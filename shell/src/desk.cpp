#include "desk.h"
#include <KGlobalAccel>
#include <KIdleTime>
#include <KWindowEffects>
#include <QAction>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QIcon>
#include <QGuiApplication>
#include <QUrl>
#include <QJSValue>
#include <QPainterPath>
#include <QRegion>
#include <QSettings>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace {
const QString kKWin = u"org.kde.KWin"_s;
const QString kDevice = u"org.kde.KWin.InputDevice"_s;

QDBusMessage kwinCall(const QString &path, const QString &iface, const QString &method)
{
    return QDBusMessage::createMethodCall(kKWin, path, iface, method);
}
}

// The window manager's "Search" hot corner calls KDE's search program by name, so we answer for it.
class Corner : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.krunner.App")
public:
    explicit Corner(Desk *desk) : QObject(desk), m_desk(desk) {}
public Q_SLOTS:
    Q_SCRIPTABLE void display() { Q_EMIT m_desk->action(u"search"_s); }
private:
    Desk *m_desk;
};

Desk::Desk(bool greeting, QObject *parent) : QObject(parent), m_greeting(greeting)
{
    if (greeting) {
        // The desktop leaves a note here while an alarm rings.
        const QString dir = qEnvironmentVariable("XDG_RUNTIME_DIR");
        const auto look = [this, dir] {
            QFile f(dir + u"/bmc-ringing"_s);
            const QString now = f.open(QIODevice::ReadOnly) ? QString::fromLatin1(f.read(16)) : QString();
            if (now != m_ringing) {
                m_ringing = now;
                Q_EMIT ringingChanged();
            }
        };
        connect(&m_rings, &QFileSystemWatcher::directoryChanged, this, look);
        if (!dir.isEmpty())
            m_rings.addPath(dir);
        look();
    }
    if (preview() || greeting)
        return;
    auto bus = QDBusConnection::sessionBus();
    bus.registerService(u"tv.bmcplus.Shell"_s);
    bus.registerObject(u"/Shell"_s, this, QDBusConnection::ExportScriptableSlots);
    bus.registerObject(u"/App"_s, new Corner(this), QDBusConnection::ExportScriptableSlots);
    bus.registerService(u"org.kde.krunner"_s);
    shortcut(u"menu"_s, tr("BMC+ menu"), {QKeySequence(Qt::META)});
    // Windows key + L belongs to the window manager itself, so it works even when this program hangs.
    shortcut(u"tasks"_s, tr("Task Manager"), {Qt::CTRL | Qt::SHIFT | Qt::Key_Escape});
    shortcut(u"search"_s, tr("Search"), {Qt::META | Qt::Key_S, Qt::META | Qt::Key_Q});
    shortcut(u"settings"_s, tr("Settings"), {Qt::META | Qt::Key_I});
    shortcut(u"files"_s, tr("Files"), {Qt::META | Qt::Key_E});
    shortcut(u"notifications"_s, tr("Notifications"), {Qt::META | Qt::Key_N});
    shortcut(u"controls"_s, tr("Control center"), {Qt::META | Qt::Key_A});
    shortcut(u"spaces"_s, tr("Workspaces and layouts"), {Qt::META | Qt::Key_W});
    shortcut(u"clips"_s, tr("Clipboard history"), {Qt::META | Qt::Key_V});
    shortcut(u"play"_s, tr("Play or pause"), {Qt::Key_MediaPlay, Qt::Key_MediaTogglePlayPause, Qt::Key_MediaPause});
    shortcut(u"next-song"_s, tr("Next song"), {Qt::Key_MediaNext});
    shortcut(u"last-song"_s, tr("Previous song"), {Qt::Key_MediaPrevious});
    shortcut(u"power"_s, tr("Power options"), {Qt::META | Qt::Key_X});
    shortcut(u"shot-part"_s, tr("Screenshot of a part"), {Qt::Key_Print, Qt::META | Qt::SHIFT | Qt::Key_S});
    shortcut(u"shot-screen"_s, tr("Screenshot"), {Qt::META | Qt::Key_Print});
    shortcut(u"record"_s, tr("Start or stop recording"), {Qt::META | Qt::ALT | Qt::Key_R});
    shortcut(u"show-desktop"_s, tr("Show the desktop"), {Qt::META | Qt::Key_D});
    shortcut(u"read-aloud"_s, tr("Read the screen aloud"), {Qt::META | Qt::CTRL | Qt::Key_Return, Qt::META | Qt::CTRL | Qt::Key_Enter});
    shortcut(u"terminal"_s, tr("Terminal"), {Qt::CTRL | Qt::ALT | Qt::Key_T});
    shortcut(u"power-key"_s, tr("Power button"), {Qt::Key_PowerOff});
    shortcut(u"volume-up"_s, tr("Louder"), {Qt::Key_VolumeUp});
    shortcut(u"volume-down"_s, tr("Quieter"), {Qt::Key_VolumeDown});
    shortcut(u"mute"_s, tr("Mute"), {Qt::Key_VolumeMute});
    shortcut(u"brighter"_s, tr("Brighter"), {Qt::Key_MonBrightnessUp});
    shortcut(u"dimmer"_s, tr("Dimmer"), {Qt::Key_MonBrightnessDown});
    connect(KIdleTime::instance(), &KIdleTime::timeoutReached, this, [this](int id) {
        if (id == m_idleId)
            Q_EMIT idle();
    });
}

QString Desk::brand() const
{
    return u"file://"_s + qEnvironmentVariable("BMC_BRAND", u"/usr/share/bmcplus"_s);
}

