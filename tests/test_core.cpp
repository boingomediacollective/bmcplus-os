#include <QSettings>
#include <QJSEngine>
#include "desk.h"
#include "account.h"
#include "audio.h"
#include "browser.h"
#include "files.h"
#include "glyphs.h"
#include "network.h"
#include "readings.h"
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestCore : public QObject {
    Q_OBJECT
    static void put(const QString &path, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text);
    }
private Q_SLOTS:
    void choicesComeBackAsTheyWere()
    {
        qputenv("BMC_PREVIEW", "1");
        Desk d;
        const QVariantList few{u"hub"_s, u"files"_s};
        QCOMPARE(d.load(u"t/none"_s, few).toStringList(), QStringList({u"hub"_s, u"files"_s}));
        d.save(u"t/one"_s, QVariantList{u"cal"_s});
        QCOMPARE(d.load(u"t/one"_s, few).toStringList(), QStringList{u"cal"_s});
        d.save(u"t/no"_s, QVariantList{});
        QCOMPARE(d.load(u"t/no"_s, few).toStringList(), QStringList());
        QJSEngine js;
        d.save(u"t/js"_s, QVariant::fromValue(js.evaluate(u"['a','b']"_s)));
        QCOMPARE(d.load(u"t/js"_s, QVariant::fromValue(js.evaluate(u"['x']"_s))).toStringList(), QStringList({u"a"_s, u"b"_s}));
        QSettings().setValue(u"t/yes"_s, u"false"_s);
        QCOMPARE(d.load(u"t/yes"_s, true), QVariant(false));
        QSettings().remove(u"t"_s);
    }
    void textFiles()
    {
        QTemporaryDir t;
        Files f(nullptr, t.filePath(u"d"_s), t.filePath(u"t"_s));
        const QString p = f.freshPath(t.path(), u"Note.txt"_s);
        QCOMPARE(f.saveText(p, u"Café\n"_s), QString());
        QCOMPARE(f.readText(p).value(u"text"_s).toString(), u"Café\n"_s);
        QCOMPARE(QFileInfo(f.freshPath(t.path(), u"Note.txt"_s)).fileName(), u"Note 2.txt"_s);
        QFile raw(t.filePath(u"pic.txt"_s));
        QVERIFY(raw.open(QIODevice::WriteOnly) && raw.write("\x89PNG\0\1", 6) == 6);
        raw.close();
        QVERIFY(f.readText(raw.fileName()).contains(u"problem"_s));   // never opened, so never damaged
        QVERIFY(!f.saveText(u"/nowhere/x.txt"_s, u"a"_s).isEmpty());
        QCOMPARE(f.beside(p).size(), 2);
    }
    void usernameRules_data()
    {
        QTest::addColumn<QString>("name");
        QTest::addColumn<bool>("ok");
        QTest::newRow("plain") << u"Malakai"_s << true;
        QTest::newRow("spaces around") << u" malakai "_s << true;
        QTest::newRow("short") << u"ab"_s << false;
        QTest::newRow("long") << QString(21, u'a') << false;
        QTest::newRow("space") << u"mala kai"_s << false;
        QTest::newRow("path") << u"../etc"_s << false;
        QTest::newRow("html") << u"<b>hi</b>"_s << false;
        QTest::newRow("emoji") << u"mal😀kai"_s << false;
        QTest::newRow("taken") << u"ROOT"_s << false;
    }
    void usernameRules()
    {
        QFETCH(QString, name);
        QFETCH(bool, ok);
        QCOMPARE(Account().usernameProblem(name).isEmpty(), ok);
    }
    void readsTheGateway()
    {
        QTemporaryDir d;
        const QString r = d.path();
        put(r + u"/proc/meminfo"_s, "MemTotal:        3869480 kB\nMemFree: 1 kB\nMemAvailable:    1869480 kB\n");
        put(r + u"/proc/cpuinfo"_s, "model name\t: Intel(R) Pentium(R) Silver N5030 CPU @ 1.10GHz\n");
        put(r + u"/sys/class/dmi/id/sys_vendor"_s, "GATEWAY\n");
        put(r + u"/sys/class/dmi/id/product_name"_s, "GWTN156-11BL\n");
        put(r + u"/sys/class/drm/card0/device/vendor"_s, "0x8086\n");
        put(r + u"/sys/class/drm/card0/device/device"_s, "0x3184\n");
        put(r + u"/usr/share/misc/pci.ids"_s, "1002  AMD\n\t3184  Wrong\n8086  Intel Corporation\n\t3180  Other\n\t3184  GeminiLake [UHD Graphics 605]\n\t\t1 2 Sub\n");
        put(r + u"/sys/class/power_supply/BAT0/type"_s, "Battery\n");
        put(r + u"/sys/class/power_supply/BAT0/capacity"_s, "86\n");
        put(r + u"/sys/class/power_supply/BAT0/status"_s, "Discharging\n");
        put(r + u"/sys/block/mmcblk0/size"_s, "244277248\n");
        put(r + u"/sys/block/mmcblk0/removable"_s, "0\n");
        put(r + u"/sys/block/sda/size"_s, "60000000\n");
        put(r + u"/sys/block/sda/removable"_s, "1\n");
        Readings g(r);
        QCOMPARE(g.laptop(), u"GATEWAY GWTN156-11BL"_s);
        QCOMPARE(g.processorName(), u"Intel Pentium Silver N5030"_s);
        QCOMPARE(g.graphicsName(), u"Intel UHD Graphics 605"_s);
        QVERIFY(qAbs(g.memoryUsedGb() - 1.907) < .01);
        QCOMPARE(g.battery()->percent, 86);
        QVERIFY(!g.battery()->charging);
        QCOMPARE(qRound(g.storageGb()), 125);
        QVERIFY(Readings::wantsLightLook(g.memoryTotalGb(), g.processorName(), g.graphicsName()));
        QVERIFY(!Readings::wantsLightLook(31, u"Intel Core i7-13700H"_s, u"Nvidia GeForce RTX 4060"_s));
    }
    void survivesAnEmptyMachine()
    {
        QTemporaryDir d;
        Readings g(d.path());
        QCOMPARE(g.processor(), 0.);
        QVERIFY(!g.battery());
        QVERIFY(!g.graphics(0));
        QCOMPARE(g.laptop(), u"This computer"_s);
        QCOMPARE(g.storageGb(), 0.);
    }
    void processorShareIsSinceLastTime()
    {
        QTemporaryDir d;
        Readings g(d.path());
        put(d.path() + u"/proc/stat"_s, "cpu  100 0 100 800 0 0 0 0 0 0\n");
        QCOMPARE(g.processor(), 0.);
        put(d.path() + u"/proc/stat"_s, "cpu  150 0 125 825 0 0 0 0 0 0\n");
        QCOMPARE(g.processor(), .75);
    }
    void wifiNames()
    {
        const auto n = Network::parseNetworks(u" :Home\\: Net:40:WPA2\n*:Home\\: Net:70:WPA2\n :Cafe:90:\n ::10:WPA2\n :Home\\: Net:99:WPA2\nbroken\n"_s);
        QCOMPARE(n.size(), 2);
        QCOMPARE(n[0].toMap()[u"name"_s].toString(), u"Home: Net"_s);
        QVERIFY(n[0].toMap()[u"joined"_s].toBool());
        QVERIFY(!n[1].toMap()[u"locked"_s].toBool());
        QVERIFY(Network::parseNetworks({}).isEmpty());
    }
    void volume()
    {
        QCOMPARE(Audio::parse(u"Volume: 0.40 [MUTED]"_s)[u"muted"_s].toBool(), true);
        QCOMPARE(Audio::parse(u"Volume: 1.40"_s)[u"volume"_s].toDouble(), 1.);
        QVERIFY(Audio::parse(u"Translate ID error"_s).isEmpty());
    }
    void desktopAndTrash()
    {
        QTemporaryDir d;
        Files f(nullptr, d.path() + u"/Desktop"_s, d.path() + u"/Trash"_s);
        QCOMPARE(f.newFolder(), u"New folder"_s);
        QCOMPARE(f.newFolder(), u"New folder 2"_s);
        QVERIFY(!f.rename(u"New folder"_s, u"../out"_s).isEmpty());
        QVERIFY(!f.rename(u"New folder"_s, u"New folder 2"_s).isEmpty());
        QVERIFY(!f.rename(u"New folder"_s, u"   "_s).isEmpty());
        QCOMPARE(f.rename(u"New folder"_s, u"Client: 50% cut"_s), QString());
        QVERIFY(!f.moveToTrash(u"../Trash"_s));
        QVERIFY(f.moveToTrash(u"Client: 50% cut"_s));
        QCOMPARE(f.trashed().size(), 1);
        QVERIFY(f.putBack(u"Client: 50% cut"_s));
        QVERIFY(QDir(d.path() + u"/Desktop/Client: 50% cut"_s).exists());
        QVERIFY(f.moveToTrash(u"New folder 2"_s));
        f.emptyTrash();
        QCOMPARE(f.trashed().size(), 0);
        QCOMPARE(f.items().size(), 1);
    }
    void filesWindow()
    {
        QTemporaryDir t;
        const QString home = t.path();
        put(home + u"/Videos/cut/a.mov"_s, "aa");
        put(home + u"/Videos/cut/deep/b.mov"_s, "bbb");
        put(home + u"/note.txt"_s, "hello");
        QFile::link(u"/etc/passwd"_s, home + u"/Videos/cut/link"_s);
        Browser b(nullptr, home);
        QCOMPARE(b.items().size(), 2);
        QVERIFY(!b.canUp());
        b.go(home + u"/Videos"_s);
        QCOMPARE(b.crumbs().size(), 2);
        b.go(home + u"/nope"_s);
        QCOMPARE(b.path(), home + u"/Videos"_s);
        QVERIFY(!b.problem().isEmpty());

        // A folder can't be pasted into itself.
        b.hold({home + u"/Videos"_s}, false);
        b.paste();
        QVERIFY(!b.busy());
        QVERIFY(b.problem().contains(u"itself"));

        // Copying keeps both, copies links as links, and picks a free name.
        b.hold({home + u"/Videos/cut"_s}, false);
        b.paste();
        QTRY_VERIFY(!b.busy());
        QVERIFY(QFile::exists(home + u"/Videos/cut 2/deep/b.mov"_s));
        QVERIFY(QFileInfo(home + u"/Videos/cut 2/link"_s).isSymLink());
        QVERIFY(QFile::exists(home + u"/Videos/cut/a.mov"_s));

        // Moving takes it away from where it was.
        b.back();
        b.hold({home + u"/Videos/cut/a.mov"_s}, true);
        b.paste();
        QTRY_VERIFY(!b.busy());
        QVERIFY(QFile::exists(home + u"/a.mov"_s) && !QFile::exists(home + u"/Videos/cut/a.mov"_s));

        // Dragging: ours move, with Ctrl they copy, and another program's are only ever copied.
        const auto url = [&](const char *p) { return QUrl::fromLocalFile(home + QLatin1StringView(p)); };
        const QString spot = home + u"/Spot #1"_s;
        QDir().mkpath(spot);
        put(home + u"/one 100%.txt"_s, "1");
        put(home + u"/two.txt"_s, "2");
        QVERIFY(b.bring({url("/one 100%.txt")}, spot, false, true));
        QTRY_VERIFY(!b.busy());
        QVERIFY(QFile::exists(spot + u"/one 100%.txt"_s) && !QFile::exists(home + u"/one 100%.txt"_s));
        QVERIFY(!b.bring({QUrl::fromLocalFile(spot + u"/one 100%.txt"_s)}, spot, false, true));   // already there
        for (const bool ours : {true, false}) {
            QVERIFY(b.bring({url("/two.txt")}, spot, ours, ours));
            QTRY_VERIFY(!b.busy());
        }
        QVERIFY(QFile::exists(home + u"/two.txt"_s) && QFile::exists(spot + u"/two.txt"_s) && QFile::exists(spot + u"/two 2.txt"_s));
        QVERIFY(!b.bring({QUrl::fromLocalFile(spot)}, spot, false, true));
        QDir().mkpath(spot + u"/in"_s);
        QVERIFY(!b.bring({QUrl::fromLocalFile(spot)}, spot + u"/in"_s, false, true) && b.problem().contains(u"itself"));
        QVERIFY(!b.bring({QUrl(u"https://example.com/a.png"_s)}, spot, false, false));
        QVERIFY(!b.bring({url("/Videos")}, spot, false, true) && b.problem().contains(u"main folders"));
        QDir(spot).removeRecursively();
        QFile::remove(home + u"/two.txt"_s);

        b.search(u"B.MOV"_s);
        QTRY_COMPARE(b.items().size(), 2);
        QVERIFY(!b.rename(home + u"/note.txt"_s, u"../x"_s).isEmpty());
        QVERIFY(b.rename(home + u"/note.txt"_s, u"plan.txt"_s).isEmpty());

        // Deleting a link never deletes what it points at.
        b.remove({home + u"/Videos/cut 2"_s});
        QTRY_VERIFY(!b.busy());
        QVERIFY(QFile::exists(u"/etc/passwd"_s) && !QFile::exists(home + u"/Videos/cut 2"_s));

        // The trash gives things back to the folder they came from.
        Files f(nullptr, home + u"/Desktop"_s, home + u"/.trash"_s);
        QCOMPARE(f.kindAt(home + u"/Videos"_s), u"folder"_s);
        QCOMPARE(f.kindAt(home + u"/gone.txt"_s), QString());
        QCOMPARE(f.locals({QUrl::fromLocalFile(home + u"/plan.txt"_s), QUrl(u"https://example.com/plan.txt"_s)}), QStringList{home + u"/plan.txt"_s});
        QVERIFY(f.moveToTrash(home + u"/Videos/cut/deep"_s));
        QVERIFY(!QFile::exists(home + u"/Videos/cut/deep"_s));
        QVERIFY(f.putBack(u"deep"_s));
        QVERIFY(QFile::exists(home + u"/Videos/cut/deep/b.mov"_s));
    }
    void shortcutsStandForApps()
    {
        QTemporaryDir t;
        const QString desk = t.filePath(u"Desktop"_s);
        Files f(nullptr, desk, t.filePath(u"Trash"_s));
        QVERIFY(f.putApp(u"org.x.App"_s, u"AC/DC .NET"_s));
        QVERIFY(!f.putApp(u"org.x.App"_s, u"Again"_s));      // one is enough
        QVERIFY(f.putApp(u"org.y.App"_s, u"AC/DC .NET"_s));  // two apps may share a name
        QVERIFY(f.putApp(u"hidden"_s, u"..."_s));
        QCOMPARE(f.items().size(), 3);
        const QString first = desk + u"/AC DC .NET.shortcut"_s;
        QCOMPARE(f.appAt(first), u"org.x.App"_s);
        QCOMPARE(f.kindAt(first), u"app"_s);
        QCOMPARE(f.appAt(desk + u"/AC DC .NET 2.shortcut"_s), u"org.y.App"_s);

        // A new name keeps it a shortcut, and a folder on the desktop still counts as the desktop.
        Browser b(nullptr, t.path());
        QVERIFY(b.rename(first, u"Loud"_s).isEmpty());
        QCOMPARE(f.appAt(desk + u"/Loud.shortcut"_s), u"org.x.App"_s);
        QVERIFY(QDir(desk).mkdir(u"Work"_s));
        QVERIFY(QFile::rename(desk + u"/Loud.shortcut"_s, desk + u"/Work/Loud.shortcut"_s));
        QVERIFY(f.shortcuts().contains(u"org.x.App"_s));
        f.takeApp(u"org.x.App"_s);
        QVERIFY(!QFile::exists(desk + u"/Work/Loud.shortcut"_s));
        QCOMPARE(f.shortcuts().size(), 2);

        // Anything else inside is not an app, and a line break can't smuggle a second one in.
        QFile odd(desk + u"/odd.shortcut"_s);
        QVERIFY(odd.open(QIODevice::WriteOnly));
        odd.write("[Desktop Entry]\nExec=rm -rf /\n");
        odd.close();
        QVERIFY(f.appAt(odd.fileName()).isEmpty());
        QVERIFY(!f.putApp(u"a\nb"_s, u"Two"_s));
        QVERIFY(f.appAt(desk + u"/missing.shortcut"_s).isEmpty());
    }
    void everyGlyphExists()
    {
        // Names used in the QML files, so a typo can't leave an empty square.
        const QDir q(QStringLiteral(SHELL_QML));
        const QRegularExpression re(u"(?:Glyph \\{[^}]*name|icon): \"([a-z-]+)\""_s);
        int seen = 0;
        for (const QString &file : q.entryList({u"*.qml"_s})) {
            QFile f(q.filePath(file));
            QVERIFY(f.open(QIODevice::ReadOnly));
            auto it = re.globalMatch(QString::fromUtf8(f.readAll()));
            while (it.hasNext()) {
                const QString n = it.next().captured(1);
                QVERIFY2(Glyphs::has(n), qPrintable(file + u": "_s + n));
                ++seen;
            }
        }
        QVERIFY(seen > 15);
    }
};
QTEST_MAIN(TestCore)
#include "test_core.moc"
