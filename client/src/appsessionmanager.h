#pragma once
#include <optional>
#include <QObject>
#include <QTimer>
#ifdef Q_OS_WIN
#include <QAbstractNativeEventFilter>
#endif

class DatabaseManager;

class AppSessionManager : public QObject
#ifdef Q_OS_WIN
    ,
                          public QAbstractNativeEventFilter
#endif
{
  Q_OBJECT
  Q_PROPERTY(bool videoRecording MEMBER m_videoRecording NOTIFY videoRecordingChanged)
  Q_PROPERTY(bool storageError READ storageError NOTIFY changed)
  Q_PROPERTY(bool locked READ locked NOTIFY changed)
  Q_PROPERTY(bool busy READ busy NOTIFY changed)
  Q_PROPERTY(bool protectedProfile READ protectedProfile NOTIFY changed)
  Q_PROPERTY(bool interfaceOnly READ interfaceOnly NOTIFY changed)
  Q_PROPERTY(int timeoutSeconds READ timeoutSeconds NOTIFY changed)
  Q_PROPERTY(bool delayed READ delayed NOTIFY changed)
 public:
  explicit AppSessionManager(DatabaseManager* db);
  void start();
  bool videoRecording() const { return m_videoRecording; }
  bool storageError() const { return m_storageError; }
  bool locked() const { return m_locked; }
  bool busy() const { return m_busy; }
  bool protectedProfile() const;
  // The lock menu can override the saved preference for a single lock.
  bool interfaceLocked() const { return m_locked && m_interfaceLocked; }
  bool interfaceOnly() const { return m_interfaceOnly; }
  bool delayed() const { return m_retry.isActive(); }
  int timeoutSeconds() const { return m_seconds; }
  Q_INVOKABLE void unlock(const QString& password);
  Q_INVOKABLE void changePassword(const QString& current, const QString& next);
  Q_INVOKABLE void configure(int seconds, bool interfaceOnly);
  Q_INVOKABLE void lock();
  Q_INVOKABLE void lockWithMode(bool interfaceOnly);
  void setAutoLockPaused(bool paused);
#ifdef Q_OS_WIN
  void watchWindow(quintptr id);
  bool nativeEventFilter(const QByteArray&, void*, qintptr*) override;
#endif
 signals:
  void videoRecordingChanged();
  void changed();
  void locking(bool full);
  void unlocked();
  void failed();
  void passwordChanged();
 private slots:
  void systemLocked(bool active = true);

 private:
  bool eventFilter(QObject*, QEvent*) override;
  void checkDeadline();
  void restore();
  void restartIdleTimer();
  void finished(bool success, bool changing);
  DatabaseManager* m_db;
  QTimer m_timer, m_retry;
  qint64 m_lastActivity = 0;
  bool m_storageError = false;
  bool m_locked = true;
  bool m_busy = false;
  std::optional<bool> m_pendingInterfaceOnly;
  bool m_videoRecording = false;
  bool m_autoLockPaused = false;
  bool m_interfaceOnly = false;
  bool m_interfaceLocked = false;
  int m_seconds = 300;
  int m_failures = 0;
};
