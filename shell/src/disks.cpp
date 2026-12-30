#include "disks.h"
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStorageInfo>
#include <algorithm>

using namespace Qt::StringLiterals;

using Faces = QMap<QString, QVariantMap>;
using Tree = QMap<QDBusObjectPath, Faces>;

namespace {
const QString kDisks = u"org.freedesktop.UDisks2"_s;
const QString kFs = kDisks + u".Filesystem"_s;
const QString kBlock = kDisks + u".Block"_s;
const QString kDrive = kDisks + u".Drive"_s;
const QString kPart = kDisks + u".Partition"_s;
const QString kTable = kDisks + u".PartitionTable"_s;
const QString kRoot = u"/org/freedesktop/UDisks2"_s;

QDBusMessage call(const QString &path, const QString &face, const QString &method, const QVariantList &with = {}, const QVariantMap &options = {})
{
    auto m = QDBusMessage::createMethodCall(kDisks, path, face, method);
    for (const QVariant &v : with)
        m << v;
    m << options;
    m.setInteractiveAuthorizationAllowed(false);
    return m;
}
QString bytesText(const QVariant &v) { return QString::fromUtf8(v.toByteArray().constData()); }
QStringList mountsOf(const QVariant &v)
{
    QList<QByteArray> all;
    if (v.canConvert<QDBusArgument>())
        v.value<QDBusArgument>() >> all;
    QStringList out;
    for (const QByteArray &b : all)
        out << QString::fromUtf8(b.constData());
    return out;
}
// Where people's own sticks are opened. Everything else that is mounted belongs to the system.
bool forPeople(const QByteArray &at) { return at.startsWith("/media/") || at.startsWith("/run/media/"); }
}

Disks::Disks(QObject *parent) : QObject(parent)
{
    qDBusRegisterMetaType<Faces>();
    qDBusRegisterMetaType<Tree>();
    auto bus = QDBusConnection::systemBus();
    const QString om = u"org.freedesktop.DBus.ObjectManager"_s;
    bus.connect(kDisks, kRoot, om, u"InterfacesAdded"_s, this, SLOT(refresh()));
    bus.connect(kDisks, kRoot, om, u"InterfacesRemoved"_s, this, SLOT(refresh()));
    bus.connect(kDisks, {}, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s, this, SLOT(refresh()));
    refresh();
}

QStringList Disks::inUse(const QByteArray &mounts, const QString &sys)
{
    QStringList out;
    const QString all = sys + u"/class/block/"_s;
    const std::function<void(const QString &, int)> add = [&](const QString &name, int deep) {
        if (name.isEmpty() || deep > 8 || !QFileInfo::exists(all + name))
            return;
        // Locked or joined volumes sit on others. A partition sits in its disk's folder.
        for (const QString &s : QDir(all + name + u"/slaves"_s).entryList(QDir::AllEntries | QDir::NoDotAndDotDot))
            add(s, deep + 1);
        const QString disk = QFileInfo::exists(all + name + u"/partition"_s)
            ? QFileInfo(QFileInfo(all + name).canonicalFilePath()).dir().dirName() : name;
        if (!out.contains(disk))
            out << disk;
    };
    for (const QByteArray &line : mounts.split('\n')) {
        const QList<QByteArray> f = line.split(' ');
        const int dash = f.indexOf("-");
        if (dash < 5 || dash + 2 >= f.size() || forPeople(f[4]) || !f[dash + 2].startsWith("/dev/"))
            continue;
        const QString dev = QString::fromUtf8(f[dash + 2]);
        const QString real = QFileInfo(dev).canonicalFilePath();
        add((real.isEmpty() ? dev : real).section(u'/', -1), 0);
    }
    return out;
}

