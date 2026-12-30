#pragma once
#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusUnixFileDescriptor>
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <QVariant>

class Programs;
class Share;
class System;

// Looks after the work on the laptop by itself: gives editing apps a push, pauses idle apps when memory runs
// low, and lets an export, upload or live finish before a closed lid puts the laptop to sleep.
class Care : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString lid READ lid WRITE setLid NOTIFY chosen)       // "busy": sleep, but finish work first when plugged in; "sleep"; "stay"
    Q_PROPERTY(bool boost READ boost WRITE setBoost NOTIFY chosen)
    Q_PROPERTY(bool pauses READ pauses WRITE setPauses NOTIFY chosen)
    Q_PROPERTY(QVariantList busy READ busy NOTIFY changed)            // what keeps the laptop awake: [{name, what}]
    Q_PROPERTY(QStringList paused READ paused NOTIFY changed)         // app ids
    Q_PROPERTY(bool boosting READ boosting NOTIFY changed)
public:
    struct App {
        QString id;
        double cores = 0, memory = 0;   // processor cores in use, bytes
        qint64 away = 0;                // milliseconds since it was in front
        bool front = false, busy = false, paused = false, editor = false;
        QStringList groups = {};
    };

    Care(Programs *programs, Share *share, System *system, QObject *parent = nullptr);
    ~Care() override;
    QString lid() const { return m_lid; }
    void setLid(const QString &lid);
    bool boost() const { return m_boost; }
    void setBoost(bool on);
    bool pauses() const { return m_pauses; }
    void setPauses(bool on);
    QVariantList busy() const { return m_busy; }
    QStringList paused() const { return m_paused.keys(); }
    bool boosting() const { return m_boosting; }

    // Any part of bmcOS can say it is in the middle of something that sleep would spoil. No words means it's done.
    Q_INVOKABLE void hold(const QString &key, const QString &what, const QString &name = {});

    static bool isEditor(const QString &id, const QString &flatpak, const QString &name);
    static bool staysAwake(const QString &lid, bool plugged, bool busy);
    static bool isLow(double available, double total, double pressure);
    static QString pick(const QList<App> &apps, bool networkBusy);    // the app to pause next, or nothing
    static bool onlyPlays(const QString &reason);                     // music or a video, which a closed lid may stop

    // For the two D-Bus services below.
    uint ask(const QString &app, const QString &why, const QString &sender, bool sleep);
    void drop(uint cookie, const QString &sender);
    bool asked() const { return !m_asks.isEmpty(); }

Q_SIGNALS:
    void chosen();
    void changed();
    void tight(const QString &id, double memory);                     // pausing wasn't enough; id is the largest app that may close, or empty
    void closedAwake();                                               // the lid is closed and work goes on, so lock

private:
    struct Ask {
        QString app, why, sender, group;
    };
    void look();
    QList<App> apps();
    void keepAwake(bool on);
    void lookAtMemory(const QList<App> &apps);
    void pause(const App &app);
    void wake(const QString &id);
    void wakeAll();
    void unit(const char *method, const QString &group);

    Programs *m_programs;
    Share *m_share;
    System *m_system;
    QTimer m_tick;
    QElapsedTimer m_clock;
    qint64 m_at = 0, m_warned = -1;
    QHash<QString, qint64> m_used, m_seen;                            // group -> microseconds; app -> last in front
    QHash<QString, int> m_effort;                                     // app -> how long it has been working hard
    QHash<QString, QVariantMap> m_holds;
    QHash<uint, Ask> m_asks;
    uint m_cookie = 0;
    QHash<QString, QStringList> m_paused;                             // app -> its groups
    QDBusUnixFileDescriptor m_lock;
    bool m_asking = false, m_want = false, m_told = false;
    qint64 m_sent = -1, m_got = 0;
    int m_uploading = 0, m_lowFor = 0;
    bool m_networkBusy = false;
    QVariantList m_busy;
    QString m_lid;
    bool m_boost = true, m_pauses = true, m_boosting = false;
};

// The two names under which apps ask a desktop not to sleep. Browsers use the first, and Flatpak apps such as OBS
// reach the second through the desktop portal.
class AwakeForBrowsers : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.PowerManagement.Inhibit")
public:
    explicit AwakeForBrowsers(Care *care) : QObject(care), m_care(care) {}
public Q_SLOTS:
    uint Inhibit(const QString &app, const QString &reason) { return m_care->ask(app, reason, message().service(), true); }
    void UnInhibit(uint cookie) { m_care->drop(cookie, message().service()); }
    bool HasInhibit() { return m_care->asked(); }
private:
    Care *m_care;
};
class AwakeForApps : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.Solid.PowerManagement.PolicyAgent")
public:
    explicit AwakeForApps(Care *care) : QObject(care), m_care(care) {}
public Q_SLOTS:
    // Bit 0 is "don't sleep". The others are about the screen only.
    uint AddInhibition(uint types, const QString &app, const QString &reason) { return m_care->ask(app, reason, message().service(), types & 1); }
    void ReleaseInhibition(uint cookie) { m_care->drop(cookie, message().service()); }
private:
    Care *m_care;
};
