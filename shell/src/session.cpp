#include "session.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrlQuery>

using namespace Qt::StringLiterals;

namespace {
QString offline() { return Session::tr("Can’t reach BMC+. Check the internet and try again."); }
}

QUrl Session::live()
{
    // Only this computer may stand in for the real service, so a stray setting can't send a password elsewhere.
    const QUrl pretend(qEnvironmentVariable("BMC_API"));
    if (pretend.scheme() == u"http"_s && pretend.host() == u"127.0.0.1"_s)
        return pretend;
    return QUrl(u"https://cssqsnvwiqndjyfnrnax.supabase.co"_s);
}

QByteArray Session::appKey() { return "sb_publishable_7kfZaqXGS1bhd-tHnDjDZg_UYa-4ucW"; }

QString Session::place()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc/session"_s;
}

Session::Session(const QUrl &base, const QString &keep, QObject *parent) : QObject(parent), m_base(base), m_keep(keep)
{
    m_net.setRedirectPolicy(QNetworkRequest::ManualRedirectPolicy);
    m_net.setTransferTimeout(15000);
    load();
}

void Session::setBusy(bool on)
{
    if (m_busy == on)
        return;
    m_busy = on;
    Q_EMIT busyChanged();
}

void Session::send(const QByteArray &verb, const QString &path, const QJsonObject &body, const QString &token, Done done)
{
    QUrl url = m_base;
    const qsizetype q = path.indexOf(u'?');
    url.setPath(q < 0 ? path : path.left(q));
    if (q >= 0)
        url.setQuery(path.mid(q + 1));
    QNetworkRequest ask(url);
    ask.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    ask.setRawHeader("apikey", appKey());
    if (!token.isEmpty())
        ask.setRawHeader("Authorization", "Bearer " + token.toUtf8());
    QNetworkReply *r = m_net.sendCustomRequest(ask, verb, verb == "GET" ? QByteArray() : QJsonDocument(body).toJson(QJsonDocument::Compact));
    connect(r, &QNetworkReply::finished, this, [r, done] {
        r->deleteLater();
        const int status = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QJsonDocument d = QJsonDocument::fromJson(r->read(1 << 20));
        done(status, d.isArray() ? d.array().at(0).toObject() : d.object());
    });
}

void Session::signIn(const QString &email, const QString &password)
{
    const QString mail = email.trimmed().toLower();
    if (mail.isEmpty() || password.isEmpty()) {
        Q_EMIT entered(mail.isEmpty() ? tr("Type your email.") : tr("Type your password."));
        return;
    }
    if (m_busy)
        return;
    setBusy(true);
    const int turn = ++m_turn;
    auto stop = [this](const QString &why) { setBusy(false); Q_EMIT entered(why); };
    send("POST", u"/auth/v1/token?grant_type=password"_s, {{u"email"_s, mail}, {u"password"_s, password}}, {}, [=, this](int status, const QJsonObject &a) {
        if (turn != m_turn)
            return;
        const QString token = a[u"access_token"].toString(), again = a[u"refresh_token"].toString(), id = a[u"user"][u"id"].toString();
        if (status == 0 || status >= 500)
            return stop(offline());
        if (status == 429)
            return stop(tr("Too many tries. Wait a few minutes."));
        if (a[u"error_code"].toString() == u"email_not_confirmed")
            return stop(tr("Confirm your email first. The link is in your inbox."));
        if (status != 200 || token.isEmpty() || again.isEmpty() || id.isEmpty())
            return stop(tr("That email and password don’t match."));
        const QDateTime until = clock().addSecs(a[u"expires_in"].toInteger(3600));
        QUrlQuery q;
        q.addQueryItem(u"id"_s, u"eq."_s + id);
        q.addQueryItem(u"select"_s, u"role,display_name"_s);
        send("GET", u"/rest/v1/profiles?"_s + q.toString(QUrl::FullyEncoded), {}, token, [=, this](int status, const QJsonObject &p) {
            if (turn != m_turn)
                return;
            if (status != 200)
                return stop(offline());
            if (p[u"role"].toString() != u"admin") {
                send("POST", u"/auth/v1/logout?scope=local"_s, {}, token, [](int, const QJsonObject &) {});
                return stop(tr("This is the Founders Edition, and that account isn’t a founder."));
            }
            m_token = token; m_refresh = again; m_until = until;
            m_email = mail; m_id = id; m_role = p[u"role"].toString(); m_name = p[u"display_name"].toString();
            save();
            setBusy(false);
            Q_EMIT changed();
            Q_EMIT entered({});
        });
    });
}

