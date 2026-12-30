#include "../shell/src/share.h"
#include "../shell/src/toolbox.h"
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

// A stand-in for bmc-apps: what it does depends on the name it is given.
static const char *kPretend =
    "#!/bin/sh\n"
    "echo \"$*\" >> \"$LOG\"\n"
    "trap 'echo \"{\\\"event\\\":\\\"failed\\\",\\\"why\\\":\\\"stopped\\\"}\"; exit 1' TERM\n"
    "case \"$1 $2\" in\n"
    "\"size org.a.Crash\"|\"install org.a.Crash\") exit 3 ;;\n"
    "\"size org.a.Huge\") echo '{\"event\":\"sizes\",\"download\":1000,\"need\":9e15}' ;;\n"
    "\"size \"*) echo '{\"event\":\"sizes\",\"download\":1000,\"need\":2000}' ;;\n"
    "\"install org.a.Slow\") echo '{\"event\":\"progress\",\"part\":0.4}'; sleep 20 & wait ;;\n"
    "\"install org.a.Mute\") trap - TERM; exec sleep 20 ;;\n"
    "\"install org.a.Room\") echo '{\"event\":\"sizes\",\"download\":5,\"need\":77}'; echo '{\"event\":\"failed\",\"why\":\"room\"}'; exit 1 ;;\n"
    "\"install \"*|\"remove \"*) echo '{\"event\":\"progress\",\"part\":1}'; echo '{\"event\":\"done\"}' ;;\n"
    "\"update \"*) echo '{\"event\":\"done\",\"changed\":true}' ;;\n"
    "\"list \"*) echo '{\"event\":\"app\",\"id\":\"org.a.One\",\"size\":5}'; echo '{\"event\":\"done\"}' ;;\n"
    "esac\n";

// Plain quotes: Qt's code generator gives up on raw ones here.
static const char *kAnswer =
    "{\"hits\":["
    "{\"app_id\":\"org.a.Good\",\"name\":\"Good\",\"summary\":\"Fine\",\"icon\":\"https://dl.flathub.org/x.png\",\"type\":\"desktop-application\",\"verification_verified\":true,\"arches\":[\"x86_64\"]},"
    "{\"app_id\":\"--help\",\"name\":\"Bad name\"},{\"app_id\":\"org.a.Arm\",\"name\":\"Arm\",\"arches\":[\"aarch64\"]},"
    "{\"app_id\":\"org.a.Tool\",\"name\":\"Tool\",\"type\":\"console-application\"},"
    "{\"app_id\":\"org.a.Icon\",\"name\":\"Icon\",\"icon\":\"http://elsewhere.example/x.png\"}]}";

