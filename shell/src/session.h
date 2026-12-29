#pragma once
#include <QDateTime>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QUrl>
#include <functional>

// The one connection to BMC+ that every part of the desktop shares: who is signed in, and a fresh
// key for talking to bmcplus.tv. The password is only ever sent, never kept. The laptop's own
// PIN and lock live in Account and keep working without the internet.
class Session : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool signedIn READ signedIn NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString email READ email NOTIFY changed)
    Q_PROPERTY(QString userId READ userId NOTIFY changed)
    Q_PROPERTY(QString role READ role NOTIFY changed)          // "admin" is a founder
    Q_PROPERTY(QString name READ name NOTIFY changed)
public:
    using Use = std::function<void(const QString &token, const QString &problem)>;

    // `keep` is where the sign-in is kept between restarts; empty keeps it in memory only.
    explicit Session(const QUrl &base = live(), const QString &keep = place(), QObject *parent = nullptr);

    static QUrl live();          // bmcplus.tv's own service, or a pretend one on this computer for tests
    static QByteArray appKey();  // names the app, public by design; the rules on the server do the protecting
    static QString place();

    bool signedIn() const { return !m_refresh.isEmpty(); }
    bool busy() const { return m_busy; }
    QString email() const { return m_email; }
    QString userId() const { return m_id; }
    QString role() const { return m_role; }
    QString name() const { return m_name; }
    QUrl base() const { return m_base; }

    // Ends in entered("") when it worked, or entered(message to show).
    Q_INVOKABLE void signIn(const QString &email, const QString &password);
    Q_INVOKABLE void signOut();
    Q_INVOKABLE void sendReset(const QString &email);   // ends in resetSent("") or resetSent(message)

    // Calls `use` with a key that is good for at least a minute, or with the reason there is none.
    // Nothing is called once `owner` is gone. Ask again for every request instead of keeping the key.
    void withToken(QObject *owner, Use use);

    // Tests only.
    std::function<QDateTime()> clock = [] { return QDateTime::currentDateTimeUtc(); };

Q_SIGNALS:
    void changed();
    void busyChanged();
    void entered(const QString &problem);
    void resetSent(const QString &problem);

private:
    using Done = std::function<void(int status, const QJsonObject &answer)>;
    void send(const QByteArray &verb, const QString &path, const QJsonObject &body, const QString &token, Done done);
    void setBusy(bool on);
    void refresh();
    void forget();
    void save() const;
    void load();

    QNetworkAccessManager m_net;
    QUrl m_base;
    QString m_keep, m_token, m_refresh, m_email, m_id, m_role, m_name;
    QDateTime m_until;
    struct Waiting { QPointer<QObject> owner; Use use; };
    QList<Waiting> m_waiting;
    bool m_busy = false, m_refreshing = false;
    int m_turn = 0;   // answers that belong to an earlier sign-in are dropped
};
