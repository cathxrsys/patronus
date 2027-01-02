// contactsmodel.cpp
#include "contactsmodel.h"

#include <QCoreApplication>
#include <QRegularExpression>
#include <QTimeZone>

#include "databasemanager.h"

ContactsModel::ContactsModel(QObject* parent, DatabaseManager* dbManager)
    : QAbstractListModel(parent), m_db(dbManager) {
  if (m_db != nullptr) {
    connect(m_db, &DatabaseManager::contactsLoaded, this,
            &ContactsModel::onContactsLoaded);
  }

  connect(&MainSignals::instance(), &MainSignals::contactRemove, this,
          &ContactsModel::onContactRemove);
  connect(&MainSignals::instance(), &MainSignals::sessionRemoveReceived, this,
          &ContactsModel::onContactRemove);
  connect(&MainSignals::instance(), &MainSignals::setTimer, this,
          &ContactsModel::onSetTimer);
  connect(&MainSignals::instance(), &MainSignals::setTimerReceived, this,
          &ContactsModel::onSetTimer);
  connect(&MainSignals::instance(), &MainSignals::sessionFingerprintChanged,
          this,
          [this](const QString& serverId, const QString& contactPubKey,
                 const QString& sessionFingerprint) {
            const int contactIndex = findContactIndex(serverId, contactPubKey);
            if (contactIndex < 0) {
              return;
            }

            Contact& contact = m_contacts[contactIndex];
            if (contact.sessionFingerprint == sessionFingerprint) {
              return;
            }

            contact.sessionFingerprint = sessionFingerprint;

            const QModelIndex idx = index(contactIndex);
            emit dataChanged(idx, idx, {SessionFingerprintRole});
            emit contactUpdated(contactIndex);
          });

  connect(&MainSignals::instance(),
          &MainSignals::identityRevocationReceived, this,
          [this](const QString& serverId, const QString& contactPubKey) {
            const int contactIndex = findContactIndex(serverId, contactPubKey);
            if (contactIndex < 0) {
              return;
            }

            Contact& contact = m_contacts[contactIndex];
            if (contact.revoked) {
              return;
            }

            contact.revoked = true;
            contact.sessionVerified = false;
            contact.needsReverification = false;

            const QModelIndex idx = index(contactIndex);
            emit dataChanged(idx, idx, {RevokedRole, SessionVerifiedRole, NeedsReverificationRole});
            emit contactUpdated(contactIndex);
          });
}

int ContactsModel::rowCount(const QModelIndex& parent) const {
  if (parent.isValid()) return 0;
  return m_contacts.count();
}

QVariant ContactsModel::data(const QModelIndex& index, int role) const {
  if (!index.isValid() || index.row() >= m_contacts.count()) {
    return QString("");
  }

  const Contact& contact = m_contacts[index.row()];

  switch (role) {
    case SavedRole:
      return contact.isSaved();
    case FirstNameRole:
      return getFirstName(index.row());
    case LastNameRole:
      return contact.lastName;
    case LastMessageFormatsRole:
      return contact.lastMessageFormats;
    case LastMessageRole:
      if (contact.isSaved() && contact.lastMessage.isEmpty())
        return tr("Save messages and files on this device");
      return contact.lastMessage.length() > 0
                 ? contact.lastMessage
                 : tr("Contact added. Write your first message!");
    case LastActivityRole:
      return contact.lastActivity;
    case LastMessageOwnRole:
      return contact.outgoingMessageId != 0;
    case ReceivedRole:
      return contact.received;
    case AvatarRole:
      return contact.avatar;
    case AvatarSourceRole:
      return contact.avatarSource;
    case UnreadRole:
      return contact.unread;
    case IsOnlineRole:
      return contact.isOnline;
    case EmailRole:
      return contact.email;
    case PhoneRole:
      return contact.phone;
    case ServerRole:
      return contact.server;
    case SendedRole:
      return contact.sended;
    case ReadedRole:
      return contact.readed;
    case PubkeyFingerprintRole:
      return contact.pubkeyFingerprint;
    case SessionFingerprintRole:
      return contact.sessionFingerprint;
    case SessionVerifiedRole:
      return contact.sessionVerified;
    case NeedsReverificationRole:
      return contact.needsReverification;
    case LastOnlineRole:
      return contact.lastOnline;
    case AboutMeRole:
      return contact.aboutMe;
    case NameStyleRole:
      return contact.nameStyle;
    case NotificationsMutedRole:
      return contact.notificationsMuted;
    case PinnedRole:
      return contact.pinRank > 0;
    case RevokedRole:
      return contact.revoked;
    default:
      return QString("");
  }
}

