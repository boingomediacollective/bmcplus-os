#pragma once
#include <QDir>
#include <QFileSystemWatcher>
#include <QFile>
#include <QObject>
#include <QUrl>
#include <QVariant>
#include <QWindow>

// Everything that goes through the window manager: glass, shortcuts, idle time,
// touchpad settings and saved choices.
class Desk : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "tv.bmcplus.Shell")
    Q_PROPERTY(QString brand READ brand CONSTANT)
    Q_PROPERTY(QString home READ home CONSTANT)
    Q_PROPERTY(bool preview READ preview CONSTANT)
    Q_PROPERTY(QString ringing MEMBER m_ringing NOTIFY ringingChanged)   // lock screen only: alarm, timer, reminder or nothing
public:
    explicit Desk(bool greeting = false, QObject *parent = nullptr);
    QString brand() const;
    QString home() const { return QDir::homePath(); }
    Q_INVOKABLE QUrl fileUrl(const QString &path) const { return QUrl::fromLocalFile(path); }
    bool preview() const { return qEnvironmentVariableIsSet("BMC_PREVIEW"); }

    // Live blur behind one rounded panel of a window. An empty size turns it off.
    Q_INVOKABLE void blur(QWindow *window, qreal x, qreal y, qreal w, qreal h, qreal radius);
    Q_INVOKABLE void reach(QWindow *window, const QRectF &part);      // the only part of it that takes the pointer
    Q_INVOKABLE bool hasPage(const QString &file) const { return QFile::exists(QStringLiteral(":/qt/qml/BMC/") + file); }   // is this part built in
    Q_INVOKABLE void windowIcon(QWindow *window, const QString &file);
    Q_INVOKABLE void lockAfter(int minutes);
    // While locked or in setup, no shortcut or swipe may show or switch windows behind the cover.
    Q_INVOKABLE void guard(bool on);
    Q_INVOKABLE void lock();                 // the window manager's own lock
    Q_INVOKABLE void lockOnStart(bool on);    // so a window manager that stops by accident comes back locked
    Q_INVOKABLE void leaveLock();             // lock screen only: opens the laptop
    Q_INVOKABLE void hush();                  // lock screen only: stops what rings
    Q_INVOKABLE void overview();
    Q_INVOKABLE bool ctrl() const;                                    // held right now, also while dragging
    Q_INVOKABLE QVariant touchpad(const QString &property) const;
    Q_INVOKABLE void setTouchpad(const QString &property, const QVariant &value);
    Q_INVOKABLE bool hasTouchpad() const { return !touchpads().isEmpty(); }
    Q_INVOKABLE void save(const QString &key, const QVariant &value);
    Q_INVOKABLE QVariant load(const QString &key, const QVariant &fallback) const;
    Q_INVOKABLE void titleBars(const QString &look);
    Q_INVOKABLE void windowMotion(double pace);                       // 0 none, 1 as KWin made it

public Q_SLOTS:
    Q_SCRIPTABLE void toggleMenu() { Q_EMIT action(QStringLiteral("menu")); }
    Q_SCRIPTABLE void trigger(const QString &name) { Q_EMIT action(name); }

Q_SIGNALS:
    void action(const QString &name);
    void idle();
    void ringingChanged();

private:
    void shortcut(const QString &name, const QString &label, const QList<QKeySequence> &keys);
    QStringList touchpads() const;
    bool m_greeting;
    QString m_ringing;
    QFileSystemWatcher m_rings;
    int m_idleId = -1;
};
