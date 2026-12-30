#include "secretstore.h"

#include <sodium.h>
#include <QCryptographicHash>
#include <QSqlError>
#include <QSqlQuery>
#include "filemessageutils.h"

namespace secretstore {
namespace {
using Bytes = unsigned char;
Bytes* data(QByteArray& a) { return reinterpret_cast<Bytes*>(a.data()); }
const Bytes* bytes(const QByteArray& a) { return reinterpret_cast<const Bytes*>(a.constData()); }

struct PrivateKey {
  Bytes key[crypto_box_SECRETKEYBYTES]{};
  ~PrivateKey() { sodium_memzero(key, sizeof key); }
};
struct PasswordKey {
  Bytes key[crypto_secretbox_KEYBYTES]{};
  ~PasswordKey() { sodium_memzero(key, sizeof key); }
  bool derive(const QByteArray& pass, const QByteArray& salt) {
    return salt.size() == crypto_pwhash_SALTBYTES &&
        crypto_pwhash(key, sizeof key, pass.constData(), pass.size(), bytes(salt),
                      2, 64 * 1024 * 1024, crypto_pwhash_ALG_ARGON2ID13) == 0;
  }
};

bool writeKey(QSqlDatabase& db, const QByteArray& pub, const PrivateKey& sk,
              const QByteArray& pass) {
  QByteArray salt, wrapped;
  if (pass.isEmpty()) {
    wrapped = QByteArray(reinterpret_cast<const char*>(sk.key), sizeof sk.key);
  } else {
    salt.resize(crypto_pwhash_SALTBYTES);
    randombytes_buf(data(salt), salt.size());
    PasswordKey k;
    if (!k.derive(pass, salt)) return false;
    wrapped.resize(crypto_secretbox_NONCEBYTES + crypto_secretbox_MACBYTES + sizeof sk.key);
    randombytes_buf(data(wrapped), crypto_secretbox_NONCEBYTES);
    if (crypto_secretbox_easy(data(wrapped) + crypto_secretbox_NONCEBYTES,
                              sk.key, sizeof sk.key, bytes(wrapped), k.key)) return false;
  }
  QSqlQuery q(db);
  q.prepare("INSERT OR REPLACE INTO secret_keys(id,pub,salt,wrapped) VALUES(1,?,?,?)");
  q.addBindValue(pub);
  q.addBindValue(salt);
  q.addBindValue(wrapped);
  return q.exec();
}

bool readKey(QSqlDatabase& db, QByteArray& pub, PrivateKey& sk, const QByteArray& pass) {
  QSqlQuery q(db);
  if (!q.exec("SELECT pub,salt,wrapped FROM secret_keys WHERE id=1") || !q.next()) return false;
  pub = q.value(0).toByteArray();
  const auto salt = q.value(1).toByteArray();
  auto wrapped = q.value(2).toByteArray();
  if (pub.size() != crypto_box_PUBLICKEYBYTES) return false;
  if (salt.isEmpty()) {
    if (!pass.isEmpty() || wrapped.size() != sizeof sk.key) return false;
    memcpy(sk.key, wrapped.constData(), sizeof sk.key);
    sodium_memzero(data(wrapped), wrapped.size());
  } else {
    PasswordKey k;
    if (pass.isEmpty() || wrapped.size() != crypto_secretbox_NONCEBYTES +
            crypto_secretbox_MACBYTES + sizeof sk.key || !k.derive(pass, salt) ||
        crypto_secretbox_open_easy(sk.key, bytes(wrapped) + crypto_secretbox_NONCEBYTES,
            wrapped.size() - crypto_secretbox_NONCEBYTES, bytes(wrapped), k.key)) return false;
  }
  Bytes check[crypto_box_PUBLICKEYBYTES];
  return crypto_scalarmult_base(check, sk.key) == 0 &&
         sodium_memcmp(check, bytes(pub), sizeof check) == 0;
}
}  // namespace

// Only called for an acknowledged outgoing transfer. A queued upload can
// complete much later, after the original has been edited or replaced.
bool removeOriginal(const QString& original, const QByteArray& digest) {
  if (original.isEmpty() || digest.size() != 32 || !QDir::isAbsolutePath(original))
    return false;
  QFile file(original);
  const QFileInfo before(file);
  if (!before.isFile() || before.isSymLink() || before.canonicalFilePath() != original ||
      !file.open(QIODevice::ReadOnly)) return false;
  const auto modified = before.lastModified();
  const auto size = before.size();
  QCryptographicHash hash(QCryptographicHash::Sha256);
  if (!hash.addData(&file) || hash.result() != digest) return false;
  file.close();
  const QFileInfo after(original);
  return !after.isSymLink() && after.canonicalFilePath() == original &&
         after.lastModified() == modified && after.size() == size && file.remove();
}

bool initialize(QSqlDatabase& db, const QByteArray& pass, bool firstPassword) {
  QSqlQuery q(db);
  if (!q.exec("CREATE TABLE IF NOT EXISTS secret_keys(id INTEGER PRIMARY KEY, "
              "pub BLOB NOT NULL,salt BLOB,wrapped BLOB NOT NULL)") ||
      !q.exec("CREATE TABLE IF NOT EXISTS secret_media(id INTEGER PRIMARY KEY,entry BLOB NOT NULL)") ||
      !q.exec("CREATE TABLE IF NOT EXISTS secret_views(server TEXT,peer TEXT,mid INTEGER,"
              "pending INTEGER,cleanup TEXT,PRIMARY KEY(server,peer,mid))") ||
      !q.exec("SELECT salt FROM secret_keys WHERE id=1")) return false;
  PrivateKey sk;
  QByteArray pub(crypto_box_PUBLICKEYBYTES, Qt::Uninitialized);
  if (q.next()) {
    if (!firstPassword || !q.value(0).toByteArray().isEmpty()) return true;
    q.finish();
    if (!readKey(db, pub, sk, {})) return false;
  } else {
    if (q.lastError().isValid() || !q.exec("SELECT count(*) FROM secret_media") ||
        !q.next() || q.value(0).toInt() != 0 || crypto_box_keypair(data(pub), sk.key)) return false;
    q.finish();
  }
  return writeKey(db, pub, sk, pass);
}

bool authenticate(QSqlDatabase& db, const QByteArray& pass, QVariantList& items,
                  const QByteArray* replacement) {
  PrivateKey sk;
  QByteArray pub;
  if (!readKey(db, pub, sk, pass)) return false;
  if (replacement) return writeKey(db, pub, sk, *replacement);
  QSqlQuery q(db);
  if (!q.exec("SELECT id,entry FROM secret_media ORDER BY id DESC")) return false;
  QVariantList result;
  while (q.next()) {
    const auto entry = q.value(1).toByteArray();
    if (entry.size() <= crypto_box_SEALBYTES) return false;
    QByteArray raw(entry.size() - crypto_box_SEALBYTES, Qt::Uninitialized);
    if (crypto_box_seal_open(data(raw), bytes(entry), entry.size(), bytes(pub), sk.key))
      return false;
    result.append(QVariantMap{{"id", q.value(0)}, {"file", raw}});
  }
  if (q.lastError().isValid()) return false;
  items.swap(result);
  return true;
}

// Reserve on the first decoded frame. A crash or force quit cannot restart a
// timer. Commit the encrypted entry and chat deletion together, or neither.
bool consume(QSqlDatabase& db, const QString& server, const QString& peer,
             quint64 id, const QString& path) {
  if (!arc::isSecret(path) || !arc::managed(path) || !db.transaction()) return false;
  const auto move = [&]() {
    QSqlQuery q(db);
    q.prepare("SELECT content FROM messages WHERE serverAddress=? AND fromPubKey=? "
              "AND id=? AND isOwn=0");
    q.addBindValue(server);
    q.addBindValue(peer);
    q.addBindValue(id);
    AlbumMessageData album;
    if (!q.exec() || !q.next() ||
        !filemessage::deserializeAlbum(q.value(0).toByteArray(), &album) ||
        !album.secret.active() || album.items.size() != 1 ||
        album.items.first().localPath != path || !QFileInfo::exists(path)) return false;
    q.finish();
    if (!album.secret.seconds) {
      if (!q.exec("SELECT pub FROM secret_keys WHERE id=1") || !q.next()) return false;
      const auto pub = q.value(0).toByteArray();
      q.finish();
      auto raw = filemessage::serialize(album.items.first());
      QByteArray entry(raw.size() + crypto_box_SEALBYTES, Qt::Uninitialized);
      if (pub.size() != crypto_box_PUBLICKEYBYTES ||
          crypto_box_seal(data(entry), bytes(raw), raw.size(), bytes(pub))) return false;
      sodium_memzero(data(raw), raw.size());
      q.prepare("INSERT INTO secret_media(entry) VALUES(?)");
      q.addBindValue(entry);
      if (!q.exec()) return false;
    }
    q.prepare("INSERT INTO secret_views(server,peer,mid,pending,cleanup) VALUES(?,?,?,1,?)");
    q.addBindValue(server);
    q.addBindValue(peer);
    q.addBindValue(id);
    q.addBindValue(album.secret.seconds ? QFileInfo(path).fileName() : QString());
    if (!q.exec()) return false;
    q.prepare("DELETE FROM messages WHERE serverAddress=? AND fromPubKey=? AND id=? AND isOwn=0");
    q.addBindValue(server);
    q.addBindValue(peer);
    q.addBindValue(id);
    return q.exec() && q.numRowsAffected() == 1;
  };
  if (move() && db.commit()) return true;
  db.rollback();
  return false;
}
}  // namespace secretstore
