#include "databasemanager.h"

#include <algorithm>
#include <sodium.h>
#include "cipherstore.h"
#include "secretstore.h"

#include "accountmanager.h"
#include "databaseschemaservice.h"
#include "qutils.h"
#include "voicecliputils.h"

namespace {

void restoreAudioWaveformIfNeeded(FileMessageData* fileData) {
  if (fileData == nullptr || !filemessage::isAudioMessage(*fileData) ||
      !fileData->waveform.isEmpty() || fileData->localPath.isEmpty()) {
    return;
  }

  fileData->waveform = voiceclip::buildWaveformFromFile(fileData->localPath);
}

template <typename Func>
auto runWorkerBlocking(DatabaseWorker* worker,
                       Func&& func) -> decltype(func()) {
  using ReturnType = decltype(func());
  ReturnType result{};

  if (worker == nullptr) {
    return result;
  }

  if (QThread::currentThread() == worker->thread()) {
    return func();
  }

  QMetaObject::invokeMethod(
      worker, [&result, &func]() { result = func(); },
      Qt::BlockingQueuedConnection);
  return result;
}

template <typename Func>
void runWorkerBlockingVoid(DatabaseWorker* worker, Func&& func) {
  if (worker == nullptr) {
    return;
  }

  if (QThread::currentThread() == worker->thread()) {
    func();
    return;
  }

  QMetaObject::invokeMethod(worker, std::forward<Func>(func),
                            Qt::BlockingQueuedConnection);
}

}  // namespace

bool DatabaseWorker::executeQuery(const QString& query,
                                  const QVariantList& params) {
  if (!m_database.isOpen()) {
    return false;
  }

  QSqlQuery q(m_database);
  q.prepare(query);
  for (int index = 0; index < params.size(); ++index) {
    q.bindValue(index, params.at(index));
  }

  if (!q.exec()) {
    qCritical() << "Worker executeQuery failed:" << q.lastError().text()
                << "\nQuery:" << q.lastQuery();
    return false;
  }

  return true;
}

bool DatabaseWorker::wipeAllData() {
  m_contactStore.clearRatchetCache();
  if (!m_database.isOpen()) {
    qCritical() << "Worker: DB not open, cannot wipe!";
    return false;
  }

  static const char* const tables[] = {
      "messages",     "contacts",     "prekeys",
      "blobvalues",   "textsettings", "boolsettings",
      "intsettings",  "blobsettings", "pending_file_uploads",
      "pending_album_uploads", "secret_media", "secret_views"};

  if (!m_database.transaction()) return false;
  QSqlQuery q(m_database);
  if (m_database.tables().contains("vault_cleanup") && !q.exec("DELETE FROM vault_cleanup")) {
    m_database.rollback();
    return false;
  }
  for (const char* const table : tables) {
    if (!q.exec(QStringLiteral("DELETE FROM ") + QLatin1String(table))) {
      qCritical() << "Worker wipeAllData failed on" << table
                  << q.lastError().text();
      m_database.rollback();
      return false;
    }
  }
  if (!m_database.commit()) {
    m_database.rollback();
    return false;
  }
  qDebug() << "[DatabaseWorker] wipeAllData: all account data erased";
  return true;
}

QVariantList DatabaseWorker::selectRows(const QString& query,
                                        const QVariantList& params) {
  QVariantList results;

  if (!m_database.isOpen()) {
    return results;
  }

  QSqlQuery q(m_database);
  q.prepare(query);
  for (int index = 0; index < params.size(); ++index) {
    q.bindValue(index, params.at(index));
  }

  if (!q.exec()) {
    qCritical() << "Worker selectRows failed:" << q.lastError().text()
                << "\nQuery:" << q.lastQuery();
    return results;
  }

  while (q.next()) {
    QVariantMap row;
    for (int column = 0; column < q.record().count(); ++column) {
      row[q.record().fieldName(column)] = q.value(column);
    }
    results.append(row);
  }

  return results;
}

bool DatabaseWorker::beginTransaction() {
  if (!m_database.isOpen()) {
    return false;
  }

  return m_database.transaction();
}

bool DatabaseWorker::commitTransaction() {
  if (!m_database.isOpen()) {
    return false;
  }

  return m_database.commit();
}

bool DatabaseWorker::prekeyExistsRaw(const QByteArray& prekeyId) {
  if (!m_database.isOpen()) {
    return false;
  }

  QSqlQuery q(m_database);
  q.prepare("SELECT COUNT(*) FROM prekeys WHERE id = ?");
  q.bindValue(0, prekeyId);

  if (!q.exec() || !q.next()) {
    qCritical() << "Worker prekeyExistsRaw failed:" << q.lastError().text();
    return false;
  }

  return q.value(0).toInt() > 0;
}

pqdh::KeyPairs DatabaseWorker::loadPrekeyRaw(const QByteArray& prekeyId) {
  pqdh::KeyPairs keypairs;

  if (!m_database.isOpen()) {
    return keypairs;
  }

  QSqlQuery q(m_database);
  q.prepare("SELECT * FROM prekeys WHERE id = ?");
  q.bindValue(0, prekeyId);

  if (!q.exec()) {
    qCritical() << "Worker loadPrekeyRaw failed:" << q.lastError().text();
    return keypairs;
  }

  if (q.next()) {
    keypairs.dh_pub = qutils::to_vector(q.value("dh_pub").toByteArray());
    keypairs.pq_pk = qutils::to_vector(q.value("pq_pub").toByteArray());
    keypairs.dh_priv = qutils::to_vector(q.value("dh_priv").toByteArray());
    keypairs.pq_sk = qutils::to_vector(q.value("pq_priv").toByteArray());
  }

  return keypairs;
}

