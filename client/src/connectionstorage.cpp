#include "connectionstorage.h"

#include <QSet>
#include <QVariantList>
#include <QVariantMap>

#include "databasemanager.h"
#include "messagemodel.h"

ConnectionStorage::ConnectionStorage(DatabaseManager* db) : m_db(db) {}

QStringList ConnectionStorage::loadKnownServerAddresses() const {
  if (m_db == nullptr) {
    return {};
  }

  QSet<QString> addresses;

  const QVariantList contactRows =
      m_db->select("SELECT serverAddress FROM contacts", {});
  for (const QVariant& rowVar : contactRows) {
    const QString address = rowVar.toMap().value("serverAddress").toString();
    if (!address.isEmpty()) {
      addresses.insert(address);
    }
  }

  const QVariantList settingRows = m_db->select(
      "SELECT value FROM textsettings WHERE name = ?", {"serverAddress"});
  for (const QVariant& rowVar : settingRows) {
    const QString address = rowVar.toMap().value("value").toString();
    if (!address.isEmpty()) {
      addresses.insert(address);
    }
  }

  return addresses.values();
}

bool ConnectionStorage::hasPrekey(const QString& prekeyId) const {
  return m_db != nullptr && m_db->prekeyExists(prekeyId);
}

bool ConnectionStorage::hasPrekey(const std::vector<uint8_t>& prekeyId) const {
  return m_db != nullptr && m_db->prekeyExists(prekeyId);
}

pqdh::KeyPairs ConnectionStorage::loadPrekey(const QString& prekeyId) const {
  return m_db != nullptr ? m_db->getPrekey(prekeyId) : pqdh::KeyPairs{};
}

pqdh::KeyPairs ConnectionStorage::loadPrekey(
    const std::vector<uint8_t>& prekeyId) const {
  return m_db != nullptr ? m_db->getPrekey(prekeyId) : pqdh::KeyPairs{};
}

QByteArray ConnectionStorage::pendingRequest(const QString& server,
                                               const QString& peer) const {
  if (!m_db) return {};
  const auto rows = m_db->select(
      "SELECT pendingRequest FROM contacts WHERE serverAddress = ? AND "
      "pubKey = ? AND isPending = 1", {server, peer});
  return rows.isEmpty() ? QByteArray{} :
      rows.first().toMap().value("pendingRequest").toByteArray();
}

ConnectionStorage::SessionResult ConnectionStorage::storePendingContactSession(
    const QString& serverId, const QString& peer,
    const dr::DoubleRatchet& session, const QByteArray& pendingRequest) const {
  if (!m_db || session.error_code != 0) return SessionResult::Failed;
  const auto rows = m_db->select(
      "SELECT isPending FROM contacts WHERE serverAddress = ? AND pubKey = ?",
      {serverId, peer});
  if (!rows.isEmpty()) {
    const auto previous = loadDoubleRatchet(serverId, peer);
    if (previous.error_code == 0 && previous.get_uid() == session.get_uid())
      return SessionResult::Duplicate;
    if (rows.first().toMap()["isPending"].toInt() == 0)
      return SessionResult::Conflict;
  }

  const bool saved = m_db->storePendingSession(serverId, peer, session, pendingRequest);
  return saved ? SessionResult::Stored : SessionResult::Failed;
}

QStringList ConnectionStorage::loadUnenrolledContactPubKeys(
    const QString& serverId) const {
  if (m_db == nullptr) {
    return {};
  }

  QStringList pubKeys;
  const QVariantList rows = m_db->select(
      "SELECT pubKey FROM contacts WHERE serverAddress = ? AND isPending = 0 "
      "AND memberEnrolled = 0",
      {serverId});
  pubKeys.reserve(rows.size());
  for (const QVariant& rowVar : rows) {
    const QString pubKey = rowVar.toMap().value("pubKey").toString();
    if (!pubKey.isEmpty()) {
      pubKeys.append(pubKey);
    }
  }
  return pubKeys;
}

void ConnectionStorage::markContactEnrolled(
    const QString& serverId, const QString& contactPubKey) const {
  if (m_db == nullptr) {
    return;
  }

  m_db->execute(
      "UPDATE contacts SET memberEnrolled = 1 WHERE serverAddress = ? AND "
      "pubKey = ?",
      {serverId, contactPubKey});
}

dr::DoubleRatchet ConnectionStorage::loadDoubleRatchet(
    const QString& serverId, const QString& contactPubKey) const {
  return m_db != nullptr ? m_db->getDoubleRatchet(serverId, contactPubKey)
                         : dr::DoubleRatchet{};
}

