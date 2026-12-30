#include "mailbox.h"
#include "drawer.h"
#include "mailtext.h"
#include <KIMAP/AppendJob>
#include <KIMAP/CopyJob>
#include <KIMAP/ExpungeJob>
#include <KIMAP/FetchJob>
#include <KIMAP/ListJob>
#include <KIMAP/LoginJob>
#include <KIMAP/MoveJob>
#include <KIMAP/SearchJob>
#include <KIMAP/SelectJob>
#include <KIMAP/SessionUiProxy>
#include <KIMAP/StatusJob>
#include <KIMAP/StoreJob>
#include <KMime/Util>
#include <KSMTP/LoginJob>
#include <KSMTP/SendJob>
#include <KSMTP/Session>
#include <KSMTP/SessionUiProxy>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimeZone>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace {
constexpr int kPage = 50;
constexpr qint64 kBiggest = 24 * 1000 * 1000;       // what mail servers take, after attachments grow by a third

bool isHere(const QString &host) { return host == "localhost"_L1 || QHostAddress(host).isLoopback(); }

// A certificate that doesn't check out ends it. The one exception never leaves the laptop: a helper such as
// Proton Mail Bridge, which runs here and makes its own.
struct ImapTrust : KIMAP::SessionUiProxy {
    explicit ImapTrust(bool h) : here(h) {}
    bool ignoreSslError(const KSslErrorUiData &) override { return here; }
    bool here;
};
struct SmtpTrust : KSmtp::SessionUiProxy {
    explicit SmtpTrust(bool h) : here(h) {}
    bool ignoreSslError(const KSslErrorUiData &) override { return here; }
    bool here;
};

QString idFor(const QString &address) { return QString::fromLatin1(QCryptographicHash::hash(address.trimmed().toLower().toUtf8(), QCryptographicHash::Sha256).toHex().left(16)); }
QVariantMap spot(const QString &host, int port, const QString &tls) { return {{u"host"_s, host}, {u"port"_s, port}, {u"tls"_s, tls}}; }
QString headline(const QString &s) { return QString(s).replace(QRegularExpression(u"[\\r\\n\\t]+"_s), u" "_s).simplified(); }
QVariantMap row(qint64 uid, const KMime::Message::Ptr &m, const QList<QByteArray> &flags)
{
    const auto from = m->from()->mailboxes();
    const QString address = from.isEmpty() ? QString() : QString::fromUtf8(from.first().address());
    QString name = from.isEmpty() ? QString() : headline(from.first().name());
    if (name.isEmpty())
        name = address;
    QStringList to;
    for (const auto &b : m->to()->mailboxes())
        to << (b.name().isEmpty() ? QString::fromUtf8(b.address()) : headline(b.name()));
    const auto has = [&](const char *f) { return std::any_of(flags.begin(), flags.end(), [f](const QByteArray &x) { return x.compare(f, Qt::CaseInsensitive) == 0; }); };
    const QDateTime at = m->date()->dateTime();
    return {{u"uid"_s, double(uid)}, {u"from"_s, name.left(200)}, {u"address"_s, address.left(300)}, {u"to"_s, to.join(u", "_s).left(300)},
            {u"subject"_s, headline(m->subject()->asUnicodeString()).left(500)}, {u"at"_s, double(at.isValid() ? at.toMSecsSinceEpoch() : 0)},
            {u"seen"_s, has("\\Seen")}, {u"star"_s, has("\\Flagged")}, {u"answered"_s, has("\\Answered")}};
}
}

