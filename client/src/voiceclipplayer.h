#pragma once

#include <opus/opus.h>

#include <QObject>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#else
#include <QAudioOutput>
#include <QMediaPlayer>
#endif
#include <QBuffer>
#include <QTimer>

class VoiceClipPlayer : public QObject {
  Q_OBJECT

 public:
  explicit VoiceClipPlayer(QObject* parent = nullptr);
  ~VoiceClipPlayer() override;

  bool loadClip(const QString& localPath, QString* errorText = nullptr);
  bool play();
  bool setPlaybackSpeed(qreal speed);
  void pause();
  void stop();
  void purge() {
    stop();
    cleanupDecoder();
    m_pcmBufferDevice.close();
    m_pcmBufferDevice.buffer().fill(0);
    m_pcmBufferDevice.setData({});
    m_durationMs = 0;
  }
  void seek(qreal positionRatio);

  bool hasClip() const;
  int durationMs() const;
  int positionMs() const;

 signals:
  void positionChanged(int positionMs);
  void playbackFinished();
  void errorOccurred(const QString& errorText);

 private:
  void cleanupDecoder();
  int bytesPerMillisecond() const;

  OpusDecoder* m_decoder = nullptr;
  QBuffer m_pcmBufferDevice;
  int m_durationMs = 0;
#ifdef Q_OS_ANDROID
  void onPositionTimer();
  QTimer m_positionTimer;
  void releaseOutput();
  QJniObject m_output;
  qreal m_speed = 1.0;
#else
  QAudioOutput m_audioOutput;
  QMediaPlayer m_mediaPlayer;
  int m_pendingSeekMs = -1;
  bool m_playRequested = false;
#endif

  static constexpr int SAMPLE_RATE = 48000;
  static constexpr int CHANNELS = 1;
  static constexpr int FRAME_SIZE = 960;
  static constexpr int BYTES_PER_SAMPLE = sizeof(qint16);
};
