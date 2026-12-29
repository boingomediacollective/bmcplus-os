#include "vault.h"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSaveFile>
#include <algorithm>
#include <crypt.h>
#include <memory>

using namespace Qt::StringLiterals;

namespace {
constexpr int kFree = 5, kFirstWait = 30, kLongestWait = 15 * 60;
constexpr unsigned long kCost = 6;
QString tr(const char *s) { return QCoreApplication::translate("Vault", s); }
}

Vault::Vault(const QString &folder) : m_file(folder + u"/lock.json"_s)
{
    QFile f(m_file);
    if (!f.exists())
        return;
    const QJsonObject o = f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    m_password = o[u"password"].toString(); m_pin = o[u"pin"].toString(); m_pinLength = o[u"pinLength"].toInt();
    m_owner = o[u"owner"].toString(); m_email = o[u"email"].toString();
    m_misses = o[u"misses"].toInt();
    m_until = QDateTime::fromSecsSinceEpoch(o[u"until"].toInteger(), QTimeZone::UTC);
    m_damaged = !isSet();   // stays locked rather than open to a new owner
}

QJsonObject Vault::state() const
{
    return {{u"set"_s, isSet() || m_damaged}, {u"pin"_s, m_pin.isEmpty() ? 0 : m_pinLength}, {u"trial"_s, isSet() && m_password.isEmpty()}, {u"wait"_s, left()}};
}

qint64 Vault::left() const
{
    // The clock can jump, for example when the internet corrects it. Never wait longer than the longest wait.
    const qint64 s = clock().secsTo(m_until);
    return m_until.isValid() && s > 0 ? std::min<qint64>(s, kLongestWait) : 0;
}

QString Vault::waitMessage() const
{
    const qint64 s = left();
    return s <= 0 ? QString() : s < 90 ? tr("Too many tries. Wait %1 seconds.").arg(s) : tr("Too many tries. Wait %1 minutes.").arg((s + 59) / 60);
}

QString Vault::hash(const QString &secret)
{
    char salt[CRYPT_GENSALT_OUTPUT_SIZE];
    auto data = std::make_unique<crypt_data>();
    if (!crypt_gensalt_rn("$y$", kCost, nullptr, 0, salt, sizeof salt))
        return {};
    const char *out = crypt_rn(secret.toUtf8().constData(), salt, data.get(), sizeof(crypt_data));
    return out ? QString::fromLatin1(out) : QString();
}

bool Vault::matches(const QString &secret, const QString &hash)
{
    if (hash.size() < 20 || secret.isEmpty() || secret.size() > 256 || secret.contains(QChar(0)))
        return false;
    auto data = std::make_unique<crypt_data>();
    const QByteArray want = hash.toLatin1();
    const QByteArray got(crypt_rn(secret.toUtf8().constData(), want.constData(), data.get(), sizeof(crypt_data)));
    if (got.size() != want.size())
        return false;
    unsigned char diff = 0;
    for (qsizetype i = 0; i < got.size(); ++i)
        diff |= static_cast<unsigned char>(got[i] ^ want[i]);
    return diff == 0;
}

void Vault::miss()
{
    if (++m_misses >= kFree)
        m_until = clock().addSecs(std::min(kLongestWait, kFirstWait << std::min(m_misses - kFree, 10)));
    save();
}

void Vault::hit()
{
    if (m_misses == 0 && !m_until.isValid())
        return;
    m_misses = 0;
    m_until = {};
    save();
}

Vault::Answer Vault::check(const QString &secret, bool withPin)
{
    if (left() > 0)
        return Wait;
    // Counted before the check, so pulling the plug halfway is still a miss.
    miss();
    if (!matches(secret, withPin ? m_pin : m_password))
        return Wrong;
    hit();
    return Right;
}

QString Vault::pinProblem(const QString &pin)
{
    static const QRegularExpression digits(u"^[0-9]+$"_s);
    if (!digits.match(pin).hasMatch() || pin.endsWith(u'\n'))
        return tr("A PIN is numbers only.");
    if (pin.size() != 4 && pin.size() != 6 && pin.size() != 8)
        return tr("Use 4, 6 or 8 numbers.");
    return {};
}

QString Vault::set(const QString &old, const QString &password, const QString &pin, const QString &owner, const QString &email)
{
    if (!pin.isEmpty())
        if (const QString p = pinProblem(pin); !p.isEmpty())
            return p;
    if (m_damaged)
        return tr("This laptop’s lock is damaged. Start from your USB to repair it.");
    if (isSet()) {
        if (left() > 0)
            return waitMessage();
        const bool looksLikePin = !m_pin.isEmpty() && old.size() == m_pinLength && pinProblem(old).isEmpty();
        miss();
        if (!(looksLikePin && matches(old, m_pin)) && !matches(old, m_password))
            return left() > 0 ? waitMessage() : tr("That isn’t your current PIN or password.");
        hit();
        if (pin.isEmpty())
            return tr("Type a new PIN.");
    } else {
        if (password.isEmpty() && pin.isEmpty())
            return tr("Choose a PIN or a password.");
        if (!password.isEmpty() && (m_password = hash(password)).isEmpty())
            return tr("The lock couldn’t be saved.");
        m_owner = owner;
        m_email = email;
    }
    if (!pin.isEmpty()) {
        const QString h = hash(pin);
        if (h.isEmpty())
            return tr("The lock couldn’t be saved.");
        m_pin = h;
        m_pinLength = pin.size();
    }
    return save() ? QString() : tr("The lock couldn’t be saved.");
}

QString Vault::usePasswordOnly(const QString &password)
{
    if (m_password.isEmpty())
        return tr("There is no password on this laptop yet.");
    switch (check(password, false)) {
    case Wait: return waitMessage();
    case Wrong: return left() > 0 ? waitMessage() : tr("That password isn’t right.");
    case Right: break;
    }
    m_pin.clear();
    m_pinLength = 0;
    return save() ? QString() : tr("The lock couldn’t be saved.");
}

void Vault::renew(const QString &password)
{
    if (const QString h = hash(password); !h.isEmpty())
        m_password = h;
    m_misses = 0;
    m_until = {};
    save();
}

bool Vault::save() const
{
    QSaveFile f(m_file);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write(QJsonDocument(QJsonObject{{u"password"_s, m_password}, {u"pin"_s, m_pin}, {u"pinLength"_s, m_pinLength}, {u"owner"_s, m_owner}, {u"email"_s, m_email},
                                      {u"misses"_s, m_misses}, {u"until"_s, m_until.isValid() ? m_until.toSecsSinceEpoch() : 0}}).toJson());
    return f.commit();
}
