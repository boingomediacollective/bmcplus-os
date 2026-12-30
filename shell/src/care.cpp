#include "care.h"
#include "programs.h"
#include "share.h"
#include "system.h"
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QSettings>
#include <QThreadPool>

using namespace Qt::StringLiterals;

namespace {
const QString kGroups = u"/sys/fs/cgroup"_s;
const QString kLogin = u"org.freedesktop.login1"_s;
constexpr int kTick = 5000;
constexpr qint64 kMb = 1024 * 1024;

QString slurp(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}
double kbOf(const QString &meminfo, QLatin1StringView name)
{
    for (const QString &l : meminfo.split(u'\n'))
        if (l.startsWith(name))
            return l.simplified().section(u' ', 1, 1).toDouble() * 1024;
    return 0;
}
QDBusMessage login(const QString &method, const QVariantList &with = {})
{
    auto m = QDBusMessage::createMethodCall(kLogin, u"/org/freedesktop/login1"_s, u"org.freedesktop.login1.Manager"_s, method);
    m.setArguments(with);
    return m;
}
}

Care::Care(Programs *programs, Share *share, System *system, QObject *parent) : QObject(parent), m_programs(programs), m_share(share), m_system(system)
{
    QSettings s;
    setLid(s.value(u"care/lid"_s, u"busy"_s).toString());
    if (m_lid.isEmpty())
        m_lid = u"busy"_s;
    m_boost = s.value(u"care/boost"_s, true).toBool();
    m_pauses = s.value(u"care/pauses"_s, true).toBool();
    m_clock.start();
    m_tick.setInterval(kTick);
    connect(&m_tick, &QTimer::timeout, this, &Care::look);
    if (!m_programs)
        return;   // tests

    m_tick.start();
    connect(m_programs, &Programs::changed, this, [this] {
        if (const QString id = m_programs->front(); !id.isEmpty()) {
            m_seen[id] = m_clock.elapsed();
            wake(id);
        }
    });
    connect(m_programs, &Programs::wanted, this, &Care::wake);

    // If the desktop had to start again, nobody remembers which apps were paused.
    const QString slice = Share::appSlice();
    for (const QString &g : QDir(kGroups + slice).entryList({u"*.scope"_s}, QDir::Dirs))
        if (slurp(kGroups + slice + u'/' + g + u"/cgroup.freeze"_s).trimmed() == u"1")
            unit("ThawUnit", g);

    auto bus = QDBusConnection::sessionBus();
    auto *a = new AwakeForBrowsers(this);
    auto *b = new AwakeForApps(this);
    bus.registerObject(u"/org/freedesktop/PowerManagement/Inhibit"_s, a, QDBusConnection::ExportAllSlots);
    bus.registerObject(u"/org/kde/Solid/PowerManagement/PolicyAgent"_s, b, QDBusConnection::ExportAllSlots);
    bus.registerService(u"org.freedesktop.PowerManagement"_s);
    bus.registerService(u"org.freedesktop.PowerManagement.Inhibit"_s);
    bus.registerService(u"org.kde.Solid.PowerManagement.PolicyAgent"_s);
    // An app that closes or crashes doesn't always take its request back.
    auto *gone = new QDBusServiceWatcher(this);
    gone->setObjectName(u"gone"_s);
    gone->setConnection(bus);
    gone->setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(gone, &QDBusServiceWatcher::serviceUnregistered, this, [this, gone](const QString &who) {
        m_asks.removeIf([&](const auto &it) { return it.value().sender == who; });
        gone->removeWatchedService(who);
    });
}

Care::~Care() { wakeAll(); }

void Care::setLid(const QString &lid)
{
    if (lid == m_lid || !QStringList{u"busy"_s, u"sleep"_s, u"stay"_s}.contains(lid))
        return;
    m_lid = lid;
    QSettings().setValue(u"care/lid"_s, lid);
    Q_EMIT chosen();
    if (m_programs)
        look();
}

void Care::setBoost(bool on)
{
    if (on == m_boost)
        return;
    m_boost = on;
    QSettings().setValue(u"care/boost"_s, on);
    Q_EMIT chosen();
    if (m_programs)
        look();
}

