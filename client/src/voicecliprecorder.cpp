#include "voicecliprecorder.h"

#ifdef Q_OS_ANDROID
#include <QCoreApplication>
#include <QJniObject>
namespace {
constexpr auto kService = "org/patronus/client/VoiceRecordingService";

void stopService() {
  QJniObject::callStaticMethod<void>(
      kService, "stop", "(Landroid/content/Context;)V",
      QNativeInterface::QAndroidApplication::context().object());
}
}  // namespace
#else
#include <QAudioFormat>
#include <QMediaDevices>
#endif
#include <cmath>

#include "audiodevicemanager.h"
#include "audiopermission.h"

VoiceClipRecorder::VoiceClipRecorder(AudioDeviceManager* audioDeviceManager,
                                     QObject* parent)
    : QObject(parent), m_audioDeviceManager(audioDeviceManager) {
#ifdef Q_OS_ANDROID
  connect(&m_levelTimer, &QTimer::timeout, this,
          &VoiceClipRecorder::onAudioDataReady);
#endif
}

VoiceClipRecorder::~VoiceClipRecorder() {
  stopRecording(false);
  cleanupEncoder();
}

void VoiceClipRecorder::startRecording() {
  if (m_recording) {
    return;
  }

  // Latch the intent to record immediately so a stopRecording() that lands
  // while the permission prompt is still pending can cancel it (see the
  // m_recording check in the callback below).
  m_recording = true;

  audiopermission::ensureMicrophoneAccess(this, [this](bool granted) {
    if (!m_recording) {
      // stopRecording()/cancelRecording() already ran; the user backed out
      // before responding to the permission prompt.
      return;
    }
    if (!granted) {
      m_recording = false;
      emit errorOccurred(
          tr("Microphone access is required to record voice messages. "
             "Enable it in system settings."));
      return;
    }
    startCapture();
  });
}

void VoiceClipRecorder::startCapture() {
  if (!setupEncoder()) {
    m_recording = false;
    return;
  }

#ifdef Q_OS_ANDROID
  startAndroidCapture();
#else
  setupAudio();
  if (!m_audioSource) {
    cleanupEncoder();
    m_recording = false;
    return;
  }

  m_pcmBuffer.clear();
  m_pcmFrames.clear();
  m_audioDevice = m_audioSource->start();
  if (!m_audioDevice) {
    emit errorOccurred(tr("Failed to start audio recording"));
    delete m_audioSource;
    m_audioSource = nullptr;
    cleanupEncoder();
    m_recording = false;
    return;
  }

  connect(m_audioDevice, &QIODevice::readyRead, this,
          &VoiceClipRecorder::onAudioDataReady);
#endif
}

#ifdef Q_OS_ANDROID
void VoiceClipRecorder::startAndroidCapture() {
  const auto title = QJniObject::fromString(tr("Recording voice message"));
  const bool started = QJniObject::callStaticMethod<jboolean>(
      kService, "start", "(Landroid/content/Context;Ljava/lang/String;)Z",
      QNativeInterface::QAndroidApplication::context().object(),
      title.object());
  AAudioStreamBuilder* builder = nullptr;
  AAudioStream* stream = nullptr;
  if (started && AAudio_createStreamBuilder(&builder) == AAUDIO_OK) {
    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_INPUT);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setSampleRate(builder, SAMPLE_RATE);
    AAudioStreamBuilder_setChannelCount(builder, CHANNELS);
    AAudioStreamBuilder_setBufferCapacityInFrames(builder, FRAME_SIZE * 12);
    if (m_audioDeviceManager &&
        m_audioDeviceManager->selectedInputIndex() > 0) {
      const int id = m_audioDeviceManager->selectedAudioInput().id().toInt();
      if (id > 0) AAudioStreamBuilder_setDeviceId(builder, id);
    }
    if (AAudioStreamBuilder_openStream(builder, &stream) != AAUDIO_OK) {
      stream = nullptr;
    }
    AAudioStreamBuilder_delete(builder);
  }
  if (!stream || AAudioStream_requestStart(stream) != AAUDIO_OK) {
    if (stream) AAudioStream_close(stream);
    if (started) stopService();
    cleanupEncoder();
    m_recording = false;
    emit errorOccurred(tr("Failed to start audio recording"));
    return;
  }
  m_stopping = false;
  m_captureThread = std::thread(&VoiceClipRecorder::captureLoop, this, stream);
  m_levelTimer.start(40);
}

