#pragma once
#include <QObject>
#include <QTimer>
#include <QVariantMap>

class Lost;

// This laptop's health and crash reports, as the root service "health" knows them. The service notices and sends;
// this shows it, and passes on whether to send.
class Health : public QObject {
    Q_OBJECT
    // {facts, reports: [{id, kind, program, what, trace, version, times, first, last, sent}], sends: {reports, health}, known, sent}
    Q_PROPERTY(QVariantMap now READ now NOTIFY changed)
    Q_PROPERTY(bool answering READ answering NOTIFY changed)
    Q_PROPERTY(bool looking READ looking WRITE setLooking NOTIFY lookingChanged)   // while the page is open
public:
    explicit Health(Lost *lost = nullptr, const QString &socket = place(), QObject *parent = nullptr);
    static QString place();

    QVariantMap now() const { return m_now; }
    bool answering() const { return m_answering; }
    bool looking() const { return m_timer.isActive(); }
    void setLooking(bool on);

    Q_INVOKABLE void setSends(const QString &what, bool on);   // what: reports or health

Q_SIGNALS:
    void changed();
    void lookingChanged();

private:
    void ask(const QVariantMap &question);
    void take(const QByteArray &line);
    QString m_place;
    QTimer m_timer;
    QVariantMap m_now;
    bool m_answering = true;       // until it turns out otherwise
};
