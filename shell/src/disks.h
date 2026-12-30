#pragma once
#include <QDBusMessage>
#include <QObject>
#include <QVariant>
#include <functional>

// The Disks app: looks at the drives, and erases or checks the ones plugged in over USB (and memory cards).
// The laptop's own drive and the USB bmcOS runs from are refused here, right before the work, whatever the
// window asked for. The system refuses them again by itself: see image/parts/everyday.
class Disks : public QObject {
    Q_OBJECT
    // {id, name, bytes, kind: usb | card | own, safe, why, bus, model, health, parts: [{id, name, format, bytes, at, free}], stamp}
    Q_PROPERTY(QVariantList list MEMBER m_list NOTIFY changed)
    Q_PROPERTY(QString busy MEMBER m_busy NOTIFY busyChanged)         // what it is doing, or nothing
    Q_PROPERTY(bool here MEMBER m_here NOTIFY changed)                // the system's drive service answers
public:
    explicit Disks(QObject *parent = nullptr);
    // `stamp` is what the person saw, so another stick in the same place is never erased by mistake. format: exfat, vfat or ntfs.
    Q_INVOKABLE void erase(const QString &id, const QString &stamp, const QString &format, const QString &name);
    Q_INVOKABLE void check(const QString &part);                      // and repair
    Q_INVOKABLE void rename(const QString &part, const QString &name);

    Q_INVOKABLE static QString nameProblem(const QString &format, const QString &name);
    // The whole disks (such as "sda") that hold anything the system itself has open.
    static QStringList inUse(const QByteArray &mounts, const QString &sys = QStringLiteral("/sys"));

public Q_SLOTS:
    void refresh();

Q_SIGNALS:
    void changed();
    void busyChanged();
    void done(const QString &what);
    void failed(const QString &why);

private:
    using Then = std::function<void(const QDBusMessage &)>;
    void ask(const QDBusMessage &m, int seconds, Then then);          // `then` runs only when it went well
    void look(std::function<void()> then);
    void to(const QString &busy);
    void fail(const QString &why);
    QVariantMap drive(const QString &id) const;
    QVariantMap driveOf(const QString &part) const;
    void unmount(QStringList parts, std::function<void()> then);
    QVariantList m_list;
    QString m_busy;
    bool m_here = true;
};
