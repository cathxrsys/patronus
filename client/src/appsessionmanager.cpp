#include "appsessionmanager.h"

#include <QGuiApplication>
#include <QInputMethod>
#include <QKeyEvent>
#include <algorithm>
#include <utility>

#include "databasemanager.h"
#if defined(Q_OS_WIN)
#include <qt_windows.h>
#include <wtsapi32.h>
#elif defined(Q_OS_LINUX)
#include <time.h>
#ifndef Q_OS_ANDROID
#include <QDBusConnection>
#endif
#else
#include <chrono>
#endif

namespace {
// Count suspend time as idle time even when Qt's timer did not run.
qint64 bootMs() {
#ifdef Q_OS_WIN
  return GetTickCount64();
#elif defined(Q_OS_LINUX)
  timespec ts{};
  clock_gettime(CLOCK_BOOTTIME, &ts);
  return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
#else
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch())
      .count();
#endif
}
constexpr int intervals[] = {0, 30, 60, 300, 900, 1800, 3600};
}  // namespace

AppSessionManager::AppSessionManager(DatabaseManager* db) : m_db(db) {
  m_retry.setSingleShot(true);
  connect(&m_retry, &QTimer::timeout, this, &AppSessionManager::changed);
  connect(&m_timer, &QTimer::timeout, this, &AppSessionManager::checkDeadline);
  connect(qGuiApp, &QGuiApplication::applicationStateChanged, this,
          [this](Qt::ApplicationState) { checkDeadline(); });
  qGuiApp->installEventFilter(this);
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
  QDBusConnection::sessionBus().connect(
      QString(), QString(), "org.freedesktop.ScreenSaver", "ActiveChanged",
      this, SLOT(systemLocked(bool)));
  QDBusConnection::sessionBus().connect(
      QString(), QString(), "org.gnome.ScreenSaver", "ActiveChanged", this,
      SLOT(systemLocked(bool)));
#endif
}

#ifdef Q_OS_WIN
void AppSessionManager::watchWindow(quintptr id) {
  WTSRegisterSessionNotification(reinterpret_cast<HWND>(id),
                                 NOTIFY_FOR_THIS_SESSION);
  qGuiApp->installNativeEventFilter(this);
}
bool AppSessionManager::nativeEventFilter(const QByteArray&, void* message,
                                          qintptr*) {
  const auto* msg = static_cast<MSG*>(message);
  if (msg->message == WM_WTSSESSION_CHANGE && msg->wParam == WTS_SESSION_LOCK)
    systemLocked();
  return false;
}
#endif

void AppSessionManager::start() {
  m_locked = !m_db->openUnprotected();
  if (!m_locked) {
    restore();
    return;
  }
  QFile profile(m_db->databasePath());
  m_storageError = !profile.open(QIODevice::ReadOnly) || profile.size() < 512 ||
                   profile.read(16).startsWith("SQLite format 3");
}

bool AppSessionManager::protectedProfile() const { return m_db->isEncrypted(); }

void AppSessionManager::restore() {
  m_seconds = 300;
  m_interfaceOnly = false;
  for (const auto& value :
       m_db->select("SELECT name,value FROM intsettings WHERE name IN "
                    "('lockSeconds','lockUi')")) {
    const auto row = value.toMap();
    const int v = row["value"].toInt();
    if (row["name"] == "lockUi")
      m_interfaceOnly = v == 1;
    else if (std::find(std::begin(intervals), std::end(intervals), v) !=
             std::end(intervals))
      m_seconds = v;
  }
  restartIdleTimer();
}

void AppSessionManager::setAutoLockPaused(bool paused) {
  if (m_autoLockPaused == paused) return;
  m_autoLockPaused = paused;
  restartIdleTimer();
}

void AppSessionManager::restartIdleTimer() {
  m_lastActivity = bootMs();
  if (!m_locked && !m_autoLockPaused && protectedProfile() && m_seconds > 0)
    m_timer.start(250);
  else
    m_timer.stop();
}

