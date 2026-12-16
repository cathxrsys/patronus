#pragma once

#include <QCamera>
#include <QElapsedTimer>
#include <QMediaCaptureSession>
#include <QPointer>
#include <QQueue>
#include <QTimer>
#include <QVideoSink>
#include <atomic>

#include "callcodec.h"
#include "mediatransport.h"
#include "videoframecipher.h"

class CallVideo final : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool available READ available NOTIFY changed)
  Q_PROPERTY(bool enabled READ enabled NOTIFY changed)
  Q_PROPERTY(bool cameraActive READ cameraActive NOTIFY cameraActiveChanged)
  Q_PROPERTY(bool localVisible READ localVisible NOTIFY changed)
  Q_PROPERTY(bool remoteVisible READ remoteVisible NOTIFY changed)
  Q_PROPERTY(bool canFlip READ canFlip NOTIFY changed)
  Q_PROPERTY(bool paused READ paused NOTIFY changed)
 public:
  CallVideo(const std::vector<uint8_t>& send,
            const std::vector<uint8_t>& receive);
  ~CallVideo() override;
  bool available() const { return m_available; }
  bool enabled() const { return m_enabled; }
  bool cameraActive() const { return m_cameraActive; }
  bool localVisible() const { return m_localVisible; }
  bool remoteVisible() const { return m_remoteVisible; }
  bool canFlip() const;
  bool paused() const { return m_enabled && m_rate.paused(); }
  Q_INVOKABLE void attach(QVideoSink* local, QVideoSink* remote);
  Q_INVOKABLE void startCamera();
  Q_INVOKABLE void stopCamera();
  Q_INVOKABLE void flip();
  void peerStatus(bool paired, bool capable);
  bool receiveControl(const QByteArray& bytes);
  void audioState(int latency, int buffered, bool underrun);

 signals:
  void changed();
  void cameraActiveChanged(bool active);
  void failed(const QString& message);
  void control(const QByteArray& packet);
  void transportCreated(MediaTransport* transport);

 private:
  struct Worker;
  void selectCamera(const QCameraDevice& device);
  void cameraFailed();
  void capture();
  void updateTransport();
  void report();
  void tick();
  void receive(const QByteArray& encrypted);
  void decodeNext();
  void resetDecoder();
  void clearRemote();
  void display(const QVideoFrame& frame, quint32 timestamp, quint32 generation);
  VideoFrameCipher m_pictures, m_control;
  std::unique_ptr<MediaTransport> m_transport;
  std::unique_ptr<Worker> m_encoder, m_decoder;
  QPointer<QVideoSink> m_local, m_remote;
  std::atomic_bool m_fresh{false};
  QVideoSink m_input;
  QMediaCaptureSession m_source;
  std::unique_ptr<QCamera> m_camera;
  QTimer m_capture, m_watchdog, m_timer;
  QElapsedTimer m_clock;
  VideoRate m_rate;
  VideoColor m_color = VideoColor::BT601;
  struct Picture {
    QByteArray bytes;
    QSize size;
    quint32 stamp;
  };
  QQueue<Picture> m_pending;
  qint64 m_lastArrival = -1;
  quint32 m_lastStamp = 0;
  double m_jitterMs = 0;
  bool m_available = false, m_enabled = false, m_peerEnabled = false,
       m_paired = false;
  // Starts with the first usable frame and survives a front/back switch.
  bool m_cameraActive = false;
  bool m_localVisible = false, m_remoteVisible = false, m_busy = false,
       m_decoding = false;
  bool m_forceKey = true, m_needKey = true, m_congested = false,
       m_starved = false;
  quint32 m_generation = 0, m_peerGeneration = 0, m_displayGeneration = 0;
  quint32 m_lastDisplayed = 0;
  int m_roundTrip = 0;
  bool m_peerStarved = false;
  quint32 m_sequence = 0, m_received = 0, m_peerTime = 0;
  int m_latency = -1, m_buffered = 0, m_ticks = 0, m_slow = 0, m_failures = 0;
  int m_drops = 0, m_bytes = 0, m_sent = 0, m_peerReceived = 0;
  qint64 m_lastReport = -1, m_lastPicture = -1, m_nextEncode = 0,
         m_lastKey = -2000;
};
