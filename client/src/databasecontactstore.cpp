#include "databasecontactstore.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <QSqlError>
#include <QSqlQuery>

#include "nlohmann/json.hpp"
#include "apppaths.h"
#include "arcfile.h"
#include "messagemodel.h"
#include "qutils.h"

namespace {
QByteArray sessionUid(const dr::DoubleRatchet& session) {
  const auto& id = session.get_uid();
  return QByteArray(reinterpret_cast<const char*>(id.data()), id.size());
}
}  // namespace

DatabaseContactStore::DatabaseContactStore(QSqlDatabase* database)
    : m_database(database) {}

void DatabaseContactStore::setDatabase(QSqlDatabase* database) {
  clearRatchetCache();
  m_database = database;
}

bool DatabaseContactStore::ensureOpen() const {
  return m_database && m_database->isOpen();
}

QList<Contact> DatabaseContactStore::loadContactsBase() const {
  QList<Contact> contacts;
  if (!ensureOpen()) {
    return contacts;
  }

  QSqlQuery query(*m_database);
  if (!query.exec("SELECT value FROM blobvalues WHERE name='public_key'") ||
      !query.next()) return contacts;
  const auto ownIdentity = qutils::to_vector(query.value(0).toByteArray());
  query.finish();
  // Pending rows are invite-gated sessions that have not yet proven knowledge
  // of our invite secret — they must never surface as contacts.
  query.prepare("SELECT * FROM contacts WHERE isPending = 0");
  if (!query.exec()) {
    qCritical() << "ContactStore loadContactsBase failed:"
                << query.lastError().text();
    return contacts;
  }

  while (query.next()) {
    Contact contact;
    contact.firstName = query.value("firstName").toString();
    if (contact.firstName.isEmpty()) {
      contact.firstName = QStringLiteral("Anonymous");
      contact.lastName.clear();
      contact.avatarSource = QStringLiteral("resources/avatars/anonymous.svg");
    } else {
      contact.lastName = query.value("lastName").toString();
    }

    contact.server = query.value("serverAddress").toString();
    contact.pubkeyFingerprint = query.value("pubKey").toString();
    contact.aboutMe = query.value("aboutMe").toString();
    contact.nameStyle = query.value("nameStyle").toString();
    contact.timerValue = query.value("timerValue").toInt();
    contact.avatar =
        contact.firstName.isEmpty() ? QString() : contact.firstName[0];
    contact.avatarBlob = query.value("avatar").toByteArray();
    const QDateTime lastOnline = QDateTime::fromString(
        query.value("lastOnline").toString(), Qt::ISODate);
    if (lastOnline.isValid()) {
      contact.lastOnline = lastOnline.toString(Qt::ISODate);
      contact.lastSeenAge = qMax<qint64>(
          0, QDateTime::currentSecsSinceEpoch() - lastOnline.toSecsSinceEpoch());
      contact.presenceReceived.start();
    }
    contact.notificationsMuted = query.value("notificationsMuted").toBool();
    contact.pinRank = query.value("pinRank").toLongLong();
    contact.revoked = query.value("revoked").toBool();

    const std::string doubleRatchetJsonString =
        query.value("doubleratchet").toString().toStdString();
    const nlohmann::json doubleRatchetJson =
        nlohmann::json::parse(doubleRatchetJsonString, nullptr, false);
    if (!doubleRatchetJson.is_discarded()) {
      dr::DoubleRatchet doubleRatchet;
      if (doubleRatchet.from_json(doubleRatchetJson)) {
        const auto peer = QByteArray::fromHex(contact.pubkeyFingerprint.toLatin1());
        contact.sessionFingerprint = QString::fromStdString(
            doubleRatchet.get_session_key_fingerprint(ownIdentity, qutils::to_vector(peer)));
        if (!contact.revoked && !contact.sessionFingerprint.isEmpty()) {
          const auto uid = sessionUid(doubleRatchet);
          contact.sessionVerified = query.value("verifiedSessionUid").toByteArray() == uid;
          contact.needsReverification = query.value("recheckSessionUid").toByteArray() == uid;
        }
      }
    }

    contacts.append(contact);
  }

  return contacts;
}

