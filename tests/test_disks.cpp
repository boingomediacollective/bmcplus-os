// The Disks app against a pretend drive service: what it shows, what it does, and above all what it refuses.
// "test-disks --serve" runs only the pretend service, for looking at the app.
#include "disks.h"
#include <QDBusConnection>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QProcess>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;
using Faces = QMap<QString, QVariantMap>;
using Tree = QMap<QDBusObjectPath, Faces>;

namespace {
const QString kD = u"org.freedesktop.UDisks2"_s, kR = u"/org/freedesktop/UDisks2/"_s;

class Pretend : public QDBusVirtualObject {
public:
    Tree tree;
    QStringList calls;
    QString refuse;                                     // a method that fails
    std::function<void()> before;                       // something that happens just before the tree is read
    QString introspect(const QString &) const override { return {}; }
    void drive(const QString &id, const QString &model, const QString &bus, bool removable, const QString &serial)
    {
        tree[QDBusObjectPath(kR + u"drives/"_s + id)][kD + u".Drive"_s] = {{u"Vendor"_s, u""_s}, {u"Model"_s, model}, {u"Serial"_s, serial}, {u"ConnectionBus"_s, bus},
            {u"MediaRemovable"_s, removable}, {u"Removable"_s, removable || bus == "usb"_L1}};
    }
    void block(const QString &dev, const QString &drive, double gb, const QString &type, const QString &label, const QString &at, bool part, bool system = false)
    {
        Faces &f = tree[QDBusObjectPath(kR + u"block_devices/"_s + dev)];
        f[kD + u".Block"_s] = {{u"Device"_s, "/dev/"_ba + dev.toLatin1() + '\0'}, {u"Drive"_s, QVariant::fromValue(QDBusObjectPath(kR + u"drives/"_s + drive))},
            {u"Size"_s, qulonglong(gb * 1e9)}, {u"IdType"_s, type}, {u"IdLabel"_s, label}, {u"HintSystem"_s, system}, {u"HintIgnore"_s, false}, {u"ReadOnly"_s, false}};
        if (part)
            f[kD + u".Partition"_s] = {{u"Offset"_s, qulonglong(dev.right(1).toInt() * 1000000)}, {u"IsContainer"_s, false}};
        else if (type.isEmpty())
            f[kD + u".PartitionTable"_s] = {{u"Type"_s, u"dos"_s}};
        if (!type.isEmpty())
            f[kD + u".Filesystem"_s] = {{u"MountPoints"_s, QVariant::fromValue(at.isEmpty() ? QList<QByteArray>() : QList<QByteArray>{at.toUtf8() + '\0'})}};
    }
    void usual()
    {
        tree.clear();
        drive(u"own"_s, u"Gateway eMMC"_s, u"sdio"_s, false, u"E1"_s);
        block(u"mmcblk9"_s, u"own"_s, 125, {}, {}, {}, false, true);
        block(u"mmcblk9p1"_s, u"own"_s, 0.5, u"vfat"_s, u"EFI"_s, {}, true, true);
        block(u"mmcblk9p2"_s, u"own"_s, 124, u"crypto_LUKS"_s, {}, {}, true, true);
        drive(u"boot"_s, u"Kingston DataTraveler"_s, u"usb"_s, true, u"K1"_s);
        block(u"sdy"_s, u"boot"_s, 32, {}, {}, {}, false, true);        // our own rules mark it for the system
        block(u"sdy1"_s, u"boot"_s, 8, u"vfat"_s, u"BMCPLUS"_s, {}, true);
        block(u"sdy2"_s, u"boot"_s, 24, u"ext4"_s, u"saved"_s, {}, true);
        drive(u"stick"_s, u"SanDisk Ultra"_s, u"usb"_s, true, u"S1"_s);
        block(u"sdz"_s, u"stick"_s, 64, {}, {}, {}, false);
        block(u"sdz1"_s, u"stick"_s, 48, u"exfat"_s, u"SHOOTS"_s, u"/media/founder/SHOOTS"_s, true);
        block(u"sdz2"_s, u"stick"_s, 16, u"ntfs"_s, u"Old stuff"_s, {}, true);
        drive(u"card"_s, u"SD card"_s, u"sdio"_s, true, u"C1"_s);
        block(u"mmcblk8"_s, u"card"_s, 128, u"exfat"_s, u"CAMERA"_s, {}, false);
        drive(u"reader"_s, u"Card reader"_s, u"usb"_s, true, u"R1"_s);
        block(u"sdx"_s, u"reader"_s, 0, {}, {}, {}, false);
    }
    bool handleMessage(const QDBusMessage &m, const QDBusConnection &bus) override
    {
        const QString what = m.member();
        if (what == "GetManagedObjects"_L1) {
            if (before)
                std::exchange(before, nullptr)();
            return bus.send(m.createReply(QVariant::fromValue(tree)));
        }
        if (what == "GetAll"_L1 || what == "Introspect"_L1)
            return false;
        QString line = m.path().section(u'/', -1) + u' ' + what;
        for (const QVariant &v : m.arguments())
            if (v.typeId() == QMetaType::QString && !v.toString().isEmpty())
                line += u' ' + v.toString();
        calls << line;
        if (what == refuse)
            return bus.send(m.createErrorReply(kD + u".Error.NotAuthorized"_s, u"no"_s));
        if (what == "Unmount"_L1)
            tree[QDBusObjectPath(m.path())][kD + u".Filesystem"_s][u"MountPoints"_s] = QVariant::fromValue(QList<QByteArray>());
        if (what == "Repair"_L1)
            return bus.send(m.createReply(true));
        if (what == "CreatePartitionAndFormat"_L1)
            return bus.send(m.createReply(QVariant::fromValue(QDBusObjectPath(m.path() + u'1'))));
        return bus.send(m.createReply());
    }
};
}

