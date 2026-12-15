#include <QSqlQuery>
#include <QTest>

#include "../src/databasemessagestore.h"
#include "../src/databaseschemaservice.h"

class MessagePinsTest : public QObject {
  Q_OBJECT

  QSqlDatabase db;
  DatabaseSchemaService schema;
  DatabaseMessageStore store{&db};

 private slots:
  void initTestCase() {
    db = QSqlDatabase::addDatabase("QSQLITE");
    db.setDatabaseName(":memory:");
    QVERIFY(db.open());
    QVERIFY(schema.ensureSchema(&db));
  }

  void cleanup() {
    QVERIFY(QSqlQuery(db).exec("DELETE FROM messages"));
  }

  void savedChatDefaultPin() {
    QSqlQuery q(db);
    const auto rank = [&]() {
      if (!q.exec("SELECT value FROM intsettings WHERE name='savedChatPinRank'") ||
          !q.next()) return -1;
      const int value = q.value(0).toInt();
      q.finish();
      return value;
    };
    QCOMPARE(rank(), 1);
    QVERIFY(q.exec("DELETE FROM intsettings WHERE name='savedChatPinRank'"));
    QVERIFY(q.exec("INSERT INTO contacts(serverAddress,pubKey,pinRank) VALUES ('srv','a',4)"));
    QVERIFY(schema.ensureSchema(&db));
    QCOMPARE(rank(), 5);
    for (int chosen : {2, 0}) {
      QVERIFY(q.exec(QString("UPDATE intsettings SET value=%1 WHERE name='savedChatPinRank'")
                         .arg(chosen)));
      QVERIFY(schema.ensureSchema(&db));
      QCOMPARE(rank(), chosen);
    }
  }

  void migrateSavedPins() {
    QSqlQuery q(db);
    QVERIFY(q.exec("ALTER TABLE messages DROP COLUMN localPinned"));
    QVERIFY(q.exec("INSERT INTO messages(id,serverAddress,fromPubKey,type,pinned) "
                   "VALUES (1,'local:saved','saved',0,1), (2,'srv','peer',0,1)"));
    QVERIFY(schema.ensureSchema(&db));
    const auto saved = store.loadLastMessage(savedchat::server, savedchat::key);
    QVERIFY(saved.localPinned && !saved.pinned);
    const auto shared = store.loadLastMessage("srv", "peer");
    QVERIFY(!shared.localPinned && shared.pinned);
    QVERIFY(store.updatePin(savedchat::server, savedchat::key, 1, false,
                            PinScope::Local, {}));
    QVERIFY(!store.loadLastMessage(savedchat::server, savedchat::key).isPinned());
  }

  void privateAndSharedPins() {
    QSqlQuery q(db);
    QVERIFY(q.exec("INSERT INTO messages(id,serverAddress,fromPubKey,type) "
                   "VALUES (1,'srv','peer',0)"));
    Message notice;
    notice.replyKind = "pin";
    notice.text = "Peer pinned a message";
    QVERIFY(store.updatePin("srv", "peer", 1, true, PinScope::Local, {}));
    QVERIFY(q.exec("SELECT localPinned, pinned, pinPending FROM messages WHERE id=1"));
    QVERIFY(q.next() && q.value(0).toBool() && !q.value(1).toBool() && !q.value(2).toBool());
    QVERIFY(store.updatePin("srv", "peer", 1, true, PinScope::Outgoing, {}));
    QVERIFY(q.exec("SELECT pinned, pinPending FROM messages WHERE id=1"));
    QVERIFY(q.next() && q.value(0).toBool() && q.value(1).toBool());
    QVERIFY(q.exec("SELECT count(*) FROM messages WHERE type=2"));
    QVERIFY(q.next());
    QCOMPARE(q.value(0).toInt(), 0);
    QVERIFY(store.updatePin("srv", "peer", 1, false, PinScope::Incoming, {}));
    notice.id = 3;
    QVERIFY(store.updatePin("srv", "peer", 1, true, PinScope::Incoming, notice));
    notice.id = 4;
    QVERIFY(!store.updatePin("srv", "peer", 1, true, PinScope::Incoming, notice));
    QVERIFY(!store.updatePin("srv", "peer", 99, true, PinScope::Incoming, notice));
    QVERIFY(store.updatePin("srv", "peer", 1, false, PinScope::Incoming, {}));
    QVERIFY(q.exec("SELECT localPinned, pinned, pinPending FROM messages WHERE id=1"));
    QVERIFY(q.next() && q.value(0).toBool() && !q.value(1).toBool() && !q.value(2).toBool());
    QVERIFY(q.exec("SELECT count(*) FROM messages WHERE type=2 AND replyTo=1"));
    QVERIFY(q.next());
    QCOMPARE(q.value(0).toInt(), 1);
    store.deleteMessage("srv", "peer", 1);
    QVERIFY(store.loadMessages("srv", "peer").isEmpty());
  }
};

QTEST_GUILESS_MAIN(MessagePinsTest)
#include "tst_messagepins.moc"