dr::DoubleRatchet DatabaseWorker::loadDoubleRatchetValue(
    const QString& serverId, const QString& pubKeyFingerprint) {
  return m_contactStore.loadDoubleRatchet(serverId, pubKeyFingerprint);
}

bool DatabaseWorker::saveDoubleRatchetValue(
    const QString& serverId, const QString& pubKeyFingerprint,
    const dr::DoubleRatchet& doubleRatchet, bool confirmed) {
  return m_contactStore.saveDoubleRatchet(serverId, pubKeyFingerprint, doubleRatchet, confirmed);
}

QByteArray DatabaseWorker::loadMessageContentValue(const QString& serverId,
                                                   const QString& contactPubKey,
                                                   quint64 messageId) {
  return m_messageStore.loadMessageContentValue(serverId, contactPubKey,
                                                messageId);
}

bool DatabaseWorker::saveMessageContentValue(const QString& serverId,
                                             const QString& contactPubKey,
                                             quint64 id,
                                             const QByteArray& content) {
  return m_messageStore.saveMessageContentValue(serverId, contactPubKey, id,
                                                content);
}

quint64 DatabaseWorker::insertTypedMessageValue(
    quint64 mid, const QString& serverId, const QString& toPubKey,
    const QString& text, MessageModel::MESSAGE_TYPE type, quint64 timestamp,
    bool isOwn, bool isSended, bool isReaded, bool isReceived,
    const QByteArray& content, const ReplyInfo& reply) {
  return m_messageStore.insertTypedMessageValue(
      mid, serverId, toPubKey, text, type, timestamp, isOwn, isSended, isReaded,
      isReceived, content, reply);
}

QStringList DatabaseWorker::loadKnownServerAddressesValue() {
  return m_contactStore.loadKnownServerAddresses();
}

#include "apppaths.h"

bool DatabaseWorker::contactExistsValue(const QString& serverId,
                                        const QString& pubKeyFingerprint) {
  return m_contactStore.contactExists(serverId, pubKeyFingerprint);
}