void DatabaseContactStore::updateContactRecord(
    const QString& serverId, const QString& contactPubKey,
    const QString& firstName, const QString& lastName, const QString& aboutMe,
    const QString& nameStyle, const QByteArray& avatarBlob) const {
  if (!ensureOpen()) {
    return;
  }

  QSqlQuery query(*m_database);
  query.prepare(
      "UPDATE contacts SET firstName = ?, lastName = ?, aboutMe = ?, nameStyle "
      "= ?, avatar = ? WHERE serverAddress = ? AND pubKey = ?");
  query.bindValue(0, firstName);
  query.bindValue(1, lastName);
  query.bindValue(2, aboutMe);
  query.bindValue(3, nameStyle);
  query.bindValue(4, avatarBlob);
  query.bindValue(5, serverId);
  query.bindValue(6, contactPubKey);

  if (!query.exec()) {
    qCritical() << "ContactStore updateContactRecord failed:"
                << query.lastError().text() << "\nQuery:" << query.lastQuery();
  }
}

bool DatabaseContactStore::contactExists(
    const QString& serverId, const QString& pubKeyFingerprint) const {
  if (!ensureOpen()) {
    return false;
  }

  QSqlQuery query(*m_database);
  query.prepare(
      "SELECT COUNT(*) FROM contacts WHERE serverAddress = ? AND pubKey = ?");
  query.bindValue(0, serverId);
  query.bindValue(1, pubKeyFingerprint);
  if (!query.exec() || !query.next()) {
    qCritical() << "ContactStore contactExists failed:"
                << query.lastError().text();
    return false;
  }

  return query.value(0).toInt() > 0;
}

bool DatabaseContactStore::storePendingSession(
    const QString& server, const QString& peer,
    const dr::DoubleRatchet& session, const QByteArray& pendingRequest) {
  if (!ensureOpen() || session.error_code != 0) return false;
  QSqlQuery query(*m_database);
  query.prepare(
      "INSERT INTO contacts (pubKey, firstName, lastName, aboutMe, avatar, "
      "serverAddress, doubleratchet, isPending, pendingRequest) "
      "VALUES (?, '', '', '', '', ?, ?, 1, ?) "
      "ON CONFLICT(serverAddress,pubKey) DO UPDATE SET "
      "doubleratchet=excluded.doubleratchet, pendingRequest=excluded.pendingRequest, "
      "verifiedSessionUid=NULL, recheckSessionUid=NULL "
      "WHERE contacts.isPending = 1");
  query.addBindValue(peer);
  query.addBindValue(server);
  query.addBindValue(QString::fromStdString(session.to_json().dump()));
  query.addBindValue(pendingRequest);
  if (!query.exec() || query.numRowsAffected() != 1) return false;
  ratchets_.insert({server, peer}, new dr::DoubleRatchet(session));
  return true;
}

dr::DoubleRatchet DatabaseContactStore::loadDoubleRatchet(
    const QString& serverId, const QString& pubKeyFingerprint) const {
  dr::DoubleRatchet doubleRatchet;
  if (!ensureOpen()) {
    return doubleRatchet;
  }

  const auto key = qMakePair(serverId, pubKeyFingerprint);
  if (const auto* cached = ratchets_.object(key)) return *cached;

  QSqlQuery query(*m_database);
  query.prepare(
      "SELECT doubleratchet FROM contacts WHERE serverAddress = ? AND pubKey = "
      "?");
  query.bindValue(0, serverId);
  query.bindValue(1, pubKeyFingerprint);
  if (!query.exec()) {
    qCritical() << "ContactStore loadDoubleRatchet failed:"
                << query.lastError().text();
    return doubleRatchet;
  }

  if (query.next()) {
    const std::string doubleRatchetJsonString =
        query.value("doubleratchet").toString().toStdString();
    const nlohmann::json doubleRatchetJson =
        nlohmann::json::parse(doubleRatchetJsonString, nullptr, false);
    if (!doubleRatchetJson.is_discarded()) {
      if (!doubleRatchet.from_json(doubleRatchetJson) || doubleRatchet.error_code != 0)
        return {};
      ratchets_.insert(key, new dr::DoubleRatchet(doubleRatchet));
    }
  }

  return doubleRatchet;
}

