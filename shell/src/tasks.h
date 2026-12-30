#pragma once
#include <QHash>
#include <QObject>
#include <QTimer>
#include <QVariant>

class Programs;

// What is running and what it uses, for the Task Manager. It only looks while somebody is watching.
class Tasks : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY watchingChanged)
    Q_PROPERTY(QVariantList apps MEMBER m_apps NOTIFY tick)            // {id, cpu, mem, pids}: apps with a window, and what they started
    Q_PROPERTY(QVariantList all MEMBER m_list NOTIFY tick)             // {pid, name, about, cpu, mem, mine, safe, since}: every program
    Q_PROPERTY(QVariantList diskTrail MEMBER m_diskTrail NOTIFY tick)  // 0..1 of the busiest moment on the line
    Q_PROPERTY(QVariantList netTrail MEMBER m_netTrail NOTIFY tick)
    Q_PROPERTY(double disk MEMBER m_disk NOTIFY tick)                  // bytes a second
    Q_PROPERTY(double net MEMBER m_net NOTIFY tick)
    Q_PROPERTY(int up MEMBER m_up NOTIFY tick)                         // seconds since the laptop started
public:
    struct One {
        int pid = 0, parent = 0;
        uint user = 0;
        qint64 ticks = 0, since = 0, mem = 0;
        double cpu = 0;                                                // 0..1 of the whole processor
        QString name, about;
    };
    explicit Tasks(Programs *programs = nullptr, const QString &root = {}, QObject *parent = nullptr);
    bool watching() const { return m_timer.isActive(); }
    void setWatching(bool on);

    // Asks a program to close, or stops it at once. Returns a problem, or nothing. `since` makes sure it is still the same one.
    Q_INVOKABLE QString end(int pid, qint64 since, bool atOnce);
    Q_INVOKABLE QString endApp(const QString &id, bool atOnce);

    void look(qint64 nowMs);
    QList<One> found() const { return m_found.values(); }
    static bool keepsRunning(const QString &name);                     // the desktop stops without these
    static QHash<QString, QList<int>> gather(const QHash<int, One> &all, const QHash<QString, QList<int>> &windows);

Q_SIGNALS:
    void tick();
    void watchingChanged();

private:
    QByteArray read(const QString &path) const;
    void step(QVariantList &trail, QList<double> &raw, double now);
    Programs *m_programs;
    QString m_root;
    QTimer m_timer;
    QHash<int, One> m_found;
    QHash<QString, QList<int>> m_groups;
    QVariantList m_apps, m_list, m_diskTrail, m_netTrail;
    QList<double> m_diskRaw, m_netRaw;
    double m_disk = 0, m_net = 0;
    qint64 m_at = 0, m_diskWas = -1, m_netWas = -1;
    int m_up = 0;
};