DatabaseManager::DatabaseManager(QObject* parent,
                                 AvatarProvider* avatarProvider)
    : QObject(parent), m_isEncrypted(false), m_avatarProvider(avatarProvider) {
  qRegisterMetaType<Contact>("Contact");
  qRegisterMetaType<QList<Contact>>("QList<Contact>");
  qRegisterMetaType<Message>("Message");
  qRegisterMetaType<QList<Message>>("QList<Message>");

  m_databasePath = apppaths::databasePath();

  m_workerThread = new QThread(this);
  m_worker = new DatabaseWorker(apppaths::databasePath());

  // Move the worker object to a new thread
  m_worker->moveToThread(m_workerThread);

  // Connect signals
  connect(this, &DatabaseManager::sigAddMessage, m_worker,
          &DatabaseWorker::addMessage);
  connect(this, &DatabaseManager::sigMarkMessagesAsReaded, m_worker,
          &DatabaseWorker::markMessagesAsReaded);
  connect(this, &DatabaseManager::sigUpdateMessageSendedStatus, m_worker,
          &DatabaseWorker::updateMessageSendedStatus);
  connect(this, &DatabaseManager::sigUpdateMessageDeliveredStatus, m_worker,
          &DatabaseWorker::updateMessageDeliveredStatus);
  connect(this, &DatabaseManager::sigUpdateCallDuration, m_worker,
          &DatabaseWorker::updateCallDuration);
  connect(this, &DatabaseManager::sigLoadContacts, m_worker,
          &DatabaseWorker::loadContacts);
  connect(this, &DatabaseManager::sigLoadMessages, m_worker,
          &DatabaseWorker::loadMessages);
  connect(this, &DatabaseManager::sigDeleteContact, m_worker,
          &DatabaseWorker::onContactRemove);
  connect(this, &DatabaseManager::sigUpdateContact, m_worker,
          &DatabaseWorker::updateContactRecord);
  connect(m_worker, &DatabaseWorker::contactsLoaded, this,
          [this](const QList<Contact>& contacts) {
            if (!m_open) return;
            QList<Contact> enrichedContacts = contacts;
            enrichContactsWithAvatars(&enrichedContacts);
            emit contactsLoaded(enrichedContacts);
          });
  connect(m_worker, &DatabaseWorker::messagesLoaded, this,
          [this](const QString& server, const QString& peer, const QList<Message>& messages) {
            if (m_open) emit messagesLoaded(server, peer, messages);
          });

  connect(&MainSignals::instance(), &MainSignals::messageSended, m_worker,
          &DatabaseWorker::onMessageSended);
  connect(&MainSignals::instance(), &MainSignals::messageStatusDelivered,
          m_worker, &DatabaseWorker::onMessageStatusDelivered);
  connect(&MainSignals::instance(), &MainSignals::messageStatusSended, m_worker,
          &DatabaseWorker::onMessageStatusSended);
  connect(&MainSignals::instance(), &MainSignals::timerTicked, m_worker,
          &DatabaseWorker::onTimerTicked);
  connect(&MainSignals::instance(), &MainSignals::e2eTextMessageReceived,
          m_worker, &DatabaseWorker::onE2eTextMessageReceived);
  connect(&MainSignals::instance(), &MainSignals::allMessagesReaded, m_worker,
          &DatabaseWorker::onAllMessagesReaded);
  connect(&MainSignals::instance(), &MainSignals::allOwnMessagesReaded,
          m_worker, &DatabaseWorker::onAllOwnMessagesReaded);
  connect(&MainSignals::instance(), &MainSignals::settingSetBool, m_worker,
          &DatabaseWorker::onSettingSetBool);
  connect(&MainSignals::instance(), &MainSignals::settingSetText, m_worker,
          &DatabaseWorker::onSettingSetText);
  connect(&MainSignals::instance(), &MainSignals::settingSetBlob, m_worker,
          &DatabaseWorker::onSettingSetBlob);

  connect(&MainSignals::instance(), &MainSignals::avatarDeleted, m_worker,
          &DatabaseWorker::onAvatarDeleted);
  connect(&MainSignals::instance(), &MainSignals::messageDelete, m_worker,
          &DatabaseWorker::onMessageDelete);
  connect(&MainSignals::instance(), &MainSignals::localMessageDelete, m_worker,
          &DatabaseWorker::onMessageDelete);
  connect(&MainSignals::instance(), &MainSignals::messageDeleteReceived,
          m_worker, &DatabaseWorker::onMessageDelete);
  connect(&MainSignals::instance(), &MainSignals::contactRemove, m_worker,
          &DatabaseWorker::onContactRemove);
  connect(&MainSignals::instance(), &MainSignals::sessionRemoveReceived,
          m_worker, &DatabaseWorker::onContactRemove);
  connect(&MainSignals::instance(), &MainSignals::identityRevocationReceived,
          m_worker, &DatabaseWorker::onIdentityRevoked);
  connect(&MainSignals::instance(), &MainSignals::updateMessageDeliveredStatus,
          m_worker, &DatabaseWorker::onUpdateMessageDeliveredStatus);
  connect(&MainSignals::instance(), &MainSignals::messageReaded, m_worker,
          &DatabaseWorker::onMessageReaded);
  connect(&MainSignals::instance(), &MainSignals::clearHistory, m_worker,
          &DatabaseWorker::onClearHistory);
  connect(&MainSignals::instance(), &MainSignals::clearHistoryReceived,
          m_worker, &DatabaseWorker::onClearHistory);
  connect(&MainSignals::instance(), &MainSignals::setTimer, m_worker,
          &DatabaseWorker::onSetTimer);
  connect(&MainSignals::instance(), &MainSignals::setTimerReceived, m_worker,
          &DatabaseWorker::onSetTimer);

  connect(&MainSignals::instance(), &MainSignals::secondTimerTicked, m_worker,
          &DatabaseWorker::onSecondTimerTicked);

  // connect(&MainSignals::instance(), &MainSignals::addInfoMessage, m_worker,
  // &DatabaseWorker::onAddInfoMessage);
  connect(m_workerThread, &QThread::finished, m_worker, &QObject::deleteLater);

  m_workerThread->start();
}

DatabaseManager::~DatabaseManager() {
  closeDatabase();

  if (m_workerThread != nullptr) {
    m_workerThread->quit();
    m_workerThread->wait();
  }
}

bool DatabaseWorker::ensureSchema() {
  QString error;
  return DatabaseSchemaService{}.ensureSchema(&m_database, &error);
}

bool DatabaseWorker::initialize(const QByteArray& pass, bool create) {
  if (!cipherstore::open(m_database, m_dbPath, pass, create)) return false;
  if (ensureSchema() && secretstore::initialize(m_database, pass)) {
    cleanupPending = !arc::cleanupLegacy(m_database);
    return true;
  }
  qWarning("Profile schema initialization failed");
  closeDatabase();
  return false;
}

void DatabaseWorker::closeDatabase() {
  m_contactStore.clearRatchetCache();
  cipherstore::close(m_database);
}

bool DatabaseWorker::changePassword(const QByteArray& current, const QByteArray& next) {
  m_contactStore.clearRatchetCache();
  if (!current.isEmpty()) return cipherstore::replace(m_database, current, next);
  QStringList created;
  const bool ok = cipherstore::replace(m_database, current, next,
      [&](QSqlDatabase& db) {
        return arc::migrate(db, created) && secretstore::initialize(db, next, true);
      });
  // If reopening failed after installation, retain the new files.
  if (!ok && m_database.isOpen()) {
    for (const auto& path : created) QFile::remove(path);
  }
  if (ok) cleanupPending = !arc::cleanupLegacy(m_database);
  return ok;
}

void DatabaseManager::accessVault(QByteArray current, QByteArray next, bool change,
                                  std::function<void(bool, QVariantList)> done) {
  QMetaObject::invokeMethod(m_worker, [this, current = std::move(current),
      next = std::move(next), change, done = std::move(done)]() mutable {
    QVariantList items;
    const bool ok = m_worker->isOpen() && secretstore::authenticate(
        m_worker->m_database, current, items, change ? &next : nullptr);
    sodium_memzero(current.data(), current.size());
    sodium_memzero(next.data(), next.size());
    QMetaObject::invokeMethod(this, [done, ok, items] { done(ok, items); }, Qt::QueuedConnection);
  }, Qt::QueuedConnection);
}

