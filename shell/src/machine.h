#pragma once
#include <QObject>
#include <QTimer>
#include <QVariant>

class Prefs;

// The deeper choices for the system itself: name, time zone, tuning, remote sign-in, services and logs.
// Root never takes orders from here. The choices go into one file of plain words, and /usr/lib/bmcplus/tune, which
// runs as root, only acts on words it knows.
class Machine : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap set READ set NOTIFY changed)                  // what was chosen: {swap, disk, pages, floor, charge, ssh, zone, host, ntp}
    Q_PROPERTY(QVariantMap now MEMBER m_now NOTIFY changed)              // what the system uses this moment
    Q_PROPERTY(QVariantMap can MEMBER m_can NOTIFY changed)              // what this laptop is able to do
    Q_PROPERTY(QVariantList undos READ undos NOTIFY changed)             // [{at, what}] newest first
    Q_PROPERTY(bool skipped READ skipped CONSTANT)                       // tuning was left out because the last start went wrong
    Q_PROPERTY(QVariantList services MEMBER m_services NOTIFY servicesChanged)   // [{unit, name, state, sub, mine, can}]
    Q_PROPERTY(QVariantList logs MEMBER m_logs NOTIFY logsChanged)       // [{at, who, text, level}]
    Q_PROPERTY(QVariantList slow MEMBER m_slow NOTIFY slowChanged)       // [{name, ms}] what took long at the last start
    Q_PROPERTY(QString startTime MEMBER m_startTime NOTIFY slowChanged)
    Q_PROPERTY(QStringList zones READ zones CONSTANT)
    Q_PROPERTY(QString zone READ zone NOTIFY changed)
public:
    explicit Machine(Prefs *prefs, const QString &file = {}, QObject *parent = nullptr);
    QVariantMap set() const { return m_set; }
    QVariantList undos() const;
    bool skipped() const;
    QStringList zones() const;
    QString zone() const;

    Q_INVOKABLE void refresh();
    // Risky ones keep the way back first. Returns a problem, or nothing.
    Q_INVOKABLE QString choose(const QString &key, const QString &value, const QString &what = {});
    Q_INVOKABLE void undo(int index = 0);                                // back to how it was before that change
    Q_INVOKABLE void mark(const QString &what);                          // an undo point by hand
    Q_INVOKABLE void setClock(const QString &iso);                       // when the internet doesn't set it

    Q_INVOKABLE void readServices(bool mine);
    Q_INVOKABLE void service(const QString &unit, const QString &verb, bool mine);
    Q_INVOKABLE void readLogs(const QString &level, const QString &who, bool kernel);
    Q_INVOKABLE void readStart();
    Q_INVOKABLE QString saveLogs();                                      // a file in Documents, or nothing

    Q_INVOKABLE QStringList keys() const;                                // who may sign in from another computer
    Q_INVOKABLE QString addKey(const QString &line);
    Q_INVOKABLE void dropKey(int index);

    static bool fits(const QString &key, const QString &value);
    static QVariantMap read(const QString &text);
    static QString write(const QVariantMap &words);
    static QVariantList readJournal(const QByteArray &lines);
    static bool isKey(const QString &line);
    static const QStringList &helpers();                                 // system services a founder may stop and start

Q_SIGNALS:
    void changed();
    void servicesChanged();
    void logsChanged();
    void slowChanged();
    void failed(const QString &why);

private:
    void keep(const QString &what);
    QString put(const QVariantMap &words);
    Prefs *m_prefs;
    QString m_file;
    QVariantMap m_set, m_now, m_can;
    QVariantList m_services, m_logs, m_slow;
    QString m_startTime;
};
