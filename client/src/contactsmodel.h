// contactsmodel.h
#ifndef CONTACTSMODEL_H
#define CONTACTSMODEL_H

#include <QAbstractListModel>
#include <QObject>
#include <QElapsedTimer>
#include <optional>

#include "mainsignals.h"

class DatabaseManager;
struct Message;

// This endpoint exists only in the local message store. It has no contact
// record, session, server connection or public key.
namespace savedchat {
inline const QString server = QStringLiteral("local:saved");
inline const QString key = QStringLiteral("saved");
inline bool matches(const QString& address, const QString& peer) {
  return address == server && peer == key;
}
}  // namespace savedchat

struct Contact {
  bool isSaved() const { return savedchat::matches(server, pubkeyFingerprint); }
  QString firstName = "";
  QString lastName = "";
  QString lastMessage = "";
  QVariantList lastMessageFormats;
  // Zero for incoming messages, calls and service entries.
  quint64 outgoingMessageId = 0;
  bool received = false;
  void setPreview(const Message& message);
  QString avatar = "";
  QString avatarSource = "";
  QByteArray avatarBlob;
  bool notificationsMuted = false;
  qint64 pinRank = 0;
  quint64 lastActivity = 0;
  int unread = 0;
  bool isOnline = false;
  QString email = "";
  QString phone = "";
  QString server = "";
  int sended = 0;
  bool readed = false;
  QString pubkeyFingerprint = "";
  QString sessionFingerprint;
  bool sessionVerified = false;
  bool needsReverification = false;
  QString lastOnline;
  qint64 lastSeenAge = 0;
  QElapsedTimer presenceReceived;
  QString aboutMe = "";
  QString nameStyle = "";
  int timerValue = 0;
  // Set once this contact has published a key-revocation certificate ("HACKED").
  // Terminal: the key must never be trusted again.
  bool revoked = false;
};

Q_DECLARE_METATYPE(Contact)
Q_DECLARE_METATYPE(QList<Contact>)

struct ContactCallInfo {
  QString firstName = "";
  QString avatarSource = "";
  QString server = "";
  QString pubkeyFingerprint = "";
};

class ContactsModel : public QAbstractListModel {
  Q_OBJECT

 public:
  enum ContactRoles {
    FirstNameRole = Qt::UserRole + 1,
    LastNameRole,
    LastMessageRole,
    LastMessageFormatsRole,
    LastActivityRole,
    LastMessageOwnRole,
    ReceivedRole,
    AvatarRole,
    AvatarSourceRole,
    UnreadRole,
    IsOnlineRole,
    EmailRole,
    PhoneRole,
    ServerRole,
    SendedRole,
    ReadedRole,
    PubkeyFingerprintRole,
    SessionFingerprintRole,
    SessionVerifiedRole,
    NeedsReverificationRole,
    LastOnlineRole,
    AboutMeRole,
    NameStyleRole,
    RevokedRole,
    PinnedRole,
    SavedRole,
    NotificationsMutedRole
  };

  Q_ENUM(ContactRoles)

  explicit ContactsModel(QObject* parent = nullptr,
                         DatabaseManager* dbManager = nullptr);

  int rowCount(const QModelIndex& parent = QModelIndex()) const override;
  QVariant data(const QModelIndex& index,
                int role = Qt::DisplayRole) const override;
  QHash<int, QByteArray> roleNames() const override;

  Q_INVOKABLE void loadFromDatabase();
  void setContacts(const QList<Contact>& contacts);

  Q_INVOKABLE QVariantMap get(int index) const;
  Q_INVOKABLE int findContactIndex(const QString& serverId,
                                   const QString& pubkeyFingerprint) const;
  Q_INVOKABLE std::optional<Contact> getContact(const QString& serverId,
                                                const QString& pubkey) const;
  std::optional<ContactCallInfo> getCallContactInfo(
      const QString& serverId, const QString& pubkey) const;
  QList<QPair<QString, QString>> contactEndpoints() const;
  Q_INVOKABLE bool hasContact(const QString& serverId,
                              const QString& pubkey) const;

