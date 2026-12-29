#include "account.h"
#include <QJsonDocument>
#include <QLocalSocket>
#include <QRegularExpression>
#include <QSettings>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace {
QString door() { return qEnvironmentVariable("BMC_LOCK_SOCKET", u"/run/bmcplus/lock.sock"_s); }
QByteArray line(const QJsonObject &o) { return QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n'; }
}

Account::Account(QObject *parent) : QObject(parent), m_username(QSettings().value(u"username"_s, u"founder"_s).toString())
{
    // The first screen depends on this one answer, so wait for it.
    QLocalSocket s;
    s.connectToServer(door());
    if (!s.waitForConnected(3000))
        return;
    s.write(line({{u"do"_s, u"state"_s}}));
    while (!s.canReadLine() && s.waitForReadyRead(5000)) { }
    m_state = QJsonDocument::fromJson(s.readLine()).object()[u"state"].toObject();
}

QString Account::displayName() const
{
    return m_username.left(1).toUpper() + m_username.mid(1);
}

QString Account::usernameProblem(const QString &raw) const
{
    const QString name = raw.trimmed().toLower();
    static const QRegularExpression ok(u"^[a-z][a-z0-9._-]*$"_s);
    static const QStringList taken{u"root"_s, u"admin"_s, u"bmc"_s, u"bmcplus"_s};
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
    QSettings().setValue(u"username"_s, m_username);
    Q_EMIT changed();
    return {};
}

void Account::unlock(const QString &secret, bool withPin) { ask({{u"do"_s, u"check"_s}, {u"secret"_s, secret}, {u"pin"_s, withPin}}); }
void Account::changePin(const QString &old, const QString &pin) { ask({{u"do"_s, u"set"_s}, {u"old"_s, old}, {u"pin"_s, pin}}); }
void Account::passwordOnly(const QString &password) { ask({{u"do"_s, u"password-only"_s}, {u"secret"_s, password}}); }
void Account::keep(const QString &password, const QString &pin, const QString &owner, const QString &email)
{
    ask({{u"do"_s, u"set"_s}, {u"password"_s, password}, {u"pin"_s, pin}, {u"owner"_s, owner}, {u"email"_s, email}});
}
void Account::startTrial() { ask({{u"do"_s, u"set"_s}, {u"pin"_s, u"1234"_s}}); }

void Account::ask(const QJsonObject &question)
{
    if (m_busy)
        return;
    m_busy = true;
    Q_EMIT busyChanged();
    auto *s = new QLocalSocket(this);
    auto done = [this, s](const QJsonObject &a) {
        if (s->property("done").toBool())
            return;
        s->setProperty("done", true);
        s->deleteLater();
        take(a);
    };
    const bool opens = question[u"do"] == u"check"_s;
    const QJsonObject broken{{u"problem"_s, tr("The lock isn’t answering. Hold the power button to restart.")}};
    connect(s, &QLocalSocket::connected, s, [s, question] { s->write(line(question)); });
    connect(s, &QLocalSocket::readyRead, this, [=] {
        if (!s->canReadLine())
            return;
        QJsonObject a = QJsonDocument::fromJson(s->readLine()).object();
        // Nothing but a clear yes opens the laptop.
        if (opens && !a[u"open"].toBool() && a[u"problem"].toString().isEmpty())
            a = broken;
        done(a);
    });
    connect(s, &QLocalSocket::errorOccurred, this, [=] { done(broken); });
    connect(s, &QLocalSocket::disconnected, this, [=] { done(broken); });
    QTimer::singleShot(28000, s, [=] { done(broken); });
    s->connectToServer(door());
}

void Account::take(const QJsonObject &answer)
{
    if (answer.contains(u"state"))
        m_state = answer[u"state"].toObject();
    m_busy = false;
    Q_EMIT busyChanged();
    Q_EMIT changed();
    Q_EMIT answered(answer[u"problem"].toString());
}
