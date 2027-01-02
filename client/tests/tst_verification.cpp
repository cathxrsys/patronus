#include <sodium.h>

#include <QCoreApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlQuery>
#include <QTemporaryDir>

#include "cipherstore.h"
#include "databasecontactstore.h"
#include "databaseschemaservice.h"
#include "filemessageutils.h"
#include "messagemodel.h"
#include "secretstore.h"

#define CHECK(x) do { if (!(x)) qFatal("Failed at line %d: %s", __LINE__, #x); } while (false)

static dr::DHKeyPair keyPair() {
  dr::DHKeyPair keys;
  CHECK(crypto_box_keypair(keys.pub.data(), keys.priv.data()) == 0);
  return keys;
}

static QString makeFile(const QString& path) {
  QFile file(path);
  CHECK(file.open(QIODevice::WriteOnly | QIODevice::NewOnly));
  CHECK(file.write("test") == 4);
  return path;
}

int main(int argc, char** argv) {
  QCoreApplication app(argc, argv);
  CHECK(sodium_init() >= 0);
  QTemporaryDir root(QDir(QDir::temp().canonicalPath()).filePath("verification-XXXXXX"));
  CHECK(root.isValid());
  qputenv("APPIMAGE", root.filePath("Patronus").toUtf8());
  QSqlDatabase db;
  CHECK(cipherstore::open(db, root.filePath("profile.db"), {}, true));
  DatabaseSchemaService schema;
  CHECK(schema.ensureSchema(&db) && secretstore::initialize(db, {}));
  const QString server = "local";
  const QString peer = QString::fromLatin1(QByteArray(32, 'b').toHex());
  {
    QSqlQuery q(db);
    auto run = [&](const QString& sql, const QVariantList& args = {}) {
      CHECK(q.prepare(sql));
      for (const auto& arg : args) q.addBindValue(arg);
      CHECK(q.exec());
      q.finish();
    };
    run("INSERT OR REPLACE INTO blobvalues(name,value) VALUES('public_key',?)", {QByteArray(32, 'a')});
    DatabaseContactStore store(&db);
    const auto alice = keyPair(), bob = keyPair();
    dr::DoubleRatchet a, b;
    a.init({}, alice, bob.pub, true);
    b.init({}, bob, alice.pub, false);
    CHECK(store.storePendingSession(server, peer, a, {}));
    CHECK(store.loadContactsBase().isEmpty());
    CHECK(store.saveDoubleRatchet(server, peer, a, true));
    run("ALTER TABLE contacts DROP COLUMN verifiedSessionUid");
    run("ALTER TABLE contacts DROP COLUMN recheckSessionUid");
    CHECK(schema.ensureSchema(&db));
    auto contact = [&] {
      const auto contacts = store.loadContactsBase();
      CHECK(contacts.size() == 1);
      return contacts.first();
    };
    const auto initial = contact().sessionFingerprint;
    CHECK(!initial.isEmpty() && !contact().sessionVerified && !contact().needsReverification);
    CHECK(!store.verifySession(server, peer, {}));
    CHECK(!store.verifySession(server, peer, "wrong"));
    CHECK(store.verifySession(server, peer, initial));
    CHECK(contact().sessionVerified);

    const std::vector<uint8_t> message{1};
    const auto first = b.encrypt(message);
    CHECK(a.decrypt(first) == message);
    CHECK(store.saveDoubleRatchet(server, peer, a));
    store.clearRatchetCache();
    const auto current = contact().sessionFingerprint;
    CHECK(current != initial && contact().sessionVerified);
    CHECK(!store.verifySession(server, peer, initial));
    CHECK(!store.discardMismatchedSession(server, peer, initial));

    auto failure = [&](const dr::EncryptedMessage& frame) {
      bool ok = false;
      a.decrypt(frame, &ok);
      CHECK(!ok);
      return store.recordDecryptionFailure(
          server, peer, {frame.uid, frame.dh_ratchet_step, frame.seq_num});
    };
    auto unreadable = [&] {
      auto frame = b.encrypt(message);
      frame.ciphertext.back() ^= 1;
      return frame;
    };
    const auto one = unreadable();
    auto foreign = one;
    foreign.uid[0] ^= 1;
    CHECK(!failure(first) && !failure(foreign));
    CHECK(!failure(one) && !failure(one));
    const auto two = unreadable();
    CHECK(!failure(two) && contact().sessionVerified);
    // A real incoming message breaks the streak. A digest already accepted
    // before a later failure must not break the next streak a second time.
    CHECK(a.decrypt(b.encrypt(message)) == message);
    CHECK(store.saveDoubleRatchet(server, peer, a, true));
    run("INSERT INTO accepted_frames VALUES(?,?,X'02')", {server, peer});
    const auto three = unreadable(), four = unreadable(), five = unreadable();
    CHECK(!failure(three));
    run("INSERT OR IGNORE INTO accepted_frames VALUES(?,?,X'02')", {server, peer});
    CHECK(!failure(four));
    store.clearRatchetCache();
    CHECK(!failure(three) && contact().sessionVerified);
    CHECK(failure(five));
    CHECK(!contact().sessionVerified && contact().needsReverification);
    CHECK(contact().sessionFingerprint == current);
    const auto six = unreadable();
    CHECK(!failure(five) && !failure(six));
    CHECK(store.saveDoubleRatchet(server, peer, a, true));
    run("INSERT INTO accepted_frames VALUES(?,?,X'03')", {server, peer});
    CHECK(!contact().sessionVerified && contact().needsReverification);
    CHECK(!store.verifySession(server, peer, initial));
    CHECK(store.verifySession(server, peer, current));
    CHECK(!failure(three) && !failure(four) && !failure(five) && !failure(six));
    CHECK(contact().sessionVerified && !contact().needsReverification);
    CHECK(!failure(unreadable()) && !failure(unreadable()) && failure(unreadable()));
    CHECK(store.verifySession(server, peer, current));

    const auto blob = makeFile(arc::target());
    const auto queued = makeFile(arc::target());
    const auto album = makeFile(arc::secretTarget());
    const auto original = makeFile(root.filePath("original.txt"));
    FileMessageData item;
    item.localPath = blob;
    const auto insert = "INSERT INTO messages(id,serverAddress,fromPubKey,type,content) VALUES(?,?,?,?,?)";
    run(insert, {1, server, peer, int(MessageModel::FILE), filemessage::serialize(item)});
    item.localPath = original;
    run(insert, {2, server, peer, int(MessageModel::FILE), filemessage::serialize(item)});
    run(insert, {3, "other", peer, int(MessageModel::TEXT), QByteArray()});
    run("INSERT INTO pending_file_uploads(message_id,server_id,contact_pub_key,message_type,"
        "encrypted_path,file_data,timestamp) VALUES(1,?,?,3,?,X'00',1)", {server, peer, queued});
    const auto items = QJsonDocument(QJsonArray{QJsonObject{{"encrypted_path", album}}}).toJson();
    run("INSERT INTO pending_album_uploads(album_message_id,server_id,contact_pub_key,timestamp,"
        "total_items,items_json) VALUES(2,?,?,1,1,?)", {server, peer, items});
    run("INSERT INTO accepted_frames VALUES(?,?,X'01')", {server, peer});
    run("INSERT INTO secret_views(server,peer,mid) VALUES(?,?,1)", {server, peer});
    run("CREATE TRIGGER stop_delete BEFORE DELETE ON messages BEGIN SELECT RAISE(ABORT,'test'); END");
    CHECK(!store.discardMismatchedSession(server, peer, current));
    CHECK(contact().sessionVerified && QFile::exists(blob));
    run("DROP TRIGGER stop_delete");
    CHECK(store.discardMismatchedSession(server, peer, current));
    CHECK(store.loadContactsBase().isEmpty());
    CHECK(store.loadDoubleRatchet(server, peer).error_code != 0);
    CHECK(!QFile::exists(blob) && !QFile::exists(queued) && !QFile::exists(album));
    CHECK(QFile::exists(original));
    CHECK(q.exec("SELECT serverAddress FROM messages") && q.next() && q.value(0) == "other" && !q.next());
    for (const auto* table : {"pending_file_uploads", "pending_album_uploads", "accepted_frames",
                              "failed_frames", "secret_views"}) {
      CHECK(q.exec(QString("SELECT COUNT(*) FROM %1").arg(table)) && q.next() && q.value(0).toInt() == 0);
      q.finish();
    }

    a.init({}, keyPair(), bob.pub, true);
    CHECK(store.storePendingSession(server, peer, a, {}) && store.saveDoubleRatchet(server, peer, a, true));
    CHECK(!contact().sessionVerified && !contact().needsReverification &&
          !store.verifySession(server, peer, current));
    CHECK(store.verifySession(server, peer, contact().sessionFingerprint));
    store.markContactRevoked(server, peer);
    CHECK(!contact().sessionVerified && !store.verifySession(server, peer, contact().sessionFingerprint));
  }
  cipherstore::close(db);
}
