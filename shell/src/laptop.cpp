#include "laptop.h"
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>

using namespace Qt::StringLiterals;

QString Laptop::modeFrom(const QByteArray &startLine)
{
    const QList<QByteArray> words = startLine.simplified().split(' ');
    if (words.contains("bmcplus.install"))
        return u"install"_s;
    if (words.contains("bmcplus.recovery"))
        return u"recovery"_s;
    for (const QByteArray &w : words)
        if (w.startsWith("bmcplus.disk="))
            return u"desk"_s;
    for (const QByteArray &w : words)
        if (w.startsWith("bmcplus.id="))
            return u"stick"_s;
    return {};
}

bool Laptop::kept() const
{
    return qEnvironmentVariableIsSet("BMC_LAPTOP") ? qEnvironmentVariableIntValue("BMC_KEPT") : QFile::exists(u"/run/bmcplus/kept"_s);
}

bool Laptop::fresh() const
{
    QFile f(u"/proc/cmdline"_s);
    return f.open(QIODevice::ReadOnly) && f.readAll().simplified().split(' ').contains("bmcplus.fresh");
}

namespace {
QString startMode()
{
    // Only changes which screens show; the drive's own service reads the real start line itself.
    if (qEnvironmentVariableIsSet("BMC_LAPTOP"))
        return qEnvironmentVariable("BMC_LAPTOP");
    QFile f(u"/proc/cmdline"_s);
    return f.open(QIODevice::ReadOnly) ? Laptop::modeFrom(f.readAll()) : QString();
}
}

Laptop::Laptop(QObject *parent)
    : Laptop(startMode(), qEnvironmentVariable("BMC_LAPTOP_SOCKET", u"/run/bmcplus/disk.sock"_s), parent) {}

Laptop::Laptop(const QString &mode, const QString &socket, QObject *parent) : QObject(parent), m_mode(mode), m_place(socket)
{
    connect(&m_socket, &QLocalSocket::connected, this, &Laptop::flush);
    connect(&m_socket, &QLocalSocket::readyRead, this, &Laptop::read);
    connect(&m_socket, &QLocalSocket::disconnected, this, &Laptop::lost);
    connect(&m_socket, &QLocalSocket::errorOccurred, this, [this] {
        if (m_socket.state() == QLocalSocket::UnconnectedState)
            lost();
    });
}

void Laptop::ask(const QString &name, const QVariantMap &with)
{
    QJsonObject q = QJsonObject::fromVariantMap(with);
    q[u"do"_s] = name;
    q[u"n"_s] = ++m_count;
    m_open.append({m_count, name});
    m_waiting.append(QJsonDocument(q).toJson(QJsonDocument::Compact) + '\n');
    if (m_socket.state() == QLocalSocket::ConnectedState)
        flush();
    else if (m_socket.state() == QLocalSocket::UnconnectedState)
        m_socket.connectToServer(m_place);
}

void Laptop::flush()
{
    for (QByteArray &line : m_waiting) {
        m_socket.write(line);
        line.fill('\0');   // it may hold a password
    }
    m_waiting.clear();
}

void Laptop::read()
{
    while (m_socket.canReadLine()) {
        QVariantMap reply = QJsonDocument::fromJson(m_socket.readLine()).object().toVariantMap();
        const int n = reply.take(u"n"_s).toInt();
        for (int i = 0; i < m_open.size(); ++i)
            if (m_open[i].first == n) {
                const QString name = m_open.takeAt(i).second;
                Q_EMIT answered(name, reply);
                break;
            }
    }
}

void Laptop::lost()
{
    const auto gone = std::exchange(m_open, {});
    m_waiting.clear();
    if (gone.isEmpty())
        return;
    // Later, so a screen that asks again from here doesn't go round in circles.
    QTimer::singleShot(400, this, [this, gone] {
        for (const auto &[n, name] : gone)
            Q_EMIT answered(name, {{u"problem"_s, tr("bmcOS couldn’t reach the laptop’s drive. Try again.")}, {u"lost"_s, true}});
    });
}
