#include "secretvault.h"

#include <QGuiApplication>
#include <QPointer>
#include <algorithm>
#include <utility>
#include "appsessionmanager.h"
#include "connectionmanager.h"
#include "databasemanager.h"
#include "mainsignals.h"

namespace {
QVariantMap registerItem(const FileMessageData& file) {
  if (!arc::isSecret(file.localPath) || !arc::managed(file.localPath) ||
      !filemessage::hasLocalFile(file)) return {};
  arc::remember(file.localPath, file.fileKey, file.fileSize, file.fileName);
  return {{"path", file.localPath}, {"isVideo", filemessage::isVideoMessage(file)}};
}
}  // namespace

SecretVault::SecretVault(DatabaseManager* db, AppSessionManager* session,
                         ConnectionManager* network)
    : m_db(db), m_session(session), m_network(network) {
  m_retry.setSingleShot(true);
  m_expiry.setSingleShot(true);
  m_expiry.setTimerType(Qt::PreciseTimer);
  connect(&m_retry, &QTimer::timeout, this, &SecretVault::changed);
  connect(&m_expiry, &QTimer::timeout, this, &SecretVault::closeView);
  connect(session, &AppSessionManager::locking, this, &SecretVault::lock);
  connect(db, &DatabaseManager::databaseClosed, this, [this] { m_receipts.clear(); });
  connect(db, &DatabaseManager::databaseOpened, this, [this] { refresh(); cleanup(); });
  connect(session, &AppSessionManager::passwordChanged, this, &SecretVault::refresh);
  connect(db, &DatabaseManager::defaultsReseeded, this, [this] {
    lock();
    m_receipts.clear();
    const auto root = apppaths::filesDirectory();
    if (!root.isEmpty()) QDir(root + "/secret").removeRecursively();
    refresh();
  });
  connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](auto state) {
    if (state != Qt::ApplicationActive) lock();
  });
  connect(&MainSignals::instance(), &MainSignals::messageDeleteReceived, this,
          [this](quint64 id, const QString& server, const QString& peer) {
    if (id == m_id && m_server == server && m_peer == peer) closeView();
  });
  connect(network, &ConnectionManager::authChanged, this, [this](const QString& server, bool ok) {
    for (auto it = m_receipts.begin(); it != m_receipts.end();) {
      if (it.value().first().toString() == server) it = m_receipts.erase(it);
      else ++it;
    }
    if (ok) flush(server);
  });
  connect(network, &ConnectionManager::requestStateChanged, this,
          [this](quint32 request, const QString& state) {
    if (!m_receipts.contains(request)) return;
    const auto identity = m_receipts.take(request);
    if (state == "received" || state == "delivered")
      m_db->execute("UPDATE secret_views SET pending=0 WHERE server=? AND peer=? AND mid=?",
                    identity);
  });
}

void SecretVault::refresh() {
  const auto row = m_db->selectOne("SELECT salt FROM secret_keys WHERE id=1").toMap();
  m_protected = row.isEmpty() || !row["salt"].toByteArray().isEmpty();
  emit changed();
}

void SecretVault::unlock(const QString& pass) {
  if (!m_open) access(pass, {}, false);
}

void SecretVault::changePassword(const QString& current, const QString& next) {
  if (!m_open || (!next.isEmpty() && next.trimmed().isEmpty())) return;
  access(current, next, true);
}

void SecretVault::access(const QString& current, const QString& next, bool change) {
  if (busy() || m_session->locked() || m_session->busy() || m_id ||
      !m_db->isOpen() || (m_protected && current.isEmpty())) return;
  m_busy = true;
  emit changed();
  m_db->accessVault(current.toUtf8(), next.toUtf8(), change,
      [this, guard = QPointer<SecretVault>(this), generation = m_generation, change]
      (bool ok, const QVariantList& rows) {
    if (!guard) return;
    m_busy = false;
    if (generation != m_generation || m_session->locked()) {
      if (change && m_db->isOpen()) refresh();
      emit changed();
      return;
    }
    if (!ok) {
      if (++m_failures >= 3) m_retry.start(1000 << qMin(5, m_failures - 3));
      emit changed();
      emit failed();
      return;
    }
    m_failures = 0;
    if (change) {
      refresh();
      emit passwordSaved();
      return;
    }
    m_open = true;
    for (const auto& value : rows) {
      const auto row = value.toMap();
      FileMessageData file;
      if (!filemessage::deserialize(row["file"].toByteArray(), &file)) continue;
      auto item = registerItem(file);
      if (item.isEmpty()) continue;
      item["id"] = row["id"];
      m_items.append(item);
    }
    emit changed();
    emit itemsChanged();
  });
}

