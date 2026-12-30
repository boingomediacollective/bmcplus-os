#include "dates.h"
#include <KCalendarCore/ICalFormat>
#include <KCalendarCore/OccurrenceIterator>
#include <QBitArray>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimeZone>
#include <algorithm>

using namespace Qt::StringLiterals;
using namespace KCalendarCore;

namespace {
QTimeZone here() { return QTimeZone::systemTimeZone(); }

QString repeatOf(const Event::Ptr &e)
{
    if (!e->recurs())
        return {};
    const auto *r = e->recurrence();
    switch (r->recurrenceType()) {
    case Recurrence::rDaily: return u"day"_s;
    case Recurrence::rWeekly: return r->days().count(true) > 1 ? u"weekdays"_s : u"week"_s;
    case Recurrence::rMonthlyDay:
    case Recurrence::rMonthlyPos: return u"month"_s;
    case Recurrence::rYearlyMonth:
    case Recurrence::rYearlyDay:
    case Recurrence::rYearlyPos: return u"year"_s;
    default: return u"other"_s;
    }
}
}

Dates::Dates(QObject *parent, const QString &file)
    : QObject(parent), m_file(file.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc/calendar.ics"_s : file)
{
    fresh();
    if (QFile f(m_file); f.open(QIODevice::ReadOnly)) {
        const QByteArray raw = f.readAll();
        ICalFormat format;
        if (!raw.trimmed().isEmpty() && !format.fromRawString(m_all, raw)) {
            // Keep a file that can't be read, instead of writing over it.
            fresh();
            const QString aside = m_file + u".damaged"_s;
            QFile::remove(aside);
            m_damaged = !QFile::copy(m_file, aside);
        }
    }
}

void Dates::fresh() { m_all = MemoryCalendar::Ptr::create(here()); }

QVariantMap Dates::show(const Event::Ptr &e, const QDateTime &start)
{
    const bool whole = e->allDay();
    const QDateTime from = whole ? QDateTime(start.date(), QTime(0, 0)) : start.toLocalTime();
    // A whole-day event ends on its last day, that day included.
    const QDateTime to = whole ? QDateTime(start.date().addDays(e->dtStart().date().daysTo(e->dtEnd().date())), QTime(0, 0))
                               : from.addSecs(e->dtStart().secsTo(e->dtEnd()));
    int remind = -1;
    for (const Alarm::Ptr &a : e->alarms())
        if (a->enabled())
            remind = int(-a->startOffset().asSeconds() / 60);
    return {{u"id"_s, e->uid()}, {u"title"_s, e->summary()}, {u"place"_s, e->location()}, {u"notes"_s, e->description()}, {u"from"_s, from}, {u"to"_s, to}, {u"whole"_s, whole},
            {u"color"_s, e->color()}, {u"repeat"_s, repeatOf(e)}, {u"until"_s, e->recurs() && e->recurrence()->duration() == 0 ? e->recurrence()->endDate() : QDate()}, {u"remind"_s, remind},
            {u"day"_s, from.date()}};
}

QVariantList Dates::between(const QDate &from, const QDate &to) const
{
    QVariantList out;
    // Look a little earlier too, for events that started before and are still going.
    OccurrenceIterator it(*m_all, QDateTime(from.addDays(-31), QTime(0, 0)), QDateTime(to, QTime(23, 59, 59)));
    while (it.hasNext() && out.size() < 5000) {
        it.next();
        const Event::Ptr e = it.incidence().dynamicCast<Event>();
        if (!e)
            continue;
        const QVariantMap m = show(e, it.occurrenceStartDate());
        const QDateTime start = m[u"from"_s].toDateTime(), end = m[u"to"_s].toDateTime();
        // Something that ends at midnight doesn't touch the next day.
        const QDate last = !m[u"whole"_s].toBool() && end > start ? end.addMSecs(-1).date() : end.date();
        if (last >= from && start.date() <= to)
            out << m;
    }
    std::stable_sort(out.begin(), out.end(), [](const QVariant &x, const QVariant &y) {
        const QVariantMap a = x.toMap(), b = y.toMap();
        if (a[u"day"_s] == b[u"day"_s] && a[u"whole"_s] != b[u"whole"_s])
            return a[u"whole"_s].toBool();
        return a[u"from"_s].toDateTime() < b[u"from"_s].toDateTime();
    });
    return out;
}

QVariantMap Dates::event(const QString &id) const
{
    const Event::Ptr e = m_all->event(id);
    return e ? show(e, e->dtStart()) : QVariantMap();
}

QString Dates::put(const QVariantMap &in)
{
    const QString title = in[u"title"_s].toString().simplified();
    const QDateTime from = in[u"from"_s].toDateTime(), to = in[u"to"_s].toDateTime();
    const bool whole = in[u"whole"_s].toBool();
    if (title.isEmpty())
        return tr("Give it a name.");
    if (!from.isValid() || !to.isValid())
        return tr("Check the date and time.");
    if (whole ? to.date() < from.date() : to < from)
        return tr("It ends before it starts.");
    Event::Ptr e = m_all->event(in[u"id"_s].toString());
    const bool fresh = !e;
    if (fresh)
        e = Event::Ptr::create();
    const QString was = fresh ? QString() : repeatOf(e);
    e->setSummary(title.left(300));
    e->setLocation(in[u"place"_s].toString().left(500));
    e->setDescription(in[u"notes"_s].toString().left(20000));
    e->setColor(in[u"color"_s].toString().left(20));
    e->setAllDay(whole);
    e->setDtStart(whole ? QDateTime(from.date(), QTime(0, 0)) : from.toTimeZone(here()));
    e->setDtEnd(whole ? QDateTime(to.date(), QTime(0, 0)) : to.toTimeZone(here()));
    const QString repeat = in[u"repeat"_s].toString();
    const QDate until = in[u"until"_s].toDate();
    // "other" is a rule from another calendar that this app can't edit, so it stays as it is.
    if (repeat != u"other"_s || was != u"other"_s) {
        e->clearRecurrence();
        auto *r = e->recurrence();
        if (repeat == u"day"_s)
            r->setDaily(1);
        else if (repeat == u"week"_s || repeat == u"weekdays"_s) {
            QBitArray days(7);
            if (repeat == u"week"_s)
                days.setBit(from.date().dayOfWeek() - 1);
            else
                days.fill(true, 0, 5);
            r->setWeekly(1, days);
        } else if (repeat == u"month"_s) {
            r->setMonthly(1);
            r->addMonthlyDate(short(from.date().day()));
        } else if (repeat == u"year"_s)
            r->setYearly(1);
        if (!repeat.isEmpty() && until.isValid()) {
            if (until < from.date())
                return tr("It stops repeating before it starts.");
            r->setEndDate(until);
        }
    }
    e->clearAlarms();
    if (const int before = in.value(u"remind"_s, -1).toInt(); before >= 0) {
        const Alarm::Ptr a = e->newAlarm();
        a->setDisplayAlarm(e->summary());
        a->setStartOffset(Duration(-before * 60));
        a->setEnabled(true);
    }
    if (fresh)
        m_all->addEvent(e);
    return save();
}

void Dates::drop(const QString &id)
{
    if (const Event::Ptr e = m_all->event(id)) {
        m_all->deleteEventInstances(e);
        m_all->deleteEvent(e);
        save();
    }
}

void Dates::skip(const QString &id, const QDateTime &from)
{
    const Event::Ptr e = m_all->event(id);
    if (!e || !e->recurs())
        return drop(id);
    if (e->allDay())
        e->recurrence()->addExDate(from.date());
    else
        e->recurrence()->addExDateTime(from);
    save();
}

QString Dates::bringIn(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > 32 * 1024 * 1024)
        return tr("That file couldn’t be opened.");
    const MemoryCalendar::Ptr other = MemoryCalendar::Ptr::create(here());
    ICalFormat format;
    if (!format.fromRawString(other, f.readAll()))
        return tr("That isn’t a calendar file, or it’s damaged.");
    m_brought = 0;
    for (const Event::Ptr &e : other->rawEvents()) {
        // The same event from the same file takes the place of the older one.
        if (const Event::Ptr old = m_all->event(e->uid(), e->recurrenceId()))
            m_all->deleteEvent(old);
        const Event::Ptr copy(e->clone());
        // Alarms in a file from somebody else may name programs to run or people to write to. Only plain reminders stay.
        int before = -1;
        for (const Alarm::Ptr &a : copy->alarms())
            if (a->type() == Alarm::Display || a->type() == Alarm::Audio)
                before = int(-a->startOffset().asSeconds() / 60);
        copy->clearAlarms();
        if (before >= 0) {
            const Alarm::Ptr a = copy->newAlarm();
            a->setDisplayAlarm(copy->summary());
            a->setStartOffset(Duration(-before * 60));
            a->setEnabled(true);
        }
        if (m_all->addEvent(copy))
            ++m_brought;
    }
    return m_brought ? save() : tr("There are no events in that file.");
}