bool DatabaseManager::consumeSecret(const QString& server, const QString& peer,
                                    quint64 id, const QString& path) {
  return runWorkerBlocking(m_worker, [&] {
    return secretstore::consume(m_worker->m_database, server, peer, id, path);
  });
}

bool DatabaseManager::openUnprotected() {
  if (m_open) return false;
  const bool create = !QFileInfo::exists(m_databasePath);
  if (!runWorkerBlocking(m_worker, [this, create] {
        return m_worker->initialize({}, create);
      })) return false;
  m_cleanupPending = m_worker->cleanupPending;
  publishOpen(false);
  return true;
}

void DatabaseManager::publishOpen(bool encrypted) {
  m_open = true;
  m_isEncrypted = encrypted;
  emit isEncryptedChanged();
  emit isOpenChanged();
  emit databaseOpened();
}

void DatabaseManager::authenticate(Operation op, QByteArray current, QByteArray next,
                                   std::function<void(bool)> done) {
  // Serialize all profile operations with the writer. Never send credentials
  // through public signals or hold a password for the lifetime of a session.
  const bool encrypted = !next.isEmpty();
  QMetaObject::invokeMethod(m_worker, [this, op, current = std::move(current),
      next = std::move(next), encrypted, done = std::move(done)]() mutable {
    bool ok = false;
    if (op == Operation::Unlock) {
      ok = !current.isEmpty() && m_worker->initialize(current, false);
    } else if (m_worker->isOpen()) {
      ok = op == Operation::Verify ? cipherstore::verify(m_databasePath, current)
                                   : m_worker->changePassword(current, next);
    }
    sodium_memzero(current.data(), current.size());
    sodium_memzero(next.data(), next.size());
    const bool alive = m_worker->isOpen();
    const bool pending = m_worker->cleanupPending;
    QMetaObject::invokeMethod(this, [this, op, encrypted, ok, alive, pending, done] {
      if (ok) m_cleanupPending = pending;
      if (ok && op == Operation::Unlock) publishOpen(true);
      if (ok && op == Operation::Change) {
        m_isEncrypted = encrypted;
        emit isEncryptedChanged();
      }
      if (!alive && m_open) closeDatabase();
      done(ok);
    }, Qt::QueuedConnection);
  }, Qt::QueuedConnection);
}

void DatabaseWorker::loadContacts() {
  QList<Contact> contacts = m_contactStore.loadContactsBase();
  Contact saved;
  saved.server = savedchat::server;
  saved.pubkeyFingerprint = savedchat::key;
  QSqlQuery rank(m_database);
  if (rank.exec("SELECT value FROM intsettings WHERE name = 'savedChatPinRank'") && rank.next())
    saved.pinRank = rank.value(0).toLongLong();
  contacts.append(saved);
  for (Contact& contact : contacts) {
    const Message lastMessage = m_messageStore.loadLastMessage(
        contact.server, contact.pubkeyFingerprint);
    contact.setPreview(lastMessage);
    if (!lastMessage.isReaded && !lastMessage.isOwn &&
        !lastMessage.text.isEmpty()) {
      contact.unread =
          m_messageStore.unreadCount(contact.server, contact.pubkeyFingerprint);
    }

    // Check pending file uploads — may be newer than the last sent message
    QSqlQuery pq(m_database);
    pq.prepare(
        QStringLiteral("SELECT preview_text, timestamp, message_id FROM pending_file_uploads "
                       "WHERE server_id = ? AND contact_pub_key = ? "
                       "ORDER BY timestamp DESC LIMIT 1"));
    pq.bindValue(0, contact.server);
    pq.bindValue(1, contact.pubkeyFingerprint);
    if (pq.exec() && pq.next()) {
      const quint64 pendingTs = pq.value(1).toULongLong();
      if (pendingTs >= lastMessage.t) {
        Message pending;
        pending.text = pq.value(0).toString();
        pending.t = pendingTs;
        pending.id = pq.value(2).toULongLong();
        pending.isOwn = true;
        contact.setPreview(pending);
      }
    }
  }

  std::stable_sort(contacts.begin(), contacts.end(), [](const Contact& a, const Contact& b) {
    if (a.pinRank != b.pinRank) return a.pinRank > b.pinRank;
    return a.lastActivity > b.lastActivity;
  });
  emit contactsLoaded(contacts);
}

void DatabaseWorker::loadMessages(const QString& serverId,
                                  const QString& contactPubKey) {
  emit messagesLoaded(serverId, contactPubKey,
                      m_messageStore.loadMessages(serverId, contactPubKey));
}

void DatabaseWorker::updateContactRecord(const QString& serverId,
                                         const QString& contactPubKey,
                                         const QString& firstName,
                                         const QString& lastName,
                                         const QString& aboutMe,
                                         const QString& nameStyle,
                                         const QByteArray& avatarBlob) {
  m_contactStore.updateContactRecord(serverId, contactPubKey, firstName,
                                     lastName, aboutMe, nameStyle, avatarBlob);
}

void DatabaseManager::requestContactsLoad() { emit sigLoadContacts(); }

void DatabaseManager::requestMessagesLoad(const QString& serverId,
                                          const QString& contactPubKey) {
  emit sigLoadMessages(serverId, contactPubKey);
}

