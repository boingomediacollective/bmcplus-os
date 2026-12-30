#include "tuner.h"
#include "prefs.h"
#include <KConfig>
#include <KConfigGroup>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QKeySequence>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QTime>

using namespace Qt::StringLiterals;

// One shortcut the way the shortcut service sends it: up to four keys.
struct Keys { QList<int> k; };
Q_DECLARE_METATYPE(Keys)
QDBusArgument &operator<<(QDBusArgument &a, const Keys &k) { a.beginStructure(); a << k.k; a.endStructure(); return a; }
const QDBusArgument &operator>>(const QDBusArgument &a, Keys &k) { a.beginStructure(); a >> k.k; a.endStructure(); return a; }

namespace {
const QString kKWin = u"org.kde.KWin"_s, kDevice = u"org.kde.KWin.InputDevice"_s, kShortcuts = u"org.kde.kglobalaccel"_s, kShortcutsFace = u"org.kde.KGlobalAccel"_s;
const QString kDesktops = u"org.kde.KWin.VirtualDesktopManager"_s;

QDBusMessage ask(const QString &service, const QString &path, const QString &face, const QString &method, const QVariantList &args = {})
{
    auto m = QDBusMessage::createMethodCall(service, path, face, method);
    m.setArguments(args);
    return m;
}
void tell(const QString &service, const QString &path, const QString &face, const QString &method, const QVariantList &args = {})
{
    QDBusConnection::sessionBus().asyncCall(ask(service, path, face, method, args));
}

// The window manager's shortcuts worth showing, with plain names. Ours come from the desktop itself.
struct Known { const char *group, *id, *name, *part; };
const QList<Known> kKnown{
    {"tv.bmcplus.shell", "menu", QT_TRANSLATE_NOOP("Tuner", "BMC+ menu"), "bmcOS"},
    {"tv.bmcplus.shell", "search", QT_TRANSLATE_NOOP("Tuner", "Search"), "bmcOS"},
    {"tv.bmcplus.shell", "settings", QT_TRANSLATE_NOOP("Tuner", "Settings"), "bmcOS"},
    {"tv.bmcplus.shell", "files", QT_TRANSLATE_NOOP("Tuner", "Files"), "bmcOS"},
    {"tv.bmcplus.shell", "terminal", QT_TRANSLATE_NOOP("Tuner", "Terminal"), "bmcOS"},
    {"tv.bmcplus.shell", "notifications", QT_TRANSLATE_NOOP("Tuner", "Notifications"), "bmcOS"},
    {"tv.bmcplus.shell", "power", QT_TRANSLATE_NOOP("Tuner", "Power options"), "bmcOS"},
    {"tv.bmcplus.shell", "show-desktop", QT_TRANSLATE_NOOP("Tuner", "Show the desktop"), "bmcOS"},
    {"ksmserver", "Lock Session", QT_TRANSLATE_NOOP("Tuner", "Lock"), "bmcOS"},
    {"tv.bmcplus.shell", "shot-part", QT_TRANSLATE_NOOP("Tuner", "Screenshot of a part"), "Capture"},
    {"tv.bmcplus.shell", "shot-screen", QT_TRANSLATE_NOOP("Tuner", "Screenshot of everything"), "Capture"},
    {"tv.bmcplus.shell", "record", QT_TRANSLATE_NOOP("Tuner", "Start or stop recording"), "Capture"},
    {"kwin", "Walk Through Windows", QT_TRANSLATE_NOOP("Tuner", "Switch apps"), "Windows"},
    {"kwin", "Walk Through Windows (Reverse)", QT_TRANSLATE_NOOP("Tuner", "Switch apps, backwards"), "Windows"},
    {"kwin", "Overview", QT_TRANSLATE_NOOP("Tuner", "Show all windows"), "Windows"},
    {"kwin", "Window Close", QT_TRANSLATE_NOOP("Tuner", "Close a window"), "Windows"},
    {"kwin", "Window Maximize", QT_TRANSLATE_NOOP("Tuner", "Fill the screen, or go back"), "Windows"},
    {"kwin", "Window Minimize", QT_TRANSLATE_NOOP("Tuner", "Minimize a window"), "Windows"},
    {"kwin", "Window Fullscreen", QT_TRANSLATE_NOOP("Tuner", "Full screen without a title bar"), "Windows"},
    {"kwin", "Window Quick Tile Left", QT_TRANSLATE_NOOP("Tuner", "Snap to the left half"), "Windows"},
    {"kwin", "Window Quick Tile Right", QT_TRANSLATE_NOOP("Tuner", "Snap to the right half"), "Windows"},
    {"kwin", "Window Quick Tile Top Left", QT_TRANSLATE_NOOP("Tuner", "Snap to the top left corner"), "Windows"},
    {"kwin", "Window Quick Tile Top Right", QT_TRANSLATE_NOOP("Tuner", "Snap to the top right corner"), "Windows"},
    {"kwin", "Window Quick Tile Bottom Left", QT_TRANSLATE_NOOP("Tuner", "Snap to the bottom left corner"), "Windows"},
    {"kwin", "Window Quick Tile Bottom Right", QT_TRANSLATE_NOOP("Tuner", "Snap to the bottom right corner"), "Windows"},
    {"kwin", "Window Above Other Windows", QT_TRANSLATE_NOOP("Tuner", "Keep a window on top"), "Windows"},
    {"kwin", "Window to Next Screen", QT_TRANSLATE_NOOP("Tuner", "Move a window to the next screen"), "Windows"},
    {"kwin", "Switch One Desktop to the Left", QT_TRANSLATE_NOOP("Tuner", "Workspace to the left"), "Workspaces"},
    {"kwin", "Switch One Desktop to the Right", QT_TRANSLATE_NOOP("Tuner", "Workspace to the right"), "Workspaces"},
    {"kwin", "Window One Desktop to the Left", QT_TRANSLATE_NOOP("Tuner", "Take the window one workspace left"), "Workspaces"},
    {"kwin", "Window One Desktop to the Right", QT_TRANSLATE_NOOP("Tuner", "Take the window one workspace right"), "Workspaces"},
    {"kwin", "view_zoom_in", QT_TRANSLATE_NOOP("Tuner", "Zoom in"), "Accessibility"},
    {"kwin", "view_zoom_out", QT_TRANSLATE_NOOP("Tuner", "Zoom out"), "Accessibility"},
    {"kwin", "view_actual_size", QT_TRANSLATE_NOOP("Tuner", "Zoom back to normal"), "Accessibility"},
};
const Known *known(const QString &id)
{
    for (const Known &k : kKnown)
        if (id == QLatin1StringView(k.group) + u'/' + QLatin1StringView(k.id))
            return &k;
    return nullptr;
}
QString text(const QList<Keys> &all)
{
    QStringList out;
    for (const Keys &k : all)
        if (!k.k.isEmpty() && k.k.first())
            out << QKeySequence(k.k.value(0), k.k.value(1), k.k.value(2), k.k.value(3)).toString(QKeySequence::PortableText);
    return out.join(u" | "_s);
}
}

