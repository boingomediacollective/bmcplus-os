#include "lost.h"
#include "hub.h"
#include "session.h"
#include <QFile>
#include <QJsonDocument>
#include <QLocalSocket>
#include <QNetworkReply>
#include <QTimer>
#include <memory>

using namespace Qt::StringLiterals;

QString Lost::place() { return qEnvironmentVariable("BMC_LOST_DIR", u"/run/bmcplus"_s); }

Lost::Lost(Session *session, const QString &folder, QObject *parent) : QObject(parent), m_session(session), m_folder(folder)
{
    m_net.setRedirectPolicy(QNetworkRequest::ManualRedirectPolicy);
    m_net.setTransferTimeout(20000);
    // The file is replaced as a whole each time, so its folder is what to watch.
    m_watch.addPath(m_folder);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, &Lost::read);
    read();
}

void Lost::read()
{
    QFile f(m_folder + u"/lost.json"_s);
    if (!f.open(QIODevice::ReadOnly))
        return;       // it isn't there while running from memory; once locked, a missing file unlocks nothing
    const QJsonDocument d = QJsonDocument::fromJson(f.read(65536));
    if (!d.isObject() || d.object() == m_now)
        return;
    m_now = d.object();
    Q_EMIT changed();
}

void Lost::setBusy(bool on)
{
    if (m_busy == on)
        return;
    m_busy = on;
    Q_EMIT busyChanged();
}

void Lost::service(const QJsonObject &question, std::function<void(const QJsonObject &)> done)
{
    auto *s = new QLocalSocket(this);
    auto once = std::make_shared<std::function<void(const QJsonObject &)>>(std::move(done));
    auto end = [s, once](const QJsonObject &a) {
        if (const auto go = std::exchange(*once, nullptr)) {
            s->deleteLater();
            go(a);
        }
    };
    connect(s, &QLocalSocket::connected, s, [s, question] { s->write(QJsonDocument(question).toJson(QJsonDocument::Compact) + '\n'); });
    connect(s, &QLocalSocket::readyRead, this, [s, end] { if (s->canReadLine()) end(QJsonDocument::fromJson(s->readLine()).object()); });
    connect(s, &QLocalSocket::errorOccurred, this, [end] { end({}); });
    connect(s, &QLocalSocket::disconnected, this, [end] { end({}); });
    QTimer::singleShot(5000, s, [end] { end({}); });
    s->connectToServer(m_folder + u"/lost.sock"_s);
}

void Lost::post(const QString &token, const QString &question, const QJsonObject &args, Done done)
{
    QNetworkRequest r(QUrl((m_session ? m_session->base() : Session::live()).toString(QUrl::StripTrailingSlash) + u"/rest/v1/rpc/"_s + question));
    r.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    r.setRawHeader("apikey", Session::appKey());
    r.setRawHeader("Authorization", "Bearer " + token.toUtf8());
    QNetworkReply *reply = m_net.post(r, QJsonDocument(args).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [reply, done] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray answer = reply->read(1 << 20);
        if (status == 0)
            done(tr("Can’t reach BMC+. Check the internet and try again."), {});
        else
            done(status < 300 ? QString() : Hub::explain(status, answer), answer);
    });
}

void Lost::join(const QString &name, const QString &model)
{
    if (m_joining || !m_id.isEmpty() || !m_session || !m_session->signedIn())
        return;
    m_joining = true;
    service({{u"do"_s, u"who"_s}}, [=, this](const QJsonObject &me) {
        const QString id = me[u"id"].toString();
        if (id.isEmpty() || !m_session) {
            m_joining = false;
            return;
        }
        const bool usb = me[u"kind"].toString() == u"usb";
        const QJsonObject args{{u"laptop"_s, id}, {u"new_print"_s, me[u"print"]}, {u"new_name"_s, usb ? tr("%1’s USB").arg(name) : tr("%1’s laptop").arg(name)},
                               {u"new_model"_s, usb ? tr("bmcOS on a USB") : model}, {u"new_kind"_s, me[u"kind"]}, {u"new_version"_s, u""_s}};
        m_session->withToken(this, [=, this](const QString &token, const QString &problem) {
            if (!problem.isEmpty()) {
                m_joining = false;
                return;
            }
            post(token, u"os_laptop_join"_s, args, [this, id](const QString &problem, const QByteArray &) {
                m_joining = false;
                if (!problem.isEmpty())
                    return;
                m_id = id;
                Q_EMIT changed();
                look();
            });
        });
    });
}

void Lost::look() { service({{u"do"_s, u"look"_s}}, [](const QJsonObject &) {}); }

void Lost::signInOnce(const QString &email, const QString &password, Token use, std::function<void(const QString &)> failed)
{
    auto *once = new Session(m_session ? m_session->base() : Session::live(), {}, this);
    connect(once, &Session::entered, this, [=, this](const QString &problem) {
        if (!problem.isEmpty()) {
            once->deleteLater();
            failed(problem);
            return;
        }
        once->withToken(this, [=](const QString &token, const QString &) { use(token, once); });
    });
    once->signIn(email, password);
}

void Lost::sure(const QString &email, const QString &password, const QString &question, const QString &args, const QJSValue &done)
{
    auto end = [this, done](const QString &problem, const QByteArray &answer) {
        setBusy(false);
        if (done.isCallable())
            done.call({problem, QString::fromUtf8(answer)});
    };
    if (m_busy)
        return;
    setBusy(true);
    const QJsonObject o = QJsonDocument::fromJson(args.toUtf8()).object();
    signInOnce(email, password, [=, this](const QString &token, Session *with) {
        post(token, question, o, [=](const QString &problem, const QByteArray &answer) {
            with->signOut();
            QTimer::singleShot(10000, with, &QObject::deleteLater);   // signing out still has to reach BMC+
            end(problem, answer);
        });
    }, [end](const QString &problem) { end(problem, {}); });
}

void Lost::release(const QString &email, const QString &password)
{
    if (m_busy)
        return;
    setBusy(true);
    auto end = [this](const QString &problem) {
        setBusy(false);
        if (problem.isEmpty())
            look();
        Q_EMIT released(problem);
    };
    service({{u"do"_s, u"who"_s}}, [=, this](const QJsonObject &me) {
        const QString id = me[u"id"].toString();
        if (id.isEmpty())
            return end(tr("The lock isn’t answering. Hold the power button to restart."));
        signInOnce(email, password, [=, this](const QString &token, Session *with) {
            auto finish = [=](const QString &problem) {
                with->signOut();
                QTimer::singleShot(10000, with, &QObject::deleteLater);
                end(problem);
            };
            post(token, u"os_laptop_release"_s, {{u"laptop"_s, id}}, [=, this](const QString &problem, const QByteArray &answer) {
                if (!answer.contains("no longer on the list"))
                    return finish(problem);
                // It was unlocked and taken off the list while this laptop wasn't listening. Joining again says so.
                post(token, u"os_laptop_join"_s, {{u"laptop"_s, id}, {u"new_print"_s, me[u"print"]}, {u"new_name"_s, tr("Laptop")}, {u"new_model"_s, u""_s}, {u"new_kind"_s, me[u"kind"]}, {u"new_version"_s, u""_s}},
                     [=](const QString &worse, const QByteArray &) { finish(worse); });
            });
        }, end);
    });
}
