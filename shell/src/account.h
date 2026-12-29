#pragma once
#include <QJsonObject>
#include <QObject>
#include <functional>

// The person on this laptop: the name they chose, and the PIN or password that opens it.
// The secrets themselves live with bmc-lockd; this class only asks it questions.
class Account : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY changed)           // setup is done
    Q_PROPERTY(bool trial READ trial NOTIFY changed)           // looking around without a BMC+ sign-in
    Q_PROPERTY(bool usesPin READ usesPin NOTIFY changed)
    Q_PROPERTY(int pinLength READ pinLength NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString username READ username NOTIFY changed)
    Q_PROPERTY(QString displayName READ displayName NOTIFY changed)
public:
    explicit Account(QObject *parent = nullptr);

    bool ready() const { return m_state[u"set"].toBool(); }
    bool trial() const { return m_state[u"trial"].toBool(); }
    bool usesPin() const { return pinLength() > 0; }
    int pinLength() const { return m_state[u"pin"].toInt(); }
    bool busy() const { return m_busy; }
    QString username() const { return m_username; }
    QString displayName() const;

    // Each returns an empty string when it is fine, or the message to show.
    Q_INVOKABLE QString usernameProblem(const QString &name) const;
    Q_INVOKABLE QString takeUsername(const QString &name);

    // These end in answered("") or answered(message to show).
    Q_INVOKABLE void unlock(const QString &secret, bool withPin);
    Q_INVOKABLE void keep(const QString &password, const QString &pin, const QString &owner, const QString &email);
    Q_INVOKABLE void changePin(const QString &old, const QString &pin);
    Q_INVOKABLE void passwordOnly(const QString &password);
    Q_INVOKABLE void startTrial();   // PIN 1234, shown on the lock screen

Q_SIGNALS:
    void changed();
    void busyChanged();
    void answered(const QString &problem);

private:
    void ask(const QJsonObject &question);
    void take(const QJsonObject &answer);
    QJsonObject m_state;
    QString m_username;
    bool m_busy = false;
};