class TestDisks : public QObject {
    Q_OBJECT
    Pretend p;
    static QVariantMap named(const Disks &d, const QString &name)
    {
        const auto all = d.property("list").toList();
        for (const QVariant &x : all)
            if (x.toMap()[u"name"_s] == name)
                return x.toMap();
        return {};
    }
    static bool ready(Disks &d) { return QTest::qWaitFor([&] { return !d.property("list").toList().isEmpty(); }); }

private Q_SLOTS:
    void initTestCase()
    {
        qDBusRegisterMetaType<Faces>();
        qDBusRegisterMetaType<Tree>();
        qDBusRegisterMetaType<QList<QByteArray>>();
        if (!qEnvironmentVariableIsSet("BMC_TEST_BUS"))
            QSKIP("no bus program here");
        auto bus = QDBusConnection::connectToBus(QDBusConnection::SystemBus, u"pretend"_s);
        QVERIFY(bus.registerVirtualObject(u"/org/freedesktop/UDisks2"_s, &p, QDBusConnection::SubPath));
        QVERIFY(bus.registerService(kD));
    }
    void init() { p.usual(); p.calls.clear(); p.refuse.clear(); p.before = nullptr; }

    void showsDrivesAndLocksItsOwn()
    {
        Disks d;
        QVERIFY(ready(d));
        QCOMPARE(d.property("list").toList().size(), 4);     // the empty card reader stays out
        QVERIFY(!named(d, u"This laptop’s drive"_s)[u"safe"_s].toBool());
        QVERIFY(!named(d, u"bmcOS USB"_s)[u"safe"_s].toBool());
        QCOMPARE(named(d, u"bmcOS USB"_s)[u"kind"_s].toString(), u"usb"_s);
        QVERIFY(named(d, u"SHOOTS"_s)[u"safe"_s].toBool());
        QVERIFY(named(d, u"CAMERA"_s)[u"safe"_s].toBool());
        QCOMPARE(d.property("list").toList().last().toMap()[u"kind"_s].toString(), u"own"_s);
    }
    void erasesAStick()
    {
        Disks d;
        QVERIFY(ready(d));
        QSignalSpy done(&d, &Disks::done);
        const auto s = named(d, u"SHOOTS"_s);
        d.erase(s[u"id"_s].toString(), s[u"stamp"_s].toString(), u"vfat"_s, u"Clips"_s);
        QVERIFY(done.wait());
        QCOMPARE(p.calls, QStringList({u"sdz1 Unmount"_s, u"sdz Format dos"_s, u"sdz CreatePartitionAndFormat 0x0c vfat"_s}));
        QVERIFY(d.property("busy").toString().isEmpty());
    }
    void neverErasesItsOwn()
    {
        for (const QString &name : {u"This laptop’s drive"_s, u"bmcOS USB"_s}) {
            Disks d;
            QVERIFY(ready(d));
            QSignalSpy no(&d, &Disks::failed);
            const auto s = named(d, name);
            d.erase(s[u"id"_s].toString(), s[u"stamp"_s].toString(), u"exfat"_s, {});
            QVERIFY(no.wait());
            for (const QVariant &part : s[u"parts"_s].toList()) {
                d.check(part.toMap()[u"id"_s].toString());
                QVERIFY(no.wait());
                d.rename(part.toMap()[u"id"_s].toString(), u"X"_s);
                QVERIFY(no.wait());
            }
        }
        QCOMPARE(p.calls, QStringList());
    }
    void anotherStickInItsPlaceIsLeftAlone()
    {
        Disks d;
        QVERIFY(ready(d));
        QSignalSpy no(&d, &Disks::failed);
        const auto s = named(d, u"SHOOTS"_s);
        p.before = [this] { p.drive(u"stick"_s, u"SanDisk Ultra"_s, u"usb"_s, true, u"S2"_s); };   // the same model, swapped
        d.erase(s[u"id"_s].toString(), s[u"stamp"_s].toString(), u"exfat"_s, {});
        QVERIFY(no.wait());
        QCOMPARE(p.calls, QStringList());
    }
    void aRefusalEndsIt()
    {
        Disks d;
        QVERIFY(ready(d));
        QSignalSpy no(&d, &Disks::failed);
        p.refuse = u"Format"_s;
        const auto s = named(d, u"CAMERA"_s);
        d.erase(s[u"id"_s].toString(), s[u"stamp"_s].toString(), u"exfat"_s, {});
        QVERIFY(no.wait());
        QCOMPARE(p.calls, QStringList{u"mmcblk8 Format dos"_s});
        QVERIFY(d.property("busy").toString().isEmpty());
    }
    void namesFit()
    {
        QVERIFY(Disks::nameProblem(u"exfat"_s, u"Shoot 4"_s).isEmpty());
        QVERIFY(Disks::nameProblem(u"exfat"_s, u"Été"_s).isEmpty());
        QVERIFY(!Disks::nameProblem(u"vfat"_s, u"Été"_s).isEmpty());
        QVERIFY(!Disks::nameProblem(u"exfat"_s, u"a/b"_s).isEmpty());
        QVERIFY(!Disks::nameProblem(u"ntfs"_s, u"much too long a name"_s).isEmpty());
    }
    void findsWhatTheSystemUses()
    {
        QTemporaryDir t;
        QDir d(t.path());
        const auto disk = [&](const QString &name, const QStringList &parts) {
            for (const QString &x : parts) {
                d.mkpath(u"devices/%1/%2/slaves"_s.arg(name, x));
                QFile f(d.filePath(u"devices/%1/%2/partition"_s.arg(name, x)));
                QVERIFY(f.open(QIODevice::WriteOnly));
                QFile::link(d.filePath(u"devices/%1/%2"_s.arg(name, x)), d.filePath(u"class/block/"_s + x));
            }
            d.mkpath(u"devices/%1/slaves"_s.arg(name));
            QFile::link(d.filePath(u"devices/"_s + name), d.filePath(u"class/block/"_s + name));
        };
        d.mkpath(u"class/block"_s);
        disk(u"tdisk1"_s, {u"tdisk1p1"_s, u"tdisk1p2"_s});
        disk(u"tdisk2"_s, {u"tdisk2p1"_s});
        disk(u"tdisk3"_s, {u"tdisk3p1"_s});
        disk(u"tdm-0"_s, {});
        QFile::link(d.filePath(u"devices/tdisk1/tdisk1p2"_s), d.filePath(u"devices/tdm-0/slaves/tdisk1p2"_s));
        const QByteArray mounts = "22 1 253:0 / / rw shared:1 - btrfs /dev/tdm-0 rw\n"
                                  "30 22 0:5 / /proc rw - proc proc rw\n"
                                  "31 22 8:17 / /run/bmcplus/usb ro - vfat /dev/tdisk2p1 ro\n"
                                  "32 22 8:33 / /run/media/founder/PICS rw - exfat /dev/tdisk3p1 rw\n";
        const QStringList used = Disks::inUse(mounts, t.path());
        QVERIFY(used.contains(u"tdisk1"_s));        // through the encryption
        QVERIFY(used.contains(u"tdisk2"_s));
        QVERIFY(!used.contains(u"tdisk3"_s));
    }
};