class TestToolbox : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;

    static QString state(const Toolbox &t, const QString &id, const char *what = "state") { return t.jobs().value(id).toMap().value(QLatin1String(what)).toString(); }
    static QString slurp(const QString &p) { QFile f(p); return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).trimmed() : QString(); }
    static void put(const QString &p, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(p).path());
        QFile f(p);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text + '\n');
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        const QString p = m_dir.filePath(u"bmc-apps"_s);
        put(p, kPretend);
        QFile::setPermissions(p, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        qputenv("BMC_APPS", p.toUtf8());
        qputenv("LOG", m_dir.filePath(u"log"_s).toUtf8());
        qputenv("FLATPAK_USER_DIR", m_dir.filePath(u"flatpak"_s).toUtf8());
    }

    void roomLeavesSomeFree()
    {
        constexpr double mb = 1024. * 1024;
        QCOMPARE(Toolbox::safeRoom(10000 * mb, 100 * mb, false), 9400 * mb);
        QCOMPARE(Toolbox::safeRoom(10000 * mb, 2000 * mb, true), 1300 * mb);
        QCOMPARE(Toolbox::safeRoom(100 * mb, 2000 * mb, false), 0.);
        QCOMPARE(Toolbox::safeRoom(9000 * mb, 100 * mb, true), 0.);
    }

    void installsOneAtATime()
    {
        Toolbox t(nullptr);
        QSignalSpy ok(&t, &Toolbox::installed), sizes(&t, &Toolbox::sizesChanged);
        t.install(u"org.a.One"_s);
        t.install(u"org.a.Two"_s);
        t.install(u"org.a.Two"_s);   // a second press changes nothing
        QCOMPARE(state(t, u"org.a.One"_s), u"working"_s);
        QCOMPARE(state(t, u"org.a.Two"_s), u"waiting"_s);
        QTRY_COMPARE(ok.size(), 2);
        QCOMPARE(ok[0][0].toString(), u"org.a.One"_s);
        QTRY_VERIFY(!sizes.isEmpty());
        QVERIFY(t.jobs().isEmpty());
        QTest::qWait(200);
        QCOMPARE(ok.size(), 2);
    }

    void tellsTheSizeFirst()
    {
        Toolbox t(nullptr);
        QSignalSpy said(&t, &Toolbox::checked);
        t.check(u"org.a.One"_s);
        QTRY_COMPARE(said.size(), 1);
        QCOMPARE(said[0][2].toDouble(), 2000.);
        QVERIFY(t.jobs().isEmpty());
    }

    void tooBigStaysOnTheRow()
    {
        Toolbox t(nullptr);
        QSignalSpy said(&t, &Toolbox::checked);
        t.check(u"org.a.Huge"_s);
        QTRY_COMPARE(said.size(), 1);
        QVERIFY(!said[0][3].toBool());
        QTest::qWait(200);
        QCOMPARE(state(t, u"org.a.Huge"_s, "why"), u"room"_s);
    }

    void stops_data()
    {
        QTest::addColumn<QString>("id");
        QTest::newRow("tidy") << u"org.a.Slow"_s;
        QTest::newRow("says nothing") << u"org.a.Mute"_s;
    }
    void stops()
    {
        QFETCH(QString, id);
        Toolbox t(nullptr);
        QSignalSpy bad(&t, &Toolbox::failed), ok(&t, &Toolbox::installed);
        t.install(id);
        t.install(u"org.a.Two"_s);
        QTest::qWait(300);
        t.stop(id);
        QTRY_COMPARE(ok.size(), 1);   // the next one still goes ahead
        QCOMPARE(ok[0][0].toString(), u"org.a.Two"_s);
        QVERIFY(bad.isEmpty());
        QVERIFY(t.jobs().isEmpty());
    }

    void saysWhatWentWrong_data()
    {
        QTest::addColumn<QString>("id");
        QTest::addColumn<bool>("check");
        QTest::addColumn<QString>("why");
        QTest::newRow("no room") << u"org.a.Room"_s << false << u"room"_s;
        QTest::newRow("installer broke") << u"org.a.Crash"_s << false << u"other"_s;
        QTest::newRow("size broke") << u"org.a.Crash"_s << true << u"other"_s;
    }
    void saysWhatWentWrong()
    {
        QFETCH(QString, id); QFETCH(bool, check); QFETCH(QString, why);
        Toolbox t(nullptr);
        QSignalSpy bad(&t, &Toolbox::failed);
        check ? t.check(id) : t.install(id);
        QTRY_COMPARE(bad.size(), 1);
        QCOMPARE(bad[0][1].toString(), why);
        QCOMPARE(state(t, id), u"failed"_s);
        // Trying again is possible, and so is putting it away.
        QTRY_VERIFY((t.stop(id), t.jobs().isEmpty()));
        QSignalSpy ok(&t, &Toolbox::removed);
        t.remove(u"org.a.One"_s);
        QTRY_COMPARE(ok.size(), 1);
    }

    void updates()
    {
        Toolbox t(nullptr);
        QSignalSpy ok(&t, &Toolbox::updated);
        t.update();
        QTRY_COMPARE(ok.size(), 1);
        QVERIFY(ok[0][0].toBool());
        QTRY_VERIFY(t.property("sizes").toMap().contains(u"org.a.One"_s));
    }

    void searchAnswersAreChecked()
    {
        const auto found = Toolbox::readFound(kAnswer);
        QCOMPARE(found.size(), 2);
        QCOMPARE(found[0].toMap().value(u"id"_s).toString(), u"org.a.Good"_s);
        QVERIFY(found[0].toMap().value(u"official"_s).toBool());
        QVERIFY(found[1].toMap().value(u"icon"_s).toString().isEmpty());
        QVERIFY(Toolbox::readFound("not json").isEmpty());
    }

    void faders()
    {
        QCOMPARE(Share::weight(0, false), 10);
        QCOMPARE(Share::weight(.5, false), 100);
        QCOMPARE(Share::weight(1, false), 1000);
        QCOMPARE(Share::weight(.5, true), 300);
        QCOMPARE(Share::weight(9, true), 3000);
    }

    void onlyAnAppsOwnGroupCounts()
    {
        const QString base = u"/user.slice/user-1000.slice/user@1000.service/app.slice/"_s;
        QCOMPARE(Share::groupOf(u"0::"_s + base + u"app-brave-12.scope/tab"_s), base + u"app-brave-12.scope"_s);
        QCOMPARE(Share::groupOf(u"0::/user.slice/user-1000.slice/session-2.scope"_s), QString());
        QCOMPARE(Share::groupOf(u"0::/system.slice/app.slice/x.service"_s), QString());
        QCOMPARE(Share::groupOf(u"0::"_s + base), QString());
        QCOMPARE(Share::groupOf(QString()), QString());
        QCOMPARE(Share::unescape(u"app-flatpak-org.a\\x2db.C-9.scope"_s), u"app-flatpak-org.a-b.C-9.scope"_s);
        QCOMPARE(Share::unescape(u"odd\\x2"_s), u"odd\\x2"_s);
    }

    void powerHelper_data()
    {
        QTest::addColumn<QByteArray>("asked");
        QTest::addColumn<bool>("battery");
        QTest::addColumn<QString>("gov");
        QTest::addColumn<QString>("epp");
        QTest::addColumn<QString>("top");
        QTest::addColumn<QString>("steady");
        const QString p = u"powersave"_s, f = u"performance"_s, was = u"untouched"_s;
        QTest::newRow("automatic, plugged in") << QByteArray("auto") << false << p << u"balance_performance"_s << u"100"_s << u"0"_s;
        QTest::newRow("automatic, battery") << QByteArray("auto") << true << p << u"balance_power"_s << u"100"_s << u"0"_s;
        QTest::newRow("editing, plugged in") << QByteArray("boost 100 burst") << false << f << f << u"100"_s << u"0"_s;
        QTest::newRow("editing, battery") << QByteArray("boost 100 burst") << true << p << u"balance_performance"_s << u"100"_s << u"0"_s;
        QTest::newRow("render") << QByteArray("render 100 burst") << false << f << f << u"100"_s << u"0"_s;
        QTest::newRow("limit and steady") << QByteArray("edit 70 steady") << false << p << u"balance_performance"_s << u"70"_s << u"1"_s;
        QTest::newRow("quiet keeps its own ceiling") << QByteArray("quiet 90") << false << p << u"power"_s << u"60"_s << u"0"_s;
        QTest::newRow("odd limit") << QByteArray("live 7000 wild") << false << f << f << u"100"_s << u"0"_s;
        QTest::newRow("too low") << QByteArray("live 5") << false << f << f << u"100"_s << u"0"_s;
        for (const char *bad : {"$(id)", "../x", "", "auto;id", "*"})
            QTest::newRow(bad) << QByteArray(bad) << false << was << was << was << was;
    }
    void powerHelper()
    {
        QFETCH(QByteArray, asked); QFETCH(bool, battery);
        QTemporaryDir d;
        const QString cpu = d.path() + u"/devices/system/cpu/"_s, pol = cpu + u"cpufreq/policy0/"_s;
        put(d.path() + u"/class/power_supply/BAT/type"_s, "Battery");
        put(d.path() + u"/class/power_supply/BAT/status"_s, battery ? "Discharging" : "Charging");
        // A wireless mouse has a battery too, and it is always running down.
        put(d.path() + u"/class/power_supply/mouse/type"_s, "Battery");
        put(d.path() + u"/class/power_supply/mouse/scope"_s, "Device");
        put(d.path() + u"/class/power_supply/mouse/status"_s, "Discharging");
        put(pol + u"scaling_available_governors"_s, "performance powersave");
        for (const QString &f : {pol + u"scaling_governor"_s, pol + u"energy_performance_preference"_s, cpu + u"intel_pstate/max_perf_pct"_s, cpu + u"intel_pstate/no_turbo"_s})
            put(f, "untouched");
        put(d.path() + u"/ask"_s, asked);
        QCOMPARE(QProcess::execute(u"sh"_s, {QStringLiteral(SHELL_QML) + u"/../../image/files/usr/lib/bmcplus/power"_s, d.path(), d.path() + u"/ask"_s}), 0);
        QTEST(slurp(pol + u"scaling_governor"_s), "gov");
        QTEST(slurp(pol + u"energy_performance_preference"_s), "epp");
        QTEST(slurp(cpu + u"intel_pstate/max_perf_pct"_s), "top");
        QTEST(slurp(cpu + u"intel_pstate/no_turbo"_s), "steady");
    }
};

QTEST_GUILESS_MAIN(TestToolbox)
#include "test_toolbox.moc"