void DatabaseManager::requestContactRemoval(const QString& serverId,
                                            const QString& contactPubKey) {
  emit sigDeleteContact(serverId, contactPubKey);
}

void DatabaseManager::requestContactUpdate(const QString& serverId,
                                           const QString& contactPubKey,
                                           const QString& firstName,
                                           const QString& lastName,
                                           const QString& aboutMe,
                                           const QString& nameStyle,
                                           const QByteArray& avatarBlob) {
  emit sigUpdateContact(serverId, contactPubKey, firstName, lastName, aboutMe,
                        nameStyle, avatarBlob);
}

void DatabaseManager::closeDatabase() {
  const bool wasOpen = m_open;
  m_open = false;
  runWorkerBlockingVoid(m_worker, [this] { m_worker->closeDatabase(); });
  if (wasOpen) {
    emit isOpenChanged();
    emit databaseClosed();
  }
}

bool DatabaseManager::execute(const QString& query,
                              const QVariantList& params) {
  return runWorkerBlocking(m_worker, [this, query, params]() {
    return m_worker->executeQuery(query, params);
  });
}

bool DatabaseManager::wipeAllData() {
  qDebug() << "[DatabaseManager] [wipeAllData] Erasing all account data";
  const bool wiped = runWorkerBlocking(
      m_worker, [this]() { return m_worker->wipeAllData(); });
  if (!wiped) {
    return false;
  }

  // wipeAllData() deletes every row, including the settings tables' seeded
  // defaults (e.g. ignoreSslErrors=1) - without this, they silently read back
  // as each call site's hardcoded fallback (often false/off) until the app is
  // fully restarted and ensureSchema() reseeds them on the next open.
  if (!runWorkerBlocking(m_worker, [this] { return m_worker->ensureSchema(); })) return false;
  emit defaultsReseeded();
  return true;
}

QVariantList DatabaseManager::select(const QString& query,
                                     const QVariantList& params) {
  return runWorkerBlocking(m_worker, [this, query, params]() {
    return m_worker->selectRows(query, params);
  });
}

QVariant DatabaseManager::selectOne(const QString& query,
                                    const QVariantList& params) {
  QVariantList results = select(query, params);
  if (results.isEmpty()) {
    return QVariant();
  }
  return results.first();
}

bool DatabaseManager::beginTransaction() {
  return runWorkerBlocking(m_worker,
                           [this]() { return m_worker->beginTransaction(); });
}

bool DatabaseManager::commitTransaction() {
  return runWorkerBlocking(m_worker,
                           [this]() { return m_worker->commitTransaction(); });
}

bool DatabaseManager::isOpen() const { return m_open; }

bool DatabaseManager::isEncrypted() const { return m_isEncrypted; }

QString DatabaseManager::lastError() const { return m_lastError; }

QString DatabaseManager::databasePath() const { return m_databasePath; }

void DatabaseManager::setLastError(const QString& error) {
  m_lastError = error;
  emit lastErrorChanged();
  emit errorOccurred(error);
  qWarning() << "[DatabaseManager] Error:" << error;
}

void DatabaseManager::enrichContactsWithAvatars(QList<Contact>* contacts) {
  if (contacts == nullptr || m_avatarProvider == nullptr) {
    return;
  }

  const QString timestamp = QString::number(QDateTime::currentSecsSinceEpoch());
  for (Contact& contact : *contacts) {
    const QString avatarId = AccountManager::contactAvatarId(
        contact.server, contact.pubkeyFingerprint);
    if (m_avatarProvider->hasAvatar(avatarId)) {
      contact.avatarSource = QStringLiteral("image://avatars/") + avatarId +
                             QStringLiteral("?t=") + timestamp;
    } else if (!contact.avatarBlob.isEmpty()) {
      m_avatarProvider->addAvatar(avatarId, contact.avatarBlob);
      contact.avatarSource = QStringLiteral("image://avatars/") + avatarId +
                             QStringLiteral("?t=") + timestamp;
    }
  }
}

bool DatabaseManager::recordDecryptionFailure(const QString& server, const QString& peer,
                                               const dr::MessageUID& message) {
  return runWorkerBlocking(m_worker, [&] {
    return m_worker->m_contactStore.recordDecryptionFailure(server, peer, message);
  });
}

bool DatabaseManager::verifySession(const QString& server, const QString& peer,
                                    const QString& displayed) {
  return runWorkerBlocking(m_worker, [&] {
    return m_worker->m_contactStore.verifySession(server, peer, displayed);
  });
}

bool DatabaseManager::discardMismatchedSession(const QString& server, const QString& peer,
                                               const QString& displayed) {
  const bool removed = runWorkerBlocking(m_worker, [&] {
    return m_worker->m_contactStore.discardMismatchedSession(server, peer, displayed);
  });
  if (removed && m_avatarProvider)
    m_avatarProvider->removeAvatar(AccountManager::contactAvatarId(server, peer));
  return removed;
}

bool DatabaseManager::storePendingSession(
    const QString& server, const QString& peer,
    const dr::DoubleRatchet& session, const QByteArray& pendingRequest) {
  return runWorkerBlocking(m_worker, [&] {
    return m_worker->m_contactStore.storePendingSession(
        server, peer, session, pendingRequest);
  });
}

