#pragma once
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QVideoFrame>
#include <QVideoSink>

// Sits between the player and its picture. A frame that still lives inside the graphics chip is
// copied out to plain memory first, because on some laptops showing it straight from there is black.
class Relay : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVideoSink *sink READ sink CONSTANT)                       // give this to the player
    Q_PROPERTY(QVideoSink *to MEMBER m_to NOTIFY toChanged)               // the picture on screen
public:
    explicit Relay(QObject *parent = nullptr);
    Q_INVOKABLE void wipe();        // before another video
    ~Relay() override;
    QVideoSink *sink() { return &m_in; }
    static QVideoFrame plain(const QVideoFrame &frame);

Q_SIGNALS:
    void toChanged();

private:
    void pass(const QVideoFrame &frame);
    void work();
    QVideoSink m_in;
    QPointer<QVideoSink> m_to;
    QVideoFrame m_next;
    QThread *m_hand = nullptr;
    QMutex m_lock;
    bool m_busy = false;
};
