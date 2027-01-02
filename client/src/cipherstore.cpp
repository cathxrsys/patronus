#include "cipherstore.h"

#include <sqlite3.h>

#include <QFile>
#include <QFileInfo>
#include <QSqlError>
#include <QSqlQuery>
#include <QUuid>

#include "qsql_sqlite_p.h"

#ifdef Q_OS_WIN
#include <qt_windows.h>
#else
#include <fcntl.h>
#include <unistd.h>
#endif

namespace cipherstore {
void close(QSqlDatabase& db) {
  if (!db.isValid()) return;
  const auto name = db.connectionName();
  db.close();
  db = {};
  QSqlDatabase::removeDatabase(name);
}

static bool readable(QSqlDatabase& db, const QByteArray& pass) {
  // This is always our statically linked driver, never a system plugin.
  const auto handle = db.driver()->handle();
  auto* native = *static_cast<sqlite3* const*>(handle.constData());
  if (!native ||
      (!pass.isEmpty() &&
       sqlite3_key(native, pass.constData(), int(pass.size())) != SQLITE_OK))
    return false;
  QSqlQuery q(db);
  return q.exec("PRAGMA cipher_version") && q.next() &&
         q.value(0).toString().startsWith("4.") &&
         q.exec("PRAGMA cipher_memory_security=ON") &&
         q.exec("PRAGMA trusted_schema=OFF") &&
         q.exec("PRAGMA secure_delete=ON") &&
         q.exec("SELECT count(*) FROM sqlite_master") && q.next();
}

bool open(QSqlDatabase& db, const QString& path, const QByteArray& pass,
          bool create, bool readOnly) {
  if (db.isValid() || path.isEmpty() || QFileInfo(path).isSymLink() ||
      (!create && QFileInfo(path).size() <= 0))
    return false;
  db = QSqlDatabase::addDatabase(new QSQLiteDriver,
                                 QUuid::createUuid().toString());
  db.setDatabaseName(path);
  QString opts = readOnly ? "QSQLITE_OPEN_READONLY;" : "";
  // Android may alias a parent of the sandbox. The SQLite flag rejects
  // symlinks in any path component, including those managed by the OS.
#ifndef Q_OS_ANDROID
  opts += "QSQLITE_OPEN_NOFOLLOW";
#endif
  db.setConnectOptions(opts);
  if (db.open()) {
    if (readable(db, pass)) return true;
    if (create)
      qWarning("Profile codec or schema check failed during creation");
  } else {
    qWarning() << "Profile open failed" << db.lastError().nativeErrorCode();
  }
  close(db);
  return false;
}

bool verify(const QString& path, const QByteArray& pass) {
  QSqlDatabase check;
  const bool ok = open(check, path, pass, false, true);
  close(check);
  return ok;
}

static bool integrity(QSqlDatabase& db, bool encrypted) {
  QSqlQuery q(db);
  if (encrypted && (!q.exec("PRAGMA cipher_integrity_check") || q.next() ||
                    q.lastError().isValid()))
    return false;
  return q.exec("PRAGMA integrity_check") && q.next() && q.value(0) == "ok";
}

static bool exportAndCompare(QSqlDatabase& db, const QString& path,
                             const QByteArray& next) {
  QSqlQuery q(db);
  if (!q.prepare("ATTACH DATABASE ? AS converted KEY ?")) return false;
  q.addBindValue(path);
  // Bind the passphrase as bytes. Never put a secret in SQL or diagnostics.
  q.addBindValue(next.isEmpty() ? QVariant(QStringLiteral(""))
                                : QVariant(next));
  if (!q.exec()) return false;
  bool ok = q.exec("SELECT sqlcipher_export('converted')") && q.next();
  QStringList tables;
  ok = ok && q.exec(
                 "SELECT name FROM main.sqlite_master WHERE type='table' "
                 "AND name NOT LIKE 'sqlite_%'");
  while (ok && q.next()) tables << q.value(0).toString();
  ok = ok && !q.lastError().isValid() && !tables.isEmpty();
  for (auto name : tables) {
    name.replace('"', "\"\"");
    const auto sql =
        QStringLiteral(
            "SELECT (SELECT count(*) FROM main.\"%1\") = "
            "(SELECT count(*) FROM converted.\"%1\") AND NOT EXISTS "
            "(SELECT * FROM main.\"%1\" EXCEPT SELECT * FROM converted.\"%1\")")
            .arg(name);
    if (!ok || !q.exec(sql) || !q.next() || !q.value(0).toBool()) {
      ok = false;
      break;
    }
  }
  q.finish();
  return q.exec("DETACH DATABASE converted") && ok;
}

static bool install(const QString& path, const QString& target) {
#ifdef Q_OS_WIN
  return MoveFileExW(reinterpret_cast<LPCWSTR>(path.utf16()),
                     reinterpret_cast<LPCWSTR>(target.utf16()),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
#else
  if (::rename(QFile::encodeName(path), QFile::encodeName(target)) != 0)
    return false;
  const int fd =
      ::open(QFile::encodeName(QFileInfo(target).absolutePath()), O_RDONLY);
  if (fd >= 0) {
    ::fsync(fd);
    ::close(fd);
  }
  return true;
#endif
}

bool replace(QSqlDatabase& db, const QByteArray& current,
             const QByteArray& next,
             const std::function<bool(QSqlDatabase&)>& prepare) {
  if (!db.isOpen() || !verify(db.databaseName(), current) ||
      !integrity(db, !current.isEmpty()))
    return false;
  const auto path = db.databaseName();
  const auto temp = path + ".converting";
  // Single writer, with the profile lock held. Never replace a live WAL.
  {
    QSqlQuery q(db);
    if (!q.exec("PRAGMA journal_mode=DELETE") || !q.next() ||
        q.value(0).toString() != "delete")
      return false;
  }
  QFile file(temp);
  if (!file.open(QIODevice::NewOnly | QIODevice::WriteOnly)) return false;
  file.close();
#ifndef Q_OS_WIN
  if (!file.setPermissions(QFile::ReadOwner | QFile::WriteOwner)) {
    file.remove();
    return false;
  }
#endif
  bool ok = exportAndCompare(db, temp, next);
  QSqlDatabase check;
  ok = ok && open(check, temp, next, false, !prepare) &&
       (!prepare || prepare(check)) && integrity(check, !next.isEmpty());
  close(check);
  // A failed export might have left an attachment. Release all handles first.
  close(db);
  const bool installed = ok && install(temp, path);
  if (!installed) file.remove();
  return open(db, path, installed ? next : current) && installed;
}
}  // namespace cipherstore
