#include "mediatransport.h"

#include <QDeadlineTimer>
#include <QNetworkRequest>
#include <QSslConfiguration>
#include <QWebSocket>

#include "appversion.h"
#include "wireprotocol.h"

namespace {
constexpr int kMaxAgeMs = 120;
constexpr int kMaxFrame = 8 + 16 + 4000;  // nonce, AEAD tag, encoder capacity
constexpr int kMinFrame = 8 + 16 + 1;
constexpr int kSocketTimeoutMs = 5000;
constexpr int kPeerTimeoutMs = 15000;
}  // namespace

MediaTransport::MediaTransport(QObject* parent) : QObject(parent) {
  m_watchdog.setSingleShot(true);
  m_peerTimeout.setSingleShot(true);
  connect(&m_watchdog, &QTimer::timeout, this, &MediaTransport::retry);
  connect(&m_peerTimeout, &QTimer::timeout, this, [this] {
    m_watchdog.stop();
    emit timedOut();
  });
}

MediaTransport::~MediaTransport() {
  // The worker never waits on the owner. Its child socket is destroyed on
  // its own thread, and queued deliveries die with this call's QObject.
  m_thread.quit();
  m_thread.wait();
}

void MediaTransport::start() {
  if (m_worker) return;
  m_worker = new QObject;
  m_worker->moveToThread(&m_thread);
  connect(&m_thread, &QThread::finished, m_worker, &QObject::deleteLater);
  m_thread.start();
  m_peerTimeout.start(kPeerTimeoutMs);
  requestTicket();
}

void MediaTransport::requestTicket() {
  m_waitingForTicket = true;
  m_watchdog.start(3000);
  emit ticketNeeded();
}

void MediaTransport::retry() {
  ++m_attempt;  // ignore callbacks queued by the previous socket
  m_paired = false;
  emit relayLatencyChanged(-1);
  m_watchdog.stop();
  m_waitingForTicket = false;
  QMetaObject::invokeMethod(m_worker, [this] {
    if (!m_socket) return;
    m_socket->disconnect(m_worker);
    m_socket->abort();
    m_socket->deleteLater();
    m_socket = nullptr;
  });
  QTimer::singleShot(500, this, &MediaTransport::requestTicket);
}

void MediaTransport::open(const QUrl& server, const QByteArray& ticket,
                          const QList<QSslError>& acceptedErrors) {
  if (!m_waitingForTicket || ticket.size() != wire::kAudioTicketSize ||
      server.scheme() != QStringLiteral("https") || server.host().isEmpty())
    return;
  m_waitingForTicket = false;
  m_watchdog.start(kSocketTimeoutMs);
  QUrl url = server.resolved(QUrl(QStringLiteral("/media/audio")));
  url.setScheme(QStringLiteral("wss"));
  QNetworkRequest request(url);
  request.setRawHeader("Authorization", "Bearer " + ticket.toHex());
  request.setRawHeader("X-Protocol-Version", appversion::kProtocolVersion);

  const auto attempt = ++m_attempt;
  QMetaObject::invokeMethod(m_worker, [this, attempt, request, acceptedErrors] {
    m_socket =
        new QWebSocket(QString(), QWebSocketProtocol::VersionLatest, m_worker);
    m_socket->setMaxAllowedIncomingFrameSize(kMaxFrame);
    m_socket->setMaxAllowedIncomingMessageSize(kMaxFrame);
    auto ssl = QSslConfiguration::defaultConfiguration();
    ssl.setProtocol(QSsl::TlsV1_2OrLater);
    ssl.setPeerVerifyMode(QSslSocket::VerifyPeer);
    m_socket->setSslConfiguration(ssl);
    // Self-hosted servers can use a self-signed certificate. Only reuse
    // exceptions already accepted for this server on the chat connection.
    if (!acceptedErrors.isEmpty()) m_socket->ignoreSslErrors(acceptedErrors);

    const auto lost = [this, attempt] {
      QMetaObject::invokeMethod(this, [this, attempt] {
        if (attempt == m_attempt) retry();
      });
    };
    connect(m_socket, &QWebSocket::disconnected, m_worker, lost);
    connect(m_socket, &QWebSocket::errorOccurred, m_worker, lost);
    connect(m_socket, &QWebSocket::pong, m_worker, [this, attempt](quint64 ms) {
      QMetaObject::invokeMethod(this, [this, attempt, ms] {
        if (attempt == m_attempt && m_paired)
          emit relayLatencyChanged(static_cast<int>(ms));
      });
    });
    connect(m_socket, &QWebSocket::binaryMessageReceived, m_worker,
            [this, attempt](const QByteArray& data) {
              if (data.size() == 1 && (data[0] == 0 || data[0] == 1)) {
                const bool paired = data[0] == 1;
                QMetaObject::invokeMethod(this, [this, attempt, paired] {
                  if (attempt != m_attempt) return;
                  m_watchdog.start(kSocketTimeoutMs);
                  m_paired = paired;
                  if (paired)
                    m_peerTimeout.start(kPeerTimeoutMs);
                  else
                    emit relayLatencyChanged(-1);
                });
                if (paired) m_socket->ping();
                return;
              }
              if (data.size() < kMinFrame || !m_inbound.tryAcquire()) return;
              QMetaObject::invokeMethod(
                  this,
                  [this, attempt, data, deadline = QDeadlineTimer(kMaxAgeMs)] {
                    m_inbound.release();
                    if (attempt == m_attempt && !deadline.hasExpired())
                      emit audioFrameReceived(data);
                  });
            });
    m_socket->open(request);
  });
}

void MediaTransport::sendAudioFrame(const QByteArray& encrypted) {
  // Bound both the Qt event queue and the socket backlog. Never wait for IO
  // or replay frames captured while disconnected.
  if (!m_worker || m_waitingForTicket || !m_outbound.tryAcquire()) return;
  QMetaObject::invokeMethod(
      m_worker, [this, encrypted, generation = m_sendGeneration.load(),
                 deadline = QDeadlineTimer(kMaxAgeMs)] {
        m_outbound.release();
        if (generation != m_sendGeneration || !m_socket ||
            m_socket->state() != QAbstractSocket::ConnectedState ||
            deadline.hasExpired() || m_socket->bytesToWrite() > 0)
          return;
        m_socket->sendBinaryMessage(encrypted);
      });
}