QHash<int, QByteArray> ContactsModel::roleNames() const {
  QHash<int, QByteArray> roles;
  roles[FirstNameRole] = "firstName";
  roles[LastNameRole] = "lastName";
  roles[LastMessageFormatsRole] = "lastMessageFormats";
  roles[LastMessageRole] = "lastMessage";
  roles[LastActivityRole] = "lastActivity";
  roles[LastMessageOwnRole] = "lastMessageOwn";
  roles[ReceivedRole] = "received";
  roles[AvatarRole] = "avatar";
  roles[AvatarSourceRole] = "avatarSource";
  roles[UnreadRole] = "unread";
  roles[IsOnlineRole] = "isOnline";
  roles[EmailRole] = "email";
  roles[PhoneRole] = "phone";
  roles[ServerRole] = "server";
  roles[SendedRole] = "sended";
  roles[ReadedRole] = "readed";
  roles[PubkeyFingerprintRole] = "pubkeyFingerprint";
  roles[SessionFingerprintRole] = "sessionFingerprint";
  roles[SessionVerifiedRole] = "sessionVerified";
  roles[NeedsReverificationRole] = "needsReverification";
  roles[LastOnlineRole] = "lastOnline";
  roles[AboutMeRole] = "aboutMe";
  roles[NameStyleRole] = "nameStyle";
  roles[RevokedRole] = "revoked";
  roles[NotificationsMutedRole] = "notificationsMuted";
  roles[SavedRole] = "savedChat";
  roles[PinnedRole] = "pinned";
  return roles;
}

void ContactsModel::loadFromDatabase() {
  if (m_db == nullptr) {
    setContacts({});
    return;
  }

  m_db->requestContactsLoad();
}
int ContactsModel::findContactIndex(const QString& serverId,
                                    const QString& pubkeyFingerprint) const {
  for (int i = 0; i < m_contacts.count(); ++i) {
    if (m_contacts[i].server == serverId &&
        m_contacts[i].pubkeyFingerprint == pubkeyFingerprint) {
      return i;
    }
  }

  return -1;
}

void ContactsModel::onContactsLoaded(const QList<Contact>& contacts) {
  setContacts(contacts);
}

void ContactsModel::setContacts(const QList<Contact>& contacts) {
  beginResetModel();
  m_contacts = contacts;
  endResetModel();
}

QVariantMap ContactsModel::get(int index) const {
  QVariantMap map;

  map["firstName"] = "";
  map["lastName"] = "";
  map["lastMessage"] = "";
  map["lastMessageFormats"] = QVariantList{};
  map["lastActivity"] = 0;
  map["lastMessageOwn"] = false;
  map["received"] = false;
  map["avatar"] = "";
  map["avatarSource"] = "";
  map["unread"] = 0;
  map["isOnline"] = false;
  map["email"] = "";
  map["phone"] = "";
  map["server"] = "";
  map["sended"] = 0;
  map["readed"] = false;
  map["pubkeyFingerprint"] = "";
  map["sessionFingerprint"] = "";
  map["sessionVerified"] = false;
  map["needsReverification"] = false;
  map["lastOnline"] = "";
  map["aboutMe"] = "";
  map["nameStyle"] = "";
  map["timerValue"] = 0;
  map["revoked"] = false;
  map["avatarBlob"] = QByteArray();

  if (index >= 0 && index < m_contacts.count()) {
    const Contact& contact = m_contacts[index];

    map["firstName"] = getFirstName(index);
    map["lastName"] = contact.lastName;
    map["lastMessage"] = contact.lastMessage;
    map["lastMessageFormats"] = contact.lastMessageFormats;
    map["lastActivity"] = contact.lastActivity;
    map["lastMessageOwn"] = contact.outgoingMessageId != 0;
    map["received"] = contact.received;
    map["avatar"] = contact.avatar;
    map["avatarSource"] = contact.avatarSource;
    map["unread"] = contact.unread;
    map["isOnline"] = contact.isOnline;
    map["email"] = contact.email;
    map["phone"] = contact.phone;
    map["server"] = contact.server;
    map["sended"] = contact.sended;
    map["readed"] = contact.readed;
    map["pubkeyFingerprint"] = contact.pubkeyFingerprint;
    map["sessionFingerprint"] = contact.sessionFingerprint;
    map["sessionVerified"] = contact.sessionVerified;
    map["needsReverification"] = contact.needsReverification;
    map["lastOnline"] = contact.lastOnline;
    map["aboutMe"] = contact.aboutMe;
    map["nameStyle"] = contact.nameStyle;
    map["timerValue"] = contact.timerValue;
    map["revoked"] = contact.revoked;
    if (contact.avatarBlob.size() > 0) {
      map["avatarBlob"] = contact.avatarBlob;
    }
  }

  return map;
}

