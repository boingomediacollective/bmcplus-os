#include "drawer.h"
#include <QFile>
#include <QJsonDocument>
#include <QLocalSocket>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTimer>

using namespace Qt::StringLiterals;

bool Drawer::named(const QString &name)
{
    static const QRegularExpression ok(u"\\A[a-z0-9-]{1,64}\\z"_s);
    return ok.match(name).hasMatch();
}

QJsonObject Drawer::all() const
{
    QFile f(m_file);
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
}

QString Drawer::get(const QString &name) const { return named(name) ? all()[name].toString() : QString(); }

bool Drawer::put(const QString &name, const QString &value) const
{
    if (!named(name) || value.size() > 2000)
        return false;
    QJsonObject o = all();
    if (value.isEmpty())
        o.remove(name);
    else if (o.size() >= 64 && !o.contains(name))
        return false;
    else
        o[name] = value;
    QSaveFile f(m_file);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    return f.commit();
}

static void ask(QObject *owner, const QJsonObject &q, std::function<void(const QJsonObject &)> then)
{
    auto *s = new QLocalSocket(owner);
    auto done = std::make_shared<bool>(false);
    const auto end = [s, done, then](const QJsonObject &o) {
        if (std::exchange(*done, true))
            return;
        s->deleteLater();
        then(o);
    };
    QObject::connect(s, &QLocalSocket::connected, s, [s, q] { s->write(QJsonDocument(q).toJson(QJsonDocument::Compact) + '\n'); });
    QObject::connect(s, &QLocalSocket::readyRead, s, [s, end] { if (s->canReadLine()) end(QJsonDocument::fromJson(s->readLine()).object()); });
    QObject::connect(s, &QLocalSocket::errorOccurred, s, [end] { end({}); });
    QTimer::singleShot(8000, s, [end] { end({}); });
    s->connectToServer(qEnvironmentVariable("BMC_LOCK_SOCKET", u"/run/bmcplus/lock.sock"_s));
}

void Keeper::put(QObject *owner, const QString &name, const QString &value, std::function<void(bool)> then)
{
    ask(owner, {{u"do"_s, u"keep"_s}, {u"name"_s, name}, {u"value"_s, value}}, [then](const QJsonObject &o) { then(o[u"kept"].toBool()); });
}

void Keeper::get(QObject *owner, const QString &name, std::function<void(const QString &)> then)
{
    ask(owner, {{u"do"_s, u"give"_s}, {u"name"_s, name}}, [then](const QJsonObject &o) { then(o[u"value"].toString()); });
}