Tuner::Tuner(Prefs *prefs, QObject *parent) : QObject(parent), m_prefs(prefs)
{
    qDBusRegisterMetaType<Keys>();
    qDBusRegisterMetaType<QList<Keys>>();
    qRegisterMetaType<QStringList>();
    qDBusRegisterMetaType<QList<QStringList>>();
    m_kwin.setSingleShot(true);
    m_kwin.setInterval(150);
    connect(&m_kwin, &QTimer::timeout, this, [] { tell(kKWin, u"/KWin"_s, kKWin, u"reconfigure"_s); });
    m_minute.setInterval(30000);
    connect(&m_minute, &QTimer::timeout, this, &Tuner::night);
    connect(prefs, &Prefs::turned, this, [this](const QString &key) { if (m_started) apply(key); });
}

Tuner::~Tuner() { reader(false); }

bool Tuner::yes(const char *k) const { return m_prefs->value(QString::fromLatin1(k)).toBool(); }
int Tuner::num(const char *k) const { return m_prefs->value(QString::fromLatin1(k)).toInt(); }
QString Tuner::word(const char *k) const { return m_prefs->value(QString::fromLatin1(k)).toString(); }
bool Tuner::hasReader() { return !QStandardPaths::findExecutable(u"orca"_s).isEmpty(); }
bool Tuner::hasScreenKeys() { return !QStandardPaths::locate(QStandardPaths::ApplicationsLocation, u"org.kde.plasma.keyboard.desktop"_s).isEmpty(); }