bool SecretVault::remove(int index) {
  if (!m_open || m_session->locked() || index < 0 || index >= m_items.size()) return false;
  const auto item = m_items.at(index).toMap();
  if (!m_db->execute("DELETE FROM secret_media WHERE id=?", {item["id"]})) return false;
  const auto path = item["path"].toString();
  arc::forget(path);
  QFile::remove(path);
  m_items.removeAt(index);
  emit itemsChanged();
  return true;
}

void SecretVault::lock() {
  ++m_generation;
  closeView();
  if (m_open) {
    emit dismiss();
    for (const auto& item : std::as_const(m_items))
      arc::forget(item.toMap()["path"].toString());
    m_items.clear();
    m_open = false;
    emit itemsChanged();
  }
  emit changed();
}

QVariantMap SecretVault::beginView(const QString& server, const QString& peer, quint64 mid) {
  if (sensitive() || m_busy || !mid || m_session->locked() ||
      qGuiApp->applicationState() != Qt::ApplicationActive) return {};
  const auto row = m_db->selectOne(
      "SELECT content FROM messages WHERE serverAddress=? AND fromPubKey=? AND id=? AND isOwn=0",
      {server, peer, mid}).toMap();
  AlbumMessageData album;
  if (!filemessage::deserializeAlbum(row["content"].toByteArray(), &album) ||
      !album.secret.active() || album.items.size() != 1) return {};
  auto item = registerItem(album.items.first());
  if (item.isEmpty()) return {};
  m_id = mid;
  m_server = server;
  m_peer = peer;
  m_path = album.items.first().localPath;
  m_seconds = album.secret.seconds;
  item["seconds"] = m_seconds;
  item["title"] = album.caption;
  emit changed();
  return item;
}

bool SecretVault::firstFrame() {
  if (!m_id || m_session->locked()) return false;
  if (m_consumed) return true;
  if (!m_db->consumeSecret(m_server, m_peer, m_id, m_path)) return false;
  m_consumed = true;
  if (m_seconds) m_expiry.start(m_seconds * 1000);
  return true;
}

void SecretVault::closeView() {
  if (!m_id) return;
  m_expiry.stop();
  const auto mid = std::exchange(m_id, 0);
  const auto consumed = std::exchange(m_consumed, false);
  arc::forget(m_path);
  m_path.clear();
  emit dismiss();
  if (consumed) {
    MainSignals::instance().emitLocalMessageDelete(mid, m_server, m_peer);
    cleanup();
    flush(m_server);
  }
  emit changed();
}

void SecretVault::cleanup() {
  const auto base = apppaths::filesDirectory();
  if (base.isEmpty()) return;
  for (const auto& row : m_db->select("SELECT cleanup FROM secret_views WHERE cleanup IS NOT NULL")) {
    const auto leaf = row.toMap()["cleanup"].toString();
    const auto path = base + "/secret/" + leaf;
    if (arc::managed(path) && !leaf.contains('/') && (QFile::remove(path) || !QFile::exists(path)))
      m_db->execute("UPDATE secret_views SET cleanup=NULL WHERE cleanup=?", {leaf});
  }
}

void SecretVault::flush(const QString& server) {
  if (!m_network->isAuthenticated(server)) return;
  for (const auto& value : m_db->select(
           "SELECT peer,mid FROM secret_views WHERE server=? AND pending=1", {server})) {
    const auto row = value.toMap();
    const auto peer = row["peer"].toString();
    const auto mid = row["mid"].toULongLong();
    if (mid == m_id && peer == m_peer && server == m_server) continue;
    const QVariantList identity{server, peer, mid};
    if (std::find(m_receipts.cbegin(), m_receipts.cend(), identity) != m_receipts.cend()) continue;
    const auto request = m_network->e2eDeleteMessage(server, peer, mid);
    if (request) m_receipts.insert(request, identity);
  }
}