// Qt may suspend its event loop with the screen off. Read and compress here,
// leaving only small Opus packets and waveform levels for the UI to collect.
void VoiceClipRecorder::captureLoop(AAudioStream* stream) {
  QByteArray frame(BYTES_PER_FRAME, 0);
  int filled = 0;
  int timeouts = 0;
  int servicePoll = 0;
  QString error;
  while (!m_stopping) {
    const int count =
        AAudioStream_read(stream, frame.data() + filled * sizeof(qint16),
                          FRAME_SIZE - filled, 100000000);
    if (count < 0 || (count == 0 && ++timeouts >= 20) ||
        (servicePoll++ % 10 == 0 &&
         !QJniObject::callStaticMethod<jboolean>(kService, "active", "()Z"))) {
      error = tr("Audio input error (code %1)").arg(count);
      break;
    }
    if (!count) continue;
    timeouts = 0;
    filled += count;
    if (filled < FRAME_SIZE) continue;
    QByteArray packet = encodeFrame(frame, &error);
    if (packet.isEmpty()) break;
    const auto level = calculateLevel(frame);
    std::lock_guard lock(m_mutex);
    m_pending.emplaceBack(std::move(packet), level);
    filled = 0;
  }
  AAudioStream_requestStop(stream);
  AAudioStream_close(stream);
  stopService();
  if (!error.isEmpty()) {
    std::lock_guard lock(m_mutex);
    m_captureError = error;
  }
}

void VoiceClipRecorder::drainFrames() {
  decltype(m_pending) ready;
  {
    std::lock_guard lock(m_mutex);
    ready.swap(m_pending);
  }
  for (const auto& [packet, level] : std::as_const(ready)) {
    emit frameEncoded(packet);
    emit frameLevelCaptured(level);
  }
}

void VoiceClipRecorder::onAudioDataReady() {
  bool failed;
  {
    std::lock_guard lock(m_mutex);
    failed = !m_captureError.isEmpty();
  }
  if (failed) {
    stopRecording(false);
    return;
  }
  drainFrames();
}

void VoiceClipRecorder::stopRecording(bool finalize) {
  if (!m_recording) return;
  m_levelTimer.stop();
  m_stopping = true;
  if (m_captureThread.joinable()) m_captureThread.join();
  if (finalize && m_captureError.isEmpty()) drainFrames();
  m_pending.clear();
  m_recording = false;
  cleanupEncoder();
  if (!m_captureError.isEmpty()) {
    const auto error = std::exchange(m_captureError, QString());
    emit errorOccurred(error);
  }
}
#else
void VoiceClipRecorder::stopRecording(bool finalize) {
  if (!m_recording) {
    return;
  }

  if (m_audioSource) {
    m_audioSource->stop();
    delete m_audioSource;
    m_audioSource = nullptr;
  }

  m_audioDevice = nullptr;

  if (finalize) {
    finalizeEncoding();
  } else {
    m_pcmBuffer.clear();
    m_pcmFrames.clear();
  }

  m_recording = false;

  cleanupEncoder();
}

void VoiceClipRecorder::onAudioDataReady() {
  if (!m_audioDevice || !m_encoder) {
    return;
  }

  m_pcmBuffer.append(m_audioDevice->readAll());

  while (m_pcmBuffer.size() >= BYTES_PER_FRAME) {
    const QByteArray frame = m_pcmBuffer.first(BYTES_PER_FRAME);
    m_pcmBuffer.remove(0, BYTES_PER_FRAME);
    m_pcmFrames.append(frame);

    emit frameLevelCaptured(calculateLevel(frame));
  }
}

