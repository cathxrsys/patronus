#pragma once

#include <QAudioDevice>
#include <QAudioInput>
#include <QCamera>
#include <QCameraDevice>
#include <QElapsedTimer>
#include <QMediaCaptureSession>
#include <QMediaPlayer>
#include <QMediaRecorder>
#include <QPointer>
#include <QThread>
#include <QTimer>
#include <QVideoFrameInput>
#include <QVideoSink>
#include <memory>

class VideoNoteFile;
class VideoNoteWorker;

// One instance per recording. Camera changes never replace the encoder or
// microphone. Both the preview and encoder receive exactly the same pixels.
class VideoNoteCapture : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool canFlip READ canFlip NOTIFY cameraChanged)
  Q_PROPERTY(bool hasTorch READ hasTorch NOTIFY cameraChanged)
  Q_PROPERTY(bool torch READ torch NOTIFY cameraChanged)
  Q_PROPERTY(bool paused READ paused NOTIFY stateChanged)
  Q_PROPERTY(int duration READ duration NOTIFY durationChanged)

 public:
  explicit VideoNoteCapture(QObject* parent = nullptr);
  ~VideoNoteCapture() override;
  static bool virtualCamera();
  bool canFlip() const { return m_canFlip; }
  bool hasTorch() const { return m_hasTorch; }
  bool torch() const { return m_torch; }
  bool paused() const { return m_paused; }
  int duration() const { return m_duration; }
  Q_INVOKABLE void start(QVideoSink* preview, const QAudioDevice& device,
                         const QString& cameraId);
  std::shared_ptr<QIODevice> takeRecording();
  Q_INVOKABLE void flip();
  Q_INVOKABLE void toggleTorch();
  Q_INVOKABLE void togglePause();
  Q_INVOKABLE void finish(bool send);

 signals:
  void cameraChanged();
  void durationChanged();
  void stateChanged();
  void failed(const QString& reason);
  void finished();
  void cameraReady(const QString& cameraId);

 private:
  VideoNoteWorker* m_worker = nullptr;
  QPointer<QThread> m_thread;
  QPointer<QVideoSink> m_preview;
  std::shared_ptr<QIODevice> m_recording;
  bool m_canFlip = false, m_hasTorch = false, m_torch = false;
  bool m_paused = false, m_cancelled = false;
  int m_duration = 0;
};

// Created without multimedia objects. start() constructs them on the capture
// thread, which also owns all camera changes, conversion, encoding and probing.
class VideoNoteWorker final : public QObject {
  Q_OBJECT
 public:
  VideoNoteWorker();
  ~VideoNoteWorker() override;
  void start(const QAudioDevice& device, const QString& cameraId);
  void flip();
  void toggleTorch();
  void togglePause();
  void finish(bool send);
  void frameDelivered() { m_framePending = false; }

 signals:
  void frameReady(const QVideoFrame& video);
  void cameraState(bool canFlip, bool hasTorch, bool torch);
  void durationChanged(int duration);
  void pauseChanged(bool paused);
  void failed(const QString& reason);
  void finished(std::shared_ptr<QIODevice> recording);
  void cameraReady(const QString& cameraId);

 private:
  bool paused() const;
  bool torch() const;
  bool hasTorch() const;
  void updateCameraState();
  void selectCamera(const QCameraDevice& device);
  void tick();
  void fail(const QString& error);
  void stopped();

  std::shared_ptr<VideoNoteFile> m_mp4;
  bool m_waitingForCamera = true;
  bool m_stopped = false;
  struct Media;
  std::unique_ptr<Media> m_media;
  bool m_framePending = false;
  QTimer m_timer, m_timeout;
  QElapsedTimer m_clock;
  qint64 m_pausedAt = 0, m_pausedUs = 0;
  bool m_started = false;
  bool m_finishing = false;
  bool m_send = false;
  QString m_error;
  int m_duration = 0;
};
