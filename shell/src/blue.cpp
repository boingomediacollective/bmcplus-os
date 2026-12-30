#include "blue.h"
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QRegularExpression>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace {
using Faces = QMap<QString, QVariantMap>;
using Objects = QMap<QDBusObjectPath, Faces>;
const QString kBluez = u"org.bluez"_s, kAdapter = u"org.bluez.Adapter1"_s, kDevice = u"org.bluez.Device1"_s, kAgent = u"/tv/bmcplus/pairing"_s;
}

Blue::Blue(QObject *parent) : QObject(parent)
{
    qDBusRegisterMetaType<Faces>();
    qDBusRegisterMetaType<Objects>();
    m_soon.setSingleShot(true);
    m_soon.setInterval(120);
    connect(&m_soon, &QTimer::timeout, this, &Blue::refresh);
    auto bus = QDBusConnection::systemBus();
    bus.connect(kBluez, {}, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s, this, SLOT(soon()));
    bus.connect(kBluez, u"/"_s, u"org.freedesktop.DBus.ObjectManager"_s, u"InterfacesAdded"_s, this, SLOT(soon()));
    bus.connect(kBluez, u"/"_s, u"org.freedesktop.DBus.ObjectManager"_s, u"InterfacesRemoved"_s, this, SLOT(soon()));
    auto *watch = new QDBusServiceWatcher(kBluez, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(watch, &QDBusServiceWatcher::serviceOwnerChanged, this, [this] { m_agent = false; m_soon.start(); });
    m_soon.start();
}

QString Blue::kindOf(const QString &icon, uint type)
{
    if (icon.startsWith(u"audio") || (type & 0x1f00) == 0x0400)
        return u"sound"_s;
    if (icon == u"input-keyboard")
        return u"keyboard"_s;
    if (icon == u"input-mouse" || icon == u"input-tablet")
        return u"mouse"_s;
    if (icon == u"input-gaming")
        return u"game"_s;
    if (icon == u"phone" || (type & 0x1f00) == 0x0200)
        return u"phone"_s;
    if (icon == u"computer" || (type & 0x1f00) == 0x0100)
        return u"desktop"_s;
    if (icon == u"printer")
        return u"printer"_s;
    return u"bluetooth"_s;
}

QString Blue::explain(const QString &e)
{
    if (e.contains(u"AuthenticationFailed") || e.contains(u"AuthenticationRejected"))
        return tr("The codes didn’t match. Try again.");
    if (e.contains(u"AuthenticationCanceled"))
        return tr("Pairing was stopped.");
    if (e.contains(u"AuthenticationTimeout") || e.contains(u"NoReply"))
        return tr("It took too long to answer. Put it in pairing mode and try again.");
    if (e.contains(u"ConnectionAttemptFailed") || e.contains(u"Failed") || e.contains(u"NotAvailable"))
        return tr("It couldn’t connect. Check that it’s on and close by.");
    if (e.contains(u"NotReady"))
        return tr("Turn Bluetooth on first.");
    return tr("That didn’t work. Try again.");
}

void Blue::refresh()
{
    auto ask = QDBusMessage::createMethodCall(kBluez, u"/"_s, u"org.freedesktop.DBus.ObjectManager"_s, u"GetManagedObjects"_s);
    ask.setAutoStartService(false);
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(ask), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
        w->deleteLater();
        const QDBusPendingReply<Objects> r = *w;
        m_adapter.clear();
        m_props.clear();
        QVariantList known, nearby;
        if (r.isValid()) {
            const Objects all = r.value();
            for (auto it = all.begin(); it != all.end(); ++it)
                if (m_adapter.isEmpty() && it->contains(kAdapter)) {
                    m_adapter = it.key().path();
                    m_props = it->value(kAdapter);
                }
            for (auto it = all.begin(); it != all.end(); ++it) {
                const QVariantMap d = it->value(kDevice);
                if (d.isEmpty())
                    continue;
                const QString own = d[u"Name"_s].toString();
                const int battery = it->value(u"org.bluez.Battery1"_s).value(u"Percentage"_s, -1).toInt();
                const QVariantMap row{{u"path"_s, it.key().path()}, {u"name"_s, d[u"Alias"_s].toString()}, {u"kind"_s, kindOf(d[u"Icon"_s].toString(), d[u"Class"_s].toUInt())},
                                      {u"connected"_s, d[u"Connected"_s].toBool()}, {u"battery"_s, battery}, {u"trusted"_s, d[u"Trusted"_s].toBool()}, {u"signal"_s, d.value(u"RSSI"_s, -200).toInt()}};
                if (d[u"Paired"_s].toBool())
                    known << row;
                else if (!own.isEmpty() && d.contains(u"RSSI"_s))   // things without a name only fill the list
                    nearby << row;
            }
            const auto order = [](const QVariant &a, const QVariant &b) {
                const auto x = a.toMap(), y = b.toMap();
                if (x[u"connected"_s] != y[u"connected"_s])
                    return x[u"connected"_s].toBool();
                return x[u"name"_s].toString().localeAwareCompare(y[u"name"_s].toString()) < 0;
            };
            std::sort(known.begin(), known.end(), order);
            std::sort(nearby.begin(), nearby.end(), order);
        }
        m_known = known;
        m_nearby = nearby;
        if (available() && !m_agent)
            registerAgent();
        Q_EMIT changed();
    });
}