void Tuner::write(const QString &file, const QString &group, const QString &key, const QVariant &value)
{
    // With a notice, so that KWin picks up keyboard and pointer changes at once.
    KConfig c(file, KConfig::FullConfig);
    auto g = c.group(group);
    if (value.isValid())
        g.writeEntry(key, value.toString(), KConfig::Notify);
    else
        g.deleteEntry(key, KConfig::Notify);
    c.sync();
}

void Tuner::effect(const QString &name, bool on)
{
    if (on == m_effects.contains(name) && m_started)
        return;
    on ? (void)m_effects.insert(name) : (void)m_effects.remove(name);
    write(u"kwinrc"_s, u"Plugins"_s, name + u"Enabled"_s, on ? u"true"_s : u"false"_s);
    tell(kKWin, u"/Effects"_s, u"org.kde.kwin.Effects"_s, on ? u"loadEffect"_s : u"unloadEffect"_s, {name});
}

void Tuner::invoke(const QString &shortcut)
{
    tell(kShortcuts, u"/component/kwin"_s, u"org.kde.kglobalaccel.Component"_s, u"invokeShortcut"_s, {shortcut});
}

void Tuner::start()
{
    // Only what isn't as it came is written again, so a normal start stays quick.
    for (const Prefs::Rule &r : Prefs::rules()) {
        const QString key = QString::fromLatin1(r.key);
        if (m_prefs->value(key) != r.normal && key != u"shortcuts")
            apply(key);
    }
    m_started = true;
    readSpaces();
    refreshMice();
    m_minute.start();
    night();
}

