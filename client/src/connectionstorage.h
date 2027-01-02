#pragma once

#include <QByteArray>
#include <QList>
#include <QString>
#include <QStringList>

#include "doubleratchet.h"
#include "pqdh.h"

class DatabaseManager;
struct ReplyInfo;

struct PendingTextMessage {
  quint64 id = 0;
  QString contactPubKey;
  QString text;
  QByteArray formats;
  quint64 timestamp = 0;
};

class ConnectionStorage {
 public:
  explicit ConnectionStorage(DatabaseManager* db = nullptr);

  QStringList loadKnownServerAddresses() const;

  bool hasPrekey(const QString& prekeyId) const;
  bool hasPrekey(const std::vector<uint8_t>& prekeyId) const;
  pqdh::KeyPairs loadPrekey(const QString& prekeyId) const;
  pqdh::KeyPairs loadPrekey(const std::vector<uint8_t>& prekeyId) const;

  // Both inbound and outbound handshakes remain invisible until the
  // first authenticated response is persisted. Never replace a live chat.
  enum class SessionResult { Stored, Duplicate, Conflict, Failed };
  SessionResult storePendingContactSession(
      const QString& serverId, const QString& peer,
      const dr::DoubleRatchet& session, const QByteArray& pendingRequest = {}) const;
  QByteArray pendingRequest(const QString& server, const QString& peer) const;

  // Materialized (non-pending) contacts the server has not yet confirmed as
  // enrolled (see ResponseEnrollAck) - candidates for
  // ConnectionManager::retryPendingMemberEnrollments() on reconnect.
  QStringList loadUnenrolledContactPubKeys(const QString& serverId) const;
  void markContactEnrolled(const QString& serverId,
                           const QString& contactPubKey) const;

  dr::DoubleRatchet loadDoubleRatchet(const QString& serverId,
                                      const QString& contactPubKey) const;
  bool saveDoubleRatchet(const QString& serverId, const QString& contactPubKey,
                         const dr::DoubleRatchet& doubleRatchet, bool confirmed = false) const;
  QList<PendingTextMessage> loadPendingTextMessages(
      const QString& serverId) const;

  bool acceptedFrame(const QString& server, const QString& peer,
                     const QByteArray& digest) const;
  void rememberFrame(const QString& server, const QString& peer,
                     const QByteArray& digest) const;

  bool hasSecret(const QString& server, const QString& peer, quint64 mid) const;
  void addTypedMessage(const quint64 messageId, const QString& serverId,
                       const QString& contactPubKey, const QString& text,
                       int messageType, quint64 timestamp, bool isOwn,
                       bool isSended, bool isReaded, bool isReceived,
                       const QByteArray& content, const ReplyInfo& reply) const;

  void addCallMessageAsync(const quint64 messageId, const QString& serverId,
                           const QString& contactPubKey, const QString& text,
                           quint64 timestamp, bool isOwn, bool isSended,
                           bool isReaded, bool isReceived) const;
  void updateMessageTimestamp(const QString& serverId,
                              const QString& contactPubKey, quint64 messageId,
                              quint64 timestamp) const;
  void updateMessageSentStatus(const QString& serverId,
                               const QString& contactPubKey,
                               quint64 messageId) const;
  void updateMessageDeliveredStatus(const QString& serverId,
                                    const QString& contactPubKey,
                                    quint64 messageId) const;

 private:
  DatabaseManager* m_db = nullptr;
};