#pragma once
#include <QJSValue>
#include <QLocalSocket>
#include <QObject>
#include <QTimer>
#include <QVariant>

// The desktop's side of the firewall and defender. The work is done by the bmc-guard service (guard/), which keeps
// running without the desktop; this class shows what it says and passes on what the person wants.
class Guard : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool answering READ answering NOTIFY changed)          // the service is there
    Q_PROPERTY(QVariantMap now READ now NOTIFY changed)               // everything it told us, see Core::state in guard/src/serve.rs
    Q_PROPERTY(double blocked MEMBER m_blocked NOTIFY blockedChanged) // visits turned away since bmcOS started; needs looking
    Q_PROPERTY(bool looking READ looking WRITE setLooking NOTIFY lookingChanged)   // someone has the page open
    Q_PROPERTY(QVariantMap network READ network NOTIFY changed)       // the one in use: id, name, wifi, open, home. Empty when offline
    Q_PROPERTY(bool home READ home NOTIFY changed)                    // it is marked as the home network
    Q_PROPERTY(QStringList offline READ offline NOTIFY offlineChanged)   // apps without internet, by id
public:
    explicit Guard(QObject *parent = nullptr);
    ~Guard() override { m_line.disconnect(this); }   // it says goodbye on its way out, to someone who is half gone
    bool answering() const { return !m_now.isEmpty(); }
    QVariantMap now() const { return m_now; }
    bool looking() const { return m_look.isActive(); }
    void setLooking(bool on);
    QVariantMap network() const;
    bool home() const { return network()[QStringLiteral("home")].toBool(); }
    static QStringList offline();

    // Asks the service for something. `then` gets the answer: {ok}, {problem: what to show} or {need: true} when it
    // wants the PIN or password first. Then ask again with secret and pin.
    Q_INVOKABLE void ask(const QVariantMap &question, const QJSValue &then = {});
    Q_INVOKABLE void setHome(bool home);
    Q_INVOKABLE void setOffline(const QString &app, bool off);        // counts from the next time the app starts

Q_SIGNALS:
    void changed();
    void blockedChanged();
    void lookingChanged();
    void offlineChanged();
    void said(const QString &kind, const QString &title, const QString &body, const QVariantMap &more);   // worth a pop-up

private:
    void listen();
    void count();
    QLocalSocket m_line;
    QTimer m_again, m_look;
    QVariantMap m_now;
    double m_blocked = 0;
};