void Tuner::apply(const QString &k)
{
    const auto kwin = [this](const QString &group, const QString &key, const QVariant &v) { write(u"kwinrc"_s, group, key, v); kwinSoon(); };
    const auto access = [this](const QString &group, const QString &key, const QVariant &v) { write(u"kaccessrc"_s, group, key, v); };
    const auto tf = [](bool b) { return b ? u"true"_s : u"false"_s; };

    if (k == u"winFocus")
        kwin(u"Windows"_s, u"FocusPolicy"_s, word("winFocus") == u"hover" ? u"FocusFollowsMouse"_s : u"ClickToFocus"_s);
    else if (k == u"snap")
        kwin(u"Windows"_s, u"ElectricBorderTiling"_s, tf(yes("snap")));
    else if (k == u"snapTop")
        kwin(u"Windows"_s, u"ElectricBorderMaximize"_s, tf(yes("snapTop")));
    else if (k == u"winDouble")
        kwin(u"Windows"_s, u"TitlebarDoubleClickCommand"_s, QMap<QString, QString>{{u"fill"_s, u"Maximize"_s}, {u"minimize"_s, u"Minimize"_s}, {u"nothing"_s, u"Nothing"_s}}[word("winDouble")]);
    else if (k == u"winPlace")
        kwin(u"Windows"_s, u"Placement"_s, QMap<QString, QString>{{u"center"_s, u"Centered"_s}, {u"smart"_s, u"Smart"_s}, {u"mouse"_s, u"UnderMouse"_s}}[word("winPlace")]);
    else if (k == u"winButtons") {
        const bool left = word("winButtons") == u"left";
        QSettings(QSettings::IniFormat, QSettings::UserScope, u"BMC"_s, u"titlebar"_s).setValue(u"left"_s, left);
        kwin(u"org.kde.kdecoration2"_s, u"ButtonsOnLeft"_s, left ? u"XIA"_s : QString());
        kwin(u"org.kde.kdecoration2"_s, u"ButtonsOnRight"_s, left ? QString() : u"IAX"_s);
    } else if (k == u"altTab")
        kwin(u"TabBox"_s, u"LayoutName"_s, word("altTab"));
    else if (k == u"spaces")
        setSpaces(num("spaces"));
    else if (k.startsWith(u"corner")) {
        static const QList<std::tuple<QString, QString, int>> corners{{u"cornerTL"_s, u"TopLeft"_s, 7}, {u"cornerTR"_s, u"TopRight"_s, 1}, {u"cornerBR"_s, u"BottomRight"_s, 3}, {u"cornerBL"_s, u"BottomLeft"_s, 5}};
        QStringList all;
        for (const auto &[pref, edge, number] : corners) {
            const QString what = m_prefs->value(pref).toString();
            write(u"kwinrc"_s, u"ElectricBorders"_s, edge, what == u"desktop" ? u"ShowDesktop"_s : what == u"lock" ? u"LockScreen"_s : what == u"search" ? u"KRunner"_s : u"None"_s);
            if (what == u"all")
                all << QString::number(number);
        }
        write(u"kwinrc"_s, u"Effect-overview"_s, u"BorderActivate"_s, all.isEmpty() ? u"9"_s : all.join(u','));
        kwinSoon();
        tell(kKWin, u"/Effects"_s, u"org.kde.kwin.Effects"_s, u"reconfigureEffect"_s, {u"overview"_s});
    } else if (k == u"layouts" || k == u"capsKey") {
        QStringList l = m_prefs->value(u"layouts"_s).toStringList();
        QStringList names, kinds;
        for (const QString &one : std::as_const(l)) {
            names << one.section(u':', 0, 0);
            kinds << one.section(u':', 1);
        }
        if (names.isEmpty())
            names << u"us"_s, kinds << QString();
        const QString caps = QMap<QString, QString>{{u"ctrl"_s, u"ctrl:nocaps"_s}, {u"esc"_s, u"caps:escape"_s}, {u"off"_s, u"caps:none"_s}}.value(word("capsKey"));
        write(u"kxkbrc"_s, u"Layout"_s, u"LayoutList"_s, names.join(u','));
        write(u"kxkbrc"_s, u"Layout"_s, u"VariantList"_s, kinds.join(u','));
        write(u"kxkbrc"_s, u"Layout"_s, u"Options"_s, caps);
        write(u"kxkbrc"_s, u"Layout"_s, u"ResetOldOptions"_s, u"true"_s);
        write(u"kxkbrc"_s, u"Layout"_s, u"Use"_s, u"true"_s);
        QDBusConnection::sessionBus().send(QDBusMessage::createSignal(u"/Layouts"_s, u"org.kde.keyboard"_s, u"reloadConfig"_s));
    } else if (k == u"keyDelay" || k == u"keyRate") {
        write(u"kcminputrc"_s, u"Keyboard"_s, u"RepeatDelay"_s, num("keyDelay"));
        write(u"kcminputrc"_s, u"Keyboard"_s, u"RepeatRate"_s, num("keyRate"));
    } else if (k == u"numLock")
        write(u"kcminputrc"_s, u"Keyboard"_s, u"NumLock"_s, yes("numLock") ? 0 : 1);
    else if (k == u"termSize" || k == u"termColors")
        terminal();
    else if (k == u"cursorSize") {
        write(u"kcminputrc"_s, u"Mouse"_s, u"cursorSize"_s, num("cursorSize"));
        auto s = QDBusMessage::createSignal(u"/KGlobalSettings"_s, u"org.kde.KGlobalSettings"_s, u"notifyChange"_s);
        s << 5 << 0;
        QDBusConnection::sessionBus().send(s);
    } else if (k == u"sticky" || k == u"stickyLatch") {
        access(u"Keyboard"_s, u"StickyKeys"_s, tf(yes("sticky")));
        access(u"Keyboard"_s, u"StickyKeysLatch"_s, tf(yes("stickyLatch")));
        access(u"Keyboard"_s, u"StickyKeysAutoOff"_s, u"false"_s);
    } else if (k == u"slowKeys" || k == u"slowDelay") {
        access(u"Keyboard"_s, u"SlowKeysDelay"_s, num("slowDelay"));
        access(u"Keyboard"_s, u"SlowKeys"_s, tf(yes("slowKeys")));
    } else if (k == u"bounceKeys" || k == u"bounceDelay") {
        access(u"Keyboard"_s, u"BounceKeysDelay"_s, num("bounceDelay"));
        access(u"Keyboard"_s, u"BounceKeys"_s, tf(yes("bounceKeys")));
    } else if (k == u"mouseKeys")
        access(u"Mouse"_s, u"MouseKeys"_s, tf(yes("mouseKeys")));
    else if (k == u"toggleBeep")
        access(u"Keyboard"_s, u"ToggleKeysBeep"_s, tf(yes("toggleBeep")));
    else if (k == u"filter" || k == u"filterStrength") {
        const QString f = word("filter");
        const int mode = QStringList{u"red"_s, u"green"_s, u"blue"_s, u"gray"_s}.indexOf(f);
        const QString name = u"colorblindnesscorrection"_s;
        if (mode >= 0) {
            write(u"kwinrc"_s, u"Effect-colorblindnesscorrection"_s, u"Mode"_s, mode);
            write(u"kwinrc"_s, u"Effect-colorblindnesscorrection"_s, u"Intensity"_s, QString::number(num("filterStrength") / 100.));
            effect(name, true);
            tell(kKWin, u"/Effects"_s, u"org.kde.kwin.Effects"_s, u"reconfigureEffect"_s, {name});
        } else {
            effect(name, false);
        }
        // Inverting is a switch inside the effect, so it always starts from a fresh one.
        const bool invert = f == u"invert";
        if (invert != m_effects.contains(u"invert"_s)) {
            effect(u"invert"_s, invert);
            if (invert)
                QTimer::singleShot(600, this, [this] { if (word("filter") == u"invert") invoke(u"Invert"_s); });
        }
    } else if (k == u"zoomKeys" || k == u"zoomStep" || k == u"magnifier") {
        const bool glass = yes("magnifier");
        const QString step = QString::number(num("zoomStep") / 100.);
        write(u"kwinrc"_s, u"Effect-zoom"_s, u"ZoomFactor"_s, step);
        effect(u"zoom"_s, yes("zoomKeys") && !glass);
        effect(u"magnifier"_s, glass);
        tell(kKWin, u"/Effects"_s, u"org.kde.kwin.Effects"_s, u"reconfigureEffect"_s, {u"zoom"_s});
        if (glass)
            QTimer::singleShot(600, this, [this] { if (yes("magnifier")) invoke(u"view_zoom_in"_s); });
    } else if (k == u"findPointer")
        effect(u"shakecursor"_s, yes("findPointer"));
    else if (k == u"fps")
        effect(u"showfps"_s, yes("fps"));
    else if (k == u"paint")
        effect(u"showpaint"_s, yes("paint"));
    else if (k == u"screenKeys") {
        kwin(u"Wayland"_s, u"InputMethod"_s, yes("screenKeys") ? QVariant(QStandardPaths::locate(QStandardPaths::ApplicationsLocation, u"org.kde.plasma.keyboard.desktop"_s)) : QVariant());
        kwin(u"Wayland"_s, u"VirtualKeyboardEnabled"_s, tf(yes("screenKeys")));
    } else if (k == u"reader")
        reader(yes("reader"));
    else if (k.startsWith(u"night") || k == u"autoLook" || k == u"lightFrom" || k == u"darkFrom")
        night();
}

