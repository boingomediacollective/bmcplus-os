#pragma once
#include <KIMAP/Session>
#include <KMime/Message>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariant>
#include <functional>

class KJob;

// One open Mail window: the mailboxes the person added, and what is in them. It talks to the mailbox's own
// server over an encrypted line, and nothing of it runs while Mail is closed. Passwords stay with bmc-lockd.
//
// Mailboxes can come from anywhere: `add` takes everything it needs in one map, so a later version can hand it
// the mailbox that belongs to the person's BMC+ account when they sign in, without them typing anything.
class MailBox : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList accounts READ accounts NOTIFY accountsChanged)     // {id, address, name, kind, user, imap, smtp}
    Q_PROPERTY(QString account READ account WRITE setAccount NOTIFY accountChanged)
    Q_PROPERTY(QString state MEMBER m_state NOTIFY stateChanged)               // none, joining, on, offline or refused
    Q_PROPERTY(QString problem MEMBER m_problem NOTIFY stateChanged)
    Q_PROPERTY(QVariantList folders MEMBER m_folders NOTIFY foldersChanged)    // {path, name, role, unread}
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY folderChanged)
    Q_PROPERTY(QVariantList list MEMBER m_list NOTIFY listChanged)             // {uid, from, address, to, subject, at, seen, star, answered}
    Q_PROPERTY(bool loading MEMBER m_loading NOTIFY listChanged)
    Q_PROPERTY(bool more READ more NOTIFY listChanged)
    Q_PROPERTY(QString query READ query NOTIFY listChanged)
    Q_PROPERTY(bool sending MEMBER m_sending NOTIFY sendingChanged)
    Q_PROPERTY(bool watching MEMBER m_watching)                                // the window is in sight: look for new mail
public:
    explicit MailBox(QObject *parent = nullptr, const QString &folder = {});
    ~MailBox() override;

    QVariantList accounts() const;
    QString account() const { return m_account; }
    void setAccount(const QString &id);
    QString folder() const { return m_folder; }
    void setFolder(const QString &path);
    bool more() const { return m_low > 1 && m_query.isEmpty(); }
    QString query() const { return m_query; }

    // What is known about an address: {kind, title, site, how: app-password | password | website, page, imap: {host, port, tls}, smtp: {…}}
    Q_INVOKABLE static QVariantMap guess(const QString &address);
    // {address, name, password, user, imap: {host, port, tls: tls | start | none}, smtp: {…}}. Tries both, then keeps it. Ends in `added`.
    Q_INVOKABLE void add(const QVariantMap &account);
    Q_INVOKABLE void remove(const QString &id);

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void loadMore();
    Q_INVOKABLE void search(const QString &text);                              // the folder's mail again when it is empty
    Q_INVOKABLE void open(double uid);                                         // ends in `opened`
    Q_INVOKABLE void mark(double uid, const QString &what, bool on);           // seen or star
    Q_INVOKABLE void move(double uid, const QString &role);                    // archive, trash, junk, inbox
    Q_INVOKABLE void saveFile(int index);                                      // of the open message, to Downloads
    Q_INVOKABLE QString original() const;                                      // the open message as a web page, for the browser

    // {to, cc, bcc, subject, text, files: [paths], answers (message id), refs, draft (uid)}
    Q_INVOKABLE QString check(const QVariantMap &mail) const;                  // a problem, or nothing
    Q_INVOKABLE void send(const QVariantMap &mail);
    Q_INVOKABLE void saveDraft(const QVariantMap &mail);
    Q_INVOKABLE QVariantMap answer(const QVariantMap &opened, const QString &how) const;   // reply, all or forward: what to start with
    Q_INVOKABLE QStringList people(const QString &text) const;                 // addresses seen before that fit
    Q_INVOKABLE static QString plain(const QString &safeHtml);

    static KMime::Message::Ptr build(const QVariantMap &mail, const QString &from, const QString &name, QString *problem);
    static QVariantMap read(const KMime::Message::Ptr &m);
    static QString roleOf(const QString &path, QChar separator, const QList<QByteArray> &flags);
    static QStringList addresses(const QString &text, bool *ok = nullptr);

Q_SIGNALS:
    void accountsChanged();
    void accountChanged();
    void stateChanged();
    void foldersChanged();
    void folderChanged();
    void listChanged();
    void sendingChanged();
    void added(const QString &problem);
    void opened(const QVariantMap &message);
    void sent();
    void drafted();
    void failed(const QString &why);
    void saved(const QString &path);
    void arrived(int count);

private:
    struct Server { QString host; int port = 0; QString tls; };
    static Server server(const QVariant &v);
    static QString whyNot(KJob *job, const QVariantMap &account, bool incoming);
    static KIMAP::Session *line(const Server &s, QObject *parent);
    void login(KIMAP::Session *s, const QVariantMap &account, const QString &password, std::function<void(KJob *)> then);
    void deliver(const QVariantMap &account, const QString &password, const KMime::Message::Ptr &m, const QStringList &to, std::function<void(const QString &)> then);
    QVariantMap current() const;
    QString roleFolder(const QString &role) const;
    void join();
    void leave();
    void to(const QString &state, const QString &problem = {});
    void listFolders();
    void countUnread();
    void select(bool quiet);
    void fetch(qint64 from, qint64 to, bool first);
    void show(const QVariantList &items, bool first);
    void deliverOpened(double uid, const QByteArray &raw);
    void append(const QString &role, const KMime::Message::Ptr &m, const QList<QByteArray> &flags, double old);
    void forget(double uid);
    void remember(const QVariantList &items);
    void saveAccounts();
    void cacheList() const;
    QString cachePath(const QString &name) const;

    QString m_dir, m_cache, m_account, m_state = QStringLiteral("none"), m_problem, m_folder, m_query;
    QVariantList m_accounts, m_folders, m_list;
    QPointer<KIMAP::Session> m_session;
    QStringList m_known;        // people who wrote before
    QTimer m_beat;

    int m_turn = 0;             // answers for an earlier folder or mailbox are ignored
    int m_count = 0;
    qint64 m_low = 0, m_next = 0;
    bool m_loading = false, m_sending = false, m_watching = true, m_dirty = false;
    KMime::Message::Ptr m_open;
};
