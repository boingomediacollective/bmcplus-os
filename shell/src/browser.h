#pragma once
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVariant>
#include <atomic>
#include <functional>
#include <memory>

// One Files window: where it is, what is there, and the work it can do.
class Browser : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString path READ path NOTIFY moved)
    Q_PROPERTY(QString title READ title NOTIFY moved)
    Q_PROPERTY(QVariantList crumbs READ crumbs NOTIFY moved)
    Q_PROPERTY(bool canBack READ canBack NOTIFY moved)
    Q_PROPERTY(bool canForward READ canForward NOTIFY moved)
    Q_PROPERTY(bool canUp READ canUp NOTIFY moved)
    Q_PROPERTY(QVariantList items MEMBER m_items NOTIFY itemsChanged)
    Q_PROPERTY(QString room READ room NOTIFY itemsChanged)
    Q_PROPERTY(QString sort MEMBER m_sort WRITE setSort NOTIFY itemsChanged)
    Q_PROPERTY(QString query MEMBER m_query NOTIFY itemsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString doing MEMBER m_doing NOTIFY busyChanged)
    Q_PROPERTY(QString problem MEMBER m_problem NOTIFY problemChanged)
    Q_PROPERTY(bool looking READ looking NOTIFY lookingChanged)   // waiting for a list from the shared drive
    Q_PROPERTY(bool canPaste READ canPaste NOTIFY clipChanged)
public:
    explicit Browser(QObject *parent = nullptr, const QString &home = {});
    ~Browser() override;

    QString path() const { return m_path; }
    QString title() const;
    QVariantList crumbs() const;
    bool canBack() const { return !m_back.isEmpty(); }
    bool canForward() const { return !m_forward.isEmpty(); }
    bool canUp() const;
    QString room() const;
    QVariantList items() const { return m_items; }
    QString problem() const { return m_problem; }
    bool busy() const { return m_work != nullptr; }
    bool canPaste() const;
    bool looking() const { return m_looking; }
    void setSort(const QString &s);

    Q_INVOKABLE void go(const QString &path);
    Q_INVOKABLE void back();
    Q_INVOKABLE void forward();
    Q_INVOKABLE void up();
    Q_INVOKABLE void search(const QString &text);
    Q_INVOKABLE QString newFolder();
    Q_INVOKABLE QString rename(const QString &path, const QString &name);
    Q_INVOKABLE void hold(const QStringList &paths, bool move);   // copy or cut
    Q_INVOKABLE void paste();
    // Files dropped on a folder. Ours move, unless copy is asked for; anyone else's are copied.
    Q_INVOKABLE bool bring(const QList<QUrl> &files, const QString &to, bool copy, bool ours);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void touched(const QString &folder);             // changed on the shared drive; empty: anything
    Q_INVOKABLE void remove(const QStringList &paths);            // for good; the trash is in Files

    static bool fixed(const QString &path, const QString &home);   // Documents and the like, which stay put
    static QString kind(const QString &name, bool folder);

Q_SIGNALS:
    void moved();
    void itemsChanged();
    void busyChanged();
    void problemChanged();
    void clipChanged();
    void lookingChanged();

private:
    struct Work;
    void show(const QString &path);
    bool carry(const QStringList &paths, const QString &to, bool move);
    void refresh();
    void lookLater();
    void start(const QString &doing, std::function<QString(std::atomic_bool &)> job);
    void say(const QString &problem);

    QString m_home, m_path, m_sort = QStringLiteral("name"), m_query, m_doing, m_problem;
    QStringList m_back, m_forward;
    QVariantList m_items;
    QFileSystemWatcher m_watch;
    QTimer m_soon;
    std::shared_ptr<Work> m_work;
    std::shared_ptr<std::atomic_bool> m_look;   // the look around that counts; older ones give up
    bool m_looking = false;
};