int Tuner::warmth(int percent) { return qRound(6500 - qBound(0, percent, 100) * 45.); }   // down to 2000 K

bool Tuner::between(int from, int to, int hour)
{
    return from == to || (from < to ? hour >= from && hour < to : hour >= from || hour < to);
}

void Tuner::night()
{
    const int hour = QTime::currentTime().hour();
    const QString when = word("night");
    const bool on = when == u"always" || (when == u"hours" && between(num("nightFrom"), num("nightTo"), hour));
    static int last = -1;
    const int now = on ? warmth(num("nightWarm")) : 0;
    if (now != last && (now || last > 0)) {
        write(u"kwinrc"_s, u"NightColor"_s, u"Active"_s, on ? u"true"_s : u"false"_s);
        write(u"kwinrc"_s, u"NightColor"_s, u"Mode"_s, u"Constant"_s);
        if (on)
            write(u"kwinrc"_s, u"NightColor"_s, u"NightTemperature"_s, now);
        kwinSoon();
    }
    last = now;
    m_night = on;
    if (word("autoLook") == u"hours")
        Q_EMIT daylight(between(num("lightFrom"), num("darkFrom"), hour));
    Q_EMIT changed();
}

void Tuner::reader(bool on)
{
    if (on == (m_reader.state() != QProcess::NotRunning))
        return;
    // Apps only describe themselves to a screen reader once this says that there is one.
    auto m = ask(u"org.a11y.Bus"_s, u"/org/a11y/bus"_s, u"org.freedesktop.DBus.Properties"_s, u"Set"_s, {u"org.a11y.Status"_s, u"ScreenReaderEnabled"_s, QVariant::fromValue(QDBusVariant(on))});
    if (on) {
        QDBusConnection::sessionBus().asyncCall(m);
        m_reader.start(u"orca"_s, {u"--replace"_s});
    } else {
        QDBusConnection::sessionBus().asyncCall(m);
        m_reader.terminate();
        if (!m_reader.waitForFinished(1500))
            m_reader.kill();
    }
}