void VoiceClipRecorder::setupAudio() {
  QAudioFormat format;
  format.setSampleRate(SAMPLE_RATE);
  format.setChannelCount(CHANNELS);
  format.setSampleFormat(QAudioFormat::Int16);

  const QAudioDevice inputDevice =
      m_audioDeviceManager != nullptr
          ? m_audioDeviceManager->selectedAudioInput()
          : QMediaDevices::defaultAudioInput();

  if (!inputDevice.isFormatSupported(format)) {
    emit errorOccurred(tr("Audio format not supported"));
    return;
  }

  m_audioSource = new QAudioSource(inputDevice, format, this);
  m_audioSource->setBufferSize(BYTES_PER_FRAME * 12);
  connect(
      m_audioSource, &QAudioSource::stateChanged, this,
      [this](QAudio::State state) {
        if (state == QAudio::StoppedState && m_audioSource &&
            m_audioSource->error() != QAudio::NoError) {
          qWarning() << "[VoiceClipRecorder] Audio source stopped with error:"
                     << m_audioSource->error();
          emit errorOccurred(
              tr("Audio input error (code %1)").arg(m_audioSource->error()));
        }
      });
}

void VoiceClipRecorder::finalizeEncoding() {
  if (!m_encoder) {
    return;
  }

  if (!m_pcmBuffer.isEmpty()) {
    QByteArray paddedFrame = m_pcmBuffer;
    if (paddedFrame.size() < BYTES_PER_FRAME) {
      paddedFrame.append(
          QByteArray(BYTES_PER_FRAME - paddedFrame.size(), '\0'));
    }
    m_pcmFrames.append(paddedFrame);
    m_pcmBuffer.clear();
  }

  for (const QByteArray& frame : std::as_const(m_pcmFrames)) {
    QString error;
    const auto opusData = encodeFrame(frame, &error);
    if (opusData.isEmpty()) {
      emit errorOccurred(error);
      m_pcmFrames.clear();
      return;
    }
    emit frameEncoded(opusData);
  }

  m_pcmFrames.clear();
}

#endif

bool VoiceClipRecorder::setupEncoder() {
  cleanupEncoder();

  int error = OPUS_OK;
  m_encoder = opus_encoder_create(SAMPLE_RATE, CHANNELS, OPUS_APPLICATION_AUDIO,
                                  &error);
  if (error != OPUS_OK || !m_encoder) {
    emit errorOccurred(QStringLiteral("Failed to create Opus encoder: %1")
                           .arg(QString::fromUtf8(opus_strerror(error))));
    m_encoder = nullptr;
    return false;
  }

  opus_encoder_ctl(m_encoder, OPUS_SET_BITRATE(24000));
  opus_encoder_ctl(m_encoder, OPUS_SET_COMPLEXITY(4));
  opus_encoder_ctl(m_encoder, OPUS_SET_SIGNAL(OPUS_SIGNAL_VOICE));
  opus_encoder_ctl(m_encoder, OPUS_SET_DTX(1));
  opus_encoder_ctl(m_encoder, OPUS_SET_INBAND_FEC(0));
  opus_encoder_ctl(m_encoder, OPUS_SET_PACKET_LOSS_PERC(0));
  return true;
}

void VoiceClipRecorder::cleanupEncoder() {
  if (m_encoder) {
    opus_encoder_destroy(m_encoder);
    m_encoder = nullptr;
  }
}

QByteArray VoiceClipRecorder::encodeFrame(const QByteArray& frame,
                                          QString* error) {
  QByteArray packet(4000, 0);
  const int bytes = opus_encode(
      m_encoder, reinterpret_cast<const qint16*>(frame.constData()), FRAME_SIZE,
      reinterpret_cast<unsigned char*>(packet.data()), packet.size());
  if (bytes < 0) {
    *error = QStringLiteral("Opus encode error: %1")
                 .arg(QString::fromUtf8(opus_strerror(bytes)));
    return {};
  }
  packet.resize(bytes);
  packet.squeeze();
  return packet;
}

qreal VoiceClipRecorder::calculateLevel(const QByteArray& pcmData) const {
  if (pcmData.isEmpty()) {
    return 0.0;
  }

  const auto* samples = reinterpret_cast<const qint16*>(pcmData.constData());
  const int sampleCount = pcmData.size() / static_cast<int>(sizeof(qint16));
  if (sampleCount <= 0) {
    return 0.0;
  }

  qint64 sumSquares = 0;
  for (int index = 0; index < sampleCount; ++index) {
    const qint64 sample = samples[index];
    sumSquares += sample * sample;
  }

  const qreal rms = std::sqrt(static_cast<qreal>(sumSquares) /
                              static_cast<qreal>(sampleCount));
  constexpr qreal kSpeechReference = 5000.0;
  return qBound<qreal>(0.0, rms / kSpeechReference, 1.0);
}