void Session::sendReset(const QString &email)
{
    const QString mail = email.trimmed().toLower();
    if (!mail.contains(u'@')) {
        Q_EMIT resetSent(tr("Type your email."));
        return;
    }
    send("POST", u"/auth/v1/recover"_s, {{u"email"_s, mail}}, {}, [this](int status, const QJsonObject &) {
        Q_EMIT resetSent(status == 200 ? QString() : status == 429 ? tr("Too many tries. Wait a few minutes.") : offline());
    });
}

void Session::signOut()
{
    if (!m_token.isEmpty())
        send("POST", u"/auth/v1/logout?scope=local"_s, {}, m_token, [](int, const QJsonObject &) {});
    forget();
}

void Session::forget()
{
    ++m_turn;
    m_refreshing = false;
    m_token.clear(); m_refresh.clear(); m_email.clear(); m_id.clear(); m_role.clear(); m_name.clear();
    m_until = {};
    if (!m_keep.isEmpty())
        QFile::remove(m_keep);
    setBusy(false);
    const auto waiting = std::exchange(m_waiting, {});
    Q_EMIT changed();
    for (const Waiting &w : waiting)
        if (w.owner)
            w.use({}, tr("Sign in to BMC+ again."));
}

void Session::withToken(QObject *owner, Use use)
{
    if (!signedIn()) {
        use({}, tr("Sign in to BMC+ first."));
        return;
    }
    if (!m_token.isEmpty() && clock().secsTo(m_until) > 60) {
        use(m_token, {});
        return;
    }
    m_waiting.append({owner, std::move(use)});
    refresh();
}

// BMC+ swaps the long-lived key each time it is used, so only one swap may run at a time.
void Session::refresh()
{
    if (m_refreshing)
        return;
    m_refreshing = true;
    const int turn = m_turn;
    send("POST", u"/auth/v1/token?grant_type=refresh_token"_s, {{u"refresh_token"_s, m_refresh}}, {}, [=, this](int status, const QJsonObject &a) {
        if (turn != m_turn)
            return;
        if (status == 400 || status == 401 || status == 403) {
            forget();
            return;
        }
        m_refreshing = false;
        const QString token = a[u"access_token"].toString(), again = a[u"refresh_token"].toString();
        const bool fine = status == 200 && !token.isEmpty() && !again.isEmpty();
        if (fine) {
            m_token = token; m_refresh = again;
            m_until = clock().addSecs(a[u"expires_in"].toInteger(3600));
            save();
        }
        const auto waiting = std::exchange(m_waiting, {});
        for (const Waiting &w : waiting)
            if (w.owner)
                w.use(fine ? token : QString(), fine ? QString() : offline());
    });
}

void Session::save() const
{
    if (m_keep.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_keep).path());
    QSaveFile f(m_keep);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write(QJsonDocument(QJsonObject{{u"refresh"_s, m_refresh}, {u"email"_s, m_email}, {u"id"_s, m_id}, {u"role"_s, m_role}, {u"name"_s, m_name}}).toJson());
    f.commit();
}

void Session::load()
{
    QFile f(m_keep);
    if (m_keep.isEmpty() || !f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    m_refresh = o[u"refresh"].toString(); m_email = o[u"email"].toString(); m_id = o[u"id"].toString();
    m_role = o[u"role"].toString(); m_name = o[u"name"].toString();
}