bool DatabaseContactStore::saveDoubleRatchet(
    const QString& serverId, const QString& pubKeyFingerprint,
    const dr::DoubleRatchet& doubleRatchet, bool confirmed) const {
  if (!ensureOpen() || doubleRatchet.error_code != 0) return false;

  QSqlQuery query(*m_database);
  query.prepare("UPDATE contacts SET doubleratchet = ?, "
                "verifiedSessionUid = CASE WHEN verifiedSessionUid = ? THEN verifiedSessionUid END, "
                "recheckSessionUid = CASE WHEN recheckSessionUid = ? THEN recheckSessionUid END, "
                "isPending = CASE WHEN ? THEN 0 ELSE isPending END, "
                "pendingRequest = CASE WHEN ? THEN NULL ELSE pendingRequest END "
                "WHERE serverAddress = ? AND pubKey = ?");
  query.addBindValue(QString::fromStdString(doubleRatchet.to_json().dump()));
  const auto uid = sessionUid(doubleRatchet);
  query.addBindValue(uid);
  query.addBindValue(uid);
  query.addBindValue(int(confirmed));
  query.addBindValue(int(confirmed));
  query.addBindValue(serverId);
  query.addBindValue(pubKeyFingerprint);
  const auto key = qMakePair(serverId, pubKeyFingerprint);
  if (!query.exec() || query.numRowsAffected() != 1) {
    ratchets_.remove(key);
    return false;
  }
  ratchets_.insert(key, new dr::DoubleRatchet(doubleRatchet));
  return true;
}

// Resolve the displayed code again on the worker. A click on a stale page
// must never grant trust to (or delete) the replacement session.
QByteArray DatabaseContactStore::matchingSessionUid(
    const QString& server, const QString& peer, const QString& displayed) const {
  if (!ensureOpen() || displayed.isEmpty() || savedchat::matches(server, peer)) return {};
  QSqlQuery query(*m_database);
  if (!query.exec("SELECT value FROM blobvalues WHERE name='public_key'") || !query.next())
    return {};
  const auto own = qutils::to_vector(query.value(0).toByteArray());
  query.finish();
  const auto session = loadDoubleRatchet(server, peer);
  const auto code = session.get_session_key_fingerprint(own, qutils::to_vector(peer));
  if (code.empty() || QString::fromStdString(code) != displayed) return {};
  return sessionUid(session);
}

bool DatabaseContactStore::recordDecryptionFailure(
    const QString& server, const QString& peer, const dr::MessageUID& message) {
  constexpr int threshold = 3;
  const auto session = loadDoubleRatchet(server, peer);
  // Reject other sessions and old positions, including late arrivals whose
  // skipped keys or accepted-frame digests have already expired.
  if (session.error_code != 0 || message.uid != session.get_uid() ||
      message < session.get_recv_message_uid()) return false;
  const auto uid = sessionUid(session);
  if (!m_database->transaction()) return false;
  QSqlQuery query(*m_database);
  auto run = [&](const QString& sql, const QVariantList& values) {
    if (!query.prepare(sql)) return false;
    for (const auto& value : values) query.addBindValue(value);
    return query.exec();
  };
  // While the warning is outstanding, remember retries without starting
  // another streak. Only an explicit user action can restore trust.
  bool ok = run(
      "INSERT OR IGNORE INTO failed_frames(server,peer,uid,step,seq,pending) "
      "SELECT serverAddress,pubKey,?,?,?,verifiedSessionUid IS NOT NULL FROM contacts "
      "WHERE serverAddress=? AND pubKey=? AND isPending=0 AND revoked=0 "
      "AND (verifiedSessionUid=? OR recheckSessionUid=?)",
      {uid, message.dh_ratchet_step, message.seq_num, server, peer, uid, uid});
  bool changed = false;
  if (ok && query.numRowsAffected() == 1) {
    ok = run(
        "UPDATE contacts SET recheckSessionUid=verifiedSessionUid, verifiedSessionUid=NULL "
        "WHERE serverAddress=? AND pubKey=? AND verifiedSessionUid=? AND "
        "(SELECT COUNT(*) FROM failed_frames WHERE server=? AND peer=? AND uid=? AND pending=1)>=?",
        {server, peer, uid, server, peer, uid, threshold});
    changed = ok && query.numRowsAffected() == 1;
    if (changed)
      ok = run("UPDATE failed_frames SET pending=0 WHERE server=? AND peer=? AND uid=? AND pending=1",
               {server, peer, uid});
  }
  if (!ok || !m_database->commit()) {
    qWarning() << "Could not save decryption failure" << query.lastError() << m_database->lastError();
    m_database->rollback();
    return false;
  }
  return changed;
}

