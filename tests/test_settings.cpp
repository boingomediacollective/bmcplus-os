// The parts behind Settings that read what the system says or decide what may be written to it.
#include "../shell/src/appcare.h"
#include "../shell/src/blue.h"
#include "../shell/src/links.h"
#include "../shell/src/machine.h"
#include "../shell/src/mixer.h"
#include "../shell/src/posts.h"
#include "../shell/src/prefs.h"
#include "../shell/src/printers.h"
#include "../shell/src/screens.h"
#include "../shell/src/store.h"
#include "../shell/src/tuner.h"
#include <QImage>
#include <QSettings>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestSettings : public QObject {
    Q_OBJECT
    static void put(const QString &path, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text);
    }
private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        QCoreApplication::setOrganizationName(u"BMC"_s);
        QCoreApplication::setApplicationName(u"test-settings"_s);
        QSettings().clear();
    }

    void screens()
    {
        const auto l = Screens::read(R"({"outputs":[
            {"id":1,"name":"eDP-1","connected":true,"enabled":true,"priority":1,"scale":1.25,"rotation":1,"type":7,"currentModeId":"1","preferredModes":["1"],"pos":{"x":0,"y":0},
             "modes":[{"id":"1","refreshRate":60,"size":{"width":1920,"height":1080}},{"id":"2","refreshRate":48,"size":{"width":1920,"height":1080}},{"id":"3","refreshRate":60,"size":{"width":1280,"height":720}}]},
            {"id":2,"name":"HDMI-A-1","connected":true,"enabled":true,"priority":2,"scale":1,"rotation":2,"currentModeId":"1","pos":{"x":1536,"y":0},"modes":[{"id":"1","refreshRate":75,"size":{"width":2560,"height":1440}}]},
            {"id":3,"name":"DP-1","connected":false}]})");
        QCOMPARE(l.size(), 2);
        const auto a = l[0].toMap(), b = l[1].toMap();
        QVERIFY(a[u"main"_s].toBool() && a[u"built"_s].toBool());
        QCOMPARE(a[u"w"_s].toInt(), 1536);
        QCOMPARE(a[u"width"_s].toInt(), 1920);
        QCOMPARE(a[u"sizes"_s].toList().size(), 2);
        QCOMPARE(a[u"sizes"_s].toList()[0].toMap()[u"rates"_s].toList().size(), 2);
        QCOMPARE(b[u"w"_s].toInt(), 1440);       // on its side
        QCOMPARE(Screens::placing(l, u"HDMI-A-1"_s, u"left"_s), u"-1440,0"_s);
        QCOMPARE(Screens::placing(l, u"HDMI-A-1"_s, u"right"_s), u"1536,0"_s);
        QVERIFY(Screens::placing(l, u"nope"_s, u"left"_s).isEmpty());
        QVERIFY(Screens::read("").isEmpty());
        for (const auto &s : Screens::scales(1366, 768))
            QVERIFY(1366 / s.toDouble() >= 800);
    }

    void colorProfiles()
    {
        QTemporaryDir d;
        QByteArray icc(200, 0);
        icc.replace(12, 4, "mntr");
        icc.replace(36, 4, "acsp");
        put(d.filePath(u"My screen (best).icc"_s), icc);
        const QString kept = Screens::keepProfile(d.filePath(u"My screen (best).icc"_s), d.filePath(u"icc"_s));
        QVERIFY(QFile::exists(kept) && !QFileInfo(kept).fileName().contains(u' '));
        put(d.filePath(u"no.icc"_s), QByteArray(500, 'x'));
        QVERIFY(Screens::keepProfile(d.filePath(u"no.icc"_s), d.filePath(u"icc"_s)).isEmpty());
    }

    void mixer()
    {
        const auto m = Mixer::read(R"([
            {"type":"PipeWire:Interface:Metadata","props":{"metadata.name":"default"},"metadata":[{"key":"default.audio.sink","value":{"name":"spk"}}]},
            {"type":"PipeWire:Interface:Metadata","props":{"metadata.name":"settings"},"metadata":[{"key":"clock.rate","value":48000},{"key":"clock.force-rate","value":96000}]},
            {"id":5,"type":"PipeWire:Interface:Node","info":{"props":{"media.class":"Audio/Sink","node.name":"spk","node.description":"Speakers"},"params":{"Props":[{"channelVolumes":[0.125,0.125],"mute":false}]}}},
            {"id":6,"type":"PipeWire:Interface:Node","info":{"props":{"media.class":"Audio/Sink","node.name":"bluez_output.1","node.description":"Buds"},"params":{"Props":[{"channelVolumes":[1,0.125],"mute":true}]}}},
            {"id":7,"type":"PipeWire:Interface:Node","info":{"props":{"media.class":"Stream/Output/Audio","application.name":"Brave"},"params":{"Props":[{"channelVolumes":[1]}]}}},
            {"id":8,"type":"PipeWire:Interface:Node","info":{"props":{"media.class":"Video/Source","node.name":"cam"}}}])");
        QCOMPARE(m.outputs.size(), 2);
        QCOMPARE(m.outputs[0].toMap()[u"volume"_s].toDouble(), .5);     // the way ears hear it
        QVERIFY(m.outputs[0].toMap()[u"now"_s].toBool());
        QVERIFY(!m.outputs[1].toMap()[u"now"_s].toBool());
        QCOMPARE(m.outputs[1].toMap()[u"kind"_s].toString(), u"bluetooth"_s);
        QCOMPARE(m.outputs[1].toMap()[u"balance"_s].toDouble(), -.5);
        QCOMPARE(m.apps.size(), 1);
        QCOMPARE(m.rate, 96000);
        QVERIFY(m.inputs.isEmpty());
    }

    void links()
    {
        const auto d = Links::readDetails(u"connection.id:Studio\nconnection.uuid:abc\nconnection.type:802-11-wireless\nconnection.autoconnect:yes\nGENERAL.STATE:activated\nIP4.ADDRESS[1]:192.168.1.4/24\nIP4.DNS[1]:1.1.1.1\nIP4.DNS[2]:8.8.8.8\nIP6.ADDRESS[1]:fe80\\:\\:1/64\nipv4.method:auto\nipv4.addresses:--\n"_s);
        QCOMPARE(d[u"dns"_s].toString(), u"1.1.1.1, 8.8.8.8"_s);
        QCOMPARE(d[u"address6"_s].toString(), u"fe80::1/64"_s);
        QVERIFY(d[u"now"_s].toBool() && d[u"wifi"_s].toBool());
        bool ok = false;
        QCOMPARE(Links::addresses(u"1.1.1.1, 2606:4700::1"_s, &ok).size(), 2);
        QVERIFY(ok);
        for (const char *bad : {"1.1.1.300", "dns.example", "1.1.1.1;reboot", "-x"}) {
            Links::addresses(QString::fromLatin1(bad), &ok);
            QVERIFY2(!ok, bad);
        }
        QVERIFY(Links::isAddressAndSize(u"192.168.1.20/24"_s));
        QVERIFY(!Links::isAddressAndSize(u"192.168.1.20"_s));
        QVERIFY(!Links::isAddressAndSize(u"192.168.1.20/40"_s));
    }

    void printers()
    {
        const auto l = Printers::readList(u"printer Studio_Canon is idle.  enabled since today\nprinter Old disabled since today -\n\tPaused\nsystem default destination: Studio_Canon\n"_s, u"Studio_Canon-12 founder 1024 today\nStudio_Canon-13 founder 1024 today\n"_s);
        QCOMPARE(l.size(), 2);
        QCOMPARE(l[0].toMap()[u"name"_s].toString(), u"Studio Canon"_s);
        QCOMPARE(l[0].toMap()[u"jobs"_s].toInt(), 2);
        QVERIFY(l[0].toMap()[u"now"_s].toBool());
        QCOMPARE(l[1].toMap()[u"state"_s].toString(), u"Paused"_s);
        const auto near = Printers::readNearby(u"Device: uri = ipps://Canon%20TS._ipps._tcp.local/\n        class = network\n        info = Canon TS\nDevice: uri = file:///etc/passwd\n        info = Bad\nDevice: uri = ipp://x\n        info = Canon TS\n"_s);
        QCOMPARE(near.size(), 1);
        QCOMPARE(Printers::idFrom(u" Café / Printer! "_s), u"Caf_Printer"_s);
        for (const char *bad : {"file:///dev/sda", "-o x", "ipp://a b", "http://x", ""})
            QVERIFY2(!Printers::isUri(QString::fromLatin1(bad)), bad);
    }

    void rights()
    {
        QVariantMap on;
        for (const auto &r : AppCare::readRights(u"[Context]\nshared=network;ipc;\nsockets=wayland;pulseaudio;\nfilesystems=xdg-download:ro;\n"_s))
            on[r.toMap()[u"id"_s].toString()] = r.toMap()[u"on"_s];
        QVERIFY(on.size() >= 4);
        int lit = 0;
        for (const auto &v : std::as_const(on))
            lit += v.toBool();
        QVERIFY(lit >= 2 && lit < on.size());
    }

    void machineTakesOnlyExactWords()
    {
        QVERIFY(Machine::fits(u"swap"_s, u"60"_s));
        for (const auto &[k, v] : std::initializer_list<std::pair<const char *, const char *>>{{"swap", "201"}, {"swap", "6 0"}, {"floor", "1"}, {"charge", "20"}, {"disk", "cfq"}, {"pages", "x"}, {"zone", "../etc/passwd"}, {"zone", "Mars/Base"}, {"host", "a b"}, {"host", "-a"}, {"host", "A"}, {"ssh", "yes"}, {"rm", "1"}})
            QVERIFY2(!Machine::fits(QString::fromLatin1(k), QString::fromLatin1(v)), v);
        QCOMPARE(Machine::read(u"swap=60\nswap=900\nx=1\nhost=edit-1\n"_s).size(), 2);
        QVERIFY(!Machine::helpers().contains(u"bmcplus-lock.service"_s) && !Machine::helpers().contains(u"ssh.service"_s));
    }

    void machineUndo()
    {
        QTemporaryDir d;
        Prefs p;
        Machine m(&p, d.filePath(u"tuning"_s));
        QCOMPARE(m.choose(u"swap"_s, u"60"_s, u"Memory"_s), QString());
        QCOMPARE(m.choose(u"swap"_s, u"90"_s, u"Memory"_s), QString());
        QVERIFY(!m.choose(u"swap"_s, u"900"_s, u"Memory"_s).isEmpty());
        QCOMPARE(m.undos().size(), 2);
        m.undo(0);
        QFile f(d.filePath(u"tuning"_s));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), "swap=60\n");
        m.undo(0);
        QFile g(d.filePath(u"tuning"_s));
        QVERIFY(g.open(QIODevice::ReadOnly));
        QCOMPARE(g.readAll(), "");
        QVERIFY(m.undos().isEmpty());
    }

    void sshKeys()
    {
        const QString good = u"ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ0bG9uZyBlbm91Z2ggdG8gbG9vayBsaWtlIGEga2V5 me@mac"_s;
        QVERIFY(Machine::isKey(good));
        QVERIFY(!Machine::isKey(u"command=\"rm -rf /\" "_s + good));
        QVERIFY(!Machine::isKey(good + u"\nssh-rsa x"_s));
        QVERIFY(!Machine::isKey(u"-----BEGIN OPENSSH PRIVATE KEY-----"_s));
    }

    void journal()
    {
        const auto l = Machine::readJournal("{\"MESSAGE\":\"hello\",\"PRIORITY\":\"3\",\"SYSLOG_IDENTIFIER\":\"kwin\",\"__REALTIME_TIMESTAMP\":\"1000000\"}\n{\"MESSAGE\":[104,105],\"_COMM\":\"x\"}\n\n");
        QCOMPARE(l.size(), 2);
        QCOMPARE(l[0].toMap()[u"level"_s].toInt(), 3);
        QCOMPARE(l[0].toMap()[u"at"_s].toDouble(), 1000.);
        QCOMPARE(l[1].toMap()[u"text"_s].toString(), u"hi"_s);
    }

    void shortcuts()
    {
        QCOMPARE(Tuner::keysFrom(Qt::Key_T, Qt::ControlModifier | Qt::AltModifier), u"Ctrl+Alt+T"_s);
        QCOMPARE(Tuner::keysFrom(Qt::Key_A, Qt::NoModifier), QString());
        QCOMPARE(Tuner::keysFrom(Qt::Key_A, Qt::ShiftModifier), QString());
        QCOMPARE(Tuner::keysFrom(Qt::Key_Meta, Qt::MetaModifier), QString());
        QCOMPARE(Tuner::keysFrom(Qt::Key_F5, Qt::NoModifier), u"F5"_s);
        QVERIFY(Tuner::between(21, 7, 23) && Tuner::between(21, 7, 3) && !Tuner::between(21, 7, 12));
        QVERIFY(Tuner::between(9, 17, 9) && !Tuner::between(9, 17, 17));
        QCOMPARE(Tuner::warmth(0), 6500);
        QCOMPARE(Tuner::warmth(100), 2000);
        QCOMPARE(Tuner::readLayouts(u"! layout\n  us              English (US)\n  custom x\n! variant\n  dvorak          us: English (Dvorak)\n"_s).size(), 2);
    }

    void bluetooth()
    {
        QCOMPARE(Blue::kindOf(u"audio-headset"_s, 0), u"sound"_s);
        QCOMPARE(Blue::kindOf(u"input-gaming"_s, 0), u"game"_s);
        QCOMPARE(Blue::kindOf({}, 0x5a020c), u"phone"_s);
    }

    void notesFromApps()
    {
        QCOMPARE(Posts::plain(u"<b>Hi</b> &lt;you&gt; &amp;amp; <a href='x'>there</a>"_s), u"Hi <you> &amp; there"_s);
        QVERIFY(Posts::plain(QString(5000, u'x')).size() <= 2000);
    }

    void trashSweepsOnlyOldThings()
    {
        QTemporaryDir d;
        const QString t = d.path();
        const auto add = [&](const QString &n, const char *when) { put(t + u"/files/"_s + n, "x"); put(t + u"/info/"_s + n + u".trashinfo"_s, QByteArray("[Trash Info]\nPath=/x\nDeletionDate=") + when + "\n"); };
        add(u"old.txt"_s, "2026-10-01T10:00:00");
        add(u"new.txt"_s, "2026-12-29T10:00:00");
        add(u"odd.txt"_s, "whenever");
        put(t + u"/info/.trashinfo"_s, "DeletionDate=2020-01-01T00:00:00\n");
        const QDateTime now(QDate(2026, 12, 30), QTime(12, 0));
        QCOMPARE(Store::sweep(t, 0, now), 0);
        QCOMPARE(Store::sweep(t, 30, now), 1);
        QVERIFY(!QFile::exists(t + u"/files/old.txt"_s));
        QVERIFY(QFile::exists(t + u"/files/new.txt"_s) && QFile::exists(t + u"/files/odd.txt"_s));
    }

    void ownBackgrounds()
    {
        QTemporaryDir d;
        QImage big(4000, 3000, QImage::Format_RGB32);
        big.fill(Qt::darkCyan);
        const QString from = d.filePath(u"My photo.png"_s), folder = d.filePath(u"walls"_s);
        QVERIFY(big.save(from));
        QString why;
        const QString kept = Store::keepPicture(from, folder, 1920, &why);
        QVERIFY2(!kept.isEmpty(), qPrintable(why));
        QVERIFY(kept.startsWith(folder));
        const QImage small(kept);
        QVERIFY(small.width() >= 1920 && small.width() < 4000);
        QVERIFY(QFile::exists(from));                                  // the original stays as it is
        QCOMPARE(Store::keepPicture(from, folder, 1920, &why), kept);  // the same picture twice is one file
        put(d.filePath(u"fake.jpg"_s), "not a picture");
        QVERIFY(Store::keepPicture(d.filePath(u"fake.jpg"_s), folder, 1920, &why).isEmpty());
        QVERIFY(!why.isEmpty());
    }
};
QTEST_MAIN(TestSettings)
#include "test_settings.moc"
