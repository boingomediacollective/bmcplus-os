#include "relay.h"
#include <QThread>

Relay::Relay(QObject *parent) : QObject(parent), m_hand(new QThread)
{
    m_hand->start();
    connect(&m_in, &QVideoSink::videoFrameChanged, this, &Relay::pass);
}

Relay::~Relay()
{
    m_in.disconnect(this);
    m_hand->quit();
    m_hand->wait();
    delete m_hand;
}

QVideoFrame Relay::plain(const QVideoFrame &frame)
{
    QVideoFrame from = frame;
    if (!from.isValid() || !from.map(QVideoFrame::ReadOnly))
        return {};
    QVideoFrame out(from.surfaceFormat());
    bool good = out.map(QVideoFrame::WriteOnly) && out.planeCount() == from.planeCount();
    for (int p = 0; good && p < out.planeCount(); ++p) {
        const int a = from.bytesPerLine(p), b = out.bytesPerLine(p);
        if (a <= 0 || b <= 0) {
            good = false;
            break;
        }
        const int lines = qMin(from.mappedBytes(p) / a, out.mappedBytes(p) / b);
        for (int y = 0; y < lines; ++y)
            memcpy(out.bits(p) + qsizetype(y) * b, from.bits(p) + qsizetype(y) * a, qMin(a, b));
    }
    out.unmap();
    from.unmap();
    out.setStartTime(frame.startTime());
    out.setEndTime(frame.endTime());
    return good ? out : QVideoFrame();
}

// Copying happens beside the desktop. When it can't keep up, frames are skipped.
void Relay::pass(const QVideoFrame &frame)
{
    if (!m_to)
        return;
    if (!frame.isValid())      // the end of a video: its last picture stays, instead of a black screen
        return;
    if ( frame.handleType() == QVideoFrame::NoHandle) {
        m_to->setVideoFrame(frame);
        return;
    }
    QMutexLocker hold(&m_lock);
    m_next = frame;
    if (std::exchange(m_busy, true))
        return;
    auto *there = new QObject;
    there->moveToThread(m_hand);
    QMetaObject::invokeMethod(there, [this, there] { work(); there->deleteLater(); }, Qt::QueuedConnection);
}

void Relay::wipe()
{
    if (m_to)
        m_to->setVideoFrame({});
}

void Relay::work()
{
    for (;;) {
        QVideoFrame f;
        {
            QMutexLocker hold(&m_lock);
            f = std::exchange(m_next, {});
            if (!f.isValid()) {
                m_busy = false;
                return;
            }
        }
        const QVideoFrame done = plain(f);
        if (done.isValid())
            QMetaObject::invokeMethod(this, [this, done] { if (m_to) m_to->setVideoFrame(done); }, Qt::QueuedConnection);
    }
}