QVariantMap ContactsModel::getContacts() const {
  QVariantMap contactsMap;
  for (int i = 0; i < m_contacts.count(); ++i) {
    if (!isSaved(i)) contactsMap[QString::number(contactsMap.size())] = get(i);
  }
  return contactsMap;
}

void ContactsModel::addContact(const QVariantMap& contactData) {
  if (contactData.isEmpty()) return;
  Contact contact;

  if (!contactData.contains("firstName")) {
    contact.firstName = "Anonymous";
    contact.lastName = "";
    contact.avatarSource = "resources/avatars/anonymous.svg";
  } else {
    contact.firstName = contactData["firstName"].toString();
    contact.lastName = contactData["lastName"].toString();
    contact.avatarSource = "";
    contact.avatar = contact.firstName[0];
  }

  if (!contactData.contains("lastMessage")) {
    contact.lastMessage = tr("Contact added. Write your first message!");
  } else {
    contact.lastMessage = contactData["lastMessage"].toString();
    contact.lastMessageFormats = contactData.value("lastMessageFormats").toList();
  }

  contact.server = contactData["server"].toString();
  contact.pubkeyFingerprint = contactData["pubkeyFingerprint"].toString();

  if (contactData.contains("sessionFingerprint")) {
    contact.sessionFingerprint =
        contactData.value("sessionFingerprint").toString();
  }

  if (contactData.contains("avatarBlob")) {
    contact.avatarBlob = contactData.value("avatarBlob").toByteArray();
  }

  if (contactData.contains("nameStyle")) {
    contact.nameStyle = contactData.value("nameStyle").toString();
  }

  beginInsertRows(QModelIndex(), m_contacts.count(), m_contacts.count());
  m_contacts.append(contact);
  endInsertRows();
}

void ContactsModel::addAnonymousContact(const QString& serverId,
                                        const QString& pubkeyFingerprint,
                                        const QString& sessionFingerprint,
                                        const QString& lastMessage) {
  QVariantMap contact;
  contact["firstName"] = "Anonymous";
  contact["lastName"] = "";
  contact["server"] = serverId;
  contact["pubkeyFingerprint"] = pubkeyFingerprint;
  contact["sessionFingerprint"] = sessionFingerprint;
  if (!lastMessage.isEmpty()) {
    contact["lastMessage"] = lastMessage;
  }
  addContact(contact);
}

void ContactsModel::recordDecryptionFailure(const QString& server, const QString& peer,
                                             const dr::MessageUID& message) {
  const int row = findContactIndex(server, peer);
  if (!m_db || row < 0 || isSaved(row) || m_contacts[row].revoked ||
      (!m_contacts[row].sessionVerified && !m_contacts[row].needsReverification) ||
      !m_db->recordDecryptionFailure(server, peer, message)) return;
  m_contacts[row].sessionVerified = false;
  m_contacts[row].needsReverification = true;
  emit dataChanged(index(row), index(row), {SessionVerifiedRole, NeedsReverificationRole});
  emit contactUpdated(row);
  emit reverificationRequired(server, peer);
}

