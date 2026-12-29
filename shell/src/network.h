#pragma once
#include <QObject>
#include <QTimer>
#include <QVariant>
#include <functional>

// Wi-Fi through NetworkManager.
class Network : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool on READ on NOTIFY changed)
    Q_PROPERTY(bool wired READ wired NOTIFY changed)
    Q_PROPERTY(bool online READ online NOTIFY changed)
    Q_PROPERTY(QString current READ current NOTIFY changed)
    Q_PROPERTY(int signal READ signal NOTIFY changed)
    Q_PROPERTY(QVariantList networks READ networks NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString problem READ problem NOTIFY changed)
public:
    explicit Network(QObject *parent = nullptr);
    bool available() const { return m_available; }
    bool on() const { return m_on; }
    bool wired() const { return m_wired; }
    bool online() const { return m_wired || !m_current.isEmpty(); }
    QString current() const { return m_current; }
    int signal() const { return m_signal; }
    QVariantList networks() const { return m_networks; }
    bool busy() const { return m_busy; }
    QString problem() const { return m_problem; }

    Q_INVOKABLE void refresh(bool rescan = false);
    Q_INVOKABLE void setOn(bool on);
    Q_INVOKABLE void join(const QString &name, const QString &password);
    Q_INVOKABLE void clearProblem();

    // One nmcli -t line, honouring its backslash escapes.
    static QStringList fields(const QString &line);
    // Strongest entry per name, joined one first.
    static QVariantList parseNetworks(const QString &text);

Q_SIGNALS:
    void changed();

private:
    void run(const QStringList &args, std::function<void(int, QString)> done, const QByteArray &input = {});
    QTimer m_timer;
    bool m_available = false, m_on = false, m_wired = false, m_busy = false;
    QString m_current, m_problem;
    int m_signal = 0;
    QVariantList m_networks;
};