bool DatabaseContactStore::verifySession(const QString& server, const QString& peer,
                                         const QString& displayed) {
  const auto uid = matchingSessionUid(server, peer, displayed);
  if (uid.isEmpty()) return false;
  QSqlQuery query(*m_database);
  query.prepare("UPDATE contacts SET verifiedSessionUid=?, recheckSessionUid=NULL "
                "WHERE serverAddress=? AND pubKey=? "
                "AND isPending=0 AND revoked=0");
  query.addBindValue(uid);
  query.addBindValue(server);
  query.addBindValue(peer);
  return query.exec() && query.numRowsAffected() == 1;
}

bool DatabaseContactStore::discardMismatchedSession(
    const QString& server, const QString& peer, const QString& displayed) {
  if (matchingSessionUid(server, peer, displayed).isEmpty() || !m_database->transaction())
    return false;
  const QString root = apppaths::filesDirectory();
  QSet<QString> files;
  auto collect = [&](const QJsonObject& item) {
    const auto relative = item.value("vault_path").toString();
    if (!relative.isEmpty()) files.insert(root + '/' + relative);
  };
  const auto erase = [&] {
    QSqlQuery query(*m_database);
    auto run = [&](const QString& sql) {
      if (!query.prepare(sql)) return false;
      query.addBindValue(server);
      query.addBindValue(peer);
      return query.exec();
    };
    if (!run("DELETE FROM contacts WHERE serverAddress=? AND pubKey=? AND isPending=0 "
             "AND revoked=0") || query.numRowsAffected() != 1) return false;
    if (!run(QStringLiteral("SELECT content FROM messages WHERE serverAddress=? AND fromPubKey=? "
             "AND type IN (%1,%2,%3)").arg(MessageModel::FILE).arg(MessageModel::AUDIO)
                  .arg(MessageModel::ALBUM))) return false;
    while (query.next()) {
      const auto obj = QJsonDocument::fromJson(query.value(0).toByteArray()).object();
      collect(obj);
      for (const auto& item : obj.value("items").toArray()) collect(item.toObject());
    }
    if (!run("SELECT encrypted_path FROM pending_file_uploads WHERE server_id=? AND contact_pub_key=?"))
      return false;
    while (query.next()) files.insert(query.value(0).toString());
    if (!run("SELECT items_json FROM pending_album_uploads WHERE server_id=? AND contact_pub_key=?"))
      return false;
    while (query.next()) {
      const auto items = QJsonDocument::fromJson(query.value(0).toByteArray()).array();
      for (const auto& value : items) {
        const auto item = value.toObject();
        files.insert(item.value("encrypted_path").toString());
        collect(QJsonDocument::fromJson(item.value("file_data").toString().toUtf8()).object());
      }
    }
    if (!run("SELECT cleanup FROM secret_views WHERE server=? AND peer=? AND cleanup IS NOT NULL"))
      return false;
    while (query.next()) files.insert(root + "/secret/" + query.value(0).toString());
    return run("DELETE FROM messages WHERE serverAddress=? AND fromPubKey=?") &&
           run("DELETE FROM pending_file_uploads WHERE server_id=? AND contact_pub_key=?") &&
           run("DELETE FROM pending_album_uploads WHERE server_id=? AND contact_pub_key=?") &&
           run("DELETE FROM secret_views WHERE server=? AND peer=?");
  };
  if (!erase() || !m_database->commit()) {
    m_database->rollback();
    return false;
  }
  ratchets_.remove({server, peer});
  // Only encrypted chat blobs under our profile. Never follow a supplied
  // external path or remove an export, a saved message or an unlocked original.
  for (const auto& path : files) {
    const QFileInfo file(path);
    if (!arc::managed(path) || (file.absolutePath() != root + "/vault" &&
        file.absolutePath() != root + "/secret") || QFileInfo(file.absolutePath()).isSymLink() ||
        QFileInfo(root).isSymLink()) continue;
    arc::forget(path);
    if (file.exists() && !QFile::remove(path)) qWarning() << "Could not remove chat attachment";
  }
  return true;
}

