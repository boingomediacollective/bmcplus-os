#pragma once
#include <QDateTime>
#include <QObject>
#include <functional>

// Who may use this laptop. Stage 1 knows one built-in test account and never
// talks to the live BMC+ accounts.
class Account : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString username READ username NOTIFY changed)
    Q_PROPERTY(QString displayName READ displayName NOTIFY changed)
    Q_PROPERTY(bool usesPin READ usesPin NOTIFY changed)
    Q_PROPERTY(int pinLength READ pinLength NOTIFY changed)
    Q_PROPERTY(QString testEmail READ testEmail CONSTANT)
    Q_PROPERTY(QString testPassword READ testPassword CONSTANT)
public:
    explicit Account(QObject *parent = nullptr);

    QString username() const { return m_username; }
    QString displayName() const;
    bool usesPin() const { return m_usesPin; }
    int pinLength() const { return m_pinLength; }
    QString testEmail() const { return QStringLiteral("test@bmcplus.os"); }
    QString testPassword() const { return QStringLiteral("bmcplus"); }

    // Each returns an empty string when it is fine, or the message to show.
    Q_INVOKABLE QString signIn(const QString &email, const QString &password);
    Q_INVOKABLE QString usernameProblem(const QString &name) const;
    Q_INVOKABLE QString takeUsername(const QString &name);
    Q_INVOKABLE QString setPin(const QString &pin);
    Q_INVOKABLE void usePassword();
    Q_INVOKABLE QString unlock(const QString &secret, bool withPin);
    Q_INVOKABLE void useTestAccount();

    // Kept in memory-only storage, so a desktop that stops by accident comes back locked, never open.
    Q_INVOKABLE void remember() const;
    Q_INVOKABLE bool resume();

    // Injected by tests.
    std::function<QDateTime()> clock = [] { return QDateTime::currentDateTimeUtc(); };

Q_SIGNALS:
    void changed();

private:
    static QByteArray digest(const QString &secret, const QByteArray &salt);
    QString throttled() const;
    QString failed(const QString &message);

    QString m_username;
    QByteArray m_salt, m_password, m_pin;
    bool m_usesPin = false;
    int m_pinLength = 4;
    int m_misses = 0;
    QDateTime m_waitUntil;
};
