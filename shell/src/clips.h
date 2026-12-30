#pragma once
#include <QHash>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariant>
#include <functional>

namespace KWayland::Client { class FakeInput; }

// What was copied lately: words, pictures and files. It stays in memory until the laptop turns off; only what
// is pinned is written down. What a password app marks as secret never gets in.
class Clips : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool on READ on WRITE setOn NOTIFY changed)
    Q_PROPERTY(QVariantList list READ list NOTIFY changed)      // newest first, pinned before the rest: {id, kind, text, path, count, pinned, when}
public:
    struct Clip {
        int id = 0;
        QString kind;       // text, picture, files
        QByteArray data;    // a picture's own file name instead
        QByteArray mark;    // tells two of the same apart from two that differ
        bool pinned = false;
        qint64 when = 0;
    };
    explicit Clips(QObject *parent = nullptr, const QString &keep = {}, const QString &temp = {});
    ~Clips() override;
    bool on() const { return m_on; }
    void setOn(bool on);
    QVariantList list() const;
    Q_INVOKABLE void use(int id, bool paste);                   // back on the clipboard, and into the app in front
    Q_INVOKABLE void pin(int id, bool on);
    Q_INVOKABLE void forget(int id);
    Q_INVOKABLE void clear();                                   // everything that isn't pinned
    void add(const QString &kind, const QByteArray &data);

    static constexpr int kMost = 60, kPictures = 12;
    static constexpr qsizetype kText = 1'000'000, kPicture = 30'000'000;

Q_SIGNALS:
    void changed();

private:
    void take();
    void read(const QStringList &args, qsizetype most, std::function<void(const QByteArray &)> then);
    void pasteKeys();
    void drop(int at);
    void store() const;
    void load();
    QString file(const Clip &c) const { return (c.pinned ? m_keep : m_temp) + u'/' + QString::fromLatin1(c.data); }
    QList<Clip> m_all;
    QString m_keep, m_temp;
    QProcess m_watch;
    QTimer m_soon;
    bool m_on = false;
    int m_next = 1;
    KWayland::Client::FakeInput *m_hand = nullptr;
};