QStringList DatabaseContactStore::loadKnownServerAddresses() const {
  QStringList addresses;
  if (!ensureOpen()) {
    return addresses;
  }

  QSet<QString> uniqueAddresses;

  QSqlQuery contactQuery(*m_database);
  if (contactQuery.exec("SELECT serverAddress FROM contacts")) {
    while (contactQuery.next()) {
      const QString address = contactQuery.value(0).toString();
      if (!address.isEmpty()) {
        uniqueAddresses.insert(address);
      }
    }
  }

  QSqlQuery settingQuery(*m_database);
  settingQuery.prepare("SELECT value FROM textsettings WHERE name = ?");
  settingQuery.bindValue(0, QStringLiteral("serverAddress"));
  if (settingQuery.exec()) {
    while (settingQuery.next()) {
      const QString address = settingQuery.value(0).toString();
      if (!address.isEmpty()) {
        uniqueAddresses.insert(address);
      }
    }
  }

  return uniqueAddresses.values();
}

int DatabaseContactStore::contactTimerValue(
    const QString& serverId, const QString& contactPubKey) const {
  if (!ensureOpen()) {
    return -1;
  }

  QSqlQuery query(*m_database);
  query.prepare(
      "SELECT timerValue FROM contacts WHERE serverAddress = :serverAddress "
      "AND pubKey = :pubKey");
  query.bindValue(":serverAddress", serverId);
  query.bindValue(":pubKey", contactPubKey);
  if (!query.exec()) {
    qCritical() << "ContactStore contactTimerValue failed:"
                << query.lastError().text();
    return -1;
  }

  return query.next() ? query.value(0).toInt() : -1;
}

void DatabaseContactStore::deleteContactByPubKey(
    const QString& serverId, const QString& contactPubKey) const {
  ratchets_.remove({serverId, contactPubKey});
  if (!ensureOpen()) {
    return;
  }

  QSqlQuery query(*m_database);
  query.prepare(
      "DELETE FROM contacts WHERE serverAddress = :serverAddress AND pubKey = "
      ":pubKey");
  query.bindValue(":serverAddress", serverId);
  query.bindValue(":pubKey", contactPubKey);
  if (!query.exec()) {
    qCritical() << "ContactStore deleteContactByPubKey failed:"
                << query.lastError().text() << "\nQuery:" << query.lastQuery();
  }
}

void DatabaseContactStore::updateContactTimerValue(const QString& serverId,
                                                   const QString& contactPubKey,
                                                   int timerValue) const {
  if (!ensureOpen()) {
    return;
  }

  QSqlQuery query(*m_database);
  query.prepare(
      "UPDATE contacts SET timerValue = :timerValue WHERE serverAddress = "
      ":serverAddress AND pubKey = :pubKey");
  query.bindValue(":timerValue", timerValue);
  query.bindValue(":serverAddress", serverId);
  query.bindValue(":pubKey", contactPubKey);
  if (!query.exec()) {
    qCritical() << "ContactStore updateContactTimerValue failed:"
                << query.lastError().text() << "\nQuery:" << query.lastQuery();
  }
}

void DatabaseContactStore::markContactRevoked(
    const QString& serverId, const QString& contactPubKey) const {
  if (!ensureOpen()) {
    return;
  }

  QSqlQuery query(*m_database);
  query.prepare(
      "UPDATE contacts SET revoked = 1, verifiedSessionUid = NULL, recheckSessionUid = NULL "
      "WHERE serverAddress = :serverAddress "
      "AND pubKey = :pubKey");
  query.bindValue(":serverAddress", serverId);
  query.bindValue(":pubKey", contactPubKey);
  if (!query.exec()) {
    qCritical() << "ContactStore markContactRevoked failed:"
                << query.lastError().text() << "\nQuery:" << query.lastQuery();
  }
}