bool ContactsModel::verifySession(const QString& server, const QString& peer,
                                  const QString& displayed, const QString& entered) {
  static const QRegularExpression separators(QStringLiteral("[-\\s]"));
  const QString digits = QString(entered).remove(separators);
  if (digits.size() != 20 || digits != QString(displayed).remove('-')) return false;
  return acceptSessionManually(server, peer, displayed);
}

bool ContactsModel::acceptSessionManually(const QString& server, const QString& peer,
                                          const QString& displayed) {
  const int row = findContactIndex(server, peer);
  if (!m_db || row < 0 || isSaved(row) || displayed.isEmpty() ||
      m_contacts[row].revoked || m_contacts[row].sessionFingerprint != displayed ||
      !m_db->verifySession(server, peer, displayed)) return false;
  m_contacts[row].sessionVerified = true;
  m_contacts[row].needsReverification = false;
  emit dataChanged(index(row), index(row), {SessionVerifiedRole, NeedsReverificationRole});
  emit contactUpdated(row);
  return true;
}

bool ContactsModel::discardMismatchedSession(const QString& server, const QString& peer,
                                              const QString& displayed) {
  const int row = findContactIndex(server, peer);
  if (!m_db || row < 0 || isSaved(row) || displayed.isEmpty() ||
      m_contacts[row].revoked || m_contacts[row].sessionFingerprint != displayed ||
      !m_db->discardMismatchedSession(server, peer, displayed)) return false;

  // The worker has already committed the local deletion. Do not send a
  // removal to the peer or queue a second delete against a future session.
  removeLocalRow(row);
  return true;
}

void ContactsModel::removeLocalRow(int row) {
  const QString server = m_contacts[row].server;
  const QString peer = m_contacts[row].pubkeyFingerprint;
  beginRemoveRows({}, row, row);
  m_contacts.removeAt(row);
  endRemoveRows();
  MainSignals::instance().contactRemovedIndex(row);
  MainSignals::instance().emitContactRemovedLocally(server, peer);
}

void ContactsModel::removeContactByIndex(int index) {
  if (index < 0 || index >= m_contacts.count() || isSaved(index)) return;
  if (m_db)
    m_db->requestContactRemoval(m_contacts[index].server, m_contacts[index].pubkeyFingerprint);
  removeLocalRow(index);
}

void ContactsModel::removeContactByPubKey(const QString& serverId,
                                          const QString& pubkey) {
  removeContactByIndex(findContactIndex(serverId, pubkey));
}

