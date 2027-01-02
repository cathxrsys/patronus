#pragma once

#include <QCache>
#include <QPair>
#include <QSqlDatabase>
#include <QStringList>

#include "contactsmodel.h"
#include "doubleratchet.h"

class DatabaseContactStore {
 public:
  explicit DatabaseContactStore(QSqlDatabase* database = nullptr);

  void setDatabase(QSqlDatabase* database);

  QList<Contact> loadContactsBase() const;
  void updateContactRecord(const QString& serverId,
                           const QString& contactPubKey,
                           const QString& firstName, const QString& lastName,
                           const QString& aboutMe, const QString& nameStyle,
                           const QByteArray& avatarBlob) const;
  bool contactExists(const QString& serverId,
                     const QString& pubKeyFingerprint) const;
  void clearRatchetCache() { ratchets_.clear(); }
  // Returns true only on the transition from verified to requiring a new check.
  bool recordDecryptionFailure(const QString& server, const QString& peer,
                               const dr::MessageUID& message);
  bool verifySession(const QString& server, const QString& peer, const QString& displayed);
  bool discardMismatchedSession(const QString& server, const QString& peer, const QString& displayed);
  bool storePendingSession(const QString& server, const QString& peer,
                           const dr::DoubleRatchet& session,
                           const QByteArray& pendingRequest);
  dr::DoubleRatchet loadDoubleRatchet(const QString& serverId,
                                      const QString& pubKeyFingerprint) const;
  bool saveDoubleRatchet(const QString& serverId,
                         const QString& pubKeyFingerprint,
                         const dr::DoubleRatchet& doubleRatchet, bool confirmed = false) const;
  QStringList loadKnownServerAddresses() const;
  int contactTimerValue(const QString& serverId,
                        const QString& contactPubKey) const;
  void deleteContactByPubKey(const QString& serverId,
                             const QString& contactPubKey) const;
  void updateContactTimerValue(const QString& serverId,
                               const QString& contactPubKey,
                               int timerValue) const;
  void markContactRevoked(const QString& serverId,
                          const QString& contactPubKey) const;

 private:
  bool ensureOpen() const;
  QByteArray matchingSessionUid(const QString& server, const QString& peer,
                                const QString& displayed) const;

  // Confined to DatabaseWorker. Entries are owned by QCache and destroyed
  // on replacement, eviction, contact removal and profile close.
  mutable QCache<QPair<QString, QString>, dr::DoubleRatchet> ratchets_{64};
  QSqlDatabase* m_database = nullptr;
};