QList<PendingTextMessage> ConnectionStorage::loadPendingTextMessages(
    const QString& serverId) const {
  QList<PendingTextMessage> pendingMessages;
  if (m_db == nullptr) {
    return pendingMessages;
  }

  const QVariantList rows = m_db->select(
      QStringLiteral(
          "SELECT id, fromPubKey, text, t, content FROM messages WHERE "
          "serverAddress = ? AND isOwn = 1 AND isSended = 0 AND "
          "type = ? ORDER BY t ASC, id ASC"),
      {serverId, static_cast<int>(MessageModel::MESSAGE_TYPE::TEXT)});

  pendingMessages.reserve(rows.size());
  for (const QVariant& rowVar : rows) {
    const QVariantMap row = rowVar.toMap();
    PendingTextMessage message;
    message.id = row.value(QStringLiteral("id")).toULongLong();
    message.contactPubKey = row.value(QStringLiteral("fromPubKey")).toString();
    message.text = row.value(QStringLiteral("text")).toString();
    message.formats = row.value(QStringLiteral("content")).toByteArray();
    message.timestamp = row.value(QStringLiteral("t")).toULongLong();
    if (message.id == 0 || message.contactPubKey.isEmpty() ||
        message.text.isEmpty()) {
      continue;
    }
    pendingMessages.append(message);
  }

  return pendingMessages;
}

bool ConnectionStorage::saveDoubleRatchet(
    const QString& serverId, const QString& contactPubKey,
    const dr::DoubleRatchet& doubleRatchet, bool confirmed) const {
  return m_db && m_db->setDoubleRatchet(serverId, contactPubKey, doubleRatchet, confirmed);
}

bool ConnectionStorage::acceptedFrame(const QString& server, const QString& peer,
                                      const QByteArray& digest) const {
  return m_db && !m_db->select(
      "SELECT 1 FROM accepted_frames WHERE server=? AND peer=? AND digest=?",
      {server, peer, digest}).isEmpty();
}

void ConnectionStorage::rememberFrame(const QString& server, const QString& peer,
                                      const QByteArray& digest) const {
  if (!m_db) return;
  m_db->execute(
      "INSERT OR IGNORE INTO accepted_frames(server,peer,digest) "
      "SELECT serverAddress,pubKey,? FROM contacts WHERE serverAddress=? AND pubKey=?",
      {digest, server, peer});
}

bool ConnectionStorage::hasSecret(const QString& server, const QString& peer, quint64 mid) const {
  return !m_db || !m_db->select(
      "SELECT 1 FROM secret_views WHERE server=? AND peer=? AND mid=? UNION ALL "
      "SELECT 1 FROM messages WHERE serverAddress=? AND fromPubKey=? AND id=? LIMIT 1",
      {server, peer, mid, server, peer, mid}).isEmpty();
}

void ConnectionStorage::addTypedMessage(
    const quint64 messageId, const QString& serverId,
    const QString& contactPubKey, const QString& text, int messageType,
    quint64 timestamp, bool isOwn, bool isSended, bool isReaded,
    bool isReceived, const QByteArray& content, const ReplyInfo& reply) const {
  if (m_db == nullptr) {
    return;
  }

  m_db->addTypedMessage(messageId, serverId, contactPubKey, text,
                        static_cast<MessageModel::MESSAGE_TYPE>(messageType),
                        timestamp, isOwn, isSended, isReaded, isReceived,
                        content, reply);
}

void ConnectionStorage::addCallMessageAsync(
    const quint64 messageId, const QString& serverId,
    const QString& contactPubKey, const QString& text, quint64 timestamp,
    bool isOwn, bool isSended, bool isReaded, bool isReceived) const {
  if (m_db == nullptr) {
    return;
  }

  m_db->NEW_THREAD_addMessage(messageId, serverId, contactPubKey, text,
                              timestamp, isOwn, true, isSended, isReaded,
                              isReceived, true);
}

void ConnectionStorage::updateMessageTimestamp(const QString& serverId,
                                               const QString& contactPubKey,
                                               quint64 messageId,
                                               quint64 timestamp) const {
  if (m_db == nullptr || timestamp == 0) {
    return;
  }

  m_db->execute(QStringLiteral("UPDATE messages SET t = ? WHERE serverAddress "
                               "= ? AND fromPubKey = ? AND id = ?"),
                {timestamp, serverId, contactPubKey, messageId});
}

void ConnectionStorage::updateMessageSentStatus(const QString& serverId,
                                                const QString& contactPubKey,
                                                quint64 messageId) const {
  if (m_db == nullptr) {
    return;
  }

  m_db->updateMessageSentStatus(serverId, contactPubKey, messageId);
}

void ConnectionStorage::updateMessageDeliveredStatus(
    const QString& serverId, const QString& contactPubKey,
    quint64 messageId) const {
  if (m_db == nullptr) {
    return;
  }

  m_db->updateMessageDeliveredStatus(serverId, contactPubKey, messageId);
}