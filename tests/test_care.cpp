#include "../shell/src/care.h"
#include <QSignalSpy>
#include <QStandardPaths>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestCare : public QObject {
    Q_OBJECT
    static Care::App idle(const QString &id, double mb)
    {
        Care::App a;
        a.id = id;
        a.memory = mb * 1024 * 1024;
        a.away = 120000;
        a.groups = QStringList{u"/x"_s};
        return a;
    }
private Q_SLOTS:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void lid()
    {
        QVERIFY(Care::staysAwake(u"busy"_s, true, true));
        QVERIFY(!Care::staysAwake(u"busy"_s, false, true));   // on battery, in a bag
        QVERIFY(!Care::staysAwake(u"busy"_s, true, false));
        QVERIFY(!Care::staysAwake(u"sleep"_s, true, true));
        QVERIFY(Care::staysAwake(u"stay"_s, false, false));
    }

    void pausesTheLargestIdleApp()
    {
        QList<Care::App> apps{idle(u"small"_s, 100), idle(u"large"_s, 900), idle(u"tiny"_s, 20)};
        QCOMPARE(Care::pick(apps, false), u"large"_s);
        apps[1].paused = true;
        QCOMPARE(Care::pick(apps, false), u"small"_s);
        apps[0].paused = true;
        QCOMPARE(Care::pick(apps, false), QString());         // the tiny one wouldn't help
    }

    void neverPausesWork()
    {
        for (int i = 0; i < 6; ++i) {
            Care::App a = idle(i == 5 ? u"obs"_s : u"app"_s, 900);
            if (i == 0) a.front = true;
            if (i == 1) a.busy = true;
            if (i == 2) a.cores = .1;
            if (i == 3) a.away = 5000;
            if (i == 4) a.groups.clear();
            QCOMPARE(Care::pick({a}, false), QString());
        }
        // Something is going over the network, and it might be this one.
        Care::App a = idle(u"brave"_s, 900);
        QCOMPARE(Care::pick({a}, true), QString());
        a.editor = true;
        QCOMPARE(Care::pick({a}, true), u"brave"_s);
    }

    void lowMemory()
    {
        QVERIFY(Care::isLow(300, 4000, 0));
        QVERIFY(!Care::isLow(700, 4000, 0));
        QVERIFY(Care::isLow(700, 4000, 25));
        QVERIFY(!Care::isLow(2000, 4000, 25));
        QVERIFY(!Care::isLow(0, 0, 0));
    }

    void editors()
    {
        QVERIFY(Care::isEditor(u"obs"_s, {}, {}));
        QVERIFY(Care::isEditor(u"x"_s, u"org.kde.Kdenlive"_s, {}));
        QVERIFY(Care::isEditor(u"bmcwin-1"_s, {}, u"Adobe Photoshop 2023"_s));
        QVERIFY(!Care::isEditor(u"brave"_s, {}, u"Brave"_s));
        QVERIFY(!Care::isEditor(u"x"_s, {}, u"Resolver"_s));
    }

    void musicMayStop()
    {
        QVERIFY(Care::onlyPlays(u"Playing audio"_s));
        QVERIFY(Care::onlyPlays(u"Video Wake Lock"_s));
        QVERIFY(!Care::onlyPlays(u"Download in progress"_s));
        QVERIFY(!Care::onlyPlays(u"WebRTC has active PeerConnections"_s));
        QVERIFY(!Care::onlyPlays(u"OBS Studio is streaming"_s));
    }

    void onlyTheAskerCanTakeItBack()
    {
        Care c(nullptr, nullptr, nullptr);
        const uint a = c.ask(u"App"_s, u"Upload"_s, u":1.5"_s, true);
        QVERIFY(a > 0);
        c.drop(a, u":1.6"_s);
        QVERIFY(c.asked());
        c.drop(a, u":1.5"_s);
        QVERIFY(!c.asked());
        for (int i = 0; i < 500; ++i)
            c.ask(u"App"_s, u"x"_s, u":1.7"_s, true);
        QCOMPARE(c.ask(u"App"_s, u"x"_s, u":1.7"_s, true), 0u);
    }

    void choicesAreKept()
    {
        {
            Care c(nullptr, nullptr, nullptr);
            QSignalSpy said(&c, &Care::chosen);
            c.setLid(u"stay"_s);
            c.setLid(u"nonsense"_s);
            c.setPauses(false);
            QCOMPARE(said.size(), 2);
        }
        Care c(nullptr, nullptr, nullptr);
        QCOMPARE(c.lid(), u"stay"_s);
        QVERIFY(!c.pauses());
        c.setLid(u"busy"_s);
        c.setPauses(true);
    }
};

QTEST_GUILESS_MAIN(TestCare)
#include "test_care.moc"