void Blue::registerAgent()
{
    auto bus = QDBusConnection::systemBus();
    m_agent = true;
    bus.registerObject(kAgent, this, QDBusConnection::ExportScriptableSlots);
    auto add = QDBusMessage::createMethodCall(kBluez, u"/org/bluez"_s, u"org.bluez.AgentManager1"_s, u"RegisterAgent"_s);
    add << QVariant::fromValue(QDBusObjectPath(kAgent)) << u"KeyboardDisplay"_s;
    bus.asyncCall(add);
    auto first = QDBusMessage::createMethodCall(kBluez, u"/org/bluez"_s, u"org.bluez.AgentManager1"_s, u"RequestDefaultAgent"_s);
    first << QVariant::fromValue(QDBusObjectPath(kAgent));
    bus.asyncCall(first);
}

void Blue::call(const QString &path, const QString &iface, const QString &method, const QVariantList &args, std::function<void(QString)> done, int timeout)
{
    auto m = QDBusMessage::createMethodCall(kBluez, path, iface, method);
    m.setArguments(args);
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m, timeout), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, done] {
        w->deleteLater();
        const QString error = w->isError() ? w->error().name() : QString();
        if (done)
            done(error);
        m_soon.start();
    });
}

void Blue::set(const QString &path, const QString &iface, const QString &key, const QVariant &value)
{
    if (!path.isEmpty())
        call(path, u"org.freedesktop.DBus.Properties"_s, u"Set"_s, {iface, key, QVariant::fromValue(QDBusVariant(value))}, [this](const QString &e) {
            m_problem = e.isEmpty() ? QString() : explain(e);
        });
}

void Blue::setOn(bool on) { set(m_adapter, kAdapter, u"Powered"_s, on); }
void Blue::setVisible(bool on) { set(m_adapter, kAdapter, u"Discoverable"_s, on); }
void Blue::setName(const QString &n) { if (!n.trimmed().isEmpty()) set(m_adapter, kAdapter, u"Alias"_s, n.trimmed().left(60)); }
void Blue::rename(const QString &path, const QString &n) { set(path, kDevice, u"Alias"_s, n.trimmed().left(60)); }

void Blue::look(bool on)
{
    if (available() && this->on() && on != looking())
        call(m_adapter, kAdapter, on ? u"StartDiscovery"_s : u"StopDiscovery"_s);
}

