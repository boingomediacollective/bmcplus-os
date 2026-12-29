#pragma once
#include <QDateTime>
#include <QJsonObject>
#include <functional>

// The laptop's own PIN and password. Only bmc-lockd opens it, as a system user of its own, so no app
// can read the hashes or guess faster than the waits allow.
class Vault {
public:
    explicit Vault(const QString &folder);

    // set, pin (length or 0), trial, wait (seconds)
    QJsonObject state() const;

    enum Answer { Right, Wrong, Wait };
    Answer check(const QString &secret, bool withPin);
    // Each returns an empty string when it is fine, or the message to show.
    // The first call sets everything; later ones need the current PIN or password in `old`.
    QString set(const QString &old, const QString &password, const QString &pin, const QString &owner, const QString &email);
    QString usePasswordOnly(const QString &password);
    void renew(const QString &password);   // after BMC+ itself said the new password is right

    bool isSet() const { return !m_password.isEmpty() || !m_pin.isEmpty(); }
    QString owner() const { return m_owner; }
    QString email() const { return m_email; }
    QString waitMessage() const;
    static QString pinProblem(const QString &pin);

    std::function<QDateTime()> clock = [] { return QDateTime::currentDateTimeUtc(); };

private:
    static QString hash(const QString &secret);
    static bool matches(const QString &secret, const QString &hash);
    qint64 left() const;
    void miss();
    void hit();
    bool save() const;

    QString m_file, m_password, m_pin, m_owner, m_email;
    int m_pinLength = 0, m_misses = 0;
    QDateTime m_until;
    bool m_damaged = false;
};