void Disks::look(std::function<void()> then)
{
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(
        QDBusMessage::createMethodCall(kDisks, kRoot, u"org.freedesktop.DBus.ObjectManager"_s, u"GetManagedObjects"_s)), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, then] {
        w->deleteLater();
        const QDBusPendingReply<Tree> r = *w;
        QVariantList now;
        const Tree tree = r.isError() ? Tree() : r.value();
        QFile f(u"/proc/self/mountinfo"_s);
        const bool known = f.open(QIODevice::ReadOnly);
        const QStringList used = known ? inUse(f.readAll()) : QStringList();
        for (auto d = tree.begin(); d != tree.end(); ++d) {
            const QVariantMap drive = d.value().value(kDrive);
            if (drive.isEmpty())
                continue;
            QVariantMap out{{u"id"_s, d.key().path()}};
            QVariantList parts;
            bool system = false, hidden = false, locked = false, ours = !known;
            QString block, whole;
            for (auto b = tree.begin(); b != tree.end(); ++b) {
                const QVariantMap block1 = b.value().value(kBlock);
                if (block1.value(u"Drive"_s).value<QDBusObjectPath>() != d.key())
                    continue;
                const QString dev = bytesText(block1[u"Device"_s]).section(u'/', -1);
                system |= block1[u"HintSystem"_s].toBool();
                hidden |= block1[u"HintIgnore"_s].toBool();
                locked |= block1[u"ReadOnly"_s].toBool();
                ours |= used.contains(dev) || block1[u"IdLabel"_s].toString() == "BMCPLUS"_L1;
                const bool part = b.value().contains(kPart);
                if (!part) {
                    whole = b.key().path();
                    block = dev;
                    out[u"bytes"_s] = block1[u"Size"_s].toDouble();
                }
                const QStringList at = mountsOf(b.value().value(kFs).value(u"MountPoints"_s));
                for (const QString &m : at)
                    ours |= !forPeople(m.toUtf8());
                if (part ? !b.value().contains(kTable) && !b.value().value(kPart).value(u"IsContainer"_s).toBool() : b.value().contains(kFs))
                    parts << QVariantMap{{u"id"_s, b.key().path()}, {u"name"_s, block1[u"IdLabel"_s]}, {u"format"_s, block1[u"IdType"_s]},
                                         {u"bytes"_s, block1[u"Size"_s].toDouble()}, {u"at"_s, at.value(0)}, {u"start"_s, b.value().value(kPart).value(u"Offset"_s).toDouble()},
                                         {u"free"_s, at.isEmpty() ? -1. : double(QStorageInfo(at.first()).bytesAvailable())}};
            }
            const QString bus = drive[u"ConnectionBus"_s].toString();
            // Memory cards say sdio; the laptop's own soldered storage does too, but it can't be taken out.
            const bool card = bus == "sdio"_L1 && drive[u"MediaRemovable"_s].toBool();
            const bool own = bus != "usb"_L1 && (system || !card);
            ours |= system;         // a USB the system’s rules lock is the one bmcOS runs from
            if (hidden || whole.isEmpty() || out[u"bytes"_s].toDouble() <= 0)
                continue;       // turned off for this session, or a card reader with no card
            std::sort(parts.begin(), parts.end(), [](const QVariant &x, const QVariant &y) { return x.toMap()[u"start"_s].toDouble() < y.toMap()[u"start"_s].toDouble(); });
            const QString model = (drive[u"Vendor"_s].toString() + u' ' + drive[u"Model"_s].toString()).simplified();
            QString name = own ? tr("This laptop’s drive") : ours ? tr("bmcOS USB") : QString();
            for (const QVariant &p : std::as_const(parts))
                if (name.isEmpty())
                    name = p.toMap()[u"name"_s].toString();
            if (name.isEmpty())
                name = !model.isEmpty() ? model : card ? tr("Memory card") : tr("USB drive");
            out.insert({{u"name"_s, name}, {u"model"_s, model}, {u"kind"_s, own ? u"own"_s : card ? u"card"_s : u"usb"_s}, {u"block"_s, whole},
                        {u"dev"_s, block}, {u"parts"_s, parts}, {u"safe"_s, !own && !ours && !locked},
                        {u"why"_s, own ? tr("bmcOS and your files are on this drive, so it can’t be erased here.")
                                       : ours ? tr("bmcOS is running from this USB, so it can’t be erased.")
                                       : locked ? tr("This drive is locked against changes. Some have a small switch on the side.") : QString()},
                        {u"stamp"_s, QStringList{drive[u"Serial"_s].toString(), model, QString::number(out[u"bytes"_s].toDouble(), 'f', 0), block}.join(u'|')}});
            now << out;
        }
        std::sort(now.begin(), now.end(), [](const QVariant &x, const QVariant &y) {
            const auto a = x.toMap(), b = y.toMap();
            const auto place = [](const QVariantMap &d) { return d[u"safe"_s].toBool() ? 0 : d[u"kind"_s] == u"own"_s ? 2 : 1; };
            return std::pair(place(a), a[u"dev"_s].toString()) < std::pair(place(b), b[u"dev"_s].toString());
        });
        if (now != m_list || m_here == r.isError()) {
            m_here = !r.isError();
            m_list = now;
            Q_EMIT changed();
        }
        if (then)
            then();
    });
}

