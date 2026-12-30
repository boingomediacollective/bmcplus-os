// bmc-lockd: keeps the laptop's PIN and password and the desktop's small secrets, and answers one question per connection.
// systemd starts it when the desktop or the lock screen connects, and it leaves when nobody asks.
#include "drawer.h"
#include "session.h"
#include "vault.h"
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QFile>
#include <QJsonDocument>
#include <QLocalServer>
#include <QLocalSocket>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace {
QString lostFile;
constexpr qsizetype kLongest = 4096;

void answer(QLocalSocket *s, QJsonObject o, const Vault &v)
{
    o[u"state"] = v.state();
    s->write(QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n');
    s->flush();
    s->disconnectFromServer();
}
// A founder locked this laptop as lost. The root service "lost" writes the file, and until it says otherwise no PIN or password works.
bool lost()
{
    QFile f(lostFile);
    return f.open(QIODevice::ReadOnly) && QJsonDocument::fromJson(f.read(65536)).object()[u"locked"].toBool();
}
QJsonObject said(const QString &problem) { return {{u"problem"_s, problem}}; }

void handle(QLocalSocket *s, const QJsonObject &q, Vault &v, const Drawer &d)
{
    const QString what = q[u"do"].toString(), secret = q[u"secret"].toString(), password = q[u"password"].toString();
    if (what == u"state")
        return answer(s, {}, v);
    if (lost())
        return answer(s, said(QCoreApplication::translate("Vault", "A founder locked this laptop. It opens with a BMC+ sign-in.")), v);
    if (what == u"set")
        return answer(s, said(v.set(q[u"old"].toString(), password, q[u"pin"].toString(), q[u"owner"].toString(), q[u"email"].toString())), v);
    if (what == u"password-only")
        return answer(s, said(v.usePasswordOnly(secret)), v);
    if (what == u"keep")
        return answer(s, {{u"kept"_s, d.put(q[u"name"].toString(), q[u"value"].toString())}}, v);
    if (what == u"give")
        return answer(s, {{u"value"_s, d.get(q[u"name"].toString())}}, v);
    if (what != u"check")
        return answer(s, said(u"?"_s), v);

    const bool pin = q[u"pin"].toBool();
    if (secret.isEmpty())
        return answer(s, said(pin ? QCoreApplication::translate("Vault", "Type your PIN.") : QCoreApplication::translate("Vault", "Type your password.")), v);
    const Vault::Answer a = v.check(secret, pin);
    if (a == Vault::Right)
        return answer(s, {{u"open"_s, true}}, v);
    const QString no = !v.waitMessage().isEmpty() ? v.waitMessage()
        : pin ? QCoreApplication::translate("Vault", "That PIN isn’t right.") : QCoreApplication::translate("Vault", "That password isn’t right.");
    if (a == Vault::Wait || pin || v.owner().isEmpty())
        return answer(s, said(no), v);

    // Maybe the BMC+ password was changed somewhere else. BMC+ decides, and it has to be the same person.
    auto *session = new Session(Session::live(), {}, s);
    QObject::connect(session, &Session::entered, s, [=, &v](const QString &problem) {
        const bool same = problem.isEmpty() && session->userId() == v.owner();
        if (problem.isEmpty())
            session->signOut();
        if (same)
            v.renew(secret);
        answer(s, same ? QJsonObject{{u"open"_s, true}} : said(no), v);
    });
    session->signIn(v.email(), secret);
}
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QCommandLineParser p;
    p.addOptions({{u"socket"_s, u"Listen here instead of on the socket systemd hands over."_s, u"path"_s}, {u"lost"_s, u"Says whether this laptop is lost."_s, u"file"_s, u"/run/bmcplus/lost.json"_s}, {u"dir"_s, u"Where the lock is kept."_s, u"dir"_s, u"/var/lib/bmcplus/lock"_s}});
    p.process(app);
    lostFile = p.value(u"lost"_s);
    Vault vault(p.value(u"dir"_s));
    const Drawer drawer(p.value(u"dir"_s));
    QLocalServer server;
    if (p.isSet(u"socket"_s)) {
        server.setSocketOptions(QLocalServer::UserAccessOption);
        if (!server.listen(p.value(u"socket"_s)))
            return 1;
    } else if (qEnvironmentVariableIntValue("LISTEN_PID") != QCoreApplication::applicationPid() || !server.listen(qintptr(3))) {
        return 1;
    }
    QTimer quiet;
    quiet.setInterval(30000);
    quiet.setSingleShot(true);
    if (!p.isSet(u"socket"_s))
        QObject::connect(&quiet, &QTimer::timeout, &app, &QCoreApplication::quit);
    quiet.start();
    QObject::connect(&server, &QLocalServer::newConnection, &app, [&] {
        while (QLocalSocket *s = server.nextPendingConnection()) {
            quiet.start();
            QTimer::singleShot(25000, s, [s] { s->abort(); });
            QObject::connect(s, &QLocalSocket::disconnected, s, &QObject::deleteLater);
            QObject::connect(s, &QLocalSocket::readyRead, s, [s, &vault, &drawer] {
                if (s->property("asked").toBool())
                    return;
                if (!s->canReadLine()) {
                    if (s->bytesAvailable() > kLongest)
                        s->abort();
                    return;
                }
                s->setProperty("asked", true);
                handle(s, QJsonDocument::fromJson(s->readLine(kLongest)).object(), vault, drawer);
            });
        }
    });
    return app.exec();
}
