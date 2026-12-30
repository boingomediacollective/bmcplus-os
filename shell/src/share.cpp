#include "share.h"
#include "programs.h"
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCall>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QSettings>
#include <QThread>
#include <cmath>
#include <unistd.h>

using namespace Qt::StringLiterals;

struct UnitProperty {
    QString name;
    QDBusVariant value;
};
Q_DECLARE_METATYPE(UnitProperty)
static QDBusArgument &operator<<(QDBusArgument &a, const UnitProperty &p)
{
    a.beginStructure();
    a << p.name << p.value;
    a.endStructure();
    return a;
}
static const QDBusArgument &operator>>(const QDBusArgument &a, UnitProperty &p)
{
    a.beginStructure();
    a >> p.name >> p.value;
    a.endStructure();
    return a;
}

namespace {
QString slurp(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}
const QString kRoot = u"/sys/fs/cgroup"_s;
}

Share::Share(Programs *programs, QObject *parent) : QObject(parent), m_programs(programs)
{
    qDBusRegisterMetaType<UnitProperty>();
    qDBusRegisterMetaType<QList<UnitProperty>>();
    QSettings s;
    m_frontFirst = s.value(u"share/frontFirst"_s, true).toBool();
    m_levels = s.value(u"share/levels"_s).toMap();
    m_clock.start();
    m_soon.setSingleShot(true);
    m_soon.setInterval(200);
    // Some apps, Brave among them, move to a group of their own a moment after they start.
    m_later.setSingleShot(true);
    m_later.setInterval(4000);
    m_tick.setInterval(1000);
    for (QTimer *t : {&m_soon, &m_later, &m_tick})
        connect(t, &QTimer::timeout, this, &Share::refresh);
    if (m_programs)
        connect(m_programs, &Programs::changed, this, [this] { m_soon.start(); m_later.start(); });
}

int Share::weight(double level, bool front)
{
    // 10, 100 for normal, 1000: each step up or down on the fader feels the same. The app in front counts three times.
    return qBound(1, int(std::lround(std::pow(10, 1 + 2 * qBound(0., level, 1.)))) * (front ? 3 : 1), 10000);
}

QString Share::groupOf(const QString &cgroup)
{
    const QString path = cgroup.trimmed().section(u"::"_s, 1);
    const QStringList parts = path.split(u'/', Qt::SkipEmptyParts);
    const auto at = parts.indexOf(u"app.slice"_s);
    // .../user@1000.service/app.slice/<the app's group>, and anything below that belongs to the app too.
    if (at < 1 || at + 1 >= parts.size() || !parts[at - 1].startsWith(u"user@"_s))
        return {};
    const QString unit = parts[at + 1];
    return unit.endsWith(u".scope"_s) || unit.endsWith(u".service"_s) ? u'/' + parts.mid(0, at + 2).join(u'/') : QString();
}

QString Share::appSlice() { return u"/user.slice/user-%1.slice/user@%1.service/app.slice"_s.arg(getuid()); }

int Share::weightOf(const QString &id, const QString &front) const
{
    return weight(m_levels.value(id, .5).toDouble(), id == front || m_pushed.contains(id));
}

void Share::setPushed(const QSet<QString> &ids)
{
    if (ids == m_pushed)
        return;
    m_pushed = ids;
    refresh();
}

QString Share::unescape(const QString &unit)
{
    QByteArray out;
    const QByteArray in = unit.toUtf8();
    for (qsizetype i = 0; i < in.size(); ++i) {
        if (in[i] == '\\' && in.size() > i + 3 && in[i + 1] == 'x') {
            out += QByteArray::fromHex(in.mid(i + 2, 2));
            i += 3;
        } else {
            out += in[i];
        }
    }
    return QString::fromUtf8(out);
}