void Blue::pair(const QString &path)
{
    m_busy = path;
    m_problem.clear();
    Q_EMIT changed();
    call(path, kDevice, u"Pair"_s, {}, [this, path](const QString &e) {
        m_question.clear();
        Q_EMIT questionChanged();
        if (!e.isEmpty() && !e.contains(u"AlreadyExists")) {
            m_busy.clear();
            m_problem = explain(e);
            return;
        }
        set(path, kDevice, u"Trusted"_s, true);   // it connects by itself from now on
        connectTo(path);
    }, 90000);
}

void Blue::connectTo(const QString &path)
{
    m_busy = path;
    m_problem.clear();
    Q_EMIT changed();
    call(path, kDevice, u"Connect"_s, {}, [this](const QString &e) { m_busy.clear(); m_problem = e.isEmpty() ? QString() : explain(e); });
}

void Blue::disconnectFrom(const QString &path) { call(path, kDevice, u"Disconnect"_s); }
void Blue::forget(const QString &path) { call(m_adapter, kAdapter, u"RemoveDevice"_s, {QVariant::fromValue(QDBusObjectPath(path))}); }

QString Blue::nameOf(const QString &path) const
{
    for (const QVariantList &l : {m_nearby, m_known})
        for (const QVariant &v : l)
            if (v.toMap()[u"path"_s] == path)
                return v.toMap()[u"name"_s].toString();
    return tr("A Bluetooth device");
}

void Blue::ask(const QString &kind, const QDBusObjectPath &device, const QString &code, bool waits)
{
    if (waits) {
        setDelayedReply(true);
        m_waiting = message();
    }
    m_question = {{u"kind"_s, kind}, {u"name"_s, nameOf(device.path())}, {u"code"_s, code}};
    Q_EMIT questionChanged();
}

void Blue::answer(bool yes, const QString &code)
{
    const QString kind = m_question[u"kind"_s].toString();
    m_question.clear();
    Q_EMIT questionChanged();
    if (m_waiting.type() != QDBusMessage::MethodCallMessage) {
        if (!yes && !m_busy.isEmpty())
            call(m_busy, kDevice, u"CancelPairing"_s);
        return;
    }
    QDBusMessage back;
    bool number = false;
    const uint n = code.toUInt(&number);
    if (!yes || (kind == u"type" && (code.isEmpty() || (m_waiting.member() == u"RequestPasskey" && !number))))
        back = m_waiting.createErrorReply(u"org.bluez.Error.Rejected"_s, u"No"_s);
    else if (m_waiting.member() == u"RequestPinCode")
        back = m_waiting.createReply(code);
    else if (m_waiting.member() == u"RequestPasskey")
        back = m_waiting.createReply(n);
    else
        back = m_waiting.createReply();
    m_waiting = {};
    QDBusConnection::systemBus().send(back);
}

void Blue::Cancel()
{
    m_waiting = {};
    m_question.clear();
    Q_EMIT questionChanged();
}

QString Blue::RequestPinCode(const QDBusObjectPath &d) { ask(u"type"_s, d, {}, true); return {}; }
uint Blue::RequestPasskey(const QDBusObjectPath &d) { ask(u"type"_s, d, {}, true); return 0; }
void Blue::DisplayPinCode(const QDBusObjectPath &d, const QString &code) { ask(u"show"_s, d, code, false); }
void Blue::DisplayPasskey(const QDBusObjectPath &d, uint code, ushort) { ask(u"show"_s, d, u"%1"_s.arg(code, 6, 10, u'0'), false); }
void Blue::RequestConfirmation(const QDBusObjectPath &d, uint code) { ask(u"same"_s, d, u"%1"_s.arg(code, 6, 10, u'0'), true); }
void Blue::RequestAuthorization(const QDBusObjectPath &d) { ask(u"same"_s, d, {}, true); }

void Blue::AuthorizeService(const QDBusObjectPath &d, const QString &)
{
    // Only things the person paired and that connect by themselves get in without a question.
    for (const QVariant &v : m_known)
        if (v.toMap()[u"path"_s] == d.path() && v.toMap()[u"trusted"_s].toBool())
            return;
    ask(u"same"_s, d, {}, true);
}