void Disks::refresh()
{
    if (m_busy.isEmpty())
        look({});
}

QVariantMap Disks::drive(const QString &id) const
{
    for (const QVariant &d : m_list)
        if (d.toMap()[u"id"_s] == id)
            return d.toMap();
    return {};
}

QVariantMap Disks::driveOf(const QString &part) const
{
    for (const QVariant &d : m_list)
        for (const QVariant &p : d.toMap()[u"parts"_s].toList())
            if (p.toMap()[u"id"_s] == part)
                return d.toMap();
    return {};
}

void Disks::to(const QString &busy)
{
    m_busy = busy;
    Q_EMIT busyChanged();
}

void Disks::fail(const QString &why)
{
    to({});
    refresh();
    Q_EMIT failed(why);
}

void Disks::ask(const QDBusMessage &m, int seconds, Then then)
{
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m, seconds * 1000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, then] {
        w->deleteLater();
        if (!w->isError()) {
            then(w->reply());
            return;
        }
        const QString e = w->error().name();
        qWarning("disks: %s: %s", qPrintable(e), qPrintable(w->error().message()));
        fail(e.endsWith(u"DeviceBusy") ? tr("The drive is still in use. Close its files and try again.")
             : e.contains(u"NotAuthorized") ? tr("bmcOS doesn’t allow that on this drive.")
             : e.endsWith(u"UnknownObject") || e.endsWith(u"UnknownMethod") ? tr("The drive was taken out.")
             : tr("It didn’t work. The drive may be damaged, or was taken out."));
    });
}

void Disks::unmount(QStringList parts, std::function<void()> then)
{
    if (parts.isEmpty()) {
        then();
        return;
    }
    const QString p = parts.takeFirst();
    ask(call(p, kFs, u"Unmount"_s), 120, [this, parts, then](const QDBusMessage &) { unmount(parts, then); });
}

static QStringList openParts(const QVariantMap &drive)
{
    QStringList out;
    for (const QVariant &p : drive[u"parts"_s].toList())
        if (!p.toMap()[u"at"_s].toString().isEmpty())
            out << p.toMap()[u"id"_s].toString();
    return out;
}

QString Disks::nameProblem(const QString &format, const QString &name)
{
    if (name.simplified() != name || std::any_of(name.begin(), name.end(), [](QChar c) { return c < u' ' || u"\\/:*?\"<>|+,.;=[]"_s.contains(c); }))
        return tr("Use letters, numbers and single spaces.");
    if (format == "vfat"_L1 && std::any_of(name.begin(), name.end(), [](QChar c) { return c.unicode() > 126; }))
        return tr("FAT32 names can’t have accents or emoji.");
    return name.toUtf8().size() > 11 ? tr("Keep it to 11 letters.") : QString();
}

