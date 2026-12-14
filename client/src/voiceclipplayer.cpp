#include "voiceclipplayer.h"

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#else
#include <QDataStream>
#endif
#include <vector>

#include "voicecliputils.h"

VoiceClipPlayer::VoiceClipPlayer(QObject* parent) : QObject(parent) {
#ifdef Q_OS_ANDROID
  m_positionTimer.setInterval(80);
  connect(&m_positionTimer, &QTimer::timeout, this,
          &VoiceClipPlayer::onPositionTimer);
#else
  m_mediaPlayer.setAudioOutput(&m_audioOutput);
  connect(&m_mediaPlayer, &QMediaPlayer::positionChanged, this, [this] {
    if (m_pendingSeekMs < 0) emit positionChanged(positionMs());
  });
  connect(&m_mediaPlayer, &QMediaPlayer::mediaStatusChanged, this,
          [this](QMediaPlayer::MediaStatus status) {
            if (status == QMediaPlayer::LoadedMedia) {
              // Qt opens the buffer asynchronously. A first tap on the
              // waveform can request a seek before the source is ready.
              if (m_pendingSeekMs >= 0) {
                m_mediaPlayer.setPosition(m_pendingSeekMs);
                m_pendingSeekMs = -1;
              }
              if (m_playRequested) m_mediaPlayer.play();
            } else if (status == QMediaPlayer::EndOfMedia && m_playRequested) {
              emit playbackFinished();
            }
          });
  connect(&m_mediaPlayer, &QMediaPlayer::errorOccurred, this,
          [this](QMediaPlayer::Error, const QString& message) {
            emit errorOccurred(message);
          });
#endif
}

VoiceClipPlayer::~VoiceClipPlayer() {
  stop();
  cleanupDecoder();
}

bool VoiceClipPlayer::loadClip(const QString& localPath, QString* errorText) {
  voiceclip::ClipData clipData;
  if (!voiceclip::readClip(localPath, &clipData, errorText)) {
    return false;
  }

  stop();
  cleanupDecoder();
  m_pcmBufferDevice.close();
  m_pcmBufferDevice.setData({});
  m_durationMs = 0;

  int error = OPUS_OK;
  m_decoder = opus_decoder_create(SAMPLE_RATE, CHANNELS, &error);
  if (error != OPUS_OK || !m_decoder) {
    const QString message = QStringLiteral("Failed to create Opus decoder: %1")
                                .arg(QString::fromUtf8(opus_strerror(error)));
    if (errorText) {
      *errorText = message;
    }
    cleanupDecoder();
    return false;
  }

  QByteArray playback;
  std::vector<qint16> pcmFrame(FRAME_SIZE * CHANNELS * 6);
  for (const QByteArray& opusFrame : clipData.frames) {
    const int samplesDecoded = opus_decode(
        m_decoder,
        reinterpret_cast<const unsigned char*>(opusFrame.constData()),
        opusFrame.size(), pcmFrame.data(), FRAME_SIZE * 6, 0);

    if (samplesDecoded < 0) {
      const QString message =
          QStringLiteral("Opus decode error: %1")
              .arg(QString::fromUtf8(opus_strerror(samplesDecoded)));
      if (errorText) {
        *errorText = message;
      }
      stop();
      cleanupDecoder();
      m_durationMs = 0;
      return false;
    }

    playback.append(reinterpret_cast<const char*>(pcmFrame.data()),
                    samplesDecoded * CHANNELS * BYTES_PER_SAMPLE);
  }

  cleanupDecoder();
  // Derive the end from the samples we actually have, including a padded
  // final frame. A stale duration in the file must not truncate playback.
  m_durationMs = playback.size() / bytesPerMillisecond();
  if (m_durationMs <= 0) {
    if (errorText) *errorText = tr("Voice message is empty");
    return false;
  }

#ifndef Q_OS_ANDROID
  // Wrap the decoded samples in an in-memory PCM WAV so Qt's media backend
  // can stretch speech at the requested rate without writing another file.
  QByteArray header;
  QDataStream wav(&header, QIODevice::WriteOnly);
  wav.setByteOrder(QDataStream::LittleEndian);
  wav.writeRawData("RIFF", 4);
  wav << quint32(36 + playback.size());
  wav.writeRawData("WAVEfmt ", 8);
  wav << quint32(16) << quint16(1) << quint16(CHANNELS) << quint32(SAMPLE_RATE)
      << quint32(SAMPLE_RATE * CHANNELS * BYTES_PER_SAMPLE)
      << quint16(CHANNELS * BYTES_PER_SAMPLE) << quint16(BYTES_PER_SAMPLE * 8);
  wav.writeRawData("data", 4);
  wav << quint32(playback.size());
  playback.prepend(header);
#endif
  m_pcmBufferDevice.setData(playback);
  m_pcmBufferDevice.open(QIODevice::ReadOnly);
  emit positionChanged(0);
  return true;
}