void Tuner::readSpaces()
{
    const QVariant n = QDBusInterface(kKWin, u"/VirtualDesktopManager"_s, kDesktops).property("count");
    if (n.isValid())
        m_spaces = n.toInt();
    Q_EMIT changed();
}

void Tuner::setSpaces(int want)
{
    readSpaces();
    QDBusInterface d(kKWin, u"/VirtualDesktopManager"_s, kDesktops);
    if (!d.isValid())
        return;
    while (m_spaces < want) {
        d.call(u"createDesktop"_s, uint(m_spaces), QString::number(m_spaces + 1));
        ++m_spaces;
    }
    if (m_spaces > want) {
        // Its windows move to the one before it.
        QStringList ids;
        const QVariant v = d.property("desktops");
        if (v.canConvert<QDBusArgument>()) {
            const auto a = v.value<QDBusArgument>();
            a.beginArray();
            while (!a.atEnd()) {
                uint at;
                QString id, name;
                a.beginStructure();
                a >> at >> id >> name;
                a.endStructure();
                ids << id;
            }
            a.endArray();
        }
        while (ids.size() > want)
            d.call(u"removeDesktop"_s, ids.takeLast());
    }
    readSpaces();
}

// New terminals open with this. A file someone wrote by hand is left alone.
void Tuner::terminal()
{
    const QString file = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/foot/foot.ini"_s, first = u"# Written by bmcOS Settings"_s;
    QFile old(file);
    if (old.open(QIODevice::ReadOnly) && !old.readLine(200).startsWith(first.toUtf8()))
        return;
    static const QMap<QString, QStringList> looks{{u"bmc"_s, {u"10141f"_s, u"f1f4f9"_s}}, {u"black"_s, {u"000000"_s, u"e6e6e6"_s}}, {u"paper"_s, {u"f7f5ef"_s, u"1d2433"_s}}, {u"matrix"_s, {u"050a06"_s, u"5fe38a"_s}}};
    const QStringList c = looks.value(word("termColors"), looks[u"bmc"_s]);
    QDir().mkpath(QFileInfo(file).path());
    QSaveFile out(file);
    if (out.open(QIODevice::WriteOnly)) {
        out.write(u"%1\ninclude=/etc/xdg/foot/foot.ini\nfont=Noto Sans Mono:size=%2\n[colors]\nbackground=%3\nforeground=%4\n"_s.arg(first).arg(num("termSize")).arg(c[0], c[1]).toUtf8());
        out.commit();
    }
}

