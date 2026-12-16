#pragma once

#include <QObject>
#include <QSemaphore>
#include <QSslError>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <atomic>

class QWebSocket;

// One instance per medium. Only encrypted payloads cross the
// thread boundary. The chat transport participates solely in ticket issuance.
class MediaTransport final : public QObject {
  Q_OBJECT

 public:
  enum class Kind { Audio, Video };
  static constexpr int maxVideoBytes = 256 * 1024;
  explicit MediaTransport(Kind kind = Kind::Audio);
  ~MediaTransport() override;

  void start();
  void open(const QUrl& server, const QByteArray& ticket,
            const QList<QSslError>& acceptedErrors);
  void sendFrame(const QByteArray& encrypted);
  void discardPending() { ++m_sendGeneration; }

 signals:
  void ticketNeeded();
  void frameReceived(const QByteArray& encrypted);
  void peerStatus(bool paired, bool videoCapable);
  void congested();
  // Round trip to the relay. Negative while waiting for the peer.
  void relayLatencyChanged(int milliseconds);
  void timedOut();

 private:
  void retry();
  void requestTicket();

  const bool m_video;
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