void ContactsModel::updateContact(const QString& serverId,
                                  const QString& pubkeyFingerprint,
                                  const QVariantMap& contactData) {
  const int contactIndex = findContactIndex(serverId, pubkeyFingerprint);
  if (contactIndex < 0) {
    return;
  }

  Contact& contact = m_contacts[contactIndex];

  if (contactData.contains("firstName")) {
    contact.firstName = contactData["firstName"].toString();
  }
  if (contactData.contains("lastName")) {
    contact.lastName = contactData["lastName"].toString();
  }
  if (contactData.contains("lastMessage")) {
    contact.lastMessage = contactData["lastMessage"].toString();
    contact.lastMessageFormats = contactData.value("lastMessageFormats").toList();
  }

  if (contactData.contains("avatar")) {
    contact.avatar = contactData["avatar"].toString();
  }
  if (contactData.contains("avatarSource")) {
    contact.avatarSource = contactData["avatarSource"].toString();
  }
  if (contactData.contains("unread")) {
    contact.unread = contactData["unread"].toInt();
  }
  if (contactData.contains("isOnline")) {
    contact.isOnline = contactData["isOnline"].toBool();
  }
  if (contactData.contains("email")) {
    contact.email = contactData["email"].toString();
  }
  if (contactData.contains("phone")) {
    contact.phone = contactData["phone"].toString();
  }
  if (contactData.contains("server")) {
    contact.server = contactData["server"].toString();
  }
  if (contactData.contains("sended")) {
    contact.sended = contactData["sended"].toInt();
  }
  if (contactData.contains("readed")) {
    contact.readed = contactData["readed"].toBool();
  }
  if (contactData.contains("sessionFingerprint")) {
    contact.sessionFingerprint = contactData["sessionFingerprint"].toString();
  }
  if (contactData.contains("lastOnline")) {
    contact.lastOnline = contactData["lastOnline"].toString();
  }
  if (contactData.contains("aboutMe")) {
    contact.aboutMe = contactData["aboutMe"].toString();
  }
  if (contactData.contains("nameStyle")) {
    contact.nameStyle = contactData["nameStyle"].toString();
  }
  if (contactData.contains("avatarBlob")) {
    contact.avatarBlob = contactData["avatarBlob"].toByteArray();

    qDebug() << "[ContactsModel] contactData['avatarBlob'] size:"
             << contact.avatarBlob.size();
    qDebug() << "[ContactsModel] Updating avatarBlob for contact with "
                "pubkeyFingerprint:"
             << contact.pubkeyFingerprint;
  }

  QModelIndex idx = index(contactIndex);

  qDebug() << "[ContactsModel] Emitting dataChanged for index" << contactIndex
           << "pubkeyFingerprint:" << contact.pubkeyFingerprint;

  emit dataChanged(idx, idx);
  emit contactUpdated(contactIndex);

  if (m_db) {
    m_db->requestContactUpdate(contact.server, contact.pubkeyFingerprint,
                               contact.firstName, contact.lastName,
                               contact.aboutMe, contact.nameStyle,
                               contact.avatarBlob);
  }
}

Q_INVOKABLE QString ContactsModel::getFirstName(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return isSaved(index) ? tr("Saved Messages") : m_contacts[index].firstName;
}

Q_INVOKABLE QString ContactsModel::getLastName(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].lastName.length() > 0 ? m_contacts[index].lastName
                                                 : "";
}

Q_INVOKABLE QString ContactsModel::getAvatar(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].avatar;
}

Q_INVOKABLE QString ContactsModel::getAvatarSource(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].avatarSource;
}

Q_INVOKABLE QString ContactsModel::getAboutMe(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].aboutMe;
}

Q_INVOKABLE QString ContactsModel::getNameStyle(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].nameStyle;
}

Q_INVOKABLE QString ContactsModel::getLastNameByKey(const QString& serverId,
                                                     const QString& pubKey) const {
  const int idx = findContactIndex(serverId, pubKey);
  if (idx < 0) return "";
  return m_contacts[idx].lastName;
}

Q_INVOKABLE QString ContactsModel::getNameStyleByKey(const QString& serverId,
                                                      const QString& pubKey) const {
  const int idx = findContactIndex(serverId, pubKey);
  if (idx < 0) return "";
  return m_contacts[idx].nameStyle;
}

Q_INVOKABLE bool ContactsModel::getIsOnline(int index) const {
  if (index < 0 || index >= m_contacts.count()) return false;
  return m_contacts[index].isOnline;
}

Q_INVOKABLE bool ContactsModel::getRevoked(int index) const {
  if (index < 0 || index >= m_contacts.count()) return false;
  return m_contacts[index].revoked;
}

Q_INVOKABLE QString ContactsModel::getPubKeyFingerprint(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].pubkeyFingerprint;
}

Q_INVOKABLE QString ContactsModel::getSessionFingerprint(int index) const {
  if (index < 0 || index >= m_contacts.count())
    return {};
  return m_contacts[index].sessionFingerprint;
}

Q_INVOKABLE QString ContactsModel::getServer(int index) const {
  if (index < 0 || index >= m_contacts.count()) return "";
  return m_contacts[index].server;
}

Q_INVOKABLE int ContactsModel::getTimerValue(int index) const {
  if (index < 0 || index >= m_contacts.count()) return 0;
  return m_contacts[index].timerValue;
}

Q_INVOKABLE QString ContactsModel::getTimerValueS(int timerValue) const {
  if (m_db == nullptr) {
    return QString();
  }

  return m_db->getTimerValueS(timerValue);
}

