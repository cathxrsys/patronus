#include <QDir>
#include <QFile>
#include <QHash>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <nlohmann/json.hpp>

#include "apppaths.h"
#include "arcfile.h"

namespace arc {
namespace {
using Json = nlohmann::json;

struct Imported {
  QString path;
  QString key;
  qint64 size;
};

bool owned(const QString& path) {
  const auto base = apppaths::appDataDirectory();
  if (base.isEmpty() || path != QDir::cleanPath(path) ||
      (!path.startsWith(base + "/files/") &&
       !path.startsWith(base + "/tmp/")) ||
      isSecret(path) || path.startsWith(base + "/files/vault/") || QFileInfo(path).isSymLink())
    return false;
  const auto canonical = QFileInfo(base).canonicalFilePath();
  return !canonical.isEmpty() && QFileInfo(path).canonicalFilePath() ==
                                     canonical + path.mid(base.size());
}

bool identical(const QString& path, const Imported& copy) {
  if (!owned(path) || !managed(copy.path)) return false;
  QFile original(path);
  if (!original.open(QIODevice::ReadOnly) || original.size() != copy.size)
    return false;
  remember(copy.path, copy.key, copy.size, {});
  auto decoded = reader(copy.path);
  bool ok = bool(decoded);
  for (qint64 i = 0; ok && i < copy.size; i += Block) {
    auto n = qMin<qint64>(Block, copy.size - i);
    const auto block = decoded->read(n);
    ok = block.size() == n && block == original.read(n);
  }
  forget(copy.path);
  return ok && original.atEnd();
}

bool importItem(QSqlDatabase& db, Json& item, QHash<QString, Imported>& copies,
                QStringList& created) {
  if (!item.is_object() || !item.contains("local_path")) return true;
  const auto path =
      QString::fromStdString(item.at("local_path").get<std::string>());
  if (path.isEmpty() || !QFileInfo::exists(path)) return true;
  // Originals selected outside the profile belong to the user.
  if (!owned(path)) return true;
  if (!copies.contains(path)) {
    QFile input(path);
    if (!input.open(QIODevice::ReadOnly)) return false;
    const auto saved = apppaths::filesDirectory() + "/saved/";
    Imported copy{target(path.startsWith(saved) ? QFileInfo(path).absolutePath()
                                                : QString()),
                  {},
                  input.size()};
    if (!seal(input, copy.path, copy.key)) return false;
    created.append(copy.path);
    if (!identical(path, copy)) return false;
    QSqlQuery q(db);
    if (!q.prepare("INSERT INTO vault_cleanup VALUES(?,?,?,?)")) return false;
    q.addBindValue(path);
    q.addBindValue(copy.path);
    q.addBindValue(copy.key);
    q.addBindValue(copy.size);
    if (!q.exec()) return false;
    copies.insert(path, copy);
  }
  const auto& copy = copies.constFind(path).value();
  item.erase("local_path");
  item["vault_path"] = QDir(apppaths::filesDirectory())
                           .relativeFilePath(copy.path)
                           .toStdString();
  item["local_key"] = copy.key.toStdString();
  item["file_size"] = copy.size;
  return true;
}
}  // namespace

// Runs on the unpublished, encrypted replacement. An interrupted conversion
// leaves the old database and every legacy source usable.
bool migrate(QSqlDatabase& db, QStringList& created) {
  QSqlQuery q(db);
  if (!q.exec("CREATE TABLE IF NOT EXISTS vault_cleanup("
              "source TEXT PRIMARY KEY, destination TEXT, secret TEXT, size "
              "INTEGER)"))
    return false;
  QHash<QString, Imported> copies;
  struct Source {
    QString table, field, filter;
  };
  const Source sources[] = {{"messages", "content", " AND type IN (3,4,5)"},
                            {"pending_file_uploads", "file_data", {}},
                            {"pending_album_uploads", "items_json", {}}};
  try {
    for (const auto& source : sources) {
      // Page by rowid so no cursor is active when we update the same table.
      qint64 row = 0;
      const auto select = "SELECT rowid," + source.field + " FROM " +
                          source.table + " WHERE rowid>?" + source.filter +
                          " ORDER BY rowid LIMIT 1";
      if (!q.prepare(select)) return false;
      QSqlQuery update(db);
      if (!update.prepare("UPDATE " + source.table + " SET " + source.field +
                          "=? WHERE rowid=?"))
        return false;
      for (;;) {
        q.bindValue(0, row);
        if (!q.exec()) return false;
        if (!q.next()) {
          if (q.lastError().isValid()) return false;
          break;
        }
        row = q.value(0).toLongLong();
        auto raw = q.value(1).toByteArray();
        q.finish();
        if (!raw.contains("local_path")) continue;
        auto data = Json::parse(raw.constData(), raw.constData() + raw.size());
        if (data.is_array()) {
          for (auto& pending : data) {
            auto f = Json::parse(pending.at("file_data").get<std::string>());
            if (!importItem(db, f, copies, created)) return false;
            pending["file_data"] = f.dump();
          }
        } else if (data.contains("items")) {
          for (auto& f : data.at("items"))
            if (!importItem(db, f, copies, created)) return false;
        } else if (!importItem(db, data, copies, created))
          return false;
        update.bindValue(0, QByteArray::fromStdString(data.dump()));
        update.bindValue(1, row);
        if (!update.exec()) return false;
      }
    }
  } catch (const Json::exception&) {
    return false;
  }
  return true;
}

// The cleanup journal moves into place atomically with the new profile.
// Re-check both files on retry. Never remove a replacement at a reused path.
bool cleanupLegacy(QSqlDatabase& db) {
  if (!db.tables().contains("vault_cleanup")) return true;
  QSqlQuery q(db);
  if (!q.exec("SELECT source,destination,secret,size FROM vault_cleanup"))
    return false;
  QStringList done;
  bool all = true;
  while (q.next()) {
    const auto path = q.value(0).toString();
    const Imported copy{q.value(1).toString(), q.value(2).toString(),
                        q.value(3).toLongLong()};
    if (!QFileInfo::exists(path) ||
        (identical(path, copy) && QFile::remove(path)))
      done << path;
    else
      all = false;
  }
  if (q.lastError().isValid()) return false;
  q.finish();
  if (!q.prepare("DELETE FROM vault_cleanup WHERE source=?")) return false;
  for (const auto& path : done) {
    q.bindValue(0, path);
    if (!q.exec()) return false;
  }
  return all;
}
}  // namespace arc
