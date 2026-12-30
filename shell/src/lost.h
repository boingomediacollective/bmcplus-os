#pragma once
#include <QFileSystemWatcher>
#include <QJSValue>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <functional>

class Session;

// Whether a founder locked this laptop as lost, and the questions that need the BMC+ password typed again.
// The root service "lost" decides and does everything; this only shows it and passes on what a founder types.
class Lost : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool locked READ locked NOTIFY changed)
    Q_PROPERTY(bool erasing READ erasing NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(QString id READ id NOTIFY changed)          // this laptop's place on the list; empty when it isn't on it
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
public:
    // The lock screen has no sign-in of its own, so it passes none.
    explicit Lost(Session *session = nullptr, const QString &folder = place(), QObject *parent = nullptr);
    static QString place();

    bool locked() const { return m_now[u"locked"].toBool(); }
    bool erasing() const { return m_now[u"erasing"].toBool(); }
    QString message() const { return m_now[u"message"].toString(); }
    QString id() const { return m_id; }
    bool busy() const { return m_busy; }

    // Puts this laptop on the founders' list. Does nothing when it isn't installed, or is there already.
    Q_INVOKABLE void join(const QString &name, const QString &model);
    // Signs in just for this one question, asks it, and signs out. done(problem, answer as JSON)
    Q_INVOKABLE void sure(const QString &email, const QString &password, const QString &question, const QString &args, const QJSValue &done);
    // From the locked laptop itself. Ends in released("") or released(what went wrong).
    Q_INVOKABLE void release(const QString &email, const QString &password);
    Q_INVOKABLE void look();                               // asks BMC+ now instead of in a minute

Q_SIGNALS:
    void changed();
    void busyChanged();
    void released(const QString &problem);

private:
    using Done = std::function<void(const QString &problem, const QByteArray &answer)>;
    using Token = std::function<void(const QString &token, Session *with)>;
    void read();
    void setBusy(bool on);
    void service(const QJsonObject &question, std::function<void(const QJsonObject &)> done);
    void post(const QString &token, const QString &question, const QJsonObject &args, Done done);
    void signInOnce(const QString &email, const QString &password, Token use, std::function<void(const QString &)> failed);

    QNetworkAccessManager m_net;
    QFileSystemWatcher m_watch;
    QPointer<Session> m_session;
    QString m_folder, m_id;
    QJsonObject m_now;
    bool m_busy = false, m_joining = false;
};