void Care::setPauses(bool on)
{
    if (on == m_pauses)
        return;
    m_pauses = on;
    QSettings().setValue(u"care/pauses"_s, on);
    if (!on)
        wakeAll();
    Q_EMIT chosen();
}

void Care::hold(const QString &key, const QString &what, const QString &name)
{
    if (what.isEmpty() ? !m_holds.remove(key) : false)
        return;
    if (!what.isEmpty())
        m_holds[key] = {{u"name"_s, name}, {u"what"_s, what}};
    if (m_programs)
        look();
}

uint Care::ask(const QString &app, const QString &why, const QString &sender, bool sleep)
{
    // Nobody needs hundreds of these, and each one costs a little.
    if (m_asks.size() >= 200)
        return 0;
    QString group;
    auto *bus = QDBusConnection::sessionBus().interface();
    if (const auto pid = bus ? bus->servicePid(sender) : QDBusReply<uint>(QDBusError()); pid.isValid())
        group = Share::groupOf(slurp(u"/proc/%1/cgroup"_s.arg(pid.value())));
    if (auto *gone = findChild<QDBusServiceWatcher *>(u"gone"_s))
        gone->addWatchedService(sender);
    // A request about the screen only is answered, and changes nothing here.
    m_asks[++m_cookie] = {app.left(100), sleep ? why.left(200) : u"playing video"_s, sender, group};
    return m_cookie;
}

void Care::drop(uint cookie, const QString &sender)
{
    if (const auto it = m_asks.constFind(cookie); it != m_asks.cend() && it->sender == sender)
        m_asks.erase(it);
}

bool Care::isEditor(const QString &id, const QString &flatpak, const QString &name)
{
    static const QStringList ids{u"com.obsproject.studio"_s, u"org.kde.kdenlive"_s, u"org.audacityteam.audacity"_s, u"org.ardour.ardour"_s, u"fr.handbrake.ghb"_s,
                                 u"org.gimp.gimp"_s, u"org.kde.krita"_s, u"org.inkscape.inkscape"_s, u"org.blender.blender"_s, u"org.shotcut.shotcut"_s,
                                 u"org.openshot.openshot"_s, u"org.pitivi.pitivi"_s, u"org.darktable.darktable"_s, u"com.rawtherapee.rawtherapee"_s, u"org.olivevideoeditor.olive"_s};
    static const QRegularExpression words(u"\\b(photoshop|premiere|after effects|media encoder|audition|lightroom|illustrator|davinci|resolve|vegas)\\b"_s,
                                          QRegularExpression::CaseInsensitiveOption);
    return id == "obs"_L1 || id == "photoshop"_L1 || ids.contains(flatpak.toLower()) || words.match(name).hasMatch();
}

bool Care::onlyPlays(const QString &reason)
{
    static const QRegularExpression plays(u"play(ing|back)|audio|video wake|music"_s, QRegularExpression::CaseInsensitiveOption);
    return plays.match(reason).hasMatch();
}

bool Care::staysAwake(const QString &lid, bool plugged, bool busy)
{
    // On battery in a bag, going on would only heat up and run flat.
    return lid == "stay"_L1 || (lid == "busy"_L1 && plugged && busy);
}

bool Care::isLow(double available, double total, double pressure)
{
    // `pressure` is the part of the last ten seconds, in percent, in which everything waited for memory.
    return total > 0 && (available < total * .1 || (available < total * .2 && pressure > 10));
}

QString Care::pick(const QList<App> &apps, bool networkBusy)
{
    const App *best = nullptr;
    for (const App &a : apps) {
        // Something quiet may still be uploading, and only an editing app is sure not to be.
        if (a.front || a.busy || a.paused || a.id == "obs"_L1 || a.groups.isEmpty() || a.away < 60000 || a.cores > .02 || a.memory < 80. * kMb || (networkBusy && !a.editor))
            continue;
        if (!best || a.memory > best->memory)
            best = &a;
    }
    return best ? best->id : QString();
}

