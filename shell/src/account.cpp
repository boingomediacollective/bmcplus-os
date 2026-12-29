#include "account.h"
#include <QCryptographicHash>
#include <QDataStream>
#include <QFile>
#include <QPasswordDigestor>
#include <QRandomGenerator>
#include <QRegularExpression>

namespace {
constexpr int kFreeTries = 5;
constexpr int kWaitSeconds = 30;

QString keepsake()
{
    return qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/nonexistent")) + QStringLiteral("/bmc-account");
}

bool same(const QByteArray &a, const QByteArray &b)
{
    if (a.size() != b.size() || a.isEmpty())
        return false;
    unsigned char diff = 0;
    for (qsizetype i = 0; i < a.size(); ++i)
        diff |= static_cast<unsigned char>(a[i] ^ b[i]);
    return diff == 0;
}
}

Account::Account(QObject *parent) : QObject(parent), m_username(QStringLiteral("founder"))
{
    m_salt.resize(16);
    for (char &c : m_salt)
        c = static_cast<char>(QRandomGenerator::system()->bounded(256));
    m_password = digest(testPassword(), m_salt);
}

QByteArray Account::digest(const QString &secret, const QByteArray &salt)
{
    return QPasswordDigestor::deriveKeyPbkdf2(QCryptographicHash::Sha256, secret.toUtf8(), salt, 20000, 32);
}

QString Account::displayName() const
{
    return m_username.left(1).toUpper() + m_username.mid(1);
}

QString Account::throttled() const
{
    const qint64 left = clock().secsTo(m_waitUntil);
    return m_waitUntil.isValid() && left > 0 ? tr("Too many tries. Wait %1 seconds.").arg(left) : QString();
}

QString Account::failed(const QString &message)
{
    if (++m_misses >= kFreeTries) {
        m_waitUntil = clock().addSecs(kWaitSeconds);
        m_misses = 0;
        return throttled();
    }
    return message;
}

QString Account::signIn(const QString &email, const QString &password)
{
    const QString mail = email.trimmed().toLower();
    if (mail.isEmpty())
        return tr("Type your email.");
    if (!mail.contains(QLatin1Char('@')))
        return tr("That doesn’t look like an email.");
    if (password.isEmpty())
        return tr("Type your password.");
    if (const QString wait = throttled(); !wait.isEmpty())
        return wait;
    if (mail != testEmail() || !same(digest(password, m_salt), m_password))
        return failed(tr("This version only knows the test account shown below."));
    m_misses = 0;
    return {};
}

QString Account::usernameProblem(const QString &raw) const
{
    const QString name = raw.trimmed().toLower();
    static const QRegularExpression ok(QStringLiteral("^[a-z][a-z0-9._-]*$"));
    static const QStringList taken{QStringLiteral("root"), QStringLiteral("admin"), QStringLiteral("bmc"), QStringLiteral("bmcplus")};
    if (name.size() < 3)
        return tr("Use at least 3 characters.");
    if (name.size() > 20)
        return tr("Use 20 characters or fewer.");
    if (!ok.match(name).hasMatch())
        return tr("Start with a letter, then letters, numbers, dots or dashes.");
    if (taken.contains(name))
        return tr("%1 is taken.").arg(name);
    return {};
}

QString Account::takeUsername(const QString &name)
{
    if (const QString p = usernameProblem(name); !p.isEmpty())
        return p;
    m_username = name.trimmed().toLower();
    Q_EMIT changed();
    return {};
}

QString Account::setPin(const QString &pin)
{
    static const QRegularExpression digits(QStringLiteral("^[0-9]+$"));
    if (!digits.match(pin).hasMatch())
        return tr("A PIN is numbers only.");
    if (pin.size() != 4 && pin.size() != 6 && pin.size() != 8)
        return tr("Use 4, 6 or 8 numbers.");
    m_pin = digest(pin, m_salt);
    m_pinLength = pin.size();
    m_usesPin = true;
    Q_EMIT changed();
    return {};
}

void Account::usePassword()
{
    m_pin.clear();
    m_usesPin = false;
    Q_EMIT changed();
}

void Account::useTestAccount()
{
    m_username = QStringLiteral("founder");
    setPin(QStringLiteral("1234"));
}

QString Account::unlock(const QString &secret, bool withPin)
{
    if (const QString wait = throttled(); !wait.isEmpty())
        return wait;
    if (secret.isEmpty())
        return withPin ? tr("Type your PIN.") : tr("Type your password.");
    if (!same(digest(secret, m_salt), withPin ? m_pin : m_password))
        return failed(withPin ? tr("That PIN isn’t right.") : tr("That password isn’t right."));
    m_misses = 0;
    return {};
}

void Account::remember() const
{
    QFile f(keepsake());
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate, QFile::ReadOwner | QFile::WriteOwner))
        return;
    QDataStream out(&f);
    out << m_username << m_salt << m_password << m_pin << m_usesPin << qint32(m_pinLength);
}

bool Account::resume()
{
    QFile f(keepsake());
    if (!f.exists())
        return false;
    qint32 length = 0;
    if (f.open(QIODevice::ReadOnly)) {
        QDataStream in(&f);
        in >> m_username >> m_salt >> m_password >> m_pin >> m_usesPin >> length;
        m_pinLength = length;
    }
    Q_EMIT changed();
    return true;   // locked, even if the file is damaged
}
