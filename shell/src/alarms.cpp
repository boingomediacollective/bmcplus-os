#include "alarms.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimeZone>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace {
constexpr qint64 kLate = 10 * 60;            // later than this, say it was missed instead of ringing
qint64 ms(const QDateTime &t) { return t.toMSecsSinceEpoch(); }
}

Alarms::Alarms(QObject *parent, const QString &file, const QString &lock, const QString &wake)
    : QObject(parent)
    , m_file(file.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc/clock.json"_s : file)
    , m_lock(lock.isEmpty() ? qEnvironmentVariable("XDG_RUNTIME_DIR") + u"/bmc-ringing"_s : lock)
    , m_wake(wake.isEmpty() ? u"/run/bmcplus/wake"_s : wake)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &Alarms::check);
    QFile::remove(m_lock);
    load();
    QTimer::singleShot(0, this, &Alarms::check);
}

QDateTime Alarms::next(const QVariantMap &a, const QDateTime &after)
{
    const QTime at(a[u"hour"_s].toInt(), a[u"minute"_s].toInt());
    const QVariantList days = a[u"days"_s].toList();
    if (!at.isValid())
        return {};
    for (int i = 0; i < 9; ++i) {
        const QDate d = after.date().addDays(i);
        if (!days.isEmpty() && !std::any_of(days.begin(), days.end(), [&](const QVariant &v) { return v.toInt() == d.dayOfWeek() % 7; }))
            continue;
        // When the clocks change, an hour can be missing. It then rings at the first minute after.
        const QDateTime t(d, at, QDateTime::TransitionResolution::RelativeToBefore);
        if (t > after)
            return t;
    }
    return {};
}

QVariantList Alarms::alarms() const
{
    QVariantList out;
    const QDateTime now = clock();
    for (const QVariant &v : m_alarms) {
        QVariantMap a = v.toMap();
        a[u"next"_s] = a[u"on"_s].toBool() ? double(ms(next(a, now))) : 0.;
        out << a;
    }
    std::stable_sort(out.begin(), out.end(), [](const QVariant &x, const QVariant &y) {
        const auto t = [](const QVariant &v) { return v.toMap()[u"hour"_s].toInt() * 60 + v.toMap()[u"minute"_s].toInt(); };
        return t(x) < t(y);
    });
    return out;
}

QVariantList Alarms::timers() const { return m_timers; }

QString Alarms::freshId()
{
    static int n = 0;
    return QString::number(ms(clock()), 36) + u'-' + QString::number(++n);
}

void Alarms::setAlarm(const QVariantMap &in)
{
    check();   // a new alarm only counts from now on
    QVariantMap a{{u"id"_s, in[u"id"_s].toString()}, {u"hour"_s, qBound(0, in[u"hour"_s].toInt(), 23)}, {u"minute"_s, qBound(0, in[u"minute"_s].toInt(), 59)},
                  {u"name"_s, in[u"name"_s].toString().simplified().left(80)}, {u"on"_s, in.value(u"on"_s, true).toBool()}};
    QVariantList days;
    for (const QVariant &d : in[u"days"_s].toList())
        if (const int n = d.toInt(); n >= 0 && n < 7 && !days.contains(n))
            days << n;
    std::sort(days.begin(), days.end(), [](const QVariant &x, const QVariant &y) { return x.toInt() < y.toInt(); });
    a[u"days"_s] = days;
    bool found = false;
    for (QVariant &v : m_alarms)
        if (v.toMap()[u"id"_s] == a[u"id"_s]) {
            v = a;
            found = true;
        }
    if (!found) {
        a[u"id"_s] = freshId();
        m_alarms << a;
    }
    save();
}

void Alarms::dropAlarm(const QString &id)
{
    m_alarms.removeIf([&](const QVariant &v) { return v.toMap()[u"id"_s] == id; });
    m_snoozed.removeIf([&](const QVariant &v) { return v.toMap()[u"id"_s] == id; });
    save();
}

QString Alarms::startTimer(int seconds, const QString &name)
{
    if (seconds < 1)
        return {};
    seconds = qMin(seconds, 99 * 3600 + 59 * 60 + 59);
    const QString id = freshId();
    m_timers << QVariantMap{{u"id"_s, id}, {u"name"_s, name.simplified().left(80)}, {u"length"_s, seconds}, {u"ends"_s, double(ms(clock()) + seconds * 1000LL)}};
    save();
    return id;
}

void Alarms::holdTimer(const QString &id)
{
    for (QVariant &v : m_timers) {
        QVariantMap t = v.toMap();
        if (t[u"id"_s] != id)
            continue;
        if (t.contains(u"ends"_s)) {
            t[u"left"_s] = double(qMax(0LL, t.take(u"ends"_s).toLongLong() - ms(clock())));
        } else {
            t[u"ends"_s] = double(ms(clock()) + t.take(u"left"_s).toLongLong());
        }
        v = t;
    }
    save();
}