void VoiceClipPlayer::seek(qreal positionRatio) {
  if (!hasClip()) {
    return;
  }

  const int position =
      qRound(qBound<qreal>(0, positionRatio, 1) * m_durationMs);
#ifdef Q_OS_ANDROID
  releaseOutput();
  m_pcmBufferDevice.seek(qint64(position) * bytesPerMillisecond());
#else
  if (!m_mediaPlayer.sourceDevice() ||
      m_mediaPlayer.mediaStatus() == QMediaPlayer::LoadingMedia) {
    m_pendingSeekMs = position;
  } else {
    m_mediaPlayer.setPosition(position);
  }
#endif
  emit positionChanged(position);
}

bool VoiceClipPlayer::hasClip() const {
  return m_pcmBufferDevice.isOpen() && m_durationMs > 0;
}

int VoiceClipPlayer::durationMs() const { return m_durationMs; }

void VoiceClipPlayer::cleanupDecoder() {
  if (m_decoder) {
    opus_decoder_destroy(m_decoder);
    m_decoder = nullptr;
  }
}

#ifdef Q_OS_ANDROID
bool VoiceClipPlayer::setPlaybackSpeed(qreal speed) {
  if (m_output.isValid() &&
      !m_output.callMethod<jboolean>("setSpeed", "(F)Z", jfloat(speed))) {
    return false;
  }
  m_speed = speed;
  return true;
}

bool VoiceClipPlayer::play() {
  if (!hasClip()) return false;
  if (m_output.isValid()) return true;
  if (m_pcmBufferDevice.atEnd()) {
    emit playbackFinished();
    return false;
  }
  m_output = QJniObject("org/patronus/client/VoiceClipOutput");
  // Keep the decoded storage stable until releaseOutput() joins the writer.
  QJniEnvironment env;
  auto& pcm = m_pcmBufferDevice.buffer();
  const auto offset = m_pcmBufferDevice.pos();
  const auto buffer = QJniObject::fromLocalRef(
      env->NewDirectByteBuffer(pcm.data() + offset, pcm.size() - offset));
  if (!m_output.isValid() || !buffer.isValid() ||
      !m_output.callMethod<jboolean>("start", "(Ljava/nio/ByteBuffer;F)Z",
                                     buffer.object(), jfloat(m_speed))) {
    releaseOutput();
    emit errorOccurred(tr("Audio output failed to start"));
    return false;
  }
  m_positionTimer.start();
  return true;
}

void VoiceClipPlayer::releaseOutput() {
  m_positionTimer.stop();
  if (m_output.isValid()) {
    m_output.callMethod<void>("release");
    m_output = QJniObject();
  }
}

void VoiceClipPlayer::pause() {
  const int position = positionMs();
  releaseOutput();
  m_pcmBufferDevice.seek(position * bytesPerMillisecond());
  emit positionChanged(position);
}

void VoiceClipPlayer::stop() {
  releaseOutput();
  if (m_pcmBufferDevice.isOpen()) m_pcmBufferDevice.seek(0);
  emit positionChanged(0);
}

int VoiceClipPlayer::positionMs() const {
  const int elapsed =
      m_output.isValid() ? m_output.callMethod<jint>("positionMs") : 0;
  return qMin(
      m_durationMs,
      int(m_pcmBufferDevice.pos() / bytesPerMillisecond()) + qMax(0, elapsed));
}

void VoiceClipPlayer::onPositionTimer() {
  if (!m_output.isValid()) return;
  const int elapsed = m_output.callMethod<jint>("positionMs");
  if (elapsed < 0) {
    emit errorOccurred(tr("Audio output stopped unexpectedly"));
    return;
  }
  const int position =
      int(m_pcmBufferDevice.pos() / bytesPerMillisecond()) + elapsed;
  emit positionChanged(qMin(position, m_durationMs));
  if (position >= m_durationMs) emit playbackFinished();
}

#else
bool VoiceClipPlayer::setPlaybackSpeed(qreal speed) {
  m_mediaPlayer.setPlaybackRate(speed);
  // The FFmpeg backend stores rates as floats, including fractional presets.
  return qFuzzyCompare(float(m_mediaPlayer.playbackRate()), float(speed));
}

bool VoiceClipPlayer::play() {
  if (!hasClip()) return false;
  m_playRequested = true;
  if (!m_mediaPlayer.sourceDevice()) {
    m_mediaPlayer.setSourceDevice(&m_pcmBufferDevice);
  } else if (m_mediaPlayer.mediaStatus() != QMediaPlayer::LoadingMedia) {
    m_mediaPlayer.play();
  }
  return m_mediaPlayer.error() == QMediaPlayer::NoError;
}

void VoiceClipPlayer::pause() {
  m_playRequested = false;
  m_mediaPlayer.pause();
}

void VoiceClipPlayer::stop() {
  m_playRequested = false;
  m_pendingSeekMs = -1;
  m_mediaPlayer.stop();
  m_mediaPlayer.setSourceDevice(nullptr);
  emit positionChanged(0);
}

int VoiceClipPlayer::positionMs() const {
  return m_pendingSeekMs >= 0 ? m_pendingSeekMs : int(m_mediaPlayer.position());
}
#endif

int VoiceClipPlayer::bytesPerMillisecond() const {
  return (SAMPLE_RATE * CHANNELS * BYTES_PER_SAMPLE) / 1000;
}
