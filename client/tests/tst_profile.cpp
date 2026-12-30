#include <sodium.h>

#include <QBuffer>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDebug>
#include <QFile>
#include <QSqlError>
#include <QSqlQuery>
#include <QTemporaryDir>

#include "arcfile.h"
#include "cipherstore.h"
#include "secretstore.h"
#include "filemessageutils.h"
#include "voicecliputils.h"
#include "videonotefile.h"
#define CHECK(x)                                             \
  do {                                                       \
    if (!(x)) qFatal("Failed at line %d: %s", __LINE__, #x); \
  } while (false)

static void videoNote() {
  QByteArray payload(arc::Block * 4 + 97, Qt::Uninitialized);
  randombytes_buf(payload.data(), payload.size());
  FileMessageData note;
  note.mediaType = "video_note";
  note.mimeType = "video/mp4";
  note.fileName = "video_message.mp4";
  note.localPath = arc::target();
  note.fileSize = payload.size();
  note.videoNotePlayed = true;
  {
    VideoNoteFile recording;
    CHECK(recording.begin());
    CHECK(recording.write(payload.left(75)) == 75);
    CHECK(recording.write(payload.mid(75)) == payload.size() - 75);
    // MP4 finalization seeks back to patch headers. Cross a page boundary.
    const auto offset = arc::Block - 3;
    CHECK(recording.seek(offset));
    CHECK(recording.write("patched", 7) == 7);
    payload.replace(offset, 7, "patched");
    CHECK(recording.finalize());
    CHECK(recording.seek(payload.size() - 12));
    CHECK(recording.readAll() == payload.right(12));
    CHECK(recording.seek(0));
    CHECK(arc::seal(recording, note.localPath, note.fileKey));
  }
  FileMessageData restored;
  CHECK(filemessage::deserialize(filemessage::serialize(note), &restored));
  CHECK(restored.videoNotePlayed && filemessage::isVideoMessage(restored));
  auto player = arc::reader(restored.localPath);
  CHECK(player && player->readAll() == payload);
  CHECK(player->seek(arc::Block - 3) && player->read(7) == "patched");
}

static void files(const QTemporaryDir& root) {
  QByteArray payload(arc::Block * 3 + 41, Qt::Uninitialized);
  randombytes_buf(payload.data(), payload.size());
  QBuffer source(&payload);
  CHECK(source.open(QIODevice::ReadOnly));
  auto path = arc::target();
  QString key;
  CHECK(arc::seal(source, path, key));
  CHECK(!arc::reader(path));
  arc::remember(path, key, payload.size(), "cat.png");
  auto stream = arc::reader(path);
  CHECK(stream && stream->size() == payload.size());
  CHECK(stream->readAll() == payload);
  CHECK(stream->seek(arc::Block - 3));
  CHECK(stream->read(72) == payload.mid(arc::Block - 3, 72));
  CHECK(!stream->seek(payload.size() + 1));
  CHECK(arc::copyOut(path, root.filePath("export")));
  QFile copy(root.filePath("export"));
  CHECK(copy.open(QIODevice::ReadOnly) && copy.readAll() == payload);
  copy.close();
  arc::revoke();
  CHECK(stream->seek(0) && stream->read(15).isEmpty());
  arc::remember(path, key, payload.size(), "cat.png");
  CHECK(stream->seek(0) && stream->read(15).isEmpty());
  stream.reset();
  CHECK(!arc::copyOut(path, apppaths::databasePath()));
  const auto external = apppaths::externalDirectory() + "/test";
  CHECK(QDir().mkpath(external));
  CHECK(arc::copyOut(path, external + "/cat.png"));
  apppaths::clearExternalCopies();
  CHECK(!QFileInfo::exists(external));
  QFile disk(path);
  CHECK(disk.open(QIODevice::ReadWrite));
  CHECK(disk.read(8) == "ARCFILE1");
  CHECK(disk.seek(arc::Header + 2));
  auto byte = disk.read(1);
  byte[0] ^= 1;
  CHECK(disk.seek(arc::Header + 2) && disk.write(byte) == 1);
  disk.close();
  CHECK(!arc::copyOut(path, root.filePath("export")));
  CHECK(copy.open(QIODevice::ReadOnly) && copy.readAll() == payload);
  CHECK(disk.resize(disk.size() - 1));
  CHECK(!arc::reader(path));
  const auto voice = arc::target();
  QList<QByteArray> frames{"abc", "voice"};
  CHECK(voiceclip::writeClip(voice, frames, 40));
  voiceclip::ClipData clip;
  CHECK(voiceclip::readClip(voice, &clip) && clip.frames == frames &&
        clip.durationMs == 40);
  arc::revoke();
  CHECK(!voiceclip::readClip(voice, &clip));
}

static void migration(const QTemporaryDir& root) {
  QSqlDatabase db;
  auto path = root.filePath("legacy.db");
  CHECK(cipherstore::open(db, path, {}, true));
  QByteArray plain("photo content");
  FileMessageData item;
  item.fileName = "cat.jpg";
  item.localPath = apppaths::filesDirectory() + "/cat.jpg";
  item.fileKey = "original-wire-key";
  QFile original(item.localPath);
  CHECK(original.open(QIODevice::WriteOnly) &&
        original.write(plain) == plain.size());
  original.close();
  FileMessageData other = item;
  other.localPath = root.filePath("export");
  {
    QSqlQuery q(db);
    CHECK(q.exec("CREATE TABLE messages(type INTEGER, content BLOB)"));
    CHECK(q.exec("CREATE TABLE pending_file_uploads(file_data BLOB)"));
    CHECK(q.exec("CREATE TABLE pending_album_uploads(items_json BLOB)"));
    CHECK(q.prepare("INSERT INTO messages VALUES (3,?),(5,?)"));
    q.addBindValue(filemessage::serialize(item));
    q.addBindValue(filemessage::serializeAlbum({"test", {item, other}}));
    CHECK(q.exec());
    CHECK(
        q.exec("INSERT INTO pending_file_uploads SELECT content FROM messages "
               "WHERE type=3"));
    CHECK(q.prepare("INSERT INTO pending_album_uploads VALUES(?)"));
    auto pending = nlohmann::json::array();
    pending.push_back(
        {{"file_data", filemessage::serialize(item).toStdString()}});
    q.addBindValue(QByteArray::fromStdString(pending.dump()));
    CHECK(q.exec());
  }
  QStringList created;
  auto migrate = [&](QSqlDatabase& tmp) { return arc::migrate(tmp, created); };
  CHECK(!cipherstore::replace(db, {}, "fail", [&](QSqlDatabase& tmp) {
    CHECK(migrate(tmp));
    return false;
  }));
  CHECK(created.size() == 1 && original.exists() &&
        cipherstore::verify(path, {}));
  created.clear();
  CHECK(cipherstore::replace(db, {}, "protected", migrate));
  CHECK(original.exists() && created.size() == 1);
  cipherstore::close(db);
  CHECK(cipherstore::open(db, path, "protected"));
  CHECK(original.open(QIODevice::WriteOnly) && original.write("another") > 0);
  original.close();
  CHECK(!arc::cleanupLegacy(db) && original.exists());
  CHECK(original.open(QIODevice::WriteOnly) &&
        original.write(plain) == plain.size());
  original.close();
  CHECK(arc::cleanupLegacy(db) && !original.exists() &&
        QFile::exists(other.localPath));
  {
    QSqlQuery q(db);
    CHECK(q.exec("SELECT content FROM messages WHERE type=5") && q.next());
    AlbumMessageData album;
    CHECK(filemessage::deserializeAlbum(q.value(0).toByteArray(), &album));
    CHECK(album.items.size() == 2 &&
          album.items[1].localPath == other.localPath);
    CHECK(album.items[0].fileKey == item.fileKey &&
          album.items[0].localPath == created[0]);
    auto decoded = arc::reader(created[0]);
    CHECK(decoded && decoded->readAll() == plain);
    CHECK(
        q.exec("SELECT file_data FROM pending_file_uploads UNION ALL SELECT "
               "items_json FROM pending_album_uploads"));
    for (int i = 0; i < 2; ++i)
      CHECK(q.next() && q.value(0).toByteArray().contains("vault_path"));
  }
  arc::revoke();
  cipherstore::close(db);
}

static void secretVault(const QTemporaryDir& root) {
  QSqlDatabase db;
  const auto path = root.filePath("vault.db");
  CHECK(cipherstore::open(db, path, {}, true));
  CHECK(secretstore::initialize(db, {}));
  {
    QSqlQuery q(db);
    CHECK(q.exec("CREATE TABLE messages(serverAddress TEXT,fromPubKey TEXT,id INTEGER,"
                 "isOwn INTEGER,content BLOB)"));
  }
  QVariantList items;
  CHECK(secretstore::authenticate(db, {}, items));
  CHECK(cipherstore::replace(db, {}, "first", [](QSqlDatabase& replacement) {
    return secretstore::initialize(replacement, "first", true);
  }));
  CHECK(!secretstore::authenticate(db, {}, items));
  const QByteArray second("vault only");
  CHECK(secretstore::authenticate(db, "first", items, &second));
  CHECK(!secretstore::authenticate(db, "first", items));
  CHECK(cipherstore::replace(db, "first", "client only"));
  CHECK(cipherstore::replace(db, "client only", {}));
  CHECK(secretstore::initialize(db, {}));
  CHECK(!secretstore::authenticate(db, "client only", items));
  const auto originalPath = root.filePath("outgoing.png");
  QFile original(originalPath);
  CHECK(original.open(QIODevice::WriteOnly));
  CHECK(original.write("selected") == 8);
  original.close();
  CHECK(!secretstore::removeOriginal(originalPath, QByteArray(32, 'x')));
  CHECK(original.exists());
  const auto digest = QCryptographicHash::hash("selected", QCryptographicHash::Sha256);
  CHECK(secretstore::removeOriginal(originalPath, digest));
  CHECK(!original.exists());
  QString saved;
  for (int seconds : {0, 3, 10}) {
    QBuffer source;
    source.setData("secret test photo");
    CHECK(source.open(QIODevice::ReadOnly));
    FileMessageData file;
    file.localPath = arc::secretTarget();
    file.fileName = "secret-photo.png";
    file.mediaType = "image";
    file.fileSize = source.size();
    CHECK(arc::seal(source, file.localPath, file.fileKey));
    AlbumMessageData album;
    album.items.append(file);
    album.secret.seconds = seconds;
    QSqlQuery q(db);
    q.prepare("INSERT INTO messages VALUES('host','alice',?,0,?)");
    q.addBindValue(seconds + 1);
    q.addBindValue(filemessage::serializeAlbum(album));
    CHECK(q.exec());
    CHECK(!secretstore::consume(db, "host", "bob", seconds + 1, file.localPath));
    CHECK(secretstore::consume(db, "host", "alice", seconds + 1, file.localPath));
    CHECK(!secretstore::consume(db, "host", "alice", seconds + 1, file.localPath));
    CHECK(!arc::reader(file.localPath));
    CHECK(q.exec("SELECT entry FROM secret_media") && q.next());
    CHECK(!q.value(0).toByteArray().contains(file.fileKey.toUtf8()));
    CHECK(!q.value(0).toByteArray().contains("secret-photo"));
    q.finish();
    CHECK(secretstore::authenticate(db, second, items) && items.size() == 1);
    if (!seconds) saved = file.localPath;
  }
  FileMessageData restored;
  CHECK(filemessage::deserialize(items.first().toMap()["file"].toByteArray(), &restored));
  CHECK(restored.localPath == saved);
  arc::remember(saved, restored.fileKey, restored.fileSize, {});
  auto stream = arc::reader(saved);
  CHECK(stream && stream->readAll() == "secret test photo");
  CHECK(!arc::copyOut(saved, root.filePath("export.png")));
  arc::forget(saved);
  CHECK(!arc::reader(saved));
  const QByteArray empty;
  CHECK(!secretstore::authenticate(db, "incorrect", items, &empty));
  CHECK(secretstore::authenticate(db, second, items, &empty));
  CHECK(secretstore::authenticate(db, {}, items) && items.size() == 1);
  CHECK(!SecretMedia::valid(1) && !SecretMedia::valid(5) && !SecretMedia::valid(-1));
  cipherstore::close(db);
}

int main(int argc, char** argv) {
  QCoreApplication app(argc, argv);
  // SQLCipher opens with NOFOLLOW. macOS aliases /var to /private/var.
  QTemporaryDir root(QDir(QDir::temp().canonicalPath()).filePath("patronus-XXXXXX"));
  CHECK(root.isValid() && sodium_init() >= 0);
  qputenv("APPIMAGE", root.filePath("Patronus").toUtf8());
  videoNote();
  files(root);
  migration(root);
  secretVault(root);
  const auto path = root.filePath("main.db");
  QSqlDatabase db;
  CHECK(cipherstore::open(db, path, {}, true));
  {
    QSqlQuery q(db);
    CHECK(
        q.exec("CREATE TABLE messages(id INTEGER PRIMARY KEY, content BLOB)"));
    CHECK(q.exec("INSERT INTO messages VALUES (73, x'00123451ff')"));
  }
  QByteArray key = QString::fromUtf8("  Кот'🐈  ").toUtf8();
  QFile occupied(path + ".converting");
  CHECK(occupied.open(QIODevice::NewOnly | QIODevice::WriteOnly));
  occupied.close();
  CHECK(!cipherstore::replace(db, {}, key));
  CHECK(cipherstore::verify(path, {}) && occupied.remove());
  CHECK(cipherstore::replace(db, {}, key));
  {
    QFile disk(path);
    CHECK(disk.open(QIODevice::ReadOnly));
    const auto raw = disk.readAll();
    CHECK(!raw.startsWith("SQLite format 3") && !raw.contains("CREATE TABLE") &&
          !raw.contains(key));
  }
  CHECK(!cipherstore::verify(path, {}));
  CHECK(!cipherstore::verify(path, key.trimmed()));
  CHECK(cipherstore::verify(path, key));
  CHECK(!cipherstore::replace(db, "wrong", "new"));
  CHECK(cipherstore::replace(db, key, "new"));
  CHECK(!cipherstore::verify(path, key));
  CHECK(cipherstore::verify(path, "new"));
  CHECK(cipherstore::replace(db, "new", {}));
  CHECK(cipherstore::verify(path, {}));
  {
    QSqlQuery q(db);
    CHECK(q.exec("SELECT hex(content) FROM messages WHERE id=73"));
    CHECK(q.next() && q.value(0).toString() == "00123451FF");
  }
  cipherstore::close(db);
  CHECK(QSqlDatabase::connectionNames().isEmpty());
  qInfo() << "Profile checks passed";
}