dr::DoubleRatchet DatabaseManager::getDoubleRatchet(
    const QString& serverId, const QString& pubKeyFingerprint) {
  // The worker is the single source of truth, including immediately after
  // a local/remote delete, a pending handshake replacement or an unlock.
  return runWorkerBlocking(m_worker, [this, serverId, pubKeyFingerprint]() {
    return m_worker->loadDoubleRatchetValue(serverId, pubKeyFingerprint);
  });
}

bool DatabaseManager::setDoubleRatchet(const QString& serverId,
                                       const QString& pubKeyFingerprint,
                                       const dr::DoubleRatchet& doubleRatchet,
                                       bool confirmed) {
  return runWorkerBlocking(m_worker, [this, serverId, pubKeyFingerprint,
                                      &doubleRatchet, confirmed]() {
    return m_worker->saveDoubleRatchetValue(
        serverId, pubKeyFingerprint, doubleRatchet, confirmed);
  });
}

Message DatabaseManager::getLastMessage(const QString& serverId,
                                        const QString& contactPubKey) {
  qDebug()
      << "[DatabaseManager] [getLastMessage] Loading last message from contact"
      << contactPubKey;
  Message message;

  const QVariantMap row = selectOne(
                              "SELECT * FROM messages WHERE serverAddress = ? "
                              "AND fromPubKey = ? ORDER BY t DESC, rowid DESC LIMIT 1",
                              {serverId, contactPubKey})
                              .toMap();
  if (row.isEmpty()) {
    return message;
  }

  const MessageModel::MESSAGE_TYPE msgType =
      static_cast<MessageModel::MESSAGE_TYPE>(row.value("type").toUInt());
  if (msgType == MessageModel::MESSAGE_TYPE::TEXT) {
    message.text = row.value("text").toString();
    message.isMsg = true;
  } else if (msgType == MessageModel::MESSAGE_TYPE::CALL) {
    message.text = row.value("text").toString();
    message.isMsg = true;
    message.isCall = true;
  } else if (msgType == MessageModel::MESSAGE_TYPE::INFO) {
    message.text = row.value("text").toString();
    message.isInfo = true;
  } else if (msgType == MessageModel::MESSAGE_TYPE::FILE ||
             msgType == MessageModel::MESSAGE_TYPE::AUDIO) {
    message.text = row.value("text").toString();
    message.isMsg = true;
    message.isFile = true;
    message.isAudio = (msgType == MessageModel::MESSAGE_TYPE::AUDIO);
    filemessage::deserialize(row.value("content").toByteArray(),
                             &message.fileData);
    restoreAudioWaveformIfNeeded(&message.fileData);
  }

  const uint64_t timestamp = row.value("t").toULongLong();
  message.time = QDateTime::fromSecsSinceEpoch(timestamp).toString("HH:mm");
  message.isOwn = row.value("isOwn").toBool();
  message.isSended = row.value("isSended").toBool();
  message.isReaded = row.value("isReaded").toBool();
  message.isReceived = row.value("isReceived").toBool();
  message.id = row.value("id").toULongLong();
  message.mid = message.id;

  return message;
}

QVariantMap DatabaseManager::getLastMessageMap(const QString& serverId,
                                               const QString& contactPubKey) {
  QVariantMap map;
  Message message = getLastMessage(serverId, contactPubKey);

  map["text"] = message.text;
  map["time"] = message.time;
  map["isOwn"] = message.isOwn;
  map["isMsg"] = message.isMsg;
  map["isDate"] = message.isDate;
  map["isCall"] = message.isCall;
  map["isSended"] = message.isSended;
  map["isReaded"] = message.isReaded;
  map["isReceived"] = message.isReceived;

  return map;
}

bool DatabaseManager::contactExists(const QString& serverId,
                                    const QString& pubKeyFingerprint) {
  qDebug() << "[DatabaseManager] [contactExists] Checking existence of contact"
           << pubKeyFingerprint << "on server" << serverId;
  return runWorkerBlocking(m_worker, [this, serverId, pubKeyFingerprint]() {
    return m_worker->contactExistsValue(serverId, pubKeyFingerprint);
  });
}

bool DatabaseManager::prekeyExists(const QByteArray& prekeyId) {
  return runWorkerBlocking(m_worker, [this, prekeyId]() {
    return m_worker->prekeyExistsRaw(prekeyId);
  });
}

bool DatabaseManager::prekeyExists(const QString& prekeyId) {
  return prekeyExists(QByteArray::fromHex(prekeyId.toUtf8()));
}

bool DatabaseManager::prekeyExists(const std::vector<uint8_t>& prekeyId) {
  return prekeyExists(qutils::from_vector(prekeyId));
}

pqdh::KeyPairs DatabaseManager::getPrekey(const QByteArray& prekeyId) {
  return runWorkerBlocking(m_worker, [this, prekeyId]() {
    return m_worker->loadPrekeyRaw(prekeyId);
  });
}

pqdh::KeyPairs DatabaseManager::getPrekey(const QString& prekeyId) {
  return getPrekey(QByteArray::fromHex(prekeyId.toUtf8()));
}

pqdh::KeyPairs DatabaseManager::getPrekey(
    const std::vector<uint8_t>& prekeyId) {
  return getPrekey(qutils::from_vector(prekeyId));
}

bool DatabaseManager::updatePin(const QString& server, const QString& peer,
                                quint64 id, bool pinned, PinScope scope,
                                const Message& notice) {
  return runWorkerBlocking(m_worker, [this, server, peer, id, pinned, scope, notice]() {
    return m_worker->updatePin(server, peer, id, pinned, scope, notice);
  });
}

