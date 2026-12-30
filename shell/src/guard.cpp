#include "guard.h"
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlEngine>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace {
QString door() { return qEnvironmentVariable("BMC_GUARD_SOCKET", u"/run/bmcplus/guard.sock"_s); }
QByteArray line(const QVariantMap &m) { return QJsonDocument(QJsonObject::fromVariantMap(m)).toJson(QJsonDocument::Compact) + '\n'; }
QString offlineFile() { return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/bmcplus/offline"_s; }
}

Guard::Guard(QObject *parent) : QObject(parent)
{
    m_again.setSingleShot(true);
    m_again.setInterval(2000);
    connect(&m_again, &QTimer::timeout, this, &Guard::listen);
    m_look.setInterval(4000);
    connect(&m_look, &QTimer::timeout, this, &Guard::count);
    connect(&m_line, &QLocalSocket::connected, this, [this] { m_line.write(line({{u"do"_s, u"watch"_s}})); });
    connect(&m_line, &QLocalSocket::stateChanged, this, [this](QLocalSocket::LocalSocketState s) {
        if (s != QLocalSocket::UnconnectedState)
            return;
        if (answering()) {
            m_now.clear();
            Q_EMIT changed();
        }
        m_again.start();
    });
    connect(&m_line, &QLocalSocket::readyRead, this, [this] {
        while (m_line.canReadLine()) {
            const QVariantMap m = QJsonDocument::fromJson(m_line.readLine()).object().toVariantMap();
            if (m.contains(u"state"_s)) {
                m_now = m[u"state"_s].toMap();
                Q_EMIT changed();
            }
            const QVariantMap n = m[u"note"_s].toMap();
            if (!n.isEmpty())
                Q_EMIT said(n[u"kind"_s].toString(), n[u"title"_s].toString(), n[u"body"_s].toString(), n);
        }
    });
    listen();
}

void Guard::listen()
{
    if (m_line.state() == QLocalSocket::UnconnectedState)
        m_line.connectToServer(door());
}

QVariantMap Guard::network() const
{
    const QVariantList all = m_now[u"networks"_s].toList();
    return all.isEmpty() ? QVariantMap() : all.first().toMap();
}

void Guard::ask(const QVariantMap &question, const QJSValue &then)
{
    auto *s = new QLocalSocket(this);
    auto done = [this, s, then](QVariantMap answer) {
        s->disconnect(this);
        s->deleteLater();
        if (answer.isEmpty())
            answer = {{u"problem"_s, tr("The defender isn’t answering. Try again in a moment.")}};
        if (then.isCallable())
            if (QJSEngine *e = qjsEngine(this))
                then.call({e->toScriptValue(answer)});
    };
    connect(s, &QLocalSocket::connected, this, [s, question] { s->write(line(question)); });
    connect(s, &QLocalSocket::readyRead, this, [s, done] {
        if (s->canReadLine())
            done(QJsonDocument::fromJson(s->readLine()).object().toVariantMap());
    });
    connect(s, &QLocalSocket::errorOccurred, this, [done] { done({}); }, Qt::QueuedConnection);
    QTimer::singleShot(40000, s, [done] { done({}); });
    s->connectToServer(door());
}

void Guard::setHome(bool home)
{
    const QString id = network()[u"id"_s].toString();
    if (!id.isEmpty())
        ask({{u"do"_s, u"home"_s}, {u"id"_s, id}, {u"value"_s, home}});
}

void Guard::setLooking(bool on)
{
    if (on == looking())
        return;
    on ? m_look.start() : m_look.stop();
    if (on)
        count();
    Q_EMIT lookingChanged();
}

void Guard::count()
{
    auto *s = new QLocalSocket(this);
    connect(s, &QLocalSocket::connected, this, [s] { s->write(line({{u"do"_s, u"state"_s}})); });
    connect(s, &QLocalSocket::readyRead, this, [this, s] {
        if (!s->canReadLine())
            return;
        const double n = QJsonDocument::fromJson(s->readLine()).object()[u"blocked"].toDouble();
        if (n != m_blocked) {
            m_blocked = n;
            Q_EMIT blockedChanged();
        }
    });
    connect(s, &QLocalSocket::disconnected, s, &QObject::deleteLater);
    connect(s, &QLocalSocket::errorOccurred, s, &QObject::deleteLater);
    s->connectToServer(door());
}

QStringList Guard::offline()
{
    QFile f(offlineFile());
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).split(u'\n', Qt::SkipEmptyParts) : QStringList();
}

void Guard::setOffline(const QString &app, bool off)
{
    if (app.isEmpty() || app.contains(u'\n'))
        return;
    QStringList all = offline();
    all.removeAll(app);
    if (off)
        all << app;
    QDir().mkpath(QFileInfo(offlineFile()).path());
    QSaveFile f(offlineFile());
    if (f.open(QIODevice::WriteOnly)) {
        f.write(all.isEmpty() ? QByteArray() : all.join(u'\n').toUtf8() + '\n');
        f.commit();
    }
    Q_EMIT offlineChanged();
}