MailBox::MailBox(QObject *parent, const QString &folder)
    : QObject(parent)
    , m_dir(folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc"_s : folder)
    , m_cache(folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/bmc/mail"_s : folder + u"/cache"_s)
{
    QFile f(m_dir + u"/mail.json"_s);
    if (f.open(QIODevice::ReadOnly))
        m_accounts = QJsonDocument::fromJson(f.readAll()).object()[u"accounts"].toArray().toVariantList();
    connect(&m_beat, &QTimer::timeout, this, [this] {
        if (!m_watching || m_account.isEmpty())
            return;
        if (m_state == "offline"_L1)
            join();
        else if (m_state == "on"_L1 && m_query.isEmpty() && !m_loading)
            select(true);
    });
    m_beat.start(60000);
    if (!m_accounts.isEmpty())
        QTimer::singleShot(0, this, [this] { if (m_account.isEmpty() && !m_accounts.isEmpty()) setAccount(m_accounts.first().toMap()[u"id"_s].toString()); });
}

MailBox::~MailBox() { leave(); }

QVariantList MailBox::accounts() const
{
    QVariantList out;
    for (const QVariant &a : m_accounts) {
        const auto m = a.toMap();
        out << QVariantMap{{u"id"_s, m[u"id"_s]}, {u"address"_s, m[u"address"_s]}, {u"name"_s, m[u"name"_s]}, {u"kind"_s, guess(m[u"address"_s].toString())[u"kind"_s]},
                           {u"user"_s, m[u"user"_s]}, {u"imap"_s, m[u"imap"_s]}, {u"smtp"_s, m[u"smtp"_s]}};
    }
    return out;
}

QVariantMap MailBox::current() const
{
    for (const QVariant &a : m_accounts)
        if (a.toMap()[u"id"_s] == m_account)
            return a.toMap();
    return {};
}

void MailBox::saveAccounts()
{
    QDir().mkpath(m_dir);
    QSaveFile f(m_dir + u"/mail.json"_s);
    if (f.open(QIODevice::WriteOnly)) {
        f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
        f.write(QJsonDocument(QJsonObject{{u"accounts"_s, QJsonArray::fromVariantList(m_accounts)}}).toJson());
        f.commit();
    }
    Q_EMIT accountsChanged();
}

QVariantMap MailBox::guess(const QString &raw)
{
    const QString domain = raw.trimmed().toLower().section(u'@', -1);
    const auto known = [](const QString &kind, const QString &title, const QString &site, const QString &how, const QString &page, const QVariantMap &in, const QVariantMap &out) {
        return QVariantMap{{u"kind"_s, kind}, {u"title"_s, title}, {u"site"_s, site}, {u"how"_s, how}, {u"page"_s, page}, {u"imap"_s, in}, {u"smtp"_s, out}};
    };
    if (domain == "gmail.com"_L1 || domain == "googlemail.com"_L1)
        return known(u"gmail"_s, u"Gmail"_s, u"https://mail.google.com/"_s, u"app-password"_s, u"https://myaccount.google.com/apppasswords"_s,
                     spot(u"imap.gmail.com"_s, 993, u"tls"_s), spot(u"smtp.gmail.com"_s, 465, u"tls"_s));
    if (QStringList{u"proton.me"_s, u"protonmail.com"_s, u"pm.me"_s, u"protonmail.ch"_s}.contains(domain))
        return known(u"proton"_s, u"Proton Mail"_s, u"https://mail.proton.me/"_s, u"website"_s, u"https://proton.me/mail/bridge"_s,
                     spot(u"127.0.0.1"_s, 1143, u"start"_s), spot(u"127.0.0.1"_s, 1025, u"start"_s));
    if (QStringList{u"icloud.com"_s, u"me.com"_s, u"mac.com"_s}.contains(domain))
        return known(u"icloud"_s, u"iCloud Mail"_s, u"https://www.icloud.com/mail"_s, u"app-password"_s, u"https://account.apple.com/"_s,
                     spot(u"imap.mail.me.com"_s, 993, u"tls"_s), spot(u"smtp.mail.me.com"_s, 587, u"start"_s));
    if (domain.startsWith(u"yahoo.") || domain == "ymail.com"_L1 || domain == "rocketmail.com"_L1)
        return known(u"yahoo"_s, u"Yahoo Mail"_s, u"https://mail.yahoo.com/"_s, u"app-password"_s, u"https://login.yahoo.com/account/security"_s,
                     spot(u"imap.mail.yahoo.com"_s, 993, u"tls"_s), spot(u"smtp.mail.yahoo.com"_s, 465, u"tls"_s));
    if (domain == "outlook.com"_L1 || domain == "live.com"_L1 || domain == "msn.com"_L1 || domain.startsWith(u"hotmail."))
        return known(u"outlook"_s, u"Outlook"_s, u"https://outlook.live.com/mail/"_s, u"website"_s, {}, {}, {});
    if (domain.isEmpty() || !domain.contains(u'.'))
        return {};
    return known(u"other"_s, domain, {}, u"password"_s, {}, spot(u"imap."_s + domain, 993, u"tls"_s), spot(u"smtp."_s + domain, 465, u"tls"_s));
}

MailBox::Server MailBox::server(const QVariant &v)
{
    const auto m = v.toMap();
    return {m[u"host"_s].toString().trimmed(), m[u"port"_s].toInt(), m[u"tls"_s].toString()};
}

KIMAP::Session *MailBox::line(const Server &s, QObject *parent)
{
    auto *k = new KIMAP::Session(s.host, quint16(s.port), parent);
    k->setUiProxy(KIMAP::SessionUiProxy::Ptr(new ImapTrust(isHere(s.host))));
    k->setTimeout(40);
    return k;
}

void MailBox::login(KIMAP::Session *s, const QVariantMap &a, const QString &password, std::function<void(KJob *)> then)
{
    const Server in = server(a[u"imap"_s]);
    auto *j = new KIMAP::LoginJob(s);
    j->setUserName(a.value(u"user"_s, a[u"address"_s]).toString());
    j->setPassword(password);
    j->setEncryptionMode(in.tls == "start"_L1 ? KIMAP::LoginJob::STARTTLS : in.tls == "none"_L1 && isHere(in.host) ? KIMAP::LoginJob::Unencrypted : KIMAP::LoginJob::SSLorTLS);
    connect(j, &KJob::result, this, [then](KJob *job) { then(job); });
    j->start();
}

QString MailBox::whyNot(KJob *job, const QVariantMap &a, bool incoming)
{
    const QString said = job->errorText();
    qWarning("mail: %s: %d", incoming ? "reading" : "sending", job->error());     // never what it said: that can name the person
    if (job->error() == KIMAP::LoginJob::ERR_COULD_NOT_CONNECT || said.contains(u"connection"_s, Qt::CaseInsensitive) || said.contains(u"host"_s, Qt::CaseInsensitive))
        return tr("Couldn’t reach %1. Check the internet and the server’s name.").arg(server(a[incoming ? u"imap"_s : u"smtp"_s]).host);
    const QString how = guess(a[u"address"_s].toString())[u"how"_s].toString();
    if (how == "app-password"_L1)
        return tr("%1 didn’t take that. Use an app password, not your usual one.").arg(guess(a[u"address"_s].toString())[u"title"_s].toString());
    return tr("The mailbox didn’t take that address and password.");
}

void MailBox::add(const QVariantMap &raw)
{
    QVariantMap a = raw;
    const QString address = a[u"address"_s].toString().trimmed();
    bool ok = false;
    if (addresses(address, &ok).size() != 1 || !ok) {
        Q_EMIT added(tr("Type your whole email address."));
        return;
    }
    const QVariantMap known = guess(address);
    if (server(a[u"imap"_s]).host.isEmpty())
        a[u"imap"_s] = known[u"imap"_s];
    if (server(a[u"smtp"_s]).host.isEmpty())
        a[u"smtp"_s] = known[u"smtp"_s];
    QString password = a.take(u"password"_s).toString();
    if (known[u"how"_s] == "app-password"_L1)
        password.remove(u' ');          // they are shown in groups of four
    for (const QString &k : {u"imap"_s, u"smtp"_s}) {
        const Server s = server(a[k]);
        if (s.host.isEmpty() || s.port < 1 || s.port > 65535 || (s.tls != "tls"_L1 && s.tls != "start"_L1 && !(s.tls == "none"_L1 && isHere(s.host)))) {
            Q_EMIT added(tr("Fill in the servers. Your email provider’s help pages list them."));
            return;
        }
    }
    if (password.isEmpty()) {
        Q_EMIT added(tr("Type the password."));
        return;
    }
    a[u"address"_s] = address;
    a[u"id"_s] = idFor(address);
    if (a[u"user"_s].toString().isEmpty())
        a[u"user"_s] = address;
    auto *s = line(server(a[u"imap"_s]), this);
    login(s, a, password, [=, this](KJob *j) {
        const QString no = j->error() ? whyNot(j, a, true) : QString();
        s->close();
        s->deleteLater();
        if (!no.isEmpty()) {
            Q_EMIT added(no);
            return;
        }
        deliver(a, password, {}, {}, [=, this](const QString &why) {
            if (!why.isEmpty()) {
                Q_EMIT added(why);
                return;
            }
            Keeper::put(this, u"mail-"_s + a[u"id"_s].toString(), password, [=, this](bool kept) {
                if (!kept) {
                    Q_EMIT added(tr("The password couldn’t be kept safely, so nothing was saved. Try again."));
                    return;
                }
                m_accounts.removeIf([&](const QVariant &x) { return x.toMap()[u"id"_s] == a[u"id"_s]; });
                m_accounts << a;
                saveAccounts();
                m_account.clear();
                setAccount(a[u"id"_s].toString());
                Q_EMIT added({});
            });
        });
    });
}

void MailBox::remove(const QString &id)
{
    if (id == m_account)
        setAccount({});
    m_accounts.removeIf([&](const QVariant &x) { return x.toMap()[u"id"_s] == id; });
    Keeper::put(this, u"mail-"_s + id, {}, [](bool) {});
    static const QRegularExpression plain(u"\\A[0-9a-f]{16}\\z"_s);
    if (plain.match(id).hasMatch())
        QDir(m_cache + u'/' + id).removeRecursively();
    saveAccounts();
    if (m_account.isEmpty() && !m_accounts.isEmpty())
        setAccount(m_accounts.first().toMap()[u"id"_s].toString());
}

void MailBox::to(const QString &state, const QString &problem)
{
    if (m_state == state && m_problem == problem)
        return;
    m_state = state;
    m_problem = problem;
    Q_EMIT stateChanged();
}

void MailBox::leave()
{
    ++m_turn;
    if (m_session) {
        m_session->disconnect(this);
        m_session->close();
        m_session->deleteLater();
        m_session = nullptr;
    }
}

QString MailBox::cachePath(const QString &name) const { return m_cache + u'/' + m_account + u'/' + name; }

void MailBox::setAccount(const QString &id)
{
    if (id == m_account)
        return;
    leave();
    m_account = id;
    m_open.clear();
    m_folders.clear();
    m_known.clear();
    m_list.clear();
    m_query.clear();
    m_low = m_next = 0;
    m_count = 0;
    m_loading = false;
    m_folder = u"INBOX"_s;
    if (!current().isEmpty()) {         // what was there last time, until the server answers
        QFile f(cachePath(u"seen.json"_s));
        if (f.open(QIODevice::ReadOnly)) {
            const auto o = QJsonDocument::fromJson(f.readAll()).object();
            m_folders = o[u"folders"].toArray().toVariantList();
            m_list = o[u"list"].toArray().toVariantList();
            remember(m_list);
        }
        join();
    } else {
        m_account.clear();
        to(u"none"_s);
    }
    Q_EMIT accountChanged();
    Q_EMIT foldersChanged();
    Q_EMIT folderChanged();
    Q_EMIT listChanged();
}

void MailBox::join()
{
    leave();
    const QVariantMap a = current();
    const int turn = m_turn;
    to(u"joining"_s);
    Keeper::get(this, u"mail-"_s + m_account, [=, this](const QString &password) {
        if (turn != m_turn)
            return;
        if (password.isEmpty()) {
            to(u"refused"_s, tr("Type the password for %1 again.").arg(a[u"address"_s].toString()));
            return;
        }
        m_session = line(server(a[u"imap"_s]), this);
        connect(m_session, &KIMAP::Session::connectionLost, this, [this] {
            const bool was = m_state == "on"_L1;
            leave();
            m_loading = false;
            Q_EMIT listChanged();
            if (was || m_state == "joining"_L1)
                to(u"offline"_s, tr("Not connected. Showing what was here last."));
        });
        login(m_session, a, password, [=, this](KJob *j) {
            if (turn != m_turn)
                return;
            if (j->error()) {
                const bool reach = j->error() == KIMAP::LoginJob::ERR_COULD_NOT_CONNECT || j->errorText().contains(u"connection"_s, Qt::CaseInsensitive);
                const QString why = whyNot(j, a, true);
                leave();
                to(reach ? u"offline"_s : u"refused"_s, reach ? tr("Not connected. Showing what was here last.") : why);
                return;
            }
            to(u"on"_s);
            listFolders();
            select(false);
        });
    });
}

QString MailBox::roleOf(const QString &path, QChar separator, const QList<QByteArray> &flags)
{
    if (path.compare(u"INBOX", Qt::CaseInsensitive) == 0)
        return u"inbox"_s;
    static const QHash<QByteArray, QString> by{{"\\sent", u"sent"_s}, {"\\drafts", u"drafts"_s}, {"\\trash", u"trash"_s}, {"\\junk", u"junk"_s}, {"\\archive", u"archive"_s}, {"\\all", u"archive"_s}, {"\\flagged", u"star"_s}, {"\\important", u"hide"_s}};
    for (const QByteArray &f : flags) {
        if (f.toLower() == "\\noselect" || f.toLower() == "\\nonexistent")
            return u"hide"_s;
        if (const auto r = by.find(f.toLower()); r != by.end())
            return *r;
    }
    static const QHash<QString, QString> names{{u"sent"_s, u"sent"_s}, {u"sent items"_s, u"sent"_s}, {u"sent messages"_s, u"sent"_s}, {u"sent mail"_s, u"sent"_s}, {u"drafts"_s, u"drafts"_s}, {u"draft"_s, u"drafts"_s},
                                               {u"trash"_s, u"trash"_s}, {u"deleted"_s, u"trash"_s}, {u"deleted items"_s, u"trash"_s}, {u"deleted messages"_s, u"trash"_s}, {u"bin"_s, u"trash"_s}, {u"junk"_s, u"junk"_s}, {u"spam"_s, u"junk"_s}, {u"junk email"_s, u"junk"_s}, {u"bulk mail"_s, u"junk"_s}, {u"archive"_s, u"archive"_s}, {u"archives"_s, u"archive"_s}, {u"all mail"_s, u"archive"_s}};
    const QString last = separator.isNull() ? path : path.section(separator, -1);
    return names.value(last.toLower());
}

void MailBox::listFolders()
{
    auto *j = new KIMAP::ListJob(m_session);
    j->setOption(KIMAP::ListJob::IncludeUnsubscribed);
    const int turn = m_turn;
    auto found = std::make_shared<QVariantList>();
    connect(j, &KIMAP::ListJob::mailBoxesReceived, this, [found](const QList<KIMAP::MailBoxDescriptor> &boxes, const QList<QList<QByteArray>> &flags) {
        for (qsizetype i = 0; i < boxes.size(); ++i) {
            const auto &b = boxes[i];
            const QString role = roleOf(b.name, b.separator, flags.value(i));
            if (role == "hide"_L1)
                continue;
            static const QHash<QString, QString> nice{{u"inbox"_s, tr("Inbox")}, {u"sent"_s, tr("Sent")}, {u"drafts"_s, tr("Drafts")}, {u"trash"_s, tr("Trash")}, {u"junk"_s, tr("Junk")}, {u"archive"_s, tr("Archive")}, {u"star"_s, tr("Starred")}};
            const bool taken = !role.isEmpty() && std::any_of(found->begin(), found->end(), [&](const QVariant &x) { return x.toMap()[u"role"_s] == role; });
            *found << QVariantMap{{u"path"_s, b.name}, {u"name"_s, taken || role.isEmpty() ? (b.separator.isNull() ? b.name : b.name.section(b.separator, -1)) : nice[role]}, {u"role"_s, taken ? QString() : role}, {u"unread"_s, 0}};
        }
    });
    connect(j, &KJob::result, this, [=, this](KJob *job) {
        if (turn != m_turn || job->error() || found->isEmpty())
            return;
        static const QStringList order{u"inbox"_s, u"star"_s, u"drafts"_s, u"sent"_s, u"archive"_s, u"junk"_s, u"trash"_s};
        std::stable_sort(found->begin(), found->end(), [](const QVariant &x, const QVariant &y) {
            const auto a = x.toMap(), b = y.toMap();
            const auto at = [](const QVariantMap &m) { const auto i = order.indexOf(m[u"role"_s].toString()); return i < 0 ? 99 : i; };
            return at(a) != at(b) ? at(a) < at(b) : at(a) == 99 && a[u"name"_s].toString().localeAwareCompare(b[u"name"_s].toString()) < 0;
        });
        for (QVariant &f : *found)
            for (const QVariant &old : std::as_const(m_folders))
                if (old.toMap()[u"path"_s] == f.toMap()[u"path"_s]) {
                    auto m = f.toMap();
                    m[u"unread"_s] = old.toMap()[u"unread"_s];
                    f = m;
                }
        m_folders = *found;
        Q_EMIT foldersChanged();
        countUnread();
    });
    j->start();
}

void MailBox::countUnread()
{
    if (!m_session)
        return;
    const int turn = m_turn;
    int asked = 0;
    for (const QVariant &f : std::as_const(m_folders)) {
        const QString path = f.toMap()[u"path"_s].toString(), role = f.toMap()[u"role"_s].toString();
        if (QStringList{u"sent"_s, u"trash"_s, u"archive"_s, u"star"_s}.contains(role) || ++asked > 25)
            continue;
        auto *j = new KIMAP::StatusJob(m_session);
        j->setMailBox(path);
        j->setDataItems({role == "drafts"_L1 ? "MESSAGES" : "UNSEEN"});
        connect(j, &KJob::result, this, [=, this](KJob *) {
            const auto got = j->status();
            if (turn != m_turn || got.isEmpty())
                return;
            for (QVariant &x : m_folders)
                if (auto m = x.toMap(); m[u"path"_s] == path && m[u"unread"_s].toInt() != got.first().second) {
                    m[u"unread"_s] = int(got.first().second);
                    x = m;
                    Q_EMIT foldersChanged();
                }
        });
        j->start();
    }
}

QString MailBox::roleFolder(const QString &role) const
{
    for (const QVariant &f : m_folders)
        if (f.toMap()[u"role"_s] == role)
            return f.toMap()[u"path"_s].toString();
    return {};
}

void MailBox::setFolder(const QString &path)
{
    if (path == m_folder && m_query.isEmpty())
        return;
    m_folder = path;
    m_query.clear();
    m_list.clear();
    m_low = m_next = 0;
    m_count = 0;
    Q_EMIT folderChanged();
    Q_EMIT listChanged();
    if (m_state == "on"_L1)
        select(false);
}

void MailBox::refresh()
{
    if (m_state == "on"_L1) {
        m_next = 0;
        select(false);
        countUnread();
    } else if (!m_account.isEmpty() && m_state != "joining"_L1) {
        join();
    }
}

void MailBox::select(bool quiet)
{
    if (!m_session)
        return;
    if (!quiet) {
        m_loading = true;
        Q_EMIT listChanged();
    }
    const int turn = m_turn;
    const QString folder = m_folder;
    auto *j = new KIMAP::SelectJob(m_session);
    j->setMailBox(folder);
    connect(j, &KJob::result, this, [=, this](KJob *) {
        if (turn != m_turn || folder != m_folder)
            return;
        if (j->error()) {
            m_loading = false;
            Q_EMIT listChanged();
            Q_EMIT failed(tr("That folder couldn’t be opened."));
            return;
        }
        if (quiet && j->messageCount() == m_count && j->nextUid() == m_next)
            return;
        const bool fresh = quiet && m_next > 0 && j->nextUid() > m_next;
        if (fresh && folder.compare(u"INBOX", Qt::CaseInsensitive) == 0)
            Q_EMIT arrived(int(j->nextUid() - m_next));
        m_count = j->messageCount();
        m_next = j->nextUid();
        if (m_count == 0) {
            m_low = 0;
            m_loading = false;
            show({}, true);
            return;
        }
        fetch(std::max(1, m_count - kPage + 1), m_count, true);
        if (quiet)
            countUnread();
    });
    j->start();
}

void MailBox::fetch(qint64 from, qint64 upto, bool first)
{
    auto *j = new KIMAP::FetchJob(m_session);
    j->setSequenceSet(KIMAP::ImapSet(from, upto));
    KIMAP::FetchJob::FetchScope what;
    what.mode = KIMAP::FetchJob::FetchScope::Headers;
    j->setScope(what);
    const int turn = m_turn;
    const QString folder = m_folder;
    auto got = std::make_shared<QMap<qint64, QVariant>>();
    connect(j, &KIMAP::FetchJob::messagesAvailable, this, [got](const QMap<qint64, KIMAP::Message> &all) {
        for (auto it = all.begin(); it != all.end(); ++it)
            if (it->message)
                (*got)[it.key()] = row(it->uid, it->message, it->flags);
    });
    connect(j, &KJob::result, this, [=, this](KJob *) {
        if (turn != m_turn || folder != m_folder || !m_query.isEmpty())
            return;
        m_loading = false;
        if (!j->error())
            m_low = from;
        QVariantList items = got->values();
        std::reverse(items.begin(), items.end());
        show(items, first);
    });
    j->start();
}

void MailBox::show(const QVariantList &items, bool first)
{
    if (first)
        m_list = items;
    else
        m_list += items;
    remember(items);
    Q_EMIT listChanged();
    if (first && m_query.isEmpty() && m_folder.compare(u"INBOX", Qt::CaseInsensitive) == 0)
        cacheList();
}

void MailBox::cacheList() const
{
    QDir().mkpath(cachePath({}));
    QFile::setPermissions(m_cache, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    QSaveFile f(cachePath(u"seen.json"_s));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject{{u"folders"_s, QJsonArray::fromVariantList(m_folders)}, {u"list"_s, QJsonArray::fromVariantList(m_list.mid(0, kPage))}}).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

void MailBox::loadMore()
{
    if (m_loading || !more() || m_state != "on"_L1)
        return;
    m_loading = true;
    Q_EMIT listChanged();
    fetch(std::max<qint64>(1, m_low - kPage), m_low - 1, false);
}

void MailBox::search(const QString &raw)
{
    const QString text = raw.simplified().left(200);
    if (text == m_query)
        return;
    m_query = text;
    m_list.clear();
    if (m_state != "on"_L1) {
        Q_EMIT listChanged();
        return;
    }
    if (text.isEmpty()) {
        select(false);
        return;
    }
    m_loading = true;
    Q_EMIT listChanged();
    const int turn = m_turn;
    const QString folder = m_folder;
    const auto mine = [=, this] { return turn == m_turn && folder == m_folder && text == m_query; };
    auto *j = new KIMAP::SearchJob(m_session);
    j->setUidBased(true);
    j->setCharset("UTF-8 ");       // the library leaves this space out itself, and servers refuse it
    j->setTerm(KIMAP::Term(KIMAP::Term::Text, text));
    connect(j, &KJob::result, this, [=, this](KJob *) {
        if (!mine())
            return;
        QList<qint64> hits = j->results();
        std::sort(hits.begin(), hits.end(), std::greater<>());
        hits.resize(std::min<qsizetype>(hits.size(), 100));
        if (j->error() || hits.isEmpty()) {
            m_loading = false;
            Q_EMIT listChanged();
            return;
        }
        KIMAP::ImapSet set;
        set.add(hits);
        auto *f = new KIMAP::FetchJob(m_session);
        f->setUidBased(true);
        f->setSequenceSet(set);
        KIMAP::FetchJob::FetchScope what;
        what.mode = KIMAP::FetchJob::FetchScope::Headers;
        f->setScope(what);
        auto got = std::make_shared<QMap<qint64, QVariant>>();
        connect(f, &KIMAP::FetchJob::messagesAvailable, this, [got](const QMap<qint64, KIMAP::Message> &all) {
            for (const auto &m : all)
                if (m.message)
                    (*got)[m.uid] = row(m.uid, m.message, m.flags);
        });
        connect(f, &KJob::result, this, [=, this](KJob *) {
            if (!mine())
                return;
            m_loading = false;
            QVariantList items = got->values();
            std::reverse(items.begin(), items.end());
            show(items, true);
        });
        f->start();
    });
    j->start();
}

// Reading ----------------------------------------------------------------------------------------------------

QVariantMap MailBox::read(const KMime::Message::Ptr &m)
{
    QVariantMap out = row(0, m, {});
    KMime::Content *plain = nullptr, *html = nullptr;
    QVariantList files;
    int index = 0;
    const std::function<void(KMime::Content *, int)> walk = [&](KMime::Content *c, int deep) {
        if (deep > 20)
            return;
        const auto kids = c->contents();
        if (!kids.isEmpty() && !c->bodyIsMessage()) {
            for (KMime::Content *k : kids)
                walk(k, deep + 1);
            return;
        }
        const auto *type = c->contentType();
        const auto *place = std::as_const(*c).contentDisposition();
        const bool attached = place && place->disposition() == KMime::Headers::CDattachment;
        const bool words = !type || type->isEmpty() || type->isText();
        QString name = place ? place->filename() : QString();
        if (name.isEmpty() && type)
            name = type->name();
        if (!attached && words && name.isEmpty() && (!type || type->isEmpty() || type->isPlainText() || type->isHTMLText())) {
            KMime::Content *&slot = type && type->isHTMLText() ? html : plain;
            if (!slot) {
                slot = c;
                return;
            }
        }
        const QByteArray mime = type ? type->mimeType() : QByteArray();
        if (mime.startsWith("multipart/"))
            return;
        if (name.isEmpty()) {
            const QString end = QMimeDatabase().mimeTypeForName(QString::fromLatin1(mime)).preferredSuffix();
            name = (c->bodyIsMessage() ? tr("Message") : type && type->isImage() ? tr("Picture") : tr("File")) + (end.isEmpty() ? QString() : u'.' + end);
        }
        files << QVariantMap{{u"index"_s, index++}, {u"name"_s, headline(name)}, {u"bytes"_s, double(c->decodedBody().size())}, {u"type"_s, QString::fromLatin1(mime)}, {u"part"_s, QString::fromLatin1(c->index().toString().toLatin1())}};
    };
    walk(m.data(), 0);
    bool pictures = false;
    QString body;
    if (html) {
        const auto s = MailText::fromHtml(html->decodedText());
        body = s.html;
        pictures = s.pictures;
    }
    if (body.isEmpty() && plain)
        body = MailText::fromPlain(plain->decodedText());
    const auto list = [](const auto &header) {
        QStringList l;
        for (const auto &b : header->mailboxes())
            l << (b.name().isEmpty() ? QString::fromUtf8(b.address()) : headline(b.name()) + u" <"_s + QString::fromUtf8(b.address()) + u'>');
        return l.join(u", "_s);
    };
    out[u"html"_s] = body;
    out[u"rich"_s] = html != nullptr;
    out[u"pictures"_s] = pictures;
    out[u"files"_s] = files;
    out[u"toAll"_s] = list(m->to());
    out[u"cc"_s] = list(m->cc());
    out[u"replyTo"_s] = list(m->replyTo());
    out[u"messageId"_s] = QString::fromLatin1(m->messageID()->identifier());
    QStringList refs;
    for (const QByteArray &r : m->references()->identifiers())
        refs << QString::fromLatin1(r);
    out[u"refs"_s] = refs;
    return out;
}

void MailBox::deliverOpened(double uid, const QByteArray &raw)
{
    KMime::Message::Ptr m(new KMime::Message);
    m->setContent(KMime::CRLFtoLF(raw));
    m->parse();
    m_open = m;
    QVariantMap out = read(m);
    out[u"uid"_s] = uid;
    for (const QVariant &x : std::as_const(m_list))
        if (x.toMap()[u"uid"_s].toDouble() == uid)
            out[u"star"_s] = x.toMap()[u"star"_s];
    Q_EMIT opened(out);
}

void MailBox::open(double uid)
{
    const QString name = QString::fromLatin1(QCryptographicHash::hash((m_folder + u'/' + QString::number(uid, 'f', 0)).toUtf8(), QCryptographicHash::Sha256).toHex().left(24)) + u".eml"_s;
    const QString path = cachePath(name);
    if (QFile f(path); f.open(QIODevice::ReadOnly)) {
        deliverOpened(uid, f.readAll());
        return;
    }
    if (m_state != "on"_L1 || !m_session) {
        Q_EMIT failed(tr("This message isn’t on the laptop yet. Connect to the internet to read it."));
        return;
    }
    auto *j = new KIMAP::FetchJob(m_session);
    j->setUidBased(true);
    j->setSequenceSet(KIMAP::ImapSet(qint64(uid)));
    KIMAP::FetchJob::FetchScope what;
    what.mode = KIMAP::FetchJob::FetchScope::Content;
    j->setScope(what);
    const int turn = m_turn;
    auto got = std::make_shared<QByteArray>();
    connect(j, &KIMAP::FetchJob::messagesAvailable, this, [got](const QMap<qint64, KIMAP::Message> &all) {
        for (const auto &m : all)
            if (m.message)
                *got = m.message->encodedContent();
    });
    connect(j, &KJob::result, this, [=, this](KJob *) {
        if (turn != m_turn)
            return;
        if (j->error() || got->isEmpty()) {
            Q_EMIT failed(tr("That message couldn’t be opened. It may have been moved or deleted."));
            return;
        }
        if (got->size() < 2000000) {
            QDir d(cachePath({}));
            d.mkpath(u"."_s);
            const auto old = d.entryInfoList({u"*.eml"_s}, QDir::Files, QDir::Time);
            for (qsizetype i = 300; i < old.size(); ++i)
                QFile::remove(old[i].filePath());
            if (QSaveFile f(path); f.open(QIODevice::WriteOnly)) {
                f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
                f.write(*got);
                f.commit();
            }
        }
        deliverOpened(uid, *got);
    });
    j->start();
}

static KMime::Content *partOf(const KMime::Message::Ptr &m, const QVariantMap &file)
{
    const KMime::ContentIndex at(file[u"part"_s].toString());
    return at.isValid() ? m->content(at) : m.data();
}

void MailBox::saveFile(int index)
{
    const QVariantList files = m_open ? read(m_open)[u"files"_s].toList() : QVariantList();
    if (index < 0 || index >= files.size())
        return;
    const auto file = files[index].toMap();
    // The sender picks the name, so only its last part counts, with nothing in front that would hide it.
    QString name = file[u"name"_s].toString().section(u'/', -1).section(u'\\', -1);
    name.removeIf([](QChar c) { return c < u' ' || c.category() == QChar::Other_Format; });
    while (name.startsWith(u'.') || name.startsWith(u' '))
        name.remove(0, 1);
    name = name.right(120);
    if (name.isEmpty())
        name = tr("File");
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    QDir().mkpath(dir);
    const QFileInfo f(name);
    QString path = dir + u'/' + name;
    for (int i = 2; QFileInfo::exists(path); ++i)
        path = dir + u'/' + f.completeBaseName() + u' ' + QString::number(i) + (f.suffix().isEmpty() ? QString() : u'.' + f.suffix());
    KMime::Content *c = partOf(m_open, file);
    QSaveFile out(path);
    if (c && out.open(QIODevice::WriteOnly)) {
        out.write(c->bodyIsMessage() ? c->bodyAsMessage()->encodedContent() : c->decodedBody());
        if (out.commit()) {
            Q_EMIT saved(path);
            return;
        }
    }
    Q_EMIT failed(tr("The file couldn’t be saved. Is there room left?"));
}

QString MailBox::original() const
{
    if (!m_open)
        return {};
    KMime::Content *html = nullptr;
    const std::function<void(KMime::Content *, int)> walk = [&](KMime::Content *c, int deep) {
        for (KMime::Content *k : c->contents())
            if (deep < 20)
                walk(k, deep + 1);
        if (!html && c->contentType()->isHTMLText())
            html = c;
    };
    walk(m_open.data(), 0);
    if (!html)
        return {};
    // Pictures may load there, because the person asked to see it all. Scripts and forms still may not.
    const QString path = qEnvironmentVariable("XDG_RUNTIME_DIR", QDir::tempPath()) + u"/bmc-mail.html"_s;
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return {};
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write("<!DOCTYPE html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src https: http: data:; style-src 'unsafe-inline' https:; font-src https: data:; form-action 'none'; base-uri 'none'\"><meta name=\"referrer\" content=\"no-referrer\">\n");
    f.write(html->decodedText().toUtf8());
    return f.commit() ? path : QString();
}

// Changing ---------------------------------------------------------------------------------------------------

void MailBox::mark(double uid, const QString &what, bool on)
{
    if (!m_session || m_state != "on"_L1)
        return;
    for (QVariant &x : m_list)
        if (auto m = x.toMap(); m[u"uid"_s].toDouble() == uid) {
            if (m[what].toBool() == on)
                return;
            m[what] = on;
            x = m;
        }
    if (what == "seen"_L1)
        for (QVariant &x : m_folders)
            if (auto m = x.toMap(); m[u"path"_s] == m_folder && m[u"role"_s] != "drafts"_L1) {
                m[u"unread"_s] = std::max(0, m[u"unread"_s].toInt() + (on ? -1 : 1));
                x = m;
            }
    Q_EMIT listChanged();
    Q_EMIT foldersChanged();
    auto *j = new KIMAP::StoreJob(m_session);
    j->setUidBased(true);
    j->setSequenceSet(KIMAP::ImapSet(qint64(uid)));
    j->setMode(on ? KIMAP::StoreJob::AppendFlags : KIMAP::StoreJob::RemoveFlags);
    j->setFlags({what == "star"_L1 ? "\\Flagged" : "\\Seen"});
    j->start();
}

void MailBox::forget(double uid)
{
    m_list.removeIf([uid](const QVariant &x) { return x.toMap()[u"uid"_s].toDouble() == uid; });
    if (m_count > 0)
        --m_count;
    Q_EMIT listChanged();
}

void MailBox::move(double uid, const QString &role)
{
    if (!m_session || m_state != "on"_L1) {
        Q_EMIT failed(tr("You’re not connected right now."));
        return;
    }
    const QString target = roleFolder(role);
    const int turn = m_turn;
    const auto erase = [=, this] {
        auto *j = new KIMAP::StoreJob(m_session);
        j->setUidBased(true);
        j->setSequenceSet(KIMAP::ImapSet(qint64(uid)));
        j->setMode(KIMAP::StoreJob::AppendFlags);
        j->setFlags({"\\Deleted"});
        j->start();
        (new KIMAP::ExpungeJob(m_session))->start();
    };
    if (target.isEmpty() && role != "trash"_L1) {
        Q_EMIT failed(tr("This mailbox has no folder for that."));
        return;
    }
    if (role == "trash"_L1 && (target.isEmpty() || target == m_folder)) {      // for good; the window asked first
        erase();
        forget(uid);
        return;
    }
    if (target == m_folder)
        return;
    forget(uid);
    auto *j = new KIMAP::MoveJob(m_session);
    j->setUidBased(true);
    j->setSequenceSet(KIMAP::ImapSet(qint64(uid)));
    j->setMailBox(target);
    connect(j, &KJob::result, this, [=, this](KJob *) {
        if (turn != m_turn || !j->error())
            return;
        // Some older servers can only copy.
        auto *c = new KIMAP::CopyJob(m_session);
        c->setUidBased(true);
        c->setSequenceSet(KIMAP::ImapSet(qint64(uid)));
        c->setMailBox(target);
        connect(c, &KJob::result, this, [=, this](KJob *) {
            if (turn != m_turn)
                return;
            if (!c->error()) {
                erase();
                return;
            }
            Q_EMIT failed(tr("It couldn’t be moved."));
            refresh();
        });
        c->start();
    });
    j->start();
}

// Writing ----------------------------------------------------------------------------------------------------

QStringList MailBox::addresses(const QString &text, bool *ok)
{
    // People separate with ; as well.
    KMime::Headers::To h;
    h.fromUnicodeString(QString(text).replace(u';', u','));
    QStringList out;
    static const QRegularExpression good(u"\\A[^\\s@<>,;\"]+@[^\\s@<>,;\"]+\\.[^\\s@<>,;\".]+\\z"_s);
    int pieces = 0;
    for (const QString &p : QString(text).replace(u';', u',').split(u',', Qt::SkipEmptyParts))
        pieces += p.contains(u'@') || !p.trimmed().isEmpty();
    bool fine = true;
    for (const QByteArray &a : h.addresses()) {
        const QString s = QString::fromUtf8(a);
        fine &= good.match(s).hasMatch();
        out << s;
    }
    if (ok)
        *ok = fine && (pieces == 0 || !out.isEmpty()) && text.count(u'@') <= out.size() + text.count(u'"');
    return out;
}

QString MailBox::check(const QVariantMap &mail) const
{
    int people = 0;
    for (const QString &k : {u"to"_s, u"cc"_s, u"bcc"_s}) {
        bool ok = true;
        people += addresses(mail[k].toString(), &ok).size();
        if (!ok)
            return tr("One of the addresses isn’t whole.");
    }
    if (people == 0)
        return tr("Who is it for?");
    qint64 bytes = 0;
    for (const QVariant &f : mail[u"files"_s].toList()) {
        const QFileInfo i(f.toString());
        if (!i.isFile() || !i.isReadable())
            return tr("%1 can’t be read any more.").arg(i.fileName());
        bytes += i.size();
    }
    return bytes * 4 / 3 > kBiggest ? tr("The files are too big for email. Keep them under 18 MB together.") : QString();
}

KMime::Message::Ptr MailBox::build(const QVariantMap &mail, const QString &from, const QString &name, QString *problem)
{
    KMime::Message::Ptr m(new KMime::Message);
    m->from()->addAddress(from.toUtf8(), headline(name));
    const auto line = [](const QVariant &v) { return headline(v.toString()).replace(u';', u','); };
    m->to()->fromUnicodeString(line(mail[u"to"_s]));
    if (const QString cc = line(mail[u"cc"_s]); !cc.isEmpty())
        m->cc()->fromUnicodeString(cc);
    m->subject()->fromUnicodeString(headline(mail[u"subject"_s].toString()));
    m->date()->setDateTime(QDateTime::currentDateTime());
    m->messageID()->generate(from.section(u'@', -1).toUtf8());
    if (const QByteArray id = mail[u"answers"_s].toString().toLatin1(); !id.isEmpty()) {
        m->inReplyTo()->appendIdentifier(id);
        QStringList refs = mail[u"refs"_s].toStringList();
        refs = refs.mid(std::max<qsizetype>(0, refs.size() - 20));
        for (const QString &r : std::as_const(refs))
            m->references()->appendIdentifier(r.toLatin1());
        m->references()->appendIdentifier(id);
    }
    const auto words = [&](KMime::Content *c) {
        c->contentType()->setMimeType("text/plain");
        c->contentType()->setCharset("utf-8");
        c->contentTransferEncoding()->setEncoding(KMime::Headers::CEquPr);
        c->fromUnicodeString(mail[u"text"_s].toString());
    };
    const QVariantList files = mail[u"files"_s].toList();
    if (files.isEmpty()) {
        words(m.data());
    } else {
        m->contentType()->setMimeType("multipart/mixed");
        m->contentType()->setBoundary(KMime::multiPartBoundary());
        m->contentTransferEncoding()->setEncoding(KMime::Headers::CE7Bit);
        auto *text = new KMime::Content;
        words(text);
        m->appendContent(text);
        for (const QVariant &f : files) {
            QFile file(f.toString());
            if (!file.open(QIODevice::ReadOnly)) {
                if (problem)
                    *problem = tr("%1 can’t be read any more.").arg(QFileInfo(file).fileName());
                return {};
            }
            auto *c = new KMime::Content;
            const QString title = QFileInfo(file).fileName();
            c->contentType()->setMimeType(QMimeDatabase().mimeTypeForFile(file.fileName()).name().toLatin1());
            c->contentType()->setName(title);
            c->contentDisposition()->setDisposition(KMime::Headers::CDattachment);
            c->contentDisposition()->setFilename(title);
            c->contentTransferEncoding()->setEncoding(KMime::Headers::CEbase64);
            c->setBody(file.readAll());
            m->appendContent(c);
        }
    }
    m->assemble();
    return m;
}

void MailBox::deliver(const QVariantMap &a, const QString &password, const KMime::Message::Ptr &m, const QStringList &people, std::function<void(const QString &)> then)
{
    const Server out = server(a[u"smtp"_s]);
    auto *s = new KSmtp::Session(out.host, quint16(out.port), this);
    s->setUiProxy(KSmtp::SessionUiProxy::Ptr(new SmtpTrust(isHere(out.host))));
    s->setEncryptionMode(out.tls == "start"_L1 ? KSmtp::Session::STARTTLS : out.tls == "none"_L1 && isHere(out.host) ? KSmtp::Session::Unencrypted : KSmtp::Session::TLS);
    s->setCustomHostname(u"localhost"_s);        // not the laptop's name
    s->setSocketTimeout(60000);
    auto over = std::make_shared<bool>(false);
    const auto end = [=](const QString &why) {
        if (std::exchange(*over, true))
            return;
        s->quit();
        s->deleteLater();
        then(why);
    };
    const QString unreachable = tr("Couldn’t reach %1. Check the internet and the server’s name.").arg(out.host);
    connect(s, &KSmtp::Session::connectionError, this, [=](const QString &) { end(unreachable); });
    connect(s, &KSmtp::Session::stateChanged, this, [=, this](KSmtp::Session::State now) {
        if (*over)
            return;
        if (now == KSmtp::Session::Disconnected) {
            end(unreachable);
            return;
        }
        if (now != KSmtp::Session::NotAuthenticated)
            return;
        auto *l = new KSmtp::LoginJob(s);
        l->setUserName(a.value(u"user"_s, a[u"address"_s]).toString());
        l->setPassword(password);
        l->setPreferedAuthMode(s->availableAuthModes().contains(u"PLAIN"_s) || !s->availableAuthModes().contains(u"LOGIN"_s) ? KSmtp::LoginJob::Plain : KSmtp::LoginJob::Login);
        connect(l, &KJob::result, this, [=, this](KJob *j) {
            if (*over)
                return;
            if (j->error()) {
                end(whyNot(j, a, false));
                return;
            }
            if (!m) {               // only trying the door
                end({});
                return;
            }
            auto *send = new KSmtp::SendJob(s);
            send->setFrom(a[u"address"_s].toString());
            send->setTo(people);
            send->setData(m->encodedContent(true));
            connect(send, &KJob::result, this, [=](KJob *j2) {
                if (j2->error())
                    qWarning("mail: not sent: %d", j2->error());
                end(j2->error() ? tr("The mail server didn’t take it. Check the addresses and the size of the files.") : QString());
            });
            send->start();
        });
        l->start();
    });
    QTimer::singleShot(300000, s, [=] { end(tr("Sending took too long. Try again.")); });
    s->open();
}

void MailBox::append(const QString &role, const KMime::Message::Ptr &m, const QList<QByteArray> &flags, double old)
{
    if (!m_session)
        return;
    if (const QString path = roleFolder(role); m && !path.isEmpty()) {
        auto *j = new KIMAP::AppendJob(m_session);
        j->setMailBox(path);
        j->setFlags(flags);
        j->setContent(m->encodedContent(true));
        j->start();
    }
    if (old > 0 && m_folder == roleFolder(u"drafts"_s)) {      // the draft it was made from
        auto *j = new KIMAP::StoreJob(m_session);
        j->setUidBased(true);
        j->setSequenceSet(KIMAP::ImapSet(qint64(old)));
        j->setMode(KIMAP::StoreJob::AppendFlags);
        j->setFlags({"\\Deleted"});
        j->start();
        (new KIMAP::ExpungeJob(m_session))->start();
    }
    if (m_folder == roleFolder(u"drafts"_s) || m_folder == roleFolder(role))
        select(false);
}

void MailBox::send(const QVariantMap &mail)
{
    if (m_sending)
        return;
    const QVariantMap a = current();
    QString why = a.isEmpty() ? tr("Add a mailbox first.") : check(mail);
    const auto m = why.isEmpty() ? build(mail, a[u"address"_s].toString(), a[u"name"_s].toString(), &why) : KMime::Message::Ptr();
    if (!m) {
        Q_EMIT failed(why);
        return;
    }
    m_sending = true;
    Q_EMIT sendingChanged();
    QStringList people;
    for (const QString &k : {u"to"_s, u"cc"_s, u"bcc"_s})
        people += addresses(mail[k].toString());
    people.removeDuplicates();
    Keeper::get(this, u"mail-"_s + a[u"id"_s].toString(), [=, this](const QString &password) {
        const auto end = [=, this](const QString &no) {
            m_sending = false;
            Q_EMIT sendingChanged();
            if (!no.isEmpty()) {
                Q_EMIT failed(no);
                return;
            }
            if (m_account == a[u"id"_s]) {
                // Gmail keeps its own copy of what it sends.
                append(u"sent"_s, guess(a[u"address"_s].toString())[u"kind"_s] == "gmail"_L1 ? KMime::Message::Ptr() : m, {"\\Seen"}, mail[u"draft"_s].toDouble());
            }
            Q_EMIT sent();
        };
        if (password.isEmpty())
            end(tr("Type the password for %1 again.").arg(a[u"address"_s].toString()));
        else
            deliver(a, password, m, people, end);
    });
}

void MailBox::saveDraft(const QVariantMap &mail)
{
    const QVariantMap a = current();
    if (!m_session || m_state != "on"_L1 || roleFolder(u"drafts"_s).isEmpty()) {
        Q_EMIT failed(tr("The draft couldn’t be saved. Connect to the internet and try again."));
        return;
    }
    QString why;
    const auto m = build(mail, a[u"address"_s].toString(), a[u"name"_s].toString(), &why);
    if (!m) {
        Q_EMIT failed(why);
        return;
    }
    append(u"drafts"_s, m, {"\\Draft", "\\Seen"}, mail[u"draft"_s].toDouble());
    Q_EMIT drafted();
}

QVariantMap MailBox::answer(const QVariantMap &o, const QString &how) const
{
    const QString mine = current()[u"address"_s].toString().toLower();
    const QString subject = o[u"subject"_s].toString();
    const QDateTime at = QDateTime::fromMSecsSinceEpoch(qint64(o[u"at"_s].toDouble()));
    const QString when = QLocale().toString(at, u"MMMM d, yyyy"_s), plain = MailText::toPlain(o[u"html"_s].toString());
    if (how == "forward"_L1)
        return {{u"subject"_s, subject.startsWith(u"Fwd:"_s, Qt::CaseInsensitive) ? subject : u"Fwd: "_s + subject},
                {u"text"_s, u"\n\n---------- "_s + tr("Forwarded message") + u" ----------\n"_s + tr("From: %1 <%2>").arg(o[u"from"_s].toString(), o[u"address"_s].toString()) + u'\n' + tr("Date: %1").arg(when) + u'\n' + tr("Subject: %1").arg(subject) + u"\n\n"_s + plain}};
    const QString back = o[u"replyTo"_s].toString().isEmpty() ? o[u"from"_s].toString() + u" <"_s + o[u"address"_s].toString() + u'>' : o[u"replyTo"_s].toString();
    // Answering something they sent goes to the same people again.
    const bool own = o[u"address"_s].toString().toLower() == mine;
    QVariantMap out{{u"to"_s, own ? o[u"toAll"_s].toString() : o[u"from"_s] == o[u"address"_s] && o[u"replyTo"_s].toString().isEmpty() ? o[u"address"_s].toString() : back},
                    {u"subject"_s, subject.startsWith(u"Re:"_s, Qt::CaseInsensitive) ? subject : u"Re: "_s + subject},
                    {u"text"_s, u"\n\n"_s + tr("On %1, %2 wrote:").arg(when, o[u"from"_s].toString()) + u'\n' + MailText::quoted(plain)},
                    {u"answers"_s, o[u"messageId"_s]}, {u"refs"_s, o[u"refs"_s]}};
    if (how == "all"_L1) {
        QStringList others;
        const QStringList already = addresses(out[u"to"_s].toString());
        for (const QString &k : {u"toAll"_s, u"cc"_s})
            for (const QString &x : addresses(o[k].toString()))
                if (x.toLower() != mine && !already.contains(x, Qt::CaseInsensitive) && !others.contains(x, Qt::CaseInsensitive))
                    others << x;
        out[u"cc"_s] = others.join(u", "_s);
    }
    return out;
}

QString MailBox::plain(const QString &safeHtml) { return MailText::toPlain(safeHtml); }

void MailBox::remember(const QVariantList &items)
{
    const QString mine = current()[u"address"_s].toString();
    for (const QVariant &x : items) {
        const auto m = x.toMap();
        const QString a = m[u"address"_s].toString(), n = m[u"from"_s].toString();
        const QString whole = n == a || n.contains(u',') || n.contains(u'"') ? a : n + u" <"_s + a + u'>';
        if (!a.isEmpty() && a.compare(mine, Qt::CaseInsensitive) != 0 && !a.contains(u"reply"_s, Qt::CaseInsensitive) && !m_known.contains(whole) && m_known.size() < 2000)
            m_known << whole;
    }
}

QStringList MailBox::people(const QString &raw) const
{
    const QString text = raw.section(u',', -1).trimmed();
    QStringList out;
    if (text.size() < 2)
        return out;
    for (const QString &p : m_known)
        if (p.contains(text, Qt::CaseInsensitive)) {
            out << p;
            if (out.size() >= 5)
                break;
        }
    return out;
}
