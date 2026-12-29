#pragma once
#include <QObject>
#include <QPointer>
#include <QVariant>

namespace KWayland::Client {
class PlasmaWindowManagement;
class PlasmaWindow;
}

// Programs that aren't part of the shell, such as Brave and the terminal: starting them, and what their windows are doing.
class Programs : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap open READ open NOTIFY changed)             // app id -> how many windows
    Q_PROPERTY(QString front READ front NOTIFY changed)               // app id or window name in front, or nothing
    Q_PROPERTY(bool filled READ filled NOTIFY changed)                // one of them fills the screen
public:
    explicit Programs(QObject *parent = nullptr);
    void connectWindows();   // after the app has its Wayland connection
    QVariantMap open() const;
    QString front() const;
    bool filled() const;
    Q_INVOKABLE bool has(const QString &id) const;
    Q_INVOKABLE void show(const QString &id);                         // to the front, or start it
    Q_INVOKABLE void start(const QString &id, const QStringList &extra = {});
    Q_INVOKABLE void closeAll(const QString &id);
    Q_INVOKABLE QVariantList windows() const;                         // front first: id, name, x, y, width, height
    Q_INVOKABLE void clearDesk();                                     // every window away, or back again

Q_SIGNALS:
    void changed();

private:
    void watch(KWayland::Client::PlasmaWindow *w);
    static QString idOf(const QString &appId);
    QPointer<KWayland::Client::PlasmaWindowManagement> m_all;
    QList<QPointer<KWayland::Client::PlasmaWindow>> m_away;
    QPointer<KWayland::Client::PlasmaWindow> m_last;   // in front before the desktop was cleared
};
