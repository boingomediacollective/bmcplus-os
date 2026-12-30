#include "shared.h"
#include "session.h"
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <memory>

using namespace Qt::StringLiterals;

QString Shared::at() { return QDir::homePath() + u"/Shared"_s; }

bool Shared::inside(const QString &path)
{
    const QString p = QDir::cleanPath(path), root = at();
    return p == root || p.startsWith(root + u'/');
}

QString Shared::rel(const QString &path) { return QDir::cleanPath(path).mid(at().size() + 1); }

QString Shared::words(const QString &no)
{
    if (no == u"code") return tr("That code didn’t work. Codes work once, for 15 minutes.");
    if (no == u"nobody") return tr("The home PC didn’t answer. Check that BMC+ Share is open there and both are online.");
    if (no == u"off") return tr("The home PC is off or not online.");
    if (no == u"unplugged") return tr("The external drive isn’t plugged in at home.");
    if (no == u"signin") return tr("Sign in to BMC+ first.");
    if (no == u"busy") return tr("It’s open in a program on the home PC.");
    if (no == u"full") return tr("The shared drive is full.");
    if (no == u"gone") return tr("It isn’t there anymore.");
    return tr("That didn’t work. Try again.");
}

Shared::Shared(Session *session, QObject *parent, const QString &socket) : QObject(parent), m_session(session),
    m_socket(socket.isEmpty() ? qEnvironmentVariable("XDG_RUNTIME_DIR") + u"/bmc-drive"_s : socket)
{
    m_again.setSingleShot(true);
    m_again.setInterval(2000);
    connect(&m_again, &QTimer::timeout, this, [this] { m_line.connectToServer(m_socket); });
    connect(&m_line, &QLocalSocket::readyRead, this, [this] {
        while (m_line.canReadLine())
            hear(QJsonDocument::fromJson(m_line.readLine()).object());
    });
    // It starts on its own and may start after us.
    connect(&m_line, &QLocalSocket::stateChanged, this, [this](QLocalSocket::LocalSocketState s) {
        if (s != QLocalSocket::UnconnectedState)
            return;
        m_again.start();
        const auto waiting = std::exchange(m_waiting, {});
        for (const Then &t : waiting)
            if (t)
                t({}, u"failed"_s);
        setState(u"missing"_s);
    });
    if (session)
        connect(session, &Session::changed, this, &Shared::token);
    m_line.connectToServer(m_socket);
}

void Shared::setState(const QString &s)
{
    if (m_state == s)
        return;
    m_state = s;
    if (s != u"on")
        m_others.clear();
    Q_EMIT changed();
}

// The key is handed over only when bmc-drive asks, and it never writes it down.
void Shared::token()
{
    if (!m_session)
        return;
    if (!m_session->signedIn()) {
        ask({{u"do"_s, u"token"_s}, {u"token"_s, QString()}});
        return;
    }
    m_session->withToken(this, [this](const QString &token, const QString &) {
        ask({{u"do"_s, u"token"_s}, {u"token"_s, token}});
    });
}

void Shared::ask(QJsonObject what, Then then)
{
    if (m_line.state() != QLocalSocket::ConnectedState) {
        if (then)
            then({}, u"failed"_s);
        return;
    }
    const int id = ++m_next;
    what[u"id"_s] = id;
    if (then)
        m_waiting.insert(id, std::move(then));
    m_line.write(QJsonDocument(what).toJson(QJsonDocument::Compact) + '\n');
}

void Shared::hear(const QJsonObject &o)
{
    const QString say = o[u"say"].toString();
    if (say.isEmpty()) {
        if (const Then t = m_waiting.take(o[u"id"].toInt()))
            t(o[u"ok"], o[u"no"].toString());
        return;
    }
    if (say == u"token") {
        token();
    } else if (say == u"status") {
        m_drive = o[u"drive"].toString();
        m_person = o[u"person"].toString();
        m_others.clear();
        for (const auto &p : o[u"people"].toArray())
            if (p.toString() != m_person)
                m_others << p.toString();
        m_room = o[u"total"].toDouble() > 0 ? tr("%1 free").arg(QLocale().formattedDataSize(o[u"free"].toInteger(), 1, QLocale::DataSizeTraditionalFormat)) : QString();
        const qint64 lost = o[u"lost"].toInteger();
        m_lost = lost > 0 ? QLocale().formattedDataSize(lost, 1, QLocale::DataSizeTraditionalFormat) : QString();
        QVariantMap kept;
        QStringList mine, both;
        for (const auto &v : o[u"kept"].toArray()) {
            const QJsonObject k = v.toObject();
            const QString s = k[u"state"].toString();
            const double total = k[u"total"].toDouble();
            const QString path = at() + u'/' + k[u"path"].toString();
            if (k[u"mine"].toBool())
                mine << path;
            if (k[u"both"].toBool())
                both << path;
            const int big = k[u"big"].toInt();
            kept.insert(path,
                        s == u"copying" ? tr("Copying %1%").arg(total > 0 ? int(100 * k[u"done"].toDouble() / total) : 0)
                        : s == u"room"  ? tr("Not enough room on this laptop")
                        : s == u"waiting" ? tr("Waiting for the drive")
                        : big == 1 ? tr("Copied, except 1 file over 500 MB") : big > 1 ? tr("Copied, except %1 files over 500 MB").arg(big) : QString());
        }
        if (kept != m_kept || mine != m_mine || both != m_both) {
            m_kept = kept;
            m_mine = mine;
            m_both = both;
            Q_EMIT keptChanged();
        }
        m_state = o[u"state"].toString();
        Q_EMIT changed();
    } else if (say == u"changed") {
        const QString f = o[u"folder"].toString();
        Q_EMIT folderChanged(f.isEmpty() ? QString() : at() + u'/' + f);
    } else if (say == u"clash") {
        Q_EMIT clash(at() + u'/' + o[u"path"].toString(), at() + u'/' + o[u"copy"].toString(), o[u"by"].toString());
    } else if (say == u"unsaved") {
        Q_EMIT unsaved(at() + u'/' + o[u"path"].toString());
    } else if (say == u"trash" && !m_trash.isEmpty()) {
        loadTrash();
    }
}

