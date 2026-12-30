#pragma once
#include "installed.h"
#include <QFileSystemWatcher>
#include <QObject>
#include <QPointer>
#include <QRectF>
#include <QTimer>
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
    Q_PROPERTY(int moves MEMBER m_moves NOTIFY moved)                 // goes up when any window moves, opens or goes away
    Q_PROPERTY(QVariantList installed READ installed NOTIFY installedChanged)   // [{id, file, name, icon, flatpak, windows, main}]
public:
    explicit Programs(QObject *parent = nullptr);
    void connectWindows();   // after the app has its Wayland connection
    QVariantMap open() const;
    QString front() const;
    bool filled() const;
    QVariantList installed() const;
    QHash<QString, QList<int>> pids() const;                          // app id -> the processes its windows belong to
    Q_INVOKABLE QString appOf(const QString &window) const { return idOf(window); }   // the app id for a window class
    void rescan();                                                    // look for installed apps again, now
    Q_INVOKABLE bool has(const QString &id) const;
    Q_INVOKABLE void show(const QString &id);                         // to the front, or start it
    Q_INVOKABLE void start(const QString &id, const QStringList &extra = {});
    Q_INVOKABLE void closeAll(const QString &id);
    Q_INVOKABLE bool covers(const QRectF &place) const;               // a window on this workspace reaches into it
    Q_INVOKABLE QVariantList windows() const;                         // front first: id, name, x, y, width, height
    Q_INVOKABLE void clearDesk();                                     // every window away, or back again

Q_SIGNALS:
    void wanted(const QString &id);                                   // about to be shown, started or closed
    void changed();
    void moved();
    void installedChanged();
    void arrived(const QString &id, const QString &name);             // someone just installed it

private:
    void stir();
    int m_moves = 0;
    QTimer m_settle;
    void watch(KWayland::Client::PlasmaWindow *w);
    QString idOf(const QString &appId) const;
    const InstalledApp *added(const QString &id) const;
    QList<InstalledApp> m_added;
    QFileSystemWatcher m_folders;
    QTimer m_soon;
    QPointer<KWayland::Client::PlasmaWindowManagement> m_all;
    QList<QPointer<KWayland::Client::PlasmaWindow>> m_away;
    QPointer<KWayland::Client::PlasmaWindow> m_last;   // in front before the desktop was cleared
};
