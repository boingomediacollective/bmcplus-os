#pragma once
#include <QDBusContext>
#include <QObject>
#include <QSet>
#include <QVariant>

// Notifications from other apps, such as Brave and OBS, arrive here the standard way and look like our own.
class Posts : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
public:
    explicit Posts(QObject *parent = nullptr);
    Q_INVOKABLE bool start();                                        // false when something else already does this
    Q_INVOKABLE void chosen(uint id, const QString &action);
    Q_INVOKABLE void closed(uint id);
    static QString plain(const QString &body);           // apps may send a little markup; only the words are shown

public Q_SLOTS:
    Q_SCRIPTABLE uint Notify(const QString &app, uint replaces, const QString &icon, const QString &title, const QString &body, const QStringList &actions, const QVariantMap &hints, int timeout);
    Q_SCRIPTABLE void CloseNotification(uint id);
    Q_SCRIPTABLE QStringList GetCapabilities() const { return {QStringLiteral("body"), QStringLiteral("actions"), QStringLiteral("persistence")}; }
    Q_SCRIPTABLE QString GetServerInformation(QString &vendor, QString &version, QString &spec) const;

Q_SIGNALS:
    Q_SCRIPTABLE void NotificationClosed(uint id, uint reason);
    Q_SCRIPTABLE void ActionInvoked(uint id, const QString &action);
    // acts: [{id, name}]; app is the app's own name, file its .desktop name when it says so
    void arrived(uint id, const QString &app, const QString &file, const QString &title, const QString &body, const QVariantList &acts, bool urgent);

private:
    uint m_last = 0;
    QSet<uint> m_open;
};
