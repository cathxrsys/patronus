#pragma once

#include <atomic>

#include <QObject>
#include <QSemaphore>
#include <QSslError>
#include <QThread>
#include <QTimer>
#include <QUrl>

class QWebSocket;

// One instance per accepted call. Only the encrypted Opus payload crosses the
// thread boundary. The chat transport participates solely in ticket issuance.
class MediaTransport final : public QObject {
  Q_OBJECT

 public:
  explicit MediaTransport(QObject* parent = nullptr);
  ~MediaTransport() override;

  void start();
  void open(const QUrl& server, const QByteArray& ticket,
            const QList<QSslError>& acceptedErrors);
  void sendAudioFrame(const QByteArray& encrypted);
  void discardPendingAudio() { ++m_sendGeneration; }

 signals:
  void ticketNeeded();
  void audioFrameReceived(const QByteArray& encrypted);
  // Round trip to the audio relay. Negative while waiting for the peer.
  void relayLatencyChanged(int milliseconds);
  void timedOut();

 private:
  void retry();
  void requestTicket();

  QThread m_thread;
  QObject* m_worker = nullptr;
  QWebSocket* m_socket = nullptr;  // worker thread only
  std::atomic<quint64> m_sendGeneration{0};
  QSemaphore m_outbound{6};
  QSemaphore m_inbound{6};
  QTimer m_watchdog;
  QTimer m_peerTimeout;
  quint64 m_attempt = 0;
  bool m_waitingForTicket = false;
  bool m_paired = false;
};
