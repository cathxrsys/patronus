#pragma once

#include <opus/opus.h>

#include <QObject>

#ifdef Q_OS_ANDROID
#include <aaudio/AAudio.h>

#include <QTimer>
#include <atomic>
#include <mutex>
#include <thread>
#else
#include <QAudioSource>
#endif
#include <QIODevice>

class AudioDeviceManager;

class VoiceClipRecorder : public QObject {
  Q_OBJECT

 public:
  explicit VoiceClipRecorder(AudioDeviceManager* audioDeviceManager = nullptr,
                             QObject* parent = nullptr);
  ~VoiceClipRecorder() override;

  void startRecording();
  void stopRecording(bool finalize = true);
  bool isRecording() const { return m_recording; }

 signals:
  void frameEncoded(const QByteArray& opusData);
  void frameLevelCaptured(qreal level);
  void errorOccurred(const QString& error);

 private slots:
  void onAudioDataReady();

 private:
  // Actually opens the encoder and audio input once microphone access is
  // confirmed.
  void startCapture();

  bool setupEncoder();
  void cleanupEncoder();
  QByteArray encodeFrame(const QByteArray& frame, QString* error);
  qreal calculateLevel(const QByteArray& pcmData) const;

  AudioDeviceManager* m_audioDeviceManager = nullptr;
  OpusEncoder* m_encoder = nullptr;
  bool m_recording = false;
#ifdef Q_OS_ANDROID
  void startAndroidCapture();
  void captureLoop(AAudioStream* stream);
  void drainFrames();
  QTimer m_levelTimer;
  std::thread m_captureThread;
  std::atomic_bool m_stopping{false};
  std::mutex m_mutex;
  QList<std::pair<QByteArray, qreal>> m_pending;
  QString m_captureError;
#else
  void setupAudio();
  void finalizeEncoding();
  QAudioSource* m_audioSource = nullptr;
  QIODevice* m_audioDevice = nullptr;
  QByteArray m_pcmBuffer;
  QList<QByteArray> m_pcmFrames;
#endif

  static constexpr int SAMPLE_RATE = 48000;
  static constexpr int CHANNELS = 1;
  static constexpr int FRAME_SIZE = 960;
  static constexpr int BYTES_PER_FRAME = FRAME_SIZE * CHANNELS * sizeof(qint16);
};