Q_INVOKABLE void ContactsModel::setContactOnline(
    const QString& serverId, const QString& pubkeyFingerprint, bool isOnline,
    qint64 lastSeen, qint64 serverNow) {
  const int contactIndex = findContactIndex(serverId, pubkeyFingerprint);
  if (contactIndex < 0) {
    return;
  }

  Contact& contact = m_contacts[contactIndex];
  contact.isOnline = isOnline;

  contact.lastSeenAge = isOnline ? 0 : qMax<qint64>(0, serverNow - lastSeen);
  contact.presenceReceived.start();

  // Anchor the server-reported age to the local clock for the next launch.
  const QString lastOnline = isOnline || lastSeen > 0
      ? QDateTime::currentDateTimeUtc().addSecs(-contact.lastSeenAge).toString(Qt::ISODate)
      : QString();
  if (contact.lastOnline != lastOnline) {
    if (m_db) {
      m_db->execute("UPDATE contacts SET lastOnline = ? WHERE serverAddress = ? AND pubKey = ?",
                    {lastOnline, serverId, pubkeyFingerprint});
    }
    contact.lastOnline = lastOnline;
  }

  const QModelIndex idx = index(contactIndex);

  emit dataChanged(idx, idx);
  emit contactUpdated(contactIndex);
  emit lastOnlineUpdated(contactIndex);
}

void Contact::setPreview(const Message& message) {
  lastMessage = message.text;
  if (isSaved() && message.isAlbum && lastMessage.isEmpty())
    lastMessage = message.albumData.items.size() == 1
        ? filemessage::previewText(message.albumData.items.first())
        : QCoreApplication::translate("FileTransferManager", "Album");
  if (!lastMessage.isEmpty() && !lastMessage.contains('\n')) {
    lastMessage += '\n';
  }
  lastMessageFormats = message.formats;
  lastActivity = message.t;
  outgoingMessageId = !isSaved() && message.isOwn && !message.isCall && !message.isInfo
                          ? message.id : 0;
  sended = message.isSended;
  received = message.isReceived;
  readed = message.isReaded;
}

void ContactsModel::setLastMessage(const QString& serverId,
                                   const QString& pubkeyFingerprint,
                                   const Message& message) {
  const int row = findContactIndex(serverId, pubkeyFingerprint);
  if (row < 0) return;
  m_contacts[row].setPreview(message);
  emit dataChanged(index(row), index(row));
  emit contactUpdated(row);
}

void ContactsModel::setLastMessageAt(const QString& serverId,
                                     const QString& pubkeyFingerprint,
                                     const QString& message,
                                     quint64 timestamp,
                                     const QVariantList& formats,
                                     quint64 outgoingId) {
  Message preview;
  preview.text = message;
  preview.formats = formats;
  preview.t = timestamp;
  preview.id = outgoingId;
  preview.isOwn = outgoingId != 0;
  setLastMessage(serverId, pubkeyFingerprint, preview);
  const int row = findContactIndex(serverId, pubkeyFingerprint);
  if (row >= 0 && !m_contacts[row].pinRank) moveContact(row, pinnedCount());
}

void ContactsModel::updateLastMessageStatus(const QString& serverId,
                                             const QString& pubkey,
                                             Receipt receipt, quint64 messageId) {
  const int row = findContactIndex(serverId, pubkey);
  if (row < 0) return;
  Contact& contact = m_contacts[row];
  // Read receipts cover the conversation. Other acknowledgements are per message.
  if (!contact.outgoingMessageId ||
      (receipt != Receipt::Read && contact.outgoingMessageId != messageId)) return;

  switch (receipt) {
    case Receipt::Sent:
      contact.sended = true;
      break;
    case Receipt::Delivered:
      contact.received = true;
      break;
    case Receipt::Read:
      contact.readed = true;
      break;
  }
  emit dataChanged(index(row), index(row), {SendedRole, ReceivedRole, ReadedRole});
}

void ContactsModel::setLastMessageNow(const QString& serverId,
                                      const QString& pubkeyFingerprint,
                                      const QString& message) {
  setLastMessageAt(serverId, pubkeyFingerprint, message,
                   QDateTime::currentSecsSinceEpoch());
}