void Alarms::dropTimer(const QString &id)
{
    m_timers.removeIf([&](const QVariant &v) { return v.toMap()[u"id"_s] == id; });
    save();
}

void Alarms::setReminders(const QVariantList &soon)
{
    if (soon == m_reminders)
        return;
    check();
    m_reminders = soon;
    plan();
}

void Alarms::check()
{
    const QDateTime now = clock();
    if (!m_seen.isValid() || m_seen > now)      // the first start ever, or the clock was set back
        m_seen = now;
    const QDateTime from = m_seen;
    m_seen = now;
    bool touched = false;
    const auto due = [&](const QDateTime &t) { return t.isValid() && t > from && t <= now; };

    for (QVariant &v : m_alarms) {
        QVariantMap a = v.toMap();
        const QDateTime t = next(a, from);
        if (!a[u"on"_s].toBool() || !due(t))
            continue;
        ring({{u"id"_s, a[u"id"_s]}, {u"kind"_s, u"alarm"_s}, {u"title"_s, a[u"name"_s].toString().isEmpty() ? tr("Alarm") : a[u"name"_s]}, {u"at"_s, double(ms(t))}}, now);
        if (a[u"days"_s].toList().isEmpty())
            a[u"on"_s] = false;
        v = a;
        touched = true;
    }
    for (qsizetype i = m_timers.size() - 1; i >= 0; --i) {
        const QVariantMap t = m_timers[i].toMap();
        if (!t.contains(u"ends"_s) || t[u"ends"_s].toLongLong() > ms(now))
            continue;
        ring({{u"id"_s, t[u"id"_s]}, {u"kind"_s, u"timer"_s}, {u"title"_s, t[u"name"_s].toString().isEmpty() ? tr("Time’s up") : t[u"name"_s]}, {u"at"_s, t[u"ends"_s]}}, now);
        m_timers.removeAt(i);
        touched = true;
    }
    for (qsizetype i = m_snoozed.size() - 1; i >= 0; --i) {
        QVariantMap s = m_snoozed[i].toMap();
        if (s[u"at"_s].toLongLong() > ms(now))
            continue;
        ring(s, now);
        m_snoozed.removeAt(i);
        touched = true;
    }
    for (const QVariant &v : std::as_const(m_reminders)) {
        QVariantMap r = v.toMap();
        if (due(QDateTime::fromMSecsSinceEpoch(r[u"at"_s].toLongLong()))) {
            r[u"kind"_s] = u"reminder"_s;
            ring(r, now);
            touched = true;
        }
    }
    if (touched)
        save();
    else
        plan();
}

void Alarms::ring(const QVariantMap &what, const QDateTime &now)
{
    const QDateTime at = QDateTime::fromMSecsSinceEpoch(what[u"at"_s].toLongLong());
    if (at.secsTo(now) > kLate) {
        Q_EMIT missed(what[u"title"_s].toString(), at);
        return;
    }
    m_ringing << what;
    if (m_ringing.size() == 1)
        tell();
}

// The lock screen is another program, so it reads what rings from a small file only this person can open.
void Alarms::tell()
{
    if (m_ringing.isEmpty()) {
        QFile::remove(m_lock);
    } else if (QSaveFile f(m_lock); f.open(QIODevice::WriteOnly)) {
        f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
        f.write(ringing()[u"kind"_s].toString() == u"alarm"_s ? "alarm" : ringing()[u"kind"_s].toString() == u"timer"_s ? "timer" : "reminder");
        f.commit();
    }
    Q_EMIT ringingChanged();
}

void Alarms::stop()
{
    if (m_ringing.isEmpty())
        return;
    m_ringing.removeFirst();
    tell();
}

void Alarms::snooze(int minutes)
{
    if (m_ringing.isEmpty())
        return;
    QVariantMap r = m_ringing.takeFirst();
    r[u"at"_s] = double(ms(clock().addSecs(qBound(1, minutes, 60) * 60)));
    m_snoozed << r;
    tell();
    save();
}

void Alarms::flipWatch()
{
    const bool going = m_watch[u"going"_s].toBool();
    if (going)
        m_watch[u"held"_s] = m_watch[u"held"_s].toDouble() + double(ms(clock())) - m_watch[u"from"_s].toDouble();
    else
        m_watch[u"from"_s] = double(ms(clock()));
    m_watch[u"going"_s] = !going;
    save();
}

void Alarms::lap()
{
    if (!m_watch[u"going"_s].toBool())
        return;
    QVariantList laps = m_watch[u"laps"_s].toList();
    if (laps.size() < 999)
        laps << m_watch[u"held"_s].toDouble() + double(ms(clock())) - m_watch[u"from"_s].toDouble();
    m_watch[u"laps"_s] = laps;
    save();
}

void Alarms::resetWatch()
{
    m_watch = {{u"going"_s, false}, {u"from"_s, 0.}, {u"held"_s, 0.}, {u"laps"_s, QVariantList{}}};
    save();
}

void Alarms::setWakes(bool on)
{
    if (on == m_wakes)
        return;
    m_wakes = on;
    save();
}