void AppSessionManager::configure(int seconds, bool ui) {
  if (m_locked || m_busy || !protectedProfile() ||
      std::find(std::begin(intervals), std::end(intervals), seconds) ==
          std::end(intervals))
    return;
  if (!m_db->execute("INSERT OR REPLACE INTO intsettings(name,value) "
                     "VALUES ('lockSeconds',?),('lockUi',?)",
                     {seconds, int(ui)})) {
    emit failed();
    return;
  }
  restore();
  emit changed();
}

void AppSessionManager::checkDeadline() {
  if (!m_locked && !m_autoLockPaused && m_seconds && bootMs() - m_lastActivity >= m_seconds * 1000LL)
    lock();
}

bool AppSessionManager::eventFilter(QObject*, QEvent* e) {
  if (m_locked || !protectedProfile()) return false;
  switch (e->type()) {
    case QEvent::KeyPress:
      if (static_cast<QKeyEvent*>(e)->isAutoRepeat()) return false;
      break;
    case QEvent::MouseMove:
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonDblClick:
    case QEvent::Wheel:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TabletPress:
    case QEvent::InputMethod:
      break;
    default:
      return false;
  }
  if (!e->spontaneous() && e->type() != QEvent::InputMethod) return false;
  checkDeadline();
  if (m_locked) return true;
  m_lastActivity = bootMs();
  return false;
}

void AppSessionManager::systemLocked(bool active) {
  if (active) lock();
}

void AppSessionManager::lock() { lockWithMode(m_interfaceOnly); }

void AppSessionManager::lockWithMode(bool interfaceOnly) {
  if (m_locked || !protectedProfile()) return;
  if (m_busy) {
    m_pendingInterfaceOnly = interfaceOnly;
    return;
  }
  m_locked = true;
  m_interfaceLocked = interfaceOnly;
  m_timer.stop();
  qGuiApp->inputMethod()->reset();
  qGuiApp->inputMethod()->hide();
  emit changed();
  emit locking(!interfaceOnly);
  if (!interfaceOnly) m_db->closeDatabase();
}

void AppSessionManager::unlock(const QString& password) {
  if (m_storageError || !m_locked || m_busy || delayed() || password.isEmpty())
    return;
  m_busy = true;
  emit changed();
  using Op = DatabaseManager::Operation;
  m_db->authenticate(m_db->isOpen() ? Op::Verify : Op::Unlock,
                     password.toUtf8(), {},
                     [this](bool ok) { finished(ok, false); });
}

void AppSessionManager::changePassword(const QString& current,
                                       const QString& next) {
  if (m_locked || m_busy || delayed() || !m_db->isOpen() ||
      (!next.isEmpty() && next.trimmed().isEmpty()) ||
      protectedProfile() != !current.isEmpty() ||
      (current.isEmpty() && next.isEmpty()))
    return;
  m_busy = true;
  emit changed();
  m_db->authenticate(DatabaseManager::Operation::Change, current.toUtf8(),
                     next.toUtf8(), [this](bool ok) { finished(ok, true); });
}

void AppSessionManager::finished(bool ok, bool changing) {
  m_busy = false;
  const auto pending = std::exchange(m_pendingInterfaceOnly, std::nullopt);
  if (!ok) {
    if (++m_failures >= 3) m_retry.start(1000 << qMin(5, m_failures - 3));
    if (changing && !m_db->isOpen()) {
      m_locked = true;
      emit locking(true);
    }
    emit changed();
    emit failed();
    if (pending) lockWithMode(*pending);
    return;
  }
  m_failures = 0;
  m_locked = false;
  m_interfaceLocked = false;
  restore();
  if (pending && protectedProfile()) {
    lockWithMode(*pending);
    return;
  }
  emit changed();
  if (changing)
    emit passwordChanged();
  else
    emit unlocked();
}