bool ContactsModel::notificationsMuted(const QString& server, const QString& pubKey) const {
  const int row = findContactIndex(server, pubKey);
  return row >= 0 && m_contacts.at(row).notificationsMuted;
}

void ContactsModel::setNotificationsMuted(const QString& server, const QString& pubKey,
                                         bool muted) {
  const int row = findContactIndex(server, pubKey);
  if (row < 0 || m_contacts.at(row).notificationsMuted == muted) return;
  if (m_db && !m_db->execute("UPDATE contacts SET notificationsMuted = ? WHERE serverAddress = ? AND pubKey = ?",
                             {muted, server, pubKey})) return;

  m_contacts[row].notificationsMuted = muted;
  emit dataChanged(index(row), index(row), {NotificationsMutedRole});
}

bool ContactsModel::isSaved(int index) const {
  return index >= 0 && index < m_contacts.size() && m_contacts[index].isSaved();
}

int ContactsModel::pinnedCount() const {
  int count = 0;
  while (count < m_contacts.size() && m_contacts[count].pinRank > 0) ++count;
  return count;
}

void ContactsModel::togglePinned(const QString& server, const QString& pubKey) {
  const int from = findContactIndex(server, pubKey);
  if (from < 0) return;
  const bool pin = !m_contacts[from].pinRank;
  const qint64 rank = pin ? m_contacts.first().pinRank + 1 : 0;
  if (m_db) {
    const bool stored = isSaved(from)
        ? m_db->execute("INSERT OR REPLACE INTO intsettings(name,value) VALUES ('savedChatPinRank',?)", {rank})
        : m_db->execute("UPDATE contacts SET pinRank = ? WHERE serverAddress = ? AND pubKey = ?",
                        {rank, server, pubKey});
    if (!stored) return;
  }
  int to = 0;
  if (!pin) {
    to = pinnedCount() - 1;
    while (to + 1 < m_contacts.size() &&
           m_contacts[to + 1].lastActivity > m_contacts[from].lastActivity) ++to;
  }
  m_contacts[from].pinRank = rank;
  moveContact(from, to);
  emit dataChanged(index(to), index(to), {PinnedRole});
}

void ContactsModel::movePinned(const QString& server, const QString& pubKey, int to) {
  const int from = findContactIndex(server, pubKey);
  if (from < 0 || to < 0 || to >= pinnedCount() ||
      !m_contacts[from].pinRank || from == to) return;

  const qint64 oldRank = m_contacts[from].pinRank;
  const qint64 newRank = m_contacts[to].pinRank;
  const int shift = from < to ? 1 : -1;
  if (m_db && !m_db->execute(
          "UPDATE contacts SET pinRank = CASE WHEN pinRank = ? THEN ? ELSE pinRank + ? END "
          "WHERE pinRank BETWEEN ? AND ?",
          {oldRank, newRank, shift, qMin(oldRank, newRank), qMax(oldRank, newRank)})) return;
  for (int i = qMin(from, to); i <= qMax(from, to); ++i) m_contacts[i].pinRank += shift;
  m_contacts[from].pinRank = newRank;
  const int saved = findContactIndex(savedchat::server, savedchat::key);
  if (m_db && saved >= qMin(from, to) && saved <= qMax(from, to))
    m_db->execute("UPDATE intsettings SET value = ? WHERE name = 'savedChatPinRank'",
                  {m_contacts[saved].pinRank});
  moveContact(from, to);
}

void ContactsModel::moveContact(int from, int to) {
  if (from == to) return;
  if (!beginMoveRows({}, from, from, {}, to > from ? to + 1 : to)) return;
  m_contacts.move(from, to);
  endMoveRows();
  emit contactMoved(from, to);
}

Q_INVOKABLE void ContactsModel::setUnreadedCount(
    const QString& serverId, const QString& pubkeyFingerprint,
    int unreadCount) {
  const int contactIndex = findContactIndex(serverId, pubkeyFingerprint);
  if (contactIndex < 0) {
    return;
  }

  Contact& contact = m_contacts[contactIndex];
  contact.unread = unreadCount;

  const QModelIndex idx = index(contactIndex);

  emit dataChanged(idx, idx);
  emit contactUpdated(contactIndex);
}

