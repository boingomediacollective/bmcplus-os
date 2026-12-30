#pragma once
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QUrl>
#include <QVariant>

// Phones: files both ways with the LocalSend app, and a phone as a camera. The work is done by bmc-phone (phone/),
// which only runs while phones may send, the Phones app is open, something is moving or the camera is on.
class Phones : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList near READ near NOTIFY nearChanged)          // [{id, name, model, kind}]
    Q_PROPERTY(QVariantMap question READ question NOTIFY questionChanged) // {id, who, names, count, size} while someone wants to send
    Q_PROPERTY(QVariantList moves READ moves NOTIFY movesChanged)       // newest first, see moving() in phone/src/share.rs
    Q_PROPERTY(bool moving READ moving NOTIFY movesChanged)
    Q_PROPERTY(QVariantMap camera READ camera NOTIFY cameraChanged)     // {on, address, square, phone, fps, problem}
    Q_PROPERTY(QString problem READ problem NOTIFY problemChanged)      // "", busy or offline
    Q_PROPERTY(bool knocking READ knocking NOTIFY nearChanged)
public:
    explicit Phones(QObject *parent = nullptr);
    ~Phones() override;
    QVariantList near() const { return m_near; }
    QVariantMap question() const { return m_question; }
    QVariantList moves() const { return m_moves; }
    bool moving() const;
    QVariantMap camera() const { return m_camera; }
    QString problem() const { return m_problem; }
    bool knocking() const { return m_knocking; }

    // Who we are to phones, whether they may send, and whether anyone is here to say yes.
    Q_INVOKABLE void set(const QString &name, const QString &folder, bool receive, bool locked);
    Q_INVOKABLE void look(bool on);                     // the app is open: find phones, let them find us
    Q_INVOKABLE void knock();                           // for Wi-Fi where devices don't hear each other's calls
    Q_INVOKABLE void answer(const QString &id, bool yes);
    Q_INVOKABLE void send(const QString &to, const QStringList &paths, const QString &text = {});
    Q_INVOKABLE void stop(const QString &id);
    Q_INVOKABLE void forget(const QString &id);         // takes a finished one off the list
    Q_INVOKABLE void useCamera(bool on);
    Q_INVOKABLE void copy(const QString &text);         // works from a pop-up too, which never has the keyboard

Q_SIGNALS:
    void nearChanged();
    void questionChanged();
    void movesChanged();
    void cameraChanged();
    void problemChanged();
    void arrived(const QVariantMap &move);              // files are in, or some of them
    void sent(const QVariantMap &move);                 // done, or not
    void message(const QString &who, const QString &text);
    void full(const QString &who, double size);

private:
    void settle();
    void tell(const QVariantMap &what);
    void hear(const QVariantMap &news);
    void ended();
    QProcess m_work;
    QTimer m_rest, m_again;
    QVariantMap m_me, m_question, m_camera;
    QVariantList m_near, m_moves;
    QString m_problem;
    bool m_looking = false, m_wantCamera = false, m_knocking = false, m_leaving = false;
    int m_falls = 0;
};