QList<Care::App> Care::apps()
{
    const qint64 at = m_clock.nsecsElapsed() / 1000, now = m_clock.elapsed();
    const double span = m_at ? double(at - m_at) : 0;
    const auto groups = m_share->groups();
    const QVariantList installed = m_programs->installed();
    QHash<QString, QVariantMap> about;
    for (const QVariant &v : installed)
        about[v.toMap().value(u"id"_s).toString()] = v.toMap();
    const QString front = m_programs->front();
    QHash<QString, qint64> used, seen;
    QHash<QString, int> effort;
    QList<App> out;
    for (auto it = groups.cbegin(); it != groups.cend(); ++it) {
        App a;
        a.id = it.key();
        a.groups = it.value();
        a.front = a.id == front;
        a.paused = m_paused.contains(a.id);
        const QVariantMap known = about.value(a.id);
        const QString pak = known.value(u"flatpak"_s).toString();
        a.editor = isEditor(a.id, pak, known.value(u"name"_s).toString());
        for (const QString &g : std::as_const(a.groups)) {
            const qint64 u = slurp(kGroups + g + u"/cpu.stat"_s).section(u'\n', 0, 0).section(u' ', 1).toLongLong();
            used[g] = u;
            if (span > 0 && m_used.contains(g))
                a.cores += double(u - m_used[g]) / span;
            a.memory += slurp(kGroups + g + u"/memory.current"_s).trimmed().toDouble();
        }
        seen[a.id] = a.front ? now : m_seen.value(a.id, now);
        a.away = now - seen[a.id];
        for (const Ask &q : std::as_const(m_asks))
            a.busy |= a.groups.contains(q.group) || (!pak.isEmpty() && q.app.compare(pak, Qt::CaseInsensitive) == 0);
        // Half a core for fifteen seconds is an export. A pause between two parts of one isn't the end.
        effort[a.id] = qBound(0, m_effort.value(a.id) + (a.cores > .5 ? 1 : a.cores < .25 ? -1 : 0), 6);
        a.busy |= a.editor && effort[a.id] >= 3;
        out << a;
    }
    m_used = used;
    m_seen = seen;
    m_effort = effort;
    m_at = at;
    return out;
}

void Care::look()
{
    const auto all = apps();

    // Sending more than 100 KB each second for a while is an upload or a live, whatever app it comes from.
    qint64 sent = 0, got = 0;
    for (const QString &line : slurp(u"/proc/net/dev"_s).split(u'\n').mid(2)) {
        const QString name = line.section(u':', 0, 0).trimmed();
        const QStringList n = line.section(u':', 1).simplified().split(u' ');
        if (name != "lo"_L1 && n.size() > 8) {
            got += n[0].toLongLong();
            sent += n[8].toLongLong();
        }
    }
    const double up = m_sent >= 0 ? double(sent - m_sent) * 1000 / kTick : 0, down = m_sent >= 0 ? double(got - m_got) * 1000 / kTick : 0;
    m_sent = sent;
    m_got = got;
    m_uploading = qBound(0, m_uploading + (up > 100000 ? 1 : -1), 6);
    m_networkBusy = up > 30000 || down > 30000 || m_uploading > 0;

    QVariantList busy;
    for (const QVariantMap &h : std::as_const(m_holds))
        busy << h;
    for (const Ask &a : std::as_const(m_asks))
        if (!onlyPlays(a.why))
            busy << QVariantMap{{u"name"_s, a.app}, {u"what"_s, a.why}};
    bool effort = false, editing = false;
    for (const App &a : all) {
        effort |= a.editor && m_effort.value(a.id) >= 3;
        editing |= a.editor && a.front;
        if (a.editor && m_effort.value(a.id) >= 3)
            busy << QVariantMap{{u"name"_s, a.id}, {u"what"_s, u"Working"_s}};
    }
    if (m_uploading >= 3)
        busy << QVariantMap{{u"name"_s, QString()}, {u"what"_s, u"Uploading"_s}};

    const bool boosting = m_boost && (editing || effort);
    QSet<QString> pushed;
    if (boosting)
        for (const App &a : all)
            if (a.editor)
                pushed << a.id;
    m_share->setPushed(pushed);
    m_system->setBoosting(boosting);

    const bool plugged = !m_system->property("hasBattery").toBool() || m_system->property("charging").toBool();
    keepAwake(staysAwake(m_lid, plugged, !busy.isEmpty()));
    if (busy != m_busy || boosting != m_boosting) {
        m_busy = busy;
        m_boosting = boosting;
        Q_EMIT changed();
    }
    lookAtMemory(all);
}

