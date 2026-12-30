#pragma once
#include <QObject>
#include <QVariant>
#include <functional>

// The deeper side of the network: saved networks, addresses, DNS, VPNs, hotspots and flight mode. Joining is in Network.
class Links : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList saved MEMBER m_saved NOTIFY changed)       // [{id, name, now, auto, device}] Wi-Fi only
    Q_PROPERTY(QVariantList vpns MEMBER m_vpns NOTIFY changed)         // [{id, name, now}]
    Q_PROPERTY(QVariantList wires MEMBER m_wires NOTIFY changed)       // [{name, kind, state, id, label}] every network card
    Q_PROPERTY(QVariantMap details MEMBER m_details NOTIFY detailsChanged)   // of the one opened
    Q_PROPERTY(bool flight MEMBER m_flight NOTIFY changed)             // every radio is off
    Q_PROPERTY(bool hotspot MEMBER m_hotspot NOTIFY changed)
    Q_PROPERTY(QString hotspotKey MEMBER m_hotspotKey NOTIFY changed)
    Q_PROPERTY(QString busy MEMBER m_busy NOTIFY changed)
    Q_PROPERTY(QString problem MEMBER m_problem NOTIFY changed)
    Q_PROPERTY(QString host MEMBER m_host NOTIFY changed)
public:
    explicit Links(QObject *parent = nullptr);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void open(const QString &id);                           // fills `details`
    Q_INVOKABLE void close();
    Q_INVOKABLE void forget(const QString &id);
    Q_INVOKABLE void setAuto(const QString &id, bool on);
    Q_INVOKABLE void setMetered(const QString &id, bool on);
    Q_INVOKABLE void setPrivate(const QString &id, const QString &how);  // "stable-ssid", "random" or "permanent" address
    Q_INVOKABLE void setDns(const QString &id, const QString &servers);  // empty: whatever the network says
    Q_INVOKABLE void setAddress(const QString &id, const QString &address, const QString &gateway);   // empty: automatic
    Q_INVOKABLE void joinHidden(const QString &name, const QString &password);
    Q_INVOKABLE void setFlight(bool on);
    Q_INVOKABLE void setHotspot(bool on, const QString &name = {});
    Q_INVOKABLE void addVpn(const QString &file);                       // a WireGuard .conf
    Q_INVOKABLE void useVpn(const QString &id, bool on);
    Q_INVOKABLE void disconnect(const QString &id);

    static bool isAddress(const QString &text);                         // one IPv4 or IPv6 address
    static bool isAddressAndSize(const QString &text);                  // 192.168.1.20/24
    static QStringList addresses(const QString &text, bool *ok);
    static QVariantMap readDetails(const QString &text);

Q_SIGNALS:
    void changed();
    void detailsChanged();

private:
    void nm(const QStringList &args, std::function<void(int, QString)> done = {});
    void change(const QString &id, const QStringList &words, bool again);
    void fail(const QString &why);
    QVariantList m_saved, m_vpns, m_wires;
    QVariantMap m_details;
    bool m_flight = false, m_hotspot = false;
    QString m_hotspotKey, m_busy, m_problem, m_host;
};