void Disks::erase(const QString &id, const QString &stamp, const QString &format, const QString &raw)
{
    if (!m_busy.isEmpty())
        return;
    QString name = raw.trimmed();
    if (const QString why = nameProblem(format, name); !why.isEmpty() || !QStringList{u"exfat"_s, u"vfat"_s, u"ntfs"_s}.contains(format)) {
        Q_EMIT failed(why.isEmpty() ? tr("bmcOS can’t make that format.") : why);
        return;
    }
    if (format == "vfat"_L1)
        name = name.toUpper();
    to(tr("Getting the drive ready"));
    look([=, this] {        // looked at again right now, not as it was when the window drew it
        const QVariantMap d = drive(id);
        if (d.isEmpty() || d[u"stamp"_s] != stamp) {
            fail(tr("That isn’t the same drive any more. Nothing was erased."));
            return;
        }
        if (!d[u"safe"_s].toBool()) {
            fail(d[u"why"_s].toString());
            return;
        }
        const double bytes = d[u"bytes"_s].toDouble();
        if (format == "vfat"_L1 && bytes > 2e12) {
            fail(tr("FAT32 doesn’t work on a drive this big. Pick exFAT."));
            return;
        }
        const QString block = d[u"block"_s].toString();
        unmount(openParts(d), [=, this] {
            to(tr("Erasing"));
            const bool big = bytes > 2e12;
            ask(call(block, kBlock, u"Format"_s, {big ? u"gpt"_s : u"dos"_s}, {{u"tear-down"_s, true}}), 300, [=, this](const QDBusMessage &) {
                to(tr("Setting it up"));
                const QString type = big ? u"ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"_s : format == "vfat"_L1 ? u"0x0c"_s : u"0x07"_s;
                QVariantMap how{{u"update-partition-type"_s, false}};
                if (!name.isEmpty())
                    how[u"label"_s] = name;
                auto m = QDBusMessage::createMethodCall(kDisks, block, kTable, u"CreatePartitionAndFormat"_s);
                m << QVariant::fromValue<qulonglong>(0) << QVariant::fromValue<qulonglong>(0) << type << QString() << QVariantMap() << format << how;
                m.setInteractiveAuthorizationAllowed(false);
                ask(m, 900, [this, name](const QDBusMessage &) {
                    to({});
                    refresh();
                    Q_EMIT done(name.isEmpty() ? tr("The drive is empty and ready to use.") : tr("%1 is empty and ready to use.").arg(name));
                });
            });
        });
    });
}

void Disks::check(const QString &part)
{
    if (!m_busy.isEmpty())
        return;
    to(tr("Checking the drive"));
    look([=, this] {
        const QVariantMap d = driveOf(part);
        if (!d[u"safe"_s].toBool()) {
            fail(d.isEmpty() ? tr("The drive was taken out.") : d[u"why"_s].toString());
            return;
        }
        QStringList open;
        for (const QString &p : openParts(d))
            if (p == part)
                open << p;
        unmount(open, [=, this] {
            ask(call(part, kFs, u"Repair"_s), 1800, [this](const QDBusMessage &r) {
                to({});
                refresh();
                if (r.arguments().value(0).toBool())
                    Q_EMIT done(tr("The drive is fine. Anything small that was wrong is fixed."));
                else
                    Q_EMIT failed(tr("The drive has damage that couldn’t be fixed. Copy what you need off it, then erase it."));
            });
        });
    });
}

void Disks::rename(const QString &part, const QString &raw)
{
    if (!m_busy.isEmpty())
        return;
    to(tr("Renaming"));
    look([=, this] {
        const QVariantMap d = driveOf(part);
        QString format, name = raw.trimmed();
        for (const QVariant &p : d[u"parts"_s].toList())
            if (p.toMap()[u"id"_s] == part)
                format = p.toMap()[u"format"_s].toString();
        const QString why = nameProblem(format, name);
        if (!d[u"safe"_s].toBool() || !why.isEmpty()) {
            fail(!why.isEmpty() ? why : d.isEmpty() ? tr("The drive was taken out.") : d[u"why"_s].toString());
            return;
        }
        if (format == "vfat"_L1)
            name = name.toUpper();
        QStringList open;       // these formats only take a new name while they are closed
        for (const QString &p : openParts(d))
            if (p == part)
                open << p;
        unmount(open, [=, this] {
            ask(call(part, kFs, u"SetLabel"_s, {name}), 60, [this, name](const QDBusMessage &) {
                to({});
                refresh();
                Q_EMIT done(tr("It’s called %1 now.").arg(name));
            });
        });
    });
}
