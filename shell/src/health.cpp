#include "health.h"
#include "lost.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalSocket>
#include <memory>

using namespace Qt::StringLiterals;

QString Health::place() { return qEnvironmentVariable("BMC_HEALTH_SOCKET", u"/run/bmcplus/health.sock"_s); }

Health::Health(Lost *lost, const QString &socket, QObject *parent) : QObject(parent), m_place(socket)
{
    m_timer.setInterval(5000);
    connect(&m_timer, &QTimer::timeout, this, [this] { ask({{u"do"_s, u"now"_s}}); });
    // Right after the laptop joins the founders' list, its health is wanted there.
    if (lost)
        connect(lost, &Lost::changed, this, [this, lost, sent = QString()]() mutable {
            if (lost->id().isEmpty() || lost->id() == sent)
                return;
            sent = lost->id();
            ask({{u"do"_s, u"send"_s}});
        });
}

void Health::setLooking(bool on)
{
    if (on == looking())
        return;
    if (on) {
        m_timer.start();
        ask({{u"do"_s, u"now"_s}});
    } else {
        m_timer.stop();
    }
    Q_EMIT lookingChanged();
}

void Health::setSends(const QString &what, bool on) { ask({{u"do"_s, u"switch"_s}, {u"what"_s, what}, {u"on"_s, on}}); }

void Health::ask(const QVariantMap &question)
{
    auto *s = new QLocalSocket(this);
    auto done = std::make_shared<bool>(false);
    const auto end = [this, s, done](const QByteArray &line) {
        if (std::exchange(*done, true))
            return;
        s->deleteLater();
        take(line);
    };
    connect(s, &QLocalSocket::connected, s, [s, question] { s->write(QJsonDocument(QJsonObject::fromVariantMap(question)).toJson(QJsonDocument::Compact) + '\n'); });
    connect(s, &QLocalSocket::readyRead, this, [s, end] { if (s->canReadLine()) end(s->readLine()); });
    connect(s, &QLocalSocket::errorOccurred, this, [end] { end({}); });
    connect(s, &QLocalSocket::disconnected, this, [end] { end({}); });
    QTimer::singleShot(8000, s, [end] { end({}); });
    s->connectToServer(m_place);
}

void Health::take(const QByteArray &line)
{
    const QVariantMap now = QJsonDocument::fromJson(line).object().toVariantMap();
    const bool there = now.contains(u"facts"_s);
    if (there == m_answering && (!there || now == m_now))
        return;
    m_answering = there;
    if (there)
        m_now = now;
    Q_EMIT changed();
}