void Shared::link(const QString &code)
{
    if (m_linking)
        return;
    if (m_session && !m_session->signedIn()) {
        Q_EMIT linked(words(u"signin"_s));
        return;
    }
    m_linking = true;
    Q_EMIT changed();
    ask({{u"do"_s, u"link"_s}, {u"code"_s, code}}, [this](const QJsonValue &, const QString &no) {
        m_linking = false;
        Q_EMIT changed();
        Q_EMIT linked(no.isEmpty() ? QString() : words(no));
    });
}

void Shared::unlink() { ask({{u"do"_s, u"unlink"_s}}); }
void Shared::retry() { ask({{u"do"_s, u"retry"_s}}); }

void Shared::bin(const QStringList &paths)
{
    struct Tally { qsizetype left; QString no; };
    auto t = std::make_shared<Tally>(Tally{paths.size(), {}});
    for (const QString &p : paths) {
        auto then = [this, t](const QJsonValue &, const QString &no) {
            if (!no.isEmpty())
                t->no = no;
            if (--t->left == 0)
                Q_EMIT binned(t->no.isEmpty() ? QString() : words(t->no));
        };
        if (inside(p) && !rel(p).isEmpty())
            ask({{u"do"_s, u"delete"_s}, {u"path"_s, rel(p)}}, then);
        else
            then({}, u"failed"_s);
    }
}

void Shared::loadTrash()
{
    ask({{u"do"_s, u"trash"_s}}, [this](const QJsonValue &a, const QString &no) {
        if (!no.isEmpty()) {
            Q_EMIT problem(words(no));
            return;
        }
        m_trash.clear();
        for (const auto &v : a.toArray()) {
            const QJsonObject b = v.toObject();
            const QDateTime when = QDateTime::fromMSecsSinceEpoch(b[u"when"].toInteger());
            const int left = qMax(0, 30 - int(when.daysTo(QDateTime::currentDateTime())));
            m_trash << QVariantMap{{u"id"_s, b[u"id"].toString()}, {u"name"_s, b[u"name"].toString()}, {u"folder"_s, b[u"folder"].toBool()},
                                   {u"about"_s, (b[u"replaced"].toBool() ? tr("Older version, replaced by %1") : tr("Deleted by %1")).arg(b[u"by"].toString())},
                                   {u"left"_s, left == 1 ? tr("1 day left") : tr("%1 days left").arg(left)}};
        }
        Q_EMIT trashChanged();
    });
}

void Shared::putBack(const QString &id)
{
    ask({{u"do"_s, u"back"_s}, {u"item"_s, id}}, [this](const QJsonValue &, const QString &no) {
        if (!no.isEmpty())
            Q_EMIT problem(words(no));
        loadTrash();
    });
}

void Shared::keep(const QString &path, bool on)
{
    if (inside(path) && !rel(path).isEmpty())
        ask({{u"do"_s, u"keep"_s}, {u"path"_s, rel(path)}, {u"on"_s, on}});
}

void Shared::backUp(const QString &path, bool on)
{
    if (inside(path) && !rel(path).isEmpty())
        ask({{u"do"_s, u"both"_s}, {u"path"_s, rel(path)}, {u"on"_s, on}}, [this](const QJsonValue &, const QString &no) {
            if (!no.isEmpty())
                Q_EMIT problem(words(no));
        });
}

void Shared::restore(bool on)
{
    if (m_restoring)
        return;
    m_restoring = true;
    Q_EMIT changed();
    ask({{u"do"_s, u"restore"_s}, {u"on"_s, on}}, [this](const QJsonValue &, const QString &no) {
        m_restoring = false;
        Q_EMIT changed();
        if (!no.isEmpty())
            Q_EMIT problem(words(no));
    });
}