void Desk::shortcut(const QString &name, const QString &label, const QList<QKeySequence> &keys)
{
    auto *a = new QAction(label, this);
    a->setObjectName(name);
    connect(a, &QAction::triggered, this, [this, name] { Q_EMIT action(name); });
    KGlobalAccel::self()->setDefaultShortcut(a, keys);
    KGlobalAccel::self()->setShortcut(a, keys);   // keys the person changed in Settings stay changed
}

void Desk::blur(QWindow *window, qreal x, qreal y, qreal w, qreal h, qreal radius)
{
    if (!window)
        return;
    if (w <= 0 || h <= 0) {
        KWindowEffects::enableBlurBehind(window, false);
        return;
    }
    QPainterPath path;
    path.addRoundedRect(QRectF(x, y, w, h), radius, radius);
    KWindowEffects::enableBlurBehind(window, true, QRegion(path.toFillPolygon().toPolygon()));
}

void Desk::reach(QWindow *window, const QRectF &part)
{
    if (window)
        window->setMask(QRegion(part.toAlignedRect()));
}

void Desk::windowIcon(QWindow *window, const QString &file)
{
    if (window)
        window->setIcon(QIcon(QUrl(file).toLocalFile()));
}

void Desk::lockAfter(int minutes)
{
    if (preview())
        return;
    if (m_idleId >= 0)
        KIdleTime::instance()->removeIdleTimeout(m_idleId);
    m_idleId = minutes > 0 ? KIdleTime::instance()->addIdleTimeout(minutes * 60 * 1000) : -1;
}

void Desk::guard(bool on)
{
    auto block = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/kglobalaccel"_s, u"org.kde.KGlobalAccel"_s, u"blockGlobalShortcuts"_s);
    block << on;
    QDBusConnection::sessionBus().asyncCall(block);
    auto m = kwinCall(u"/Effects"_s, u"org.kde.kwin.Effects"_s, on ? u"unloadEffect"_s : u"loadEffect"_s);
    m << u"overview"_s;
    QDBusConnection::sessionBus().asyncCall(m);
}

bool Desk::ctrl() const
{
    return QGuiApplication::queryKeyboardModifiers() & Qt::ControlModifier;
}

void Desk::lock()
{
    if (!m_greeting)
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(u"org.freedesktop.ScreenSaver"_s, u"/ScreenSaver"_s, u"org.freedesktop.ScreenSaver"_s, u"Lock"_s));
}

void Desk::lockOnStart(bool on)
{
    if (preview() || m_greeting)
        return;
    QSettings s(QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + u"/kscreenlockerrc"_s, QSettings::IniFormat);
    s.setValue(u"Daemon/LockOnStart"_s, on);
}

void Desk::leaveLock()
{
    if (m_greeting)
        QCoreApplication::exit(0);
}

void Desk::hush()
{
    if (!m_greeting)
        return;
    auto m = QDBusMessage::createMethodCall(u"tv.bmcplus.Shell"_s, u"/Shell"_s, u"tv.bmcplus.Shell"_s, u"trigger"_s);
    m << u"hush"_s;
    QDBusConnection::sessionBus().asyncCall(m);
}

void Desk::overview()
{
    auto m = QDBusMessage::createMethodCall(u"org.kde.kglobalaccel"_s, u"/component/kwin"_s,
                                            u"org.kde.kglobalaccel.Component"_s, u"invokeShortcut"_s);
    m << u"Overview"_s;
    QDBusConnection::sessionBus().asyncCall(m);
}

QStringList Desk::touchpads() const
{
    QDBusInterface all(kKWin, u"/org/kde/KWin/InputDevice"_s, u"org.kde.KWin.InputDeviceManager"_s);
    QStringList out;
    for (const QString &name : all.property("devicesSysNames").toStringList()) {
        const QString path = u"/org/kde/KWin/InputDevice/"_s + name;
        if (QDBusInterface(kKWin, path, kDevice).property("touchpad").toBool())
            out << path;
    }
    return out;
}

QVariant Desk::touchpad(const QString &property) const
{
    const QStringList pads = touchpads();
    return pads.isEmpty() ? QVariant() : QDBusInterface(kKWin, pads.first(), kDevice).property(property.toLatin1());
}

void Desk::setTouchpad(const QString &property, const QVariant &value)
{
    for (const QString &path : touchpads())
        QDBusInterface(kKWin, path, kDevice).setProperty(property.toLatin1(), value);
}

void Desk::save(const QString &key, const QVariant &value)
{
    // Lists arrive from the screens as script values.
    QSettings().setValue(key, value.canConvert<QJSValue>() ? value.value<QJSValue>().toVariant() : value);
}

QVariant Desk::load(const QString &key, const QVariant &fallback) const
{
    const QVariant want = fallback.canConvert<QJSValue>() ? fallback.value<QJSValue>().toVariant() : fallback;
    QVariant out = QSettings().value(key, want);
    // The settings file stores everything as text, so give back the type that was asked for.
    if (want.typeId() == QMetaType::QVariantList)
        return out.toStringList();
    if (want.isValid() && out.metaType() != want.metaType())
        out.convert(want.metaType());
    return out;
}

void Desk::titleBars(const QString &look)
{
    if (preview())
        return;
    QSettings s(QSettings::IniFormat, QSettings::UserScope, u"BMC"_s, u"titlebar"_s);
    s.setValue(u"look"_s, look);
    s.sync();
    QDBusConnection::sessionBus().asyncCall(kwinCall(u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
}

void Desk::windowMotion(double pace)
{
    if (preview())
        return;
    QSettings s(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/kdeglobals"_s, QSettings::IniFormat);
    s.setValue(u"KDE/AnimationDurationFactor"_s, QString::number(pace));
    s.sync();
    QDBusConnection::sessionBus().asyncCall(kwinCall(u"/KWin"_s, u"org.kde.KWin"_s, u"reconfigure"_s));
}

#include "desk.moc"