QHash<QString, QStringList> Share::groups() const
{
    QHash<QString, QStringList> out;
    if (!m_programs)
        return out;
    const auto pids = m_programs->pids();
    const QString own = groupOf(slurp(u"/proc/self/cgroup"_s));
    QString slice;
    for (auto it = pids.cbegin(); it != pids.cend(); ++it) {
        QStringList &mine = out[it.key()];
        for (int pid : it.value()) {
            const QString g = pid > 1 ? groupOf(slurp(u"/proc/%1/cgroup"_s.arg(pid))) : QString();
            if (g.isEmpty() || g == own)
                continue;
            slice = g.left(g.lastIndexOf(u'/'));
            if (!mine.contains(g))
                mine << g;
        }
    }
    // Inside Flatpak an older-style window reports a process number that means nothing out here, so go by the group's name.
    const QVariantList added = m_programs->installed();
    for (const QVariant &v : added) {
        const QVariantMap a = v.toMap();
        const QString id = a.value(u"id"_s).toString(), pak = a.value(u"flatpak"_s).toString();
        if (pak.isEmpty() || !out.contains(id))
            continue;
        if (slice.isEmpty())
            slice = appSlice();
        QStringList named;
        for (const QString &g : QDir(kRoot + slice).entryList({u"app-flatpak-*.scope"_s}, QDir::Dirs))
            if (unescape(g).startsWith(u"app-flatpak-"_s + pak + u'-'))
                named << slice + u'/' + g;
        if (!named.isEmpty())
            out[id] = named;
    }
    return out;
}

void Share::apply(const QHash<QString, QStringList> &groups)
{
    const QString front = m_frontFirst && m_programs ? m_programs->front() : QString();
    QHash<QString, int> now;
    for (auto it = groups.cbegin(); it != groups.cend(); ++it)
        for (const QString &g : it.value())
            now[g] = weightOf(it.key(), front);
    for (auto it = now.cbegin(); it != now.cend(); ++it) {
        if (m_set.value(it.key(), 100) == it.value())
            continue;
        auto msg = QDBusMessage::createMethodCall(u"org.freedesktop.systemd1"_s, u"/org/freedesktop/systemd1"_s,
                                                  u"org.freedesktop.systemd1.Manager"_s, u"SetUnitProperties"_s);
        msg << it.key().section(u'/', -1) << true
            << QVariant::fromValue(QList<UnitProperty>{{u"CPUWeight"_s, QDBusVariant(QVariant::fromValue(quint64(it.value())))}});
        QDBusConnection::sessionBus().asyncCall(msg);
    }
    m_set = now;
}

void Share::refresh()
{
    const auto all = groups();
    apply(all);
    if (!m_watching)
        return;
    const qint64 at = m_clock.nsecsElapsed() / 1000;
    const double span = m_at ? double(at - m_at) * qMax(1, QThread::idealThreadCount()) : 0;
    const QString front = m_frontFirst ? m_programs->front() : QString();
    QHash<QString, qint64> used;
    double total = 0;
    for (auto it = all.cbegin(); it != all.cend(); ++it)
        total += it.value().isEmpty() ? 0 : weightOf(it.key(), front);
    QStringList ids = all.keys();
    ids.sort();
    QVariantList out;
    for (const QString &id : std::as_const(ids)) {
        double use = 0, memory = 0;
        for (const QString &g : all[id]) {
            const qint64 u = slurp(kRoot + g + u"/cpu.stat"_s).section(u'\n', 0, 0).section(u' ', 1).toLongLong();
            used[g] = u;
            if (span > 0 && m_used.contains(g))
                use += double(u - m_used[g]) / span;
            memory += slurp(kRoot + g + u"/memory.current"_s).trimmed().toDouble();
        }
        const double level = m_levels.value(id, .5).toDouble();
        const bool held = !all[id].isEmpty();
        out << QVariantMap{{u"id"_s, id}, {u"level"_s, level}, {u"part"_s, held && total > 0 ? weightOf(id, front) / total : 0.},
                           {u"use"_s, qBound(0., use, 1.)}, {u"memory"_s, memory}, {u"held"_s, held}};
    }
    m_used = used;
    m_at = at;
    if (out != m_apps) {
        m_apps = out;
        Q_EMIT appsChanged();
    }
}

void Share::setLevel(const QString &id, double level)
{
    level = qBound(0., level, 1.);
    if (std::abs(level - .5) < .04)
        m_levels.remove(id);
    else
        m_levels[id] = level;
    QSettings().setValue(u"share/levels"_s, m_levels);
    refresh();
}

void Share::reset()
{
    m_levels.clear();
    QSettings().remove(u"share/levels"_s);
    refresh();
    Q_EMIT appsChanged();
}

void Share::setFrontFirst(bool on)
{
    if (on == m_frontFirst)
        return;
    m_frontFirst = on;
    QSettings().setValue(u"share/frontFirst"_s, on);
    Q_EMIT frontFirstChanged();
    refresh();
}

void Share::setWatching(bool on)
{
    if (on == m_watching)
        return;
    m_watching = on;
    m_used.clear();
    m_at = 0;
    on ? m_tick.start() : m_tick.stop();
    Q_EMIT watchingChanged();
    if (on)
        refresh();
}
