#pragma once
#include <KCalendarCore/MemoryCalendar>
#include <QDate>
#include <QObject>
#include <QVariant>

// The Calendar app's own events, kept in one ordinary calendar file (.ics) that other calendars can read too.
class Dates : public QObject {
    Q_OBJECT
    Q_PROPERTY(int edition MEMBER m_edition NOTIFY changed)           // goes up with every change
public:
    explicit Dates(QObject *parent = nullptr, const QString &file = {});

    // Every time an event happens between two days, repeats included, in order:
    // {id, title, place, notes, from, to, whole, color, repeat, until, remind, day}
    Q_INVOKABLE QVariantList between(const QDate &from, const QDate &to) const;
    Q_INVOKABLE QVariantMap event(const QString &id) const;           // as it was made, for editing
    // The same fields. repeat: "", day, week, weekdays, month or year. remind: minutes before, or -1. Returns a problem, or nothing.
    Q_INVOKABLE QString put(const QVariantMap &event);
    Q_INVOKABLE void drop(const QString &id);
    Q_INVOKABLE void skip(const QString &id, const QDateTime &from);  // just this one of a repeating event
    Q_INVOKABLE QString bringIn(const QString &path);                 // adds every event in an .ics file
    Q_INVOKABLE QString sendOut(const QString &path) const;
    Q_INVOKABLE QVariantList find(const QString &text) const;
    int lastBrought() const { return m_brought; }
    Q_PROPERTY(int brought READ lastBrought NOTIFY changed)

    QVariantList reminders(const QDateTime &from, const QDateTime &to) const;   // {id, title, at}

Q_SIGNALS:
    void changed();

private:
    static QVariantMap show(const KCalendarCore::Event::Ptr &e, const QDateTime &from);
    void fresh();
    QString save();
    KCalendarCore::MemoryCalendar::Ptr m_all;
    QString m_file;
    int m_edition = 0, m_brought = 0;
    bool m_damaged = false;
};