void Tuner::refreshMice()
{
    m_mice.clear();
    QDBusInterface all(kKWin, u"/org/kde/KWin/InputDevice"_s, u"org.kde.KWin.InputDeviceManager"_s);
    for (const QString &name : all.property("devicesSysNames").toStringList()) {
        QDBusInterface d(kKWin, u"/org/kde/KWin/InputDevice/"_s + name, kDevice);
        if (d.property("pointer").toBool())
            m_mice << QVariantMap{{u"path"_s, d.path()}, {u"name"_s, d.property("name")}, {u"touchpad"_s, d.property("touchpad")}};
    }
    Q_EMIT changed();
}

QVariant Tuner::mouse(bool touchpad, const QString &property) const
{
    for (const QVariant &v : m_mice)
        if (v.toMap()[u"touchpad"_s].toBool() == touchpad)
            return QDBusInterface(kKWin, v.toMap()[u"path"_s].toString(), kDevice).property(property.toLatin1());
    return {};
}

void Tuner::setMouse(bool touchpad, const QString &property, const QVariant &value)
{
    for (const QVariant &v : std::as_const(m_mice))
        if (v.toMap()[u"touchpad"_s].toBool() == touchpad)
            QDBusInterface(kKWin, v.toMap()[u"path"_s].toString(), kDevice).setProperty(property.toLatin1(), value);
}

void Tuner::readShortcuts()
{
    m_shortcuts.clear();
    for (const Known &k : kKnown) {
        const QStringList id{QLatin1StringView(k.group), QLatin1StringView(k.id), {}, {}};
        const QDBusReply<QList<Keys>> now = QDBusConnection::sessionBus().call(ask(kShortcuts, u"/kglobalaccel"_s, kShortcutsFace, u"shortcutKeys"_s, {id}), QDBus::Block, 2000);
        const QDBusReply<QList<Keys>> usual = QDBusConnection::sessionBus().call(ask(kShortcuts, u"/kglobalaccel"_s, kShortcutsFace, u"defaultShortcutKeys"_s, {id}), QDBus::Block, 2000);
        if (!now.isValid())
            break;
        m_shortcuts << QVariantMap{{u"id"_s, QString(id[0] + u'/' + id[1])}, {u"name"_s, tr(k.name)}, {u"group"_s, QString::fromLatin1(k.part)}, {u"keys"_s, text(now.value())}, {u"normal"_s, text(usual.value())}};
    }
    Q_EMIT shortcutsChanged();
}

