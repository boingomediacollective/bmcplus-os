#pragma once
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QTimer>
#include <QVariant>

class Programs;

// Installing, updating and removing apps. The work happens in bmc-apps, one job at a time.
class Toolbox : public QObject {
    Q_OBJECT
    // id -> {state: "checking" | "waiting" | "working" | "removing" | "failed", part: 0..1, why, need}
    Q_PROPERTY(QVariantMap jobs READ jobs NOTIFY jobsChanged)
    Q_PROPERTY(QVariantMap sizes MEMBER m_sizes NOTIFY sizesChanged)      // Flatpak id -> bytes, for installed apps
    Q_PROPERTY(double room READ room NOTIFY roomChanged)                  // bytes that new apps may take
    Q_PROPERTY(QString place READ place NOTIFY roomChanged)               // where apps go: "memory", "kept" (a USB that remembers) or "disk"
    Q_PROPERTY(bool ready READ ready CONSTANT)                            // this image can install apps
    Q_PROPERTY(QVariantList found MEMBER m_found NOTIFY foundChanged)     // [{id, name, about, icon, official}]
    Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY foundChanged)
    Q_PROPERTY(bool searching MEMBER m_searching NOTIFY foundChanged)
    Q_PROPERTY(bool offline MEMBER m_offline NOTIFY foundChanged)
public:
    explicit Toolbox(Programs *programs, QObject *parent = nullptr);
    ~Toolbox() override;
    QVariantMap jobs() const { return m_jobs; }
    double room() const;
    QString place() const;
    bool ready() const;
    QString search() const { return m_search; }
    void setSearch(const QString &text);

    Q_INVOKABLE void check(const QString &id);      // ends in checked()
    Q_INVOKABLE void install(const QString &id);
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void update();                      // every app; its job is called "update"
    Q_INVOKABLE void stop(const QString &id);       // or put a failed one away
    Q_INVOKABLE void refresh();

    // Room that is safe to fill. On the USB apps live in memory, so memory counts as well as space.
    static double safeRoom(double spaceFree, double memoryFree, bool inMemory);
    static QVariantList readFound(const QByteArray &answer);

Q_SIGNALS:
    void jobsChanged();
    void sizesChanged();
    void roomChanged();
    void foundChanged();
    void checked(const QString &id, double download, double need, bool fits);
    void installed(const QString &id);
    void removed(const QString &id);
    void updated(bool any);
    void failed(const QString &id, const QString &why, double need);

private:
    struct Work {
        QString verb, id;
        bool operator==(const Work &) const = default;
    };
    void queue(const QString &verb, const QString &id);
    void next();
    void heard(const QVariantMap &line);
    void put(const QString &id, const QVariantMap &job);
    void finish(const QString &why = {});
    static QString program();

    Programs *m_programs;
    QProcess m_run;
    QList<Work> m_queue;
    Work m_now;
    double m_need = 0;
    bool m_ended = false, m_changed = false, m_stopping = false;
    QVariantMap m_jobs, m_sizes, m_newSizes;
    QNetworkAccessManager m_net;
    QPointer<QNetworkReply> m_reply;
    QTimer m_soon;
    QString m_search;
    QVariantList m_found;
    bool m_searching = false, m_offline = false;
};
