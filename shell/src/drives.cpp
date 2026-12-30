#include "drives.h"
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QLocale>
#include <QTimer>

using namespace Qt::StringLiterals;

using Faces = QMap<QString, QVariantMap>;
using Tree = QMap<QDBusObjectPath, Faces>;
Q_DECLARE_METATYPE(Faces)
Q_DECLARE_METATYPE(Tree)

namespace {
const QString kDisks = u"org.freedesktop.UDisks2"_s;
const QString kFs = u"org.freedesktop.UDisks2.Filesystem"_s;
const QString kBlock = u"org.freedesktop.UDisks2.Block"_s;
const QString kDrive = u"org.freedesktop.UDisks2.Drive"_s;

QDBusMessage call(const QString &path, const QString &face, const QString &method)
{
    auto m = QDBusMessage::createMethodCall(kDisks, path, face, method);
    m << QVariantMap{};
    m.setInteractiveAuthorizationAllowed(false);
    return m;
}
QString firstMount(const QVariant &v)
{
    QList<QByteArray> all;
    if (v.canConvert<QDBusArgument>())
        v.value<QDBusArgument>() >> all;
    return all.isEmpty() ? QString() : QString::fromUtf8(all.first().constData());
}
}

Drives::Drives(QObject *parent) : QObject(parent)
{
    qDBusRegisterMetaType<Faces>();
    qDBusRegisterMetaType<Tree>();
    auto bus = QDBusConnection::systemBus();
    const QString root = u"/org/freedesktop/UDisks2"_s, om = u"org.freedesktop.DBus.ObjectManager"_s;
    bus.connect(kDisks, root, om, u"InterfacesAdded"_s, this, SLOT(refresh()));
    bus.connect(kDisks, root, om, u"InterfacesRemoved"_s, this, SLOT(refresh()));
    bus.connect(kDisks, {}, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s, this, SLOT(refresh()));
    QTimer::singleShot(2500, this, &Drives::refresh);   // nothing at startup depends on it
}

void Drives::refresh()
{
    const auto ask = QDBusMessage::createMethodCall(kDisks, u"/org/freedesktop/UDisks2"_s, u"org.freedesktop.DBus.ObjectManager"_s, u"GetManagedObjects"_s);
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(ask), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
        w->deleteLater();
        const QDBusPendingReply<Tree> r = *w;
        if (r.isError())
            return;
        const Tree tree = r.value();
        QVariantList now;
        for (auto it = tree.begin(); it != tree.end(); ++it) {
            const QVariantMap block = it.value().value(kBlock);
            if (!it.value().contains(kFs) || block.value(u"HintIgnore"_s).toBool() || block.value(u"HintSystem"_s).toBool())
                continue;
            const QVariantMap drive = tree.value(block.value(u"Drive"_s).value<QDBusObjectPath>()).value(kDrive);
            if (drive.value(u"ConnectionBus"_s).toString() != "usb"_L1 && !drive.value(u"Removable"_s).toBool())
                continue;
            const QString at = firstMount(it.value().value(kFs).value(u"MountPoints"_s));
            if (at.startsWith(u"/run/bmcplus") || block.value(u"IdLabel"_s).toString() == "BMCPLUS"_L1)
                continue;   // the stick bmcOS is running from
            QString name = block.value(u"IdLabel"_s).toString();
            const QString size = QLocale().formattedDataSize(block.value(u"Size"_s).toULongLong(), 0, QLocale::DataSizeSIFormat);
            if (name.isEmpty())
                name = tr("USB drive, %1").arg(size);
            now << QVariantMap{{u"id"_s, it.key().path()}, {u"name"_s, name}, {u"size"_s, size}, {u"at"_s, at}};
        }
        if (now == m_list) {
            m_first = false;
            return;
        }
        const auto has = [](const QVariantList &l, const QVariant &id) {
            return std::any_of(l.begin(), l.end(), [&](const QVariant &x) { return x.toMap()[u"id"_s] == id; });
        };
        const QVariantList before = m_list;
        m_list = now;
        Q_EMIT changed();
        for (const QVariant &x : now)
            if (!has(before, x.toMap()[u"id"_s]) && !m_first)
                Q_EMIT pluggedIn(x.toMap()[u"id"_s].toString(), x.toMap()[u"name"_s].toString());
        for (const QVariant &x : before)
            if (!has(now, x.toMap()[u"id"_s]))
                Q_EMIT unplugged(x.toMap()[u"name"_s].toString());
        m_first = false;
    });
}

void Drives::open(const QString &id)
{
    for (const QVariant &x : std::as_const(m_list))
        if (const auto d = x.toMap(); d[u"id"_s] == id && !d[u"at"_s].toString().isEmpty()) {
            Q_EMIT opened(d[u"at"_s].toString());
            return;
        }
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call(id, kFs, u"Mount"_s)), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
        w->deleteLater();
        const QDBusPendingReply<QString> r = *w;
        if (r.isError())
            Q_EMIT failed(tr("That drive couldn’t be opened. It may use a format bmcOS doesn’t know, or be damaged."));
        else
            Q_EMIT opened(r.value());
    });
}

void Drives::peek(const QString &id)
{
    for (const QVariant &x : std::as_const(m_list))
        if (const auto d = x.toMap(); d[u"id"_s] == id && !d[u"at"_s].toString().isEmpty()) {
            Q_EMIT peeked(id, d[u"at"_s].toString());
            return;
        }
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call(id, kFs, u"Mount"_s)), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, id] {
        w->deleteLater();
        const QDBusPendingReply<QString> r = *w;
        Q_EMIT peeked(id, r.isError() ? QString() : r.value());
    });
}

void Drives::eject(const QString &id)
{
    QString name;
    for (const QVariant &x : std::as_const(m_list))
        if (x.toMap()[u"id"_s] == id)
            name = x.toMap()[u"name"_s].toString();
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call(id, kFs, u"Unmount"_s), 60000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, name] {
        w->deleteLater();
        if (w->isError() && !w->error().name().endsWith(u"NotMounted"))
            Q_EMIT failed(tr("%1 is still in use. Close its files and try again.").arg(name));
        else
            Q_EMIT ejected(name);
    });
}