QString Tuner::setShortcut(const QString &id, const QString &keys)
{
    const Known *k = known(id);
    if (!k)
        return tr("That shortcut can’t be changed.");
    QList<Keys> list;
    for (const QString &one : keys.split(u" | "_s, Qt::SkipEmptyParts)) {
        const QKeySequence s = QKeySequence::fromString(one, QKeySequence::PortableText);
        if (s.isEmpty() || s[0].key() == Qt::Key_unknown)
            return tr("Those keys can’t be used.");
        Keys q;
        for (int i = 0; i < 4; ++i)
            q.k << (i < s.count() ? s[i].toCombined() : 0);
        list << q;
        for (const QVariant &v : std::as_const(m_shortcuts)) {
            const QVariantMap m = v.toMap();
            if (m[u"id"_s] != id && m[u"keys"_s].toString().split(u" | "_s).contains(one))
                return tr("“%1” already uses those keys.").arg(m[u"name"_s].toString());
        }
    }
    const QStringList who{QLatin1StringView(k->group), QLatin1StringView(k->id), {}, {}};
    QDBusConnection::sessionBus().call(ask(kShortcuts, u"/kglobalaccel"_s, kShortcutsFace, u"setForeignShortcutKeys"_s, {who, QVariant::fromValue(list)}), QDBus::Block, 2000);
    readShortcuts();
    // Kept as well, so they come along in a setup file and back after a restart.
    QVariantMap mine = m_prefs->value(u"shortcuts"_s).toMap();
    for (const QVariant &v : std::as_const(m_shortcuts))
        if (v.toMap()[u"id"_s] == id)
            v.toMap()[u"keys"_s] == v.toMap()[u"normal"_s] ? (void)mine.remove(id) : (void)mine.insert(id, keys);
    m_prefs->put(u"shortcuts"_s, mine);
    return {};
}

void Tuner::resetShortcuts()
{
    for (const QVariant &v : QVariantList(m_shortcuts))
        if (v.toMap()[u"keys"_s] != v.toMap()[u"normal"_s])
            setShortcut(v.toMap()[u"id"_s].toString(), {});     // first free every key, then hand them out again
    for (const QVariant &v : QVariantList(m_shortcuts))
        if (v.toMap()[u"keys"_s] != v.toMap()[u"normal"_s])
            setShortcut(v.toMap()[u"id"_s].toString(), v.toMap()[u"normal"_s].toString());
}

QString Tuner::keysFrom(int key, int modifiers)
{
    if (key == Qt::Key_Shift || key == Qt::Key_Control || key == Qt::Key_Alt || key == Qt::Key_AltGr || key == Qt::Key_Meta || key == Qt::Key_unknown || key == 0 || key == Qt::Key_Super_L || key == Qt::Key_Super_R)
        return {};
    const auto mods = Qt::KeyboardModifiers(modifiers) & (Qt::ShiftModifier | Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier);
    const bool alone = (key >= Qt::Key_F1 && key <= Qt::Key_F35) || key == Qt::Key_Print || key == Qt::Key_Pause || key >= Qt::Key_Back;
    // A plain letter, even with Shift, must stay a letter.
    if (!alone && !(mods & ~Qt::ShiftModifier))
        return {};
    return QKeySequence(QKeyCombination(mods, Qt::Key(key))).toString(QKeySequence::PortableText);
}

QVariantList Tuner::readLayouts(const QString &lst)
{
    QVariantList out;
    QMap<QString, QString> names;
    QString part;
    for (const QString &line : lst.split(u'\n')) {
        if (line.startsWith(u'!')) {
            part = line.mid(1).trimmed();
        } else if (part == u"layout" || part == u"variant") {
            const QString t = line.trimmed(), id = t.section(u' ', 0, 0), name = t.mid(id.size()).trimmed();
            if (id.isEmpty() || id == u"custom")
                continue;
            if (part == u"layout") {
                out << QVariantMap{{u"id"_s, id}, {u"name"_s, name}};
            } else {
                const QString of = name.section(u':', 0, 0);
                out << QVariantMap{{u"id"_s, QString(of + u':' + id)}, {u"name"_s, name.section(u':', 1).trimmed()}};
            }
        }
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) { return a.toMap()[u"name"_s].toString().localeAwareCompare(b.toMap()[u"name"_s].toString()) < 0; });
    return out;
}

QVariantList Tuner::keyboardLayouts()
{
    QFile f(u"/usr/share/X11/xkb/rules/evdev.lst"_s);
    return f.open(QIODevice::ReadOnly) ? readLayouts(QString::fromUtf8(f.readAll())) : QVariantList();
}
