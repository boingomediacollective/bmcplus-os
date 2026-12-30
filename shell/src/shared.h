#pragma once
#include <QLocalSocket>
#include <QObject>
#include <QTimer>
#include <QVariant>
#include <functional>

class Session;

// The shared drive, as bmc-drive tells it: the folder is ~/Shared, and everything that isn't a file goes through here.
class Shared : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY changed)        // new, off, unplugged, signin, account, unlinked, on, or missing
    Q_PROPERTY(bool on READ on NOTIFY changed)
    Q_PROPERTY(QString drive READ drive NOTIFY changed)
    Q_PROPERTY(QString person READ person NOTIFY changed)      // whose laptop this is
    Q_PROPERTY(QStringList others READ others NOTIFY changed)  // who else is on right now
    Q_PROPERTY(QString room READ room NOTIFY changed)
    Q_PROPERTY(QString at READ at CONSTANT)
    Q_PROPERTY(bool linking MEMBER m_linking NOTIFY changed)
    Q_PROPERTY(QVariantMap kept MEMBER m_kept NOTIFY keptChanged)      // path: "" when it's here, or what it is doing
    Q_PROPERTY(QStringList mine MEMBER m_mine NOTIFY keptChanged)      // kept because this laptop's owner said so
    Q_PROPERTY(QStringList both MEMBER m_both NOTIFY keptChanged)      // backed up on both laptops
    Q_PROPERTY(QString lost MEMBER m_lost NOTIFY changed)              // how much is still here of a drive that was replaced
    Q_PROPERTY(bool restoring MEMBER m_restoring NOTIFY changed)
    Q_PROPERTY(QVariantList trash MEMBER m_trash NOTIFY trashChanged)
public:
    explicit Shared(Session *session, QObject *parent = nullptr, const QString &socket = {});

    QString state() const { return m_state; }
    bool on() const { return m_state == QStringLiteral("on"); }
    QString drive() const { return m_drive; }
    QString person() const { return m_person; }
    QStringList others() const { return m_others; }
    QString room() const { return m_room; }
    static QString at();

    static bool inside(const QString &path);                           // on the shared drive, or the folder itself
    Q_INVOKABLE bool has(const QString &path) const { return inside(path); }
    Q_INVOKABLE void link(const QString &code);                        // ends in linked("") or linked(message)
    Q_INVOKABLE void unlink();
    Q_INVOKABLE void retry();
    Q_INVOKABLE void bin(const QStringList &paths);                    // ends in binned("") or binned(message)
    Q_INVOKABLE void loadTrash();
    Q_INVOKABLE void putBack(const QString &id);
    Q_INVOKABLE void keep(const QString &path, bool on);
    Q_INVOKABLE void backUp(const QString &path, bool on);             // on both laptops
    Q_INVOKABLE void restore(bool on);                                 // put the lost drive's things on the new one, or let them go

Q_SIGNALS:
    void changed();
    void keptChanged();
    void trashChanged();
    void linked(const QString &problem);
    void binned(const QString &problem);
    void folderChanged(const QString &path);                           // empty: anything
    void clash(const QString &path, const QString &copy, const QString &by);
    void unsaved(const QString &path);
    void problem(const QString &message);

private:
    using Then = std::function<void(const QJsonValue &answer, const QString &no)>;
    void ask(QJsonObject what, Then then = {});
    void hear(const QJsonObject &o);
    void token();
    void setState(const QString &s);
    static QString rel(const QString &path);
    static QString words(const QString &no);

    Session *m_session;
    QLocalSocket m_line;
    QTimer m_again;
    QString m_socket, m_state = QStringLiteral("missing"), m_drive, m_person, m_room;
    QStringList m_others;
    bool m_linking = false, m_restoring = false;
    QString m_lost;
    QStringList m_mine, m_both;
    QVariantMap m_kept;
    QVariantList m_trash;
    QHash<int, Then> m_waiting;
    int m_next = 0;
};