  Q_INVOKABLE void togglePinned(const QString& server, const QString& pubKey);
  Q_INVOKABLE bool notificationsMuted(const QString& server, const QString& pubKey) const;
  Q_INVOKABLE void setNotificationsMuted(const QString& server, const QString& pubKey, bool muted);
  Q_INVOKABLE bool isSaved(int index) const;
  Q_INVOKABLE int pinnedCount() const;
  Q_INVOKABLE void movePinned(const QString& server, const QString& pubKey, int to);
  Q_INVOKABLE void addContact(const QVariantMap& contactData);
  void addAnonymousContact(const QString& serverId,
                           const QString& pubkeyFingerprint,
                           const QString& sessionFingerprint,
                           const QString& lastMessage);
  Q_INVOKABLE void removeContactByIndex(int index);
  Q_INVOKABLE void removeContactByPubKey(const QString& serverId,
                                         const QString& pubkey);
  Q_INVOKABLE void updateContact(const QString& serverId,
                                 const QString& pubkeyFingerprint,
                                 const QVariantMap& contactData);
  void setLastMessage(const QString& serverId, const QString& pubkeyFingerprint,
                      const Message& message);
  void setLastMessageAt(const QString& serverId, const QString& pubkeyFingerprint,
                        const QString& message, quint64 timestamp,
                        const QVariantList& formats = {}, quint64 outgoingId = 0);
  enum class Receipt { Sent, Delivered, Read };
  void updateLastMessageStatus(const QString& serverId, const QString& pubkey,
                               Receipt receipt, quint64 messageId);
  Q_INVOKABLE void setLastMessageNow(const QString& serverId,
                                     const QString& pubkeyFingerprint,
                                     const QString& message);
  Q_INVOKABLE void setUnreadedCount(const QString& serverId,
                                    const QString& pubkeyFingerprint,
                                    int unreadCount);
  Q_INVOKABLE void setContactOnline(const QString& serverId,
                                    const QString& pubkeyFingerprint,
                                    bool isOnline, qint64 lastSeen, qint64 serverNow);

  Q_INVOKABLE void incrementUnreadedCount(const QString& serverId,
                                          const QString& contactPubKey);

  Q_INVOKABLE QString getFirstName(int index) const;
  Q_INVOKABLE QString getLastName(int index) const;
  Q_INVOKABLE QString getAvatar(int index) const;
  // Q_INVOKABLE QByteArray getAvatarBlob(int index) const;
  Q_INVOKABLE QString getAvatarSource(int index) const;
  Q_INVOKABLE QString getAboutMe(int index) const;
  Q_INVOKABLE QString getNameStyle(int index) const;
  Q_INVOKABLE bool getIsOnline(int index) const;
  Q_INVOKABLE bool getRevoked(int index) const;
  Q_INVOKABLE QString getPubKeyFingerprint(int index) const;
  Q_INVOKABLE QString getSessionFingerprint(int index) const;
  void recordDecryptionFailure(const QString& server, const QString& peer,
                               const dr::MessageUID& message);
  Q_INVOKABLE bool verifySession(const QString& server, const QString& peer,
                                  const QString& displayed, const QString& entered);
  Q_INVOKABLE bool acceptSessionManually(const QString& server, const QString& peer,
                                          const QString& displayed);
  Q_INVOKABLE bool discardMismatchedSession(const QString& server, const QString& peer,
                                             const QString& displayed);
  Q_INVOKABLE QString getServer(int index) const;
  Q_INVOKABLE int getTimerValue(int index) const;
  Q_INVOKABLE QString getTimerValueS(int timerValue) const;
  Q_INVOKABLE QVariantMap getContacts() const;
  Q_INVOKABLE QString getLastOnlineDescription(int index) const;
  Q_INVOKABLE QString getLastNameByKey(const QString& serverId,
                                       const QString& pubKey) const;
  Q_INVOKABLE QString getNameStyleByKey(const QString& serverId,
                                        const QString& pubKey) const;

 public slots:
  void onContactRemove(const QString& serverId,
                       const QString& pubkeyFingerprint);
  void onSetTimer(const QString& serverId, const QString& contactPubKey,
                  int seconds);
  void onContactsLoaded(const QList<Contact>& contacts);

 signals:
  void reverificationRequired(const QString& server, const QString& peer);
  void contactUpdated(int index);
  void contactRemoved(int index);
  void lastOnlineUpdated(int index);
  // Emitted after a contact row is relocated.
  // QML uses this to keep the open-chat currentIndex pinned to its contact,
  // since QQuickListView does not adjust currentIndex on row moves.
  void contactMoved(int from, int to);

 private:
  void moveContact(int from, int to);
  void removeLocalRow(int row);
  QList<Contact> m_contacts;
  DatabaseManager* m_db;
};

#endif  // CONTACTSMODEL_H
