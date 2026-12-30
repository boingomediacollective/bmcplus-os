#include "browser.h"
#include "shared.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// The desktop's side of the shared drive, against a pretend bmc-drive.
class TestShared : public QObject {
    Q_OBJECT
    QTemporaryDir dir;
    QLocalServer server;
    QLocalSocket *line = nullptr;

    void say(const QByteArray &json) { line->write(json + '\n'); line->flush(); }
    QJsonObject next()
    {
        return QTest::qWaitFor([this] { return line->canReadLine(); }) ? QJsonDocument::fromJson(line->readLine()).object() : QJsonObject();
    }
    void answer(const QJsonObject &q, const QByteArray &rest) { say("{\"id\":" + QByteArray::number(q[u"id"].toInt()) + "," + rest + "}"); }

private Q_SLOTS:
    void initTestCase() { qputenv("HOME", dir.path().toUtf8()); QDir(dir.path()).mkpath(u"Shared/Film"_s); }

    void inside()
    {
        QVERIFY(Shared::inside(dir.path() + u"/Shared"_s));
        QVERIFY(Shared::inside(dir.path() + u"/Shared/a/b"_s));
        QVERIFY(!Shared::inside(dir.path() + u"/Shared/../Documents"_s));
        QVERIFY(!Shared::inside(dir.path() + u"/SharedStuff"_s));
        QVERIFY(!Shared::inside(dir.path()));
    }

    void talk()
    {
        const QString at = dir.path() + u"/line"_s;
        QVERIFY(server.listen(at));
        Shared s(nullptr, nullptr, at);
        QCOMPARE(s.state(), u"missing"_s);
        QVERIFY(QTest::qWaitFor([this] { return server.hasPendingConnections(); }));
        line = server.nextPendingConnection();
        say(R"({"say":"status","state":"new","drive":"","person":"","total":0,"free":0,"people":[],"kept":[]})");
        QTRY_COMPARE(s.state(), u"new"_s);

        QSignalSpy linked(&s, &Shared::linked);
        s.link(u"ABCD"_s);
        QJsonObject q = next();
        QCOMPARE(q[u"do"], u"link"_s);
        QCOMPARE(q[u"code"], u"ABCD"_s);
        answer(q, R"("no":"code")");
        QTRY_COMPARE(linked.size(), 1);
        QVERIFY(linked[0][0].toString().contains(u"code"_s));

        say(R"({"say":"status","state":"on","drive":"Home drive","person":"Malakai","total":1000,"free":500,"people":["Malakai","Sam"],"kept":[{"path":"Film","total":10,"done":5,"state":"copying","mine":true},{"path":"Cut","total":9,"done":9,"state":"","both":true,"big":2}],"lost":2048})");
        QTRY_VERIFY(s.on());
        QCOMPARE(s.others(), QStringList{u"Sam"_s});
        QCOMPARE(s.property("kept").toMap().value(s.at() + u"/Film"_s), u"Copying 50%"_s);
        QCOMPARE(s.property("mine").toStringList(), QStringList{s.at() + u"/Film"_s});
        QCOMPARE(s.property("both").toStringList(), QStringList{s.at() + u"/Cut"_s});
        QVERIFY(s.property("kept").toMap().value(s.at() + u"/Cut"_s).toString().contains(u"2 files"_s));
        QVERIFY(!s.property("lost").toString().isEmpty());

        QSignalSpy moved(&s, &Shared::folderChanged), clash(&s, &Shared::clash), binned(&s, &Shared::binned);
        say(R"({"say":"changed","folder":"Film"})");
        QTRY_COMPARE(moved.size(), 1);
        QCOMPARE(moved[0][0], s.at() + u"/Film"_s);
        say(R"({"say":"clash","path":"a.txt","copy":"a (Sam’s version).txt","by":"Sam"})");
        QTRY_COMPARE(clash.size(), 1);

        s.bin({s.at() + u"/a"_s, s.at(), u"/etc/passwd"_s});   // only the first is a thing on the drive
        q = next();
        QCOMPARE(q[u"path"], u"a"_s);
        QVERIFY(!line->canReadLine());
        answer(q, R"("ok":true)");
        QTRY_COMPARE(binned.size(), 1);
        QVERIFY(!binned[0][0].toString().isEmpty());

        s.backUp(s.at() + u"/Film"_s, true);
        q = next();
        QCOMPARE(q[u"do"], u"both"_s);
        QVERIFY(q[u"on"].toBool());
        answer(q, R"("ok":true)");

        line->disconnectFromServer();
        QTRY_COMPARE(s.state(), u"missing"_s);
    }

    void looksWithoutWaiting()
    {
        QFile f(dir.path() + u"/Shared/Film/x.txt"_s);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.close();
        Browser b(nullptr, dir.path());
        b.go(Shared::at() + u"/Film"_s);
        QVERIFY(b.looking());
        QVERIFY(b.items().isEmpty());
        QTRY_COMPARE(b.items().size(), 1);
        QVERIFY(f.remove());
        b.touched(Shared::at());            // another folder
        QTest::qWait(200);
        QCOMPARE(b.items().size(), 1);
        b.touched(Shared::at() + u"/Film"_s);
        QTRY_COMPARE(b.items().size(), 0);
        QVERIFY(QDir(Shared::at()).rmdir(u"Film"_s));
        b.touched({});
        QTRY_COMPARE(b.path(), Shared::at());
    }
};

QTEST_GUILESS_MAIN(TestShared)
#include "test_shared.moc"