int main(int argc, char **argv)
{
    // A bus of its own, so nothing here can reach the real drives.
    QProcess bus;
    bus.start(u"dbus-daemon"_s, {u"--session"_s, u"--nofork"_s, u"--print-address"_s});
    qputenv("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/nowhere");
    if (bus.waitForReadyRead(3000)) {
        qputenv("DBUS_SYSTEM_BUS_ADDRESS", bus.readLine().trimmed());
        qputenv("BMC_TEST_BUS", "1");
    }
    QCoreApplication app(argc, argv);
    int r = 0;
    if (app.arguments().contains(u"--serve"_s)) {
        qDBusRegisterMetaType<Faces>();
        qDBusRegisterMetaType<Tree>();
        qDBusRegisterMetaType<QList<QByteArray>>();
        Pretend p;
        p.usual();
        auto b = QDBusConnection::systemBus();
        b.registerVirtualObject(u"/org/freedesktop/UDisks2"_s, &p, QDBusConnection::SubPath);
        b.registerService(kD);
        printf("%s\n", qgetenv("DBUS_SYSTEM_BUS_ADDRESS").constData());
        fflush(stdout);
        r = app.exec();
    } else {
        TestDisks t;
        r = QTest::qExec(&t, argc, argv);
    }
    bus.kill();
    bus.waitForFinished();
    return r;
}

#include "test_disks.moc"
