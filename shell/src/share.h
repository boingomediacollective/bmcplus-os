#pragma once
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <QVariant>

class Programs;

// Decides which open app the processor works for first. Every app runs in a group of its own, and the
// system gives each group its part when several want the processor at once. An app alone still gets all of it.
class Share : public QObject {
    Q_OBJECT
    // [{id, level: 0..1, part: 0..1 when everything is busy, use: 0..1 right now, memory: bytes, held}]
    Q_PROPERTY(QVariantList apps MEMBER m_apps NOTIFY appsChanged)
    Q_PROPERTY(bool frontFirst READ frontFirst WRITE setFrontFirst NOTIFY frontFirstChanged)
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY watchingChanged)   // measures only while someone looks
    Q_PROPERTY(bool changedByHand READ changedByHand NOTIFY appsChanged)
public:
    explicit Share(Programs *programs, QObject *parent = nullptr);
    bool frontFirst() const { return m_frontFirst; }
    void setFrontFirst(bool on);
    bool watching() const { return m_watching; }
    void setWatching(bool on);
    bool changedByHand() const { return !m_levels.isEmpty(); }
    Q_INVOKABLE void setLevel(const QString &id, double level);   // 0 last, 0.5 normal, 1 first
    Q_INVOKABLE void reset();

    static int weight(double level, bool front);
    // The systemd group a process belongs to, from the text of /proc/PID/cgroup, or nothing if it isn't an app's own.
    static QString groupOf(const QString &cgroup);
    static QString unescape(const QString &unit);
    static QString appSlice();                                    // where the groups of this person's apps are
    QHash<QString, QStringList> groups() const;                   // app id -> its groups
    void setPushed(const QSet<QString> &ids);                     // these count three times too, wherever their window is

Q_SIGNALS:
    void appsChanged();
    void frontFirstChanged();
    void watchingChanged();

private:
    void refresh();
    int weightOf(const QString &id, const QString &front) const;
    void apply(const QHash<QString, QStringList> &groups);

    Programs *m_programs;
    QTimer m_soon, m_later, m_tick;
    QElapsedTimer m_clock;
    QHash<QString, qint64> m_used;                                // group -> microseconds of work so far
    qint64 m_at = 0;
    QHash<QString, int> m_set;                                    // group -> weight it was given
    QVariantMap m_levels;
    QSet<QString> m_pushed;
    QVariantList m_apps;
    bool m_frontFirst = true, m_watching = false;
};