// Normally the system itself sleeps when the lid closes. Holding this lock stops that, and letting go of it with the
// lid still closed sleeps right away. If the desktop ever crashes, the lock goes with it, so a laptop never stays on in a bag.
void Care::keepAwake(bool on)
{
    auto bus = QDBusConnection::systemBus();
    m_want = on;
    if (!on) {
        m_lock = {};
        m_told = false;
        return;
    }
    if (m_lock.isValid()) {
        auto ask = QDBusMessage::createMethodCall(kLogin, u"/org/freedesktop/login1"_s, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
        ask << u"org.freedesktop.login1.Manager"_s << u"LidClosed"_s;
        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(ask), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            const QDBusPendingReply<QDBusVariant> r = *w;
            const bool closed = r.isValid() && r.value().variant().toBool();
            if (closed && !m_told)
                Q_EMIT closedAwake();
            m_told = closed;
        });
        return;
    }
    if (m_asking)
        return;
    m_asking = true;
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(login(u"Inhibit"_s, {u"handle-lid-switch"_s, u"bmcOS"_s, u"Finishing work"_s, u"block"_s})), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
        w->deleteLater();
        m_asking = false;
        const QDBusPendingReply<QDBusUnixFileDescriptor> r = *w;
        if (r.isValid() && m_want)
            m_lock = r.value();
    });
}

void Care::lookAtMemory(const QList<App> &all)
{
    // Apps that closed are no longer paused.
    for (const QString &id : m_paused.keys())
        if (std::none_of(all.cbegin(), all.cend(), [&](const App &a) { return a.id == id; })) {
            m_paused.remove(id);
            Q_EMIT changed();
        }
    const QString mem = slurp(u"/proc/meminfo"_s);
    const double total = kbOf(mem, "MemTotal:"_L1), free = kbOf(mem, "MemAvailable:"_L1);
    const double pressure = slurp(u"/proc/pressure/memory"_s).section(u"full avg10="_s, 1).section(u' ', 0, 0).toDouble();
    if (!isLow(free, total, pressure)) {
        m_lowFor = 0;
        if (free > total * .35 && !m_paused.isEmpty())
            wakeAll();
        return;
    }
    if (const QString id = m_pauses ? pick(all, m_networkBusy) : QString(); !id.isEmpty()) {
        for (const App &a : all)
            if (a.id == id)
                pause(a);
        m_lowFor = 0;
        return;
    }
    // Nothing is left to pause. Give the last one a moment to help before saying something.
    if (++m_lowFor < 3 || (m_warned >= 0 && m_clock.elapsed() - m_warned < 10 * 60000))
        return;
    m_warned = m_clock.elapsed();
    const App *big = nullptr;
    for (const App &a : all)
        if (!a.front && !a.busy && a.memory > 0 && (!big || a.memory > big->memory))
            big = &a;
    big ? Q_EMIT tight(big->id, big->memory) : Q_EMIT tight({}, 0);
}

void Care::pause(const App &app)
{
    m_paused[app.id] = app.groups;
    for (const QString &g : app.groups) {
        unit("FreezeUnit", g.section(u'/', -1));
        // Its memory is packed away, and comes back piece by piece once the app is used again.
        const qint64 bytes = qint64(slurp(kGroups + g + u"/memory.current"_s).trimmed().toDouble() * .8);
        QThreadPool::globalInstance()->start([path = kGroups + g + u"/memory.reclaim"_s, bytes] {
            QFile f(path);
            if (bytes > 0 && f.open(QIODevice::WriteOnly | QIODevice::Unbuffered))
                f.write(QByteArray::number(bytes));
        });
    }
    Q_EMIT changed();
}

void Care::wake(const QString &id)
{
    const auto groups = m_paused.take(id);
    if (groups.isEmpty())
        return;
    for (const QString &g : groups)
        unit("ThawUnit", g.section(u'/', -1));
    Q_EMIT changed();
}

void Care::wakeAll()
{
    for (const QString &id : m_paused.keys())
        wake(id);
}

void Care::unit(const char *method, const QString &group)
{
    auto m = QDBusMessage::createMethodCall(u"org.freedesktop.systemd1"_s, u"/org/freedesktop/systemd1"_s, u"org.freedesktop.systemd1.Manager"_s, QString::fromLatin1(method));
    m << group;
    QDBusConnection::sessionBus().asyncCall(m);
}