quint64 DatabaseManager::addTypedMessage(
    const quint64 mid, const QString& serverId, const QString& toPubKey,
    const QString& text, MessageModel::MESSAGE_TYPE type, quint64 timestamp,
    bool isOwn, bool isSended, bool isReaded, bool isReceived,
    const QByteArray& content, const ReplyInfo& reply) {
  return runWorkerBlocking(m_worker, [this, mid, serverId, toPubKey, text, type,
                                      timestamp, isOwn, isSended, isReaded,
                                      isReceived, content, reply]() {
    return m_worker->insertTypedMessageValue(
        mid, serverId, toPubKey, text, type, timestamp, isOwn, isSended,
        isReaded, isReceived, content, reply);
  });
}

quint64 DatabaseManager::addMessage(const quint64 mid, const QString& serverId,
                                    const QString& toPubKey,
                                    const QString& text, quint64 timestamp,
                                    bool isOwn, bool isMsg, bool isSended,
                                    bool isReaded, bool isReceived,
                                    bool isCall) {
  Q_UNUSED(isMsg);
  return addTypedMessage(mid, serverId, toPubKey, text,
                         isCall ? MessageModel::MESSAGE_TYPE::CALL
                                : MessageModel::MESSAGE_TYPE::TEXT,
                         timestamp, isOwn, isSended, isReaded, isReceived,
                         QByteArray());
}

quint64 DatabaseManager::addInfoMessage(const QString& serverId,
                                        const QString& toPubKey,
                                        const QString& text) {
  const Message lastMessage = getLastMessage(serverId, toPubKey);
  const quint64 messageId = lastMessage.id + 1;
  const quint64 result = addTypedMessage(
      messageId, serverId, toPubKey, text, MessageModel::MESSAGE_TYPE::INFO,
      static_cast<quint64>(QDateTime::currentDateTimeUtc().toSecsSinceEpoch()),
      true, true, true, true, QByteArray());
  return result == static_cast<quint64>(-1) ? static_cast<quint64>(-1)
                                            : messageId;
}

void DatabaseManager::NEW_THREAD_addMessage(
    const quint64 mid, const QString& serverId, const QString& toPubKey,
    const QString& text, quint64 timestamp, bool isOwn, bool isMsg,
    bool isSended, bool isReaded, bool isReceived, bool isCall) {
  // Just emit the signal. Control returns immediately.
  // Qt will copy the arguments and queue them on the other thread.
  emit sigAddMessage(mid, serverId, toPubKey, text, timestamp, isOwn, isMsg,
                     isSended, isReaded, isReceived, isCall);
}

QByteArray DatabaseManager::getMessageContent(const QString& serverId,
                                              const QString& contactPubKey,
                                              const quint64 messageId) {
  return runWorkerBlocking(m_worker,
                           [this, serverId, contactPubKey, messageId]() {
                             return m_worker->loadMessageContentValue(
                                 serverId, contactPubKey, messageId);
                           });
}

bool DatabaseManager::updateMessageContent(const QString& serverId,
                                           const QString& contactPubKey,
                                           const quint64 id,
                                           const QByteArray& content) {
  return runWorkerBlocking(m_worker,
                           [this, serverId, contactPubKey, id, content]() {
                             return m_worker->saveMessageContentValue(
                                 serverId, contactPubKey, id, content);
                           });
}

int DatabaseManager::getUnreadedCount(const QString& serverId,
                                      const QString& contactPubKey) {
  qDebug() << "[DatabaseManager] [getUnreadedCount] Getting unreaded count for "
              "contact"
           << contactPubKey;
  return selectOne(
             "SELECT COUNT(*) AS unreadCount FROM messages WHERE serverAddress "
             "= ? AND fromPubKey = ? AND isOwn = 0 AND isReaded = 0",
             {serverId, contactPubKey})
      .toMap()
      .value("unreadCount")
      .toInt();
}

int DatabaseManager::getUnreadCount(const QString& serverId,
                                    const QString& contactPubKey) {
  return getUnreadedCount(serverId, contactPubKey);
}

void DatabaseManager::updateMessageSendedStatus(const QString& serverId,
                                                const QString& contactPubKey,
                                                const quint64 id) {
  qDebug() << "[DatabaseManager] [updateMessageSendedStatus] Updating message "
              "sended status for message ID"
           << id;
  emit sigUpdateMessageSendedStatus(serverId, contactPubKey, id);
}

void DatabaseManager::updateMessageSentStatus(const QString& serverId,
                                              const QString& contactPubKey,
                                              const quint64 id) {
  updateMessageSendedStatus(serverId, contactPubKey, id);
}

void DatabaseManager::updateMessageDeliveredStatus(const QString& serverId,
                                                   const QString& contactPubKey,
                                                   const quint64 id) {
  qDebug() << "[DatabaseManager] [updateMessageDeliveredStatus] Updating "
              "message delivered status for message ID"
           << id;
  emit sigUpdateMessageDeliveredStatus(serverId, contactPubKey, id);
}

void DatabaseManager::updateCallDuration(const QString& serverId,
                                         const QString& contactPubKey,
                                         const quint64 id,
                                         quint64 durationSec) {
  emit sigUpdateCallDuration(serverId, contactPubKey, id, durationSec);
}