QString Dates::sendOut(const QString &path) const
{
    ICalFormat format;
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(format.toString(m_all.staticCast<Calendar>()).toUtf8()) < 0 || !f.commit())
        return tr("It couldn’t be saved there. %1").arg(f.errorString());
    return {};
}

QVariantList Dates::find(const QString &text) const
{
    QVariantList out;
    const QString t = text.simplified();
    if (t.isEmpty())
        return out;
    const QDateTime now = QDateTime::currentDateTime();
    for (const Event::Ptr &e : m_all->rawEvents()) {
        if (!e->summary().contains(t, Qt::CaseInsensitive) && !e->location().contains(t, Qt::CaseInsensitive) && !e->description().contains(t, Qt::CaseInsensitive))
            continue;
        QDateTime at = e->dtStart();
        if (e->recurs())
            if (const QDateTime next = e->recurrence()->getNextDateTime(now); next.isValid())
                at = next;
        out << show(e, at);
    }
    std::sort(out.begin(), out.end(), [](const QVariant &x, const QVariant &y) { return x.toMap()[u"from"_s].toDateTime() > y.toMap()[u"from"_s].toDateTime(); });
    return out.mid(0, 100);
}

QVariantList Dates::reminders(const QDateTime &from, const QDateTime &to) const
{
    QVariantList out;
    for (const QVariant &v : between(from.date(), to.date().addDays(8))) {
        const QVariantMap m = v.toMap();
        const int before = m[u"remind"_s].toInt();
        if (before < 0)
            continue;
        const QDateTime at = m[u"from"_s].toDateTime().addSecs(-before * 60LL);
        if (at > from && at <= to)
            out << QVariantMap{{u"id"_s, m[u"id"_s]}, {u"title"_s, m[u"title"_s]}, {u"at"_s, double(at.toMSecsSinceEpoch())}};
    }
    return out;
}

QString Dates::save()
{
    ++m_edition;
    QString problem;
    if (m_damaged) {
        problem = tr("The old calendar is damaged and couldn’t be set aside, so nothing was saved.");
    } else {
        QDir().mkpath(QFileInfo(m_file).path());
        problem = sendOut(m_file);
    }
    Q_EMIT changed();
    return problem;
}