void Alarms::setCities(const QStringList &c)
{
    m_cities.clear();
    for (const QString &z : c)
        if (QTimeZone(z.toUtf8()).isValid() && !m_cities.contains(z) && m_cities.size() < 40)
            m_cities << z;
    save();
}

QVariantMap Alarms::timeIn(const QString &zone) const
{
    const QTimeZone z(zone.toUtf8());
    if (!z.isValid())
        return {};
    const QDateTime now = clock(), there = now.toTimeZone(z);
    QString city = zone.section(u'/', -1), place = zone.section(u'/', 0, 0);
    city.replace(u'_', u' ');
    place.replace(u'_', u' ');
    return {{u"name"_s, city}, {u"place"_s, place}, {u"time"_s, QDateTime(there.date(), there.time())}, {u"ahead"_s, (there.offsetFromUtc() - now.offsetFromUtc()) / 60}};
}

QStringList Alarms::findZones(const QString &text) const
{
    QString t = text.simplified();
    t.replace(u' ', u'_');
    QStringList first, rest;
    if (t.isEmpty())
        return {};
    for (const QByteArray &raw : QTimeZone::availableTimeZoneIds()) {
        const QString z = QString::fromLatin1(raw);
        if (!z.contains(u'/') || z.startsWith(u"Etc/") || z.startsWith(u"SystemV/") || z.startsWith(u"posix") || z.startsWith(u"right"))
            continue;
        const QString city = z.section(u'/', -1);
        if (city.startsWith(t, Qt::CaseInsensitive))
            first << z;
        else if (z.contains(t, Qt::CaseInsensitive))
            rest << z;
    }
    return (first + rest).mid(0, 30);
}

void Alarms::plan()
{
    const QDateTime now = clock();
    qint64 soon = -1;
    const auto at = [&](qint64 t) { if (t > 0 && (soon < 0 || t < soon)) soon = t; };
    for (const QVariant &v : std::as_const(m_alarms))
        if (v.toMap()[u"on"_s].toBool())
            if (const QDateTime t = next(v.toMap(), m_seen.isValid() ? m_seen : now); t.isValid())
                at(ms(t));
    for (const QVariant &v : std::as_const(m_timers))
        at(v.toMap()[u"ends"_s].toLongLong());
    for (const QVariant &v : std::as_const(m_snoozed))
        at(v.toMap()[u"at"_s].toLongLong());
    for (const QVariant &v : std::as_const(m_reminders))
        if (const qint64 t = v.toMap()[u"at"_s].toLongLong(); t > ms(now))
            at(t);
    if (soon < 0)
        m_timer.stop();
    else   // never longer than a minute, because the clock can be set and the laptop can sleep in between
        m_timer.start(int(qBound(0LL, soon - ms(now), 60000LL)));

    // The system wakes the laptop shortly before. It accepts only a number of seconds, or 0 for no.
    if (QFile f(m_wake); f.exists()) {
        const QByteArray want = QByteArray::number(m_wakes && soon > 0 ? soon / 1000 : 0) + '\n';
        if (f.open(QIODevice::ReadOnly) && f.readAll() != want) {
            f.close();
            if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
                f.write(want);
        }
    }
}

void Alarms::save()
{
    QDir().mkpath(QFileInfo(m_file).path());
    if (QSaveFile f(m_file); f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject{{u"alarms"_s, QJsonArray::fromVariantList(m_alarms)}, {u"timers"_s, QJsonArray::fromVariantList(m_timers)},
                                          {u"snoozed"_s, QJsonArray::fromVariantList(m_snoozed)}, {u"watch"_s, QJsonObject::fromVariantMap(m_watch)},
                                          {u"cities"_s, QJsonArray::fromStringList(m_cities)}, {u"wakes"_s, m_wakes}, {u"seen"_s, double(ms(m_seen))}}).toJson());
        f.commit();
    }
    plan();
    Q_EMIT changed();
}

void Alarms::load()
{
    m_watch = {{u"going"_s, false}, {u"from"_s, 0.}, {u"held"_s, 0.}, {u"laps"_s, QVariantList{}}};
    QFile f(m_file);
    if (!f.open(QIODevice::ReadOnly)) {
        m_cities = {u"America/Los_Angeles"_s, u"America/New_York"_s, u"Europe/London"_s, u"Asia/Tokyo"_s};
        return;
    }
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    m_alarms = o[u"alarms"].toArray().toVariantList();
    m_timers = o[u"timers"].toArray().toVariantList();
    m_snoozed = o[u"snoozed"].toArray().toVariantList();
    if (o[u"watch"].isObject())
        m_watch = o[u"watch"].toObject().toVariantMap();
    for (const QJsonValue &c : o[u"cities"].toArray())
        m_cities << c.toString();
    m_wakes = o[u"wakes"].toBool(true);
    if (const double seen = o[u"seen"].toDouble(); seen > 0)
        m_seen = QDateTime::fromMSecsSinceEpoch(qint64(seen));
}
