#include "laptop.h"
#include <QLocalServer>
#include <QTemporaryDir>
#include <QtTest>

class TestLaptop : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void knowsHowTheLaptopStarted()
    {
        QCOMPARE(Laptop::modeFrom("boot=bmcplus bmcplus.id=A-B quiet\n"), QStringLiteral("stick"));
        QCOMPARE(Laptop::modeFrom("boot=casper quiet"), QString());
        QCOMPARE(Laptop::modeFrom("bmcplus.id=A-B bmcplus.install"), QStringLiteral("install"));
        QCOMPARE(Laptop::modeFrom("bmcplus.id=A-B bmcplus.recovery"), QStringLiteral("recovery"));
        QCOMPARE(Laptop::modeFrom("bmcplus.disk=1-2 bmcplus.slot=a"), QStringLiteral("desk"));
    }
    void answersFindTheirQuestion()
    {
        QTemporaryDir t;
        QLocalServer server;
        QVERIFY(server.listen(t.filePath(QStringLiteral("s"))));
        Laptop l(QStringLiteral("install"), t.filePath(QStringLiteral("s")));
        QSignalSpy spy(&l, &Laptop::answered);
        l.ask(QStringLiteral("look"));
        l.ask(QStringLiteral("agree"), {{QStringLiteral("copied"), true}});
        QVERIFY(server.waitForNewConnection(2000));
        auto *c = server.nextPendingConnection();
        QTRY_VERIFY(c->bytesAvailable() > 40);
        const QByteArray got = c->readAll();
        QVERIFY(got.contains("\"copied\":true") && got.count('\n') == 2);
        c->write("{\"ticket\":\"x\",\"n\":2}\n{\"mode\":\"install\",\"n\":1}\n{\"n\":99}\n");
        QTRY_COMPARE(spy.size(), 2);
        QCOMPARE(spy[0][0].toString(), QStringLiteral("agree"));
        QCOMPARE(spy[1][0].toString(), QStringLiteral("look"));
        l.ask(QStringLiteral("install"));
        c->disconnectFromServer();   // the service went away: say so, never wait forever
        QTRY_COMPARE(spy.size(), 3);
        QVERIFY(spy[2][1].toMap().contains(QStringLiteral("problem")));
    }
};
QTEST_GUILESS_MAIN(TestLaptop)
#include "test_laptop.moc"