void DatabaseManager::storePendingFileUpload(
    const QString& serverId, const QString& contactPubKey, quint64 messageId,
    int messageType, const QString& encryptedPath, const QByteArray& fileData,
    quint64 timestamp, const QString& previewText) {
  execute(
      QStringLiteral("INSERT OR REPLACE INTO pending_file_uploads "
                     "(message_id, server_id, contact_pub_key, message_type, "
                     "encrypted_path, file_data, timestamp, preview_text) "
                     "VALUES (?, ?, ?, ?, ?, ?, ?, ?)"),
      {static_cast<qulonglong>(messageId), serverId, contactPubKey, messageType,
       encryptedPath, fileData, static_cast<qulonglong>(timestamp), previewText});
}

QVariantList DatabaseManager::loadPendingFileUploads(const QString& serverId) {
  return select(
      QStringLiteral("SELECT message_id, server_id, contact_pub_key, "
                     "message_type, encrypted_path, file_data, timestamp, "
                     "preview_text FROM pending_file_uploads "
                     "WHERE server_id = ? ORDER BY timestamp ASC"),
      {serverId});
}

QVariantList DatabaseManager::loadPendingFileUploadsForContact(
    const QString& serverId, const QString& contactPubKey) {
  return select(
      QStringLiteral("SELECT message_id, server_id, contact_pub_key, "
                     "message_type, encrypted_path, file_data, timestamp, "
                     "preview_text FROM pending_file_uploads "
                     "WHERE server_id = ? AND contact_pub_key = ? "
                     "ORDER BY timestamp ASC"),
      {serverId, contactPubKey});
}

QString DatabaseManager::pendingFileUploadEncryptedPath(
    quint64 messageId, const QString& serverId) {
  return selectOne(
             QStringLiteral("SELECT encrypted_path FROM pending_file_uploads "
                            "WHERE message_id = ? AND server_id = ?"),
             {static_cast<qulonglong>(messageId), serverId})
      .toMap()
      .value(QStringLiteral("encrypted_path"))
      .toString();
}

void DatabaseManager::deletePendingFileUpload(quint64 messageId,
                                              const QString& serverId) {
  execute(
      QStringLiteral("DELETE FROM pending_file_uploads "
                     "WHERE message_id = ? AND server_id = ?"),
      {static_cast<qulonglong>(messageId), serverId});
}

QVariantList DatabaseManager::loadPendingAlbumMessages(
    const QString& serverId) {
  return select(
      QStringLiteral(
          "SELECT id, fromPubKey, content, t, replyTo, replyPreview, "
          "replyKind, replyIsOwn FROM messages WHERE serverAddress = ? AND "
          "isOwn = 1 AND isSended = 0 AND type = ? ORDER BY t ASC, id ASC"),
      {serverId, static_cast<int>(MessageModel::MESSAGE_TYPE::ALBUM)});
}

void DatabaseManager::storePendingAlbumUpload(
    quint64 albumMessageId, const QString& serverId,
    const QString& contactPubKey, const QString& caption, quint64 timestamp,
    const ReplyInfo& reply, int totalItems, const QByteArray& itemsJson) {
  execute(
      QStringLiteral(
          "INSERT OR REPLACE INTO pending_album_uploads "
          "(album_message_id, server_id, contact_pub_key, caption, timestamp, "
          "reply_to, reply_preview, reply_kind, reply_is_own, total_items, "
          "items_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"),
      {static_cast<qulonglong>(albumMessageId), serverId, contactPubKey, caption,
       static_cast<qulonglong>(timestamp),
       static_cast<qulonglong>(reply.replyTo), reply.preview, reply.kind,
       reply.isOwn ? 1 : 0, totalItems, itemsJson});
}

QVariantList DatabaseManager::loadPendingAlbumUploads(const QString& serverId) {
  return select(
      QStringLiteral(
          "SELECT album_message_id, server_id, contact_pub_key, caption, "
          "timestamp, reply_to, reply_preview, reply_kind, reply_is_own, "
          "total_items, items_json FROM pending_album_uploads "
          "WHERE server_id = ? ORDER BY timestamp ASC"),
      {serverId});
}

void DatabaseManager::deletePendingAlbumUpload(quint64 albumMessageId,
                                               const QString& serverId) {
  execute(
      QStringLiteral("DELETE FROM pending_album_uploads "
                     "WHERE album_message_id = ? AND server_id = ?"),
      {static_cast<qulonglong>(albumMessageId), serverId});
}

QString DatabaseManager::getTimerValueS(int timerValue) {
  QString minutes = tr("minutes");
  QString minute = tr("minute");
  QString seconds = tr("seconds");
  QString second = tr("second");
  QString hours = tr("hours");
  QString hour = tr("hour");
  QString days = tr("days");
  QString day = tr("day");

  if (timerValue < 60) {
    return QString::number(timerValue) + " " +
           (timerValue == 1 ? second : seconds);
  } else if (timerValue < 3600) {
    int minutesValue = timerValue / 60;
    return QString::number(minutesValue) + " " +
           (minutesValue == 1 ? minute : minutes);
  } else if (timerValue < 86400) {
    int hoursValue = timerValue / 3600;
    return QString::number(hoursValue) + " " + (hoursValue == 1 ? hour : hours);
  } else {
    int daysValue = timerValue / 86400;
    return QString::number(daysValue) + " " + (daysValue == 1 ? day : days);
  }
  return "";
}
