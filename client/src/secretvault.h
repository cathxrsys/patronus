#pragma once
#include <QObject>
#include <QHash>
#include <QTimer>
#include <QVariantList>

class DatabaseManager;
class ConnectionManager;
class AppSessionManager;

class SecretVault final : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool protectedVault READ protectedVault NOTIFY changed)
  Q_PROPERTY(bool unlocked READ unlocked NOTIFY changed)
  Q_PROPERTY(bool busy READ busy NOTIFY changed)
  Q_PROPERTY(bool sensitive READ sensitive NOTIFY changed)
  Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)
 public:
  SecretVault(DatabaseManager* db, AppSessionManager* session, ConnectionManager* network);
  bool protectedVault() const { return m_protected; }
  bool unlocked() const { return m_open; }
  bool busy() const { return m_busy || m_retry.isActive(); }
  bool sensitive() const { return m_open || m_id; }
  QVariantList items() const { return m_items; }
  Q_INVOKABLE void unlock(const QString& pass);
  Q_INVOKABLE void changePassword(const QString& current, const QString& next);
  Q_INVOKABLE bool remove(int index);
  Q_INVOKABLE void lock();
  Q_INVOKABLE QVariantMap beginView(const QString& server, const QString& peer, quint64 mid);
  Q_INVOKABLE bool firstFrame();
  Q_INVOKABLE void closeView();
 signals:
  void changed();
  void itemsChanged();
  void failed();
  void passwordSaved();
  void dismiss();
 private:
  void access(const QString& current, const QString& next, bool change);
  void refresh();
  void flush(const QString& server);
  void cleanup();
  DatabaseManager* m_db;
  AppSessionManager* m_session;
  ConnectionManager* m_network;
  QVariantList m_items;
  bool m_protected = true, m_open = false, m_busy = false;
  int m_generation = 0, m_failures = 0;
  QTimer m_retry, m_expiry;
  QString m_server, m_peer, m_path;
  quint64 m_id = 0;
  int m_seconds = 0;
  bool m_consumed = false;
  QHash<quint32, QVariantList> m_receipts;
};
