#pragma once
#include <QDBusMessage>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVariant>

// What is playing right now, in any app that says so (Brave, and most media apps), and in our own Player.
class Playing : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool any READ any NOTIFY changed)
    Q_PROPERTY(bool going READ going NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString artist READ artist NOTIFY changed)
    Q_PROPERTY(QString app READ app NOTIFY changed)
    Q_PROPERTY(QUrl art READ art NOTIFY changed)
    Q_PROPERTY(bool canNext READ canNext NOTIFY changed)
    Q_PROPERTY(bool canPrevious READ canPrevious NOTIFY changed)
public:
    struct Song {
        QString service, app, title, artist;
        QUrl art;
        bool going = false, next = false, previous = false;
        bool operator==(const Song &) const = default;
    };
    explicit Playing(QObject *parent = nullptr);
    bool any() const { return !m_now.title.isEmpty(); }
    bool going() const { return m_now.going; }
    QString title() const { return m_now.title; }
    QString artist() const { return m_now.artist; }
    QString app() const { return m_now.app; }
    QUrl art() const { return m_now.art; }
    bool canNext() const { return m_now.next; }
    bool canPrevious() const { return m_now.previous; }

    Q_INVOKABLE void toggle() { tell(QStringLiteral("PlayPause")); }
    Q_INVOKABLE void next() { tell(QStringLiteral("Next")); }
    Q_INVOKABLE void previous() { tell(QStringLiteral("Previous")); }
    Q_INVOKABLE void ours(const QString &title, bool going, bool more);   // our own Player; no title means it closed

    static Song read(const QVariantMap &player, const QString &service);
    static Song choose(const QList<Song> &all, const QString &last);      // the one going, or else the one used last

Q_SIGNALS:
    void changed();
    void asked(const QString &what);     // for our own Player: PlayPause, Next or Previous

private Q_SLOTS:
    void soon() { m_soon.start(); }

private:
    void look();
    void settle();
    void tell(const QString &what);
    Song m_now, m_ours;
    QList<Song> m_found;
    QString m_last;
    QTimer m_soon;
    int m_round = 0;
};