void ContactsModel::incrementUnreadedCount(const QString& serverId,
                                           const QString& contactPubKey) {
  const int contactIndex = findContactIndex(serverId, contactPubKey);
  if (contactIndex < 0) {
    return;
  }

  Contact& contact = m_contacts[contactIndex];
  contact.unread += 1;

  const QModelIndex idx = index(contactIndex);

  emit dataChanged(idx, idx);
  emit contactUpdated(contactIndex);
}

Q_INVOKABLE std::optional<Contact> ContactsModel::getContact(
    const QString& serverId, const QString& pubkey) const {
  const int contactIndex = findContactIndex(serverId, pubkey);
  if (contactIndex >= 0) {
    return m_contacts[contactIndex];
  }
  return std::nullopt;
}

std::optional<ContactCallInfo> ContactsModel::getCallContactInfo(
    const QString& serverId, const QString& pubkey) const {
  const int contactIndex = findContactIndex(serverId, pubkey);
  if (contactIndex >= 0) {
    const Contact& contact = m_contacts[contactIndex];
    ContactCallInfo info;
    info.firstName = contact.firstName;
    info.avatarSource = contact.avatarSource;
    info.server = contact.server;
    info.pubkeyFingerprint = contact.pubkeyFingerprint;
    return info;
  }

  return std::nullopt;
}

QList<QPair<QString, QString>> ContactsModel::contactEndpoints() const {
  QList<QPair<QString, QString>> endpoints;
  endpoints.reserve(m_contacts.size());

  for (const Contact& contact : m_contacts) {
    if (!contact.isSaved()) endpoints.append(qMakePair(contact.server, contact.pubkeyFingerprint));
  }

  return endpoints;
}

Q_INVOKABLE bool ContactsModel::hasContact(const QString& serverId,
                                           const QString& pubkey) const {
  return getContact(serverId, pubkey).has_value();
}

Q_INVOKABLE QString ContactsModel::getLastOnlineDescription(int index) const {
  if (index < 0 || index >= m_contacts.count()) return tr("offline");

  const Contact& contact = m_contacts[index];

  if (contact.isOnline) {
    return tr("online");
  }

  if (contact.lastOnline.isEmpty() || !contact.presenceReceived.isValid()) {
    return tr("offline");
  }

  const qint64 secondsDiff = contact.lastSeenAge + contact.presenceReceived.elapsed() / 1000;
  if (secondsDiff < 60) {
    return tr("just now");
  } else if (secondsDiff < 3600) {
    const auto minutes = secondsDiff / 60;
    return tr("was %1 minute(s) ago").arg(minutes);
  } else if (secondsDiff < 86400) {
    const auto hours = secondsDiff / 3600;
    return tr("was %1 hour(s) ago").arg(hours);
  } else {
    const auto days = secondsDiff / 86400;
    return tr("was %1 day(s) ago").arg(days);
  }
}

void ContactsModel::onContactRemove(const QString& serverId,
                                    const QString& contactPubKey) {
  qDebug() << "[ContactsModel] onContactRemove called with contactPubKey:"
           << contactPubKey << "on server:" << serverId;
  removeContactByPubKey(serverId, contactPubKey);
}

void ContactsModel::onSetTimer(const QString& serverId,
                               const QString& contactPubKey, int seconds) {
  qDebug() << "[ContactsModel] onSetTimer called with contactPubKey:"
           << contactPubKey << "on server:" << serverId
           << "seconds:" << seconds;

  const int contactIndex = findContactIndex(serverId, contactPubKey);
  if (contactIndex < 0) {
    return;
  }

  Contact& contact = m_contacts[contactIndex];
  contact.timerValue = seconds;
  Message preview;
  preview.text = seconds == 0 ? tr("Timer is disabled")
                              : tr("Timer is set for %1").arg(m_db->getTimerValueS(seconds));
  preview.t = QDateTime::currentSecsSinceEpoch();
  contact.setPreview(preview);

  const QModelIndex idx = index(contactIndex);

  emit dataChanged(idx, idx);
}
