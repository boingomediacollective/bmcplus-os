#pragma once
#include <QDateTime>
#include <QObject>
#include <QTimer>
#include <QVariant>
#include <functional>

// Alarms, timers and the stopwatch, and the reminders the calendar asks for. This is the one part of the everyday
// apps that keeps going with every window closed. It sleeps until something is due.
class Alarms : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList alarms READ alarms NOTIFY changed)        // {id, hour, minute, days: [0..6, Sunday first], name, on, next}
    Q_PROPERTY(QVariantList timers READ timers NOTIFY changed)        // {id, name, length, ends (ms) or left (ms) while it waits}
    Q_PROPERTY(QVariantMap ringing READ ringing NOTIFY ringingChanged) // {id, kind: alarm | timer | reminder, title, at}, or empty
    Q_PROPERTY(QVariantMap watch READ watch NOTIFY changed)           // stopwatch: {going, from (ms), held (ms), laps}
    Q_PROPERTY(bool wakes READ wakes WRITE setWakes NOTIFY changed)   // wake the laptop from sleep for them
    Q_PROPERTY(QStringList cities READ cities WRITE setCities NOTIFY changed)
public:
    // `lock` keeps the lock screen told about what rings; `wake` is where the system reads when to wake up.
    explicit Alarms(QObject *parent = nullptr, const QString &file = {}, const QString &lock = {}, const QString &wake = {});
    QVariantList alarms() const;
    QVariantList timers() const;
    QVariantMap ringing() const { return m_ringing.isEmpty() ? QVariantMap() : m_ringing.first(); }
    QVariantMap watch() const { return m_watch; }
    bool wakes() const { return m_wakes; }
    void setWakes(bool on);
    QStringList cities() const { return m_cities; }
    void setCities(const QStringList &c);

    Q_INVOKABLE void setAlarm(const QVariantMap &alarm);              // without an id it is a new one
    Q_INVOKABLE void dropAlarm(const QString &id);
    Q_INVOKABLE QString startTimer(int seconds, const QString &name);
    Q_INVOKABLE void holdTimer(const QString &id);                    // pause, or go on
    Q_INVOKABLE void dropTimer(const QString &id);
    Q_INVOKABLE void stop();                                          // what rings now
    Q_INVOKABLE void snooze(int minutes = 9);
    Q_INVOKABLE void flipWatch();
    Q_INVOKABLE void lap();
    Q_INVOKABLE void resetWatch();
    Q_INVOKABLE QVariantMap timeIn(const QString &zone) const;        // {name, place, time (ms as if local), ahead (minutes)}
    Q_INVOKABLE QStringList findZones(const QString &text) const;
    void setReminders(const QVariantList &soon);                      // {id, title, at (ms)}, from the calendar

    static QDateTime next(const QVariantMap &alarm, const QDateTime &after);
    std::function<QDateTime()> clock = [] { return QDateTime::currentDateTime(); };

public Q_SLOTS:
    void check();                                                     // also after sleep and when the clock is set

Q_SIGNALS:
    void changed();
    void ringingChanged();
    void missed(const QString &title, const QDateTime &at);           // the laptop was off or asleep

private:
    void ring(const QVariantMap &what, const QDateTime &now);
    void tell();
    void save();
    void load();
    void plan();
    QString freshId();
    QString m_file, m_lock, m_wake;
    QVariantList m_alarms, m_timers, m_reminders, m_snoozed;
    QList<QVariantMap> m_ringing;
    QVariantMap m_watch;
    QStringList m_cities;
    QDateTime m_seen;                                                 // everything up to here was dealt with
    QTimer m_timer;
    bool m_wakes = true;
};
