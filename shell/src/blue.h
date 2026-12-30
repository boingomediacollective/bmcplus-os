#pragma once
#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QObject>
#include <QTimer>
#include <QVariant>
#include <functional>

// Bluetooth through BlueZ: turning it on, finding things, pairing them and connecting.
class Blue : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.bluez.Agent1")
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool on READ on NOTIFY changed)
    Q_PROPERTY(bool visible READ visible NOTIFY changed)              // others can find this laptop
    Q_PROPERTY(QString name READ name NOTIFY changed)
    Q_PROPERTY(bool looking READ looking NOTIFY changed)
    Q_PROPERTY(QVariantList known MEMBER m_known NOTIFY changed)       // [{path, name, kind, connected, battery, trusted}]
    Q_PROPERTY(QVariantList nearby MEMBER m_nearby NOTIFY changed)
    Q_PROPERTY(QString busy MEMBER m_busy NOTIFY changed)              // path of the one being worked on
    Q_PROPERTY(QString problem MEMBER m_problem NOTIFY changed)
    Q_PROPERTY(QVariantMap question MEMBER m_question NOTIFY questionChanged)   // {kind: "same" | "type" | "show", name, code}
public:
    explicit Blue(QObject *parent = nullptr);
    bool available() const { return !m_adapter.isEmpty(); }
    bool on() const { return m_props[QStringLiteral("Powered")].toBool(); }
    bool visible() const { return m_props[QStringLiteral("Discoverable")].toBool(); }
    bool looking() const { return m_props[QStringLiteral("Discovering")].toBool(); }
    QString name() const { return m_props[QStringLiteral("Alias")].toString(); }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void setOn(bool on);
    Q_INVOKABLE void setVisible(bool on);
    Q_INVOKABLE void setName(const QString &name);
    Q_INVOKABLE void look(bool on);
    Q_INVOKABLE void pair(const QString &path);
    Q_INVOKABLE void connectTo(const QString &path);
    Q_INVOKABLE void disconnectFrom(const QString &path);
    Q_INVOKABLE void forget(const QString &path);
    Q_INVOKABLE void rename(const QString &path, const QString &name);
    Q_INVOKABLE void answer(bool yes, const QString &code = {});

    static QString kindOf(const QString &icon, uint type);
    static QString explain(const QString &error);

public Q_SLOTS:   // what BlueZ asks while pairing
    Q_SCRIPTABLE void Release() {}
    Q_SCRIPTABLE void Cancel();
    Q_SCRIPTABLE QString RequestPinCode(const QDBusObjectPath &device);
    Q_SCRIPTABLE uint RequestPasskey(const QDBusObjectPath &device);
    Q_SCRIPTABLE void DisplayPinCode(const QDBusObjectPath &device, const QString &code);
    Q_SCRIPTABLE void DisplayPasskey(const QDBusObjectPath &device, uint code, ushort entered);
    Q_SCRIPTABLE void RequestConfirmation(const QDBusObjectPath &device, uint code);
    Q_SCRIPTABLE void RequestAuthorization(const QDBusObjectPath &device);
    Q_SCRIPTABLE void AuthorizeService(const QDBusObjectPath &device, const QString &uuid);

Q_SIGNALS:
    void changed();
    void questionChanged();

private Q_SLOTS:
    void soon() { m_soon.start(); }

private:
    void ask(const QString &kind, const QDBusObjectPath &device, const QString &code, bool waits);
    void set(const QString &path, const QString &iface, const QString &key, const QVariant &value);
    void call(const QString &path, const QString &iface, const QString &method, const QVariantList &args = {}, std::function<void(QString)> done = {}, int timeout = 40000);
    QString nameOf(const QString &path) const;
    void registerAgent();
    QString m_adapter, m_busy, m_problem;
    QVariantMap m_props, m_question;
    QVariantList m_known, m_nearby;
    QDBusMessage m_waiting;
    QTimer m_soon;
    bool m_agent = false;
};
