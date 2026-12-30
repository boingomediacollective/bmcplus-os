#include "../shell/src/prefs.h"
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestPrefs : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        QCoreApplication::setOrganizationName(u"BMC"_s);
        QCoreApplication::setApplicationName(u"test-prefs"_s);
    }
    void init() { QSettings().clear(); }

    void keysAreUniqueAndFitThemselves()
    {
        QSet<QString> seen;
        for (const auto *table : {&Prefs::rules(), &Prefs::shellRules()})
            for (const Prefs::Rule &r : *table) {
                const QString k = QString::fromLatin1(r.key);
                QVERIFY2(!seen.contains(k), r.key);
                seen << k;
                if (r.normal.toString().isEmpty() && r.normal.typeId() == QMetaType::QString)
                    continue;
                QVariant v = r.normal;
                QVERIFY2(Prefs::fits(r, v), r.key);
            }
    }

    void savesAndComesBack()
    {
        { Prefs p; p.put(u"round"_s, 40); p.put(u"barShape"_s, u"full"_s); p.put(u"dockTips"_s, false); p.put(u"layouts"_s, QStringList{u"fr"_s, u"us"_s}); }
        Prefs p;
        QCOMPARE(p.value(u"round"_s).toInt(), 40);
        QCOMPARE(p.value(u"barShape"_s).toString(), u"full"_s);
        QCOMPARE(p.value(u"dockTips"_s).toBool(), false);
        QCOMPARE(p.value(u"layouts"_s).toStringList(), (QStringList{u"fr"_s, u"us"_s}));
    }

    void refusesWhatDoesNotFit()
    {
        Prefs p;
        p.put(u"round"_s, 5000);
        p.put(u"barShape"_s, u"wobbly"_s);
        p.put(u"dockTips"_s, 7);
        QCOMPARE(p.value(u"round"_s).toInt(), 100);
        QCOMPARE(p.value(u"barShape"_s).toString(), u"joined"_s);
        QCOMPARE(p.value(u"dockTips"_s).toBool(), true);
        QSettings().setValue(u"pref/round"_s, u"nonsense"_s);
        QCOMPARE(Prefs().value(u"round"_s).toInt(), 100);
    }

    void theLockScreenChangesNothing()
    {
        Prefs p(true);
        p.put(u"round"_s, 40);
        QVERIFY(!QSettings().contains(u"pref/round"_s));
    }

    void resetsOnePageOnly()
    {
        Prefs p;
        QSignalSpy shell(&p, &Prefs::shellReset);
        p.put(u"round"_s, 40);
        p.put(u"glassDark"_s, 60);
        QSettings().setValue(u"look"_s, u"light"_s);
        p.reset({u"round"_s, u"look"_s});
        QCOMPARE(p.value(u"round"_s).toInt(), 100);
        QCOMPARE(p.value(u"glassDark"_s).toInt(), 60);
        QCOMPARE(QSettings().value(u"look"_s, u"dark"_s).toString(), u"dark"_s);
        QCOMPARE(shell.count(), 1);
    }

    void aSetupFileTravels()
    {
        QTemporaryDir d;
        const QString file = d.filePath(u"setup.json"_s);
        {
            Prefs p;
            p.put(u"round"_s, 40);
            p.put(u"ownWall"_s, u"/home/founder/Pictures/me.jpg"_s);
            p.put(u"folderPics"_s, QVariantMap{{u"/home/founder/Secret"_s, u"red"_s}});
            p.put(u"rate"_s, 96000);
            QSettings().setValue(u"wall"_s, u"own"_s);
            QCOMPARE(p.exportTo(file), QString());
        }
        QFile f(file);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray text = f.readAll();
        QVERIFY(!text.contains("/home/founder"));     // no names of files or folders
        QVERIFY(!text.contains("96000"));             // about this laptop's sound card
        QSettings().clear();
        Prefs p;
        QCOMPARE(p.importFrom(file), QString());
        QCOMPARE(p.value(u"round"_s).toInt(), 40);
        QCOMPARE(QSettings().value(u"wall"_s).toString(), u"dark"_s);
    }

    void aSetupFileCannotDoHarm()
    {
        QTemporaryDir d;
        const auto put = [&](const QByteArray &t) { QFile f(d.filePath(u"x.json"_s)); Q_UNUSED(f.open(QIODevice::WriteOnly)); f.write(t); return f.fileName(); };
        Prefs p;
        QCOMPARE(p.importFrom(put(R"({"bmcOS":"setup","choices":{"startApps":["terminal"],"ownWall":"/etc/passwd","appPics":{"hub":"/etc/passwd"},"dev":true,"undo":["x"],"round":-9,"nope":1,"docked":["files"],"iconStyle":"line"}})")), QString());
        QVERIFY(p.value(u"startApps"_s).toStringList().isEmpty());
        QCOMPARE(p.value(u"ownWall"_s).toString(), QString());
        QVERIFY(p.value(u"appPics"_s).toMap().isEmpty());
        QCOMPARE(p.value(u"dev"_s).toBool(), false);
        QVERIFY(p.value(u"undo"_s).toStringList().isEmpty());
        QCOMPARE(p.value(u"round"_s).toInt(), 100);
        QCOMPARE(p.value(u"iconStyle"_s).toString(), u"line"_s);
        QVERIFY(!p.importFrom(put("{}")).isEmpty());
        QVERIFY(!p.importFrom(put("not json")).isEmpty());
        QVERIFY(!p.importFrom(d.filePath(u"none"_s)).isEmpty());
    }

    void ownLooks()
    {
        Prefs p;
        p.put(u"round"_s, 20);
        p.saveLook(u"  Night / shift  "_s);
        QCOMPARE(p.looks().size(), 1);
        QCOMPARE(p.looks()[0].toMap()[u"name"_s].toString(), u"Night / shift"_s);
        p.put(u"round"_s, 100);
        p.useLook(u"Night / shift"_s);
        QCOMPARE(p.value(u"round"_s).toInt(), 20);
        p.dropLook(u"Night / shift"_s);
        QVERIFY(p.looks().isEmpty());
    }

    void searchFindsRows()
    {
        const auto rows = Prefs::readPage(uR"(OptSwitch { title: "Natural scrolling"; info: "Like a phone."; find: "reverse"; key: "x" }
            OptPick { title: "Caps Lock key"; options: [] } Line { title: "Two"; info: "here" })"_s, u"touch"_s, u"Mouse"_s, u"mouse"_s);
        QCOMPARE(rows.size(), 3);
        QCOMPARE(rows[0].toMap()[u"find"_s].toString(), u"reverse"_s);
        QCOMPARE(rows[1].toMap()[u"info"_s].toString(), QString());
        QCOMPARE(rows[2].toMap()[u"info"_s].toString(), u"here"_s);
    }

    void dates()
    {
        const QDateTime t(QDate(2026, 12, 30), QTime(18, 5));
        QCOMPARE(Prefs::day(t), u"Dec 30, 2026, 6:05 PM"_s);
        QSettings().setValue(u"pref/dateStyle"_s, u"eu"_s);
        QSettings().setValue(u"clock24"_s, true);
        QCOMPARE(Prefs::day(t), u"30/12/2026, 18:05"_s);
    }
};
QTEST_MAIN(TestPrefs)
#include "test_prefs.moc"
