#include "account.h"
#include "vault.h"
#include <QFile>
#include <QLocalSocket>
#include <QProcess>
#include <QSettings>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class TestVault : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }
    void pinRules_data()
    {
        QTest::addColumn<QString>("pin");
        QTest::addColumn<bool>("ok");
        QTest::newRow("4") << u"0000"_s << true;
        QTest::newRow("6") << u"123456"_s << true;
        QTest::newRow("8") << u"12345678"_s << true;
        QTest::newRow("5") << u"12345"_s << false;
        QTest::newRow("empty") << QString() << false;
        QTest::newRow("letters") << u"12a4"_s << false;
        QTest::newRow("line end") << u"123\n"_s << false;
        QTest::newRow("other digits") << u"١٢٣٤"_s << false;
    }
    void pinRules()
    {
        QFETCH(QString, pin);
        QFETCH(bool, ok);
        QCOMPARE(Vault::pinProblem(pin).isEmpty(), ok);
    }
    void pinAndPasswordDontMix()
    {
        QTemporaryDir d;
        Vault v(d.path());
        QVERIFY(!v.isSet());
        QCOMPARE(v.check(u"1234"_s, true), Vault::Wrong);
        QCOMPARE(v.set({}, u"long password"_s, u"1234"_s, u"u1"_s, u"a@b.c"_s), QString());
        QCOMPARE(v.check(u"1234"_s, false), Vault::Wrong);
        QCOMPARE(v.check(u"long password"_s, true), Vault::Wrong);
        QCOMPARE(v.check({}, true), Vault::Wrong);
        QCOMPARE(v.check(u"1234"_s, true), Vault::Right);
        QCOMPARE(v.check(u"long password"_s, false), Vault::Right);
        QVERIFY(!v.usePasswordOnly(u"nope"_s).isEmpty());
        QCOMPARE(v.usePasswordOnly(u"long password"_s), QString());
        QCOMPARE(v.check(u"1234"_s, true), Vault::Wrong);
        QCOMPARE(v.state()[u"pin"].toInt(), 0);
    }
    void keepsItToItself()
    {
        QTemporaryDir d;
        QCOMPARE(Vault(d.path()).set({}, u"long password"_s, u"975310"_s, u"u1"_s, u"a@b.c"_s), QString());
        QFile f(d.filePath(u"lock.json"_s));
        QCOMPARE(f.permissions() & (QFile::ReadGroup | QFile::ReadOther | QFile::WriteGroup | QFile::WriteOther), QFile::Permissions());
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray all = f.readAll();
        QVERIFY(!all.contains("long password") && !all.contains("975310") && all.contains("$y$"));
        Vault again(d.path());
        QCOMPARE(again.check(u"975310"_s, true), Vault::Right);
        QCOMPARE(again.owner(), u"u1"_s);
    }
    void damageStaysLocked()
    {
        QTemporaryDir d;
        QFile f(d.filePath(u"lock.json"_s));
        QVERIFY(f.open(QIODevice::WriteOnly) && f.write("{\"pass") > 0);
        f.close();
        Vault v(d.path());
        QVERIFY(v.state()[u"set"].toBool());
        QVERIFY(!v.set({}, u"mine now"_s, u"1111"_s, {}, {}).isEmpty());
        QVERIFY(v.check(u"1111"_s, true) != Vault::Right);
    }
    void nobodyTakesOverASetLock()
    {
        QTemporaryDir d;
        Vault v(d.path());
        v.set({}, u"long password"_s, u"1234"_s, u"u1"_s, {});
        QVERIFY(!v.set({}, u"mine"_s, u"1111"_s, u"u2"_s, {}).isEmpty());
        QVERIFY(!v.set(u"9999"_s, {}, u"1111"_s, {}, {}).isEmpty());
        QCOMPARE(v.owner(), u"u1"_s);
        QCOMPARE(v.set(u"1234"_s, {}, u"111111"_s, {}, {}), QString());
        QCOMPARE(v.set(u"long password"_s, {}, u"2222"_s, {}, {}), QString());
        QCOMPARE(v.check(u"2222"_s, true), Vault::Right);
    }
    void waitsGrowAndSurviveARestart()
    {
        QTemporaryDir d;
        QDateTime now = QDateTime::currentDateTimeUtc();
        {
            Vault v(d.path());
            v.clock = [&] { return now; };
            v.set({}, {}, u"4321"_s, {}, {});
            for (int i = 0; i < 5; ++i)
                QCOMPARE(v.check(u"0000"_s, true), Vault::Wrong);
            QCOMPARE(v.check(u"4321"_s, true), Vault::Wait);   // even the right one has to wait
        }
        Vault v(d.path());
        v.clock = [&] { return now; };
        QCOMPARE(v.check(u"4321"_s, true), Vault::Wait);
        QVERIFY(!v.set(u"4321"_s, {}, u"1111"_s, {}, {}).isEmpty());   // no way around it
        now = now.addSecs(31);
        QCOMPARE(v.check(u"0000"_s, true), Vault::Wrong);
        now = now.addSecs(31);
        QCOMPARE(v.check(u"4321"_s, true), Vault::Wait);       // twice as long now
        now = now.addSecs(31);
        QCOMPARE(v.check(u"4321"_s, true), Vault::Right);
        QCOMPARE(v.check(u"0000"_s, true), Vault::Wrong);      // and the count starts over
        QCOMPARE(v.check(u"4321"_s, true), Vault::Right);
    }
    void theDesktopAsks()
    {
        QTemporaryDir d;
        const QString door = d.filePath(u"lock.sock"_s);
        qputenv("BMC_LOCK_SOCKET", door.toUtf8());
        qputenv("BMC_API", "http://127.0.0.1:9");
        {
            Account a;                                            // nobody home: never opens
            QVERIFY(!a.ready());
            QSignalSpy said(&a, &Account::answered);
            a.unlock(u"1234"_s, true);
            QTRY_COMPARE(said.size(), 1);
            QVERIFY(!said[0][0].toString().isEmpty());
        }
        QProcess p;
        p.start(QCoreApplication::applicationDirPath() + u"/bmc-lockd"_s, {u"--socket"_s, door, u"--dir"_s, d.path()});
        QTRY_VERIFY(QFile::exists(door));
        Account a;
        QSignalSpy said(&a, &Account::answered);
        QVERIFY(!a.ready());
        a.keep(u"long password"_s, u"246810"_s, u"u1"_s, u"a@b.c"_s);
        QVERIFY(said.wait());
        QCOMPARE(said.takeFirst()[0].toString(), QString());
        QVERIFY(a.ready() && !a.trial());
        QCOMPARE(a.pinLength(), 6);
        a.unlock(u"111111"_s, true);
        QVERIFY(said.wait() && said.takeFirst()[0].toString().contains(u"isn’t right"));
        a.unlock(u"wrong password"_s, false);                     // asks BMC+, which can't be reached here
        QVERIFY(said.wait(20000) && said.takeFirst()[0].toString().contains(u"isn’t right"));
        a.unlock(u"246810"_s, true);
        QVERIFY(said.wait());
        QCOMPARE(said.takeFirst()[0].toString(), QString());
        QVERIFY(Account().ready());
        for (const QByteArray &junk : {QByteArray("\n"), QByteArray("[]\n"), QByteArray(9000, 'x')}) {
            QLocalSocket s;
            s.connectToServer(door);
            QVERIFY(s.waitForConnected());
            s.write(junk);
            s.waitForDisconnected(2000);
            QVERIFY(!s.readAll().contains("open"));
        }
        QCOMPARE(p.state(), QProcess::Running);
        p.terminate();
        p.waitForFinished();
    }
};
QTEST_GUILESS_MAIN(TestVault)
#include "test_vault.moc"
