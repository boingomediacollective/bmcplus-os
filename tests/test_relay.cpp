#include "relay.h"
#include <QTest>

class TestRelay : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void copiesEveryLine()
    {
        for (auto kind : {QVideoFrameFormat::Format_NV12, QVideoFrameFormat::Format_YUV420P, QVideoFrameFormat::Format_BGRA8888}) {
            QVideoFrame a(QVideoFrameFormat(QSize(322, 182), kind));
            QVERIFY(a.map(QVideoFrame::WriteOnly));
            for (int p = 0; p < a.planeCount(); ++p)
                for (int i = 0; i < a.mappedBytes(p); ++i)
                    a.bits(p)[i] = uchar(i * 7 + p);
            a.unmap();
            QVideoFrame b = Relay::plain(a);
            QVERIFY(b.isValid());
            QCOMPARE(b.surfaceFormat(), a.surfaceFormat());
            QVERIFY(a.map(QVideoFrame::ReadOnly) && b.map(QVideoFrame::ReadOnly));
            for (int p = 0; p < a.planeCount(); ++p)
                QCOMPARE(memcmp(a.bits(p), b.bits(p), qMin(a.mappedBytes(p), b.mappedBytes(p))), 0);
            a.unmap();
            b.unmap();
        }
        QVERIFY(!Relay::plain({}).isValid());
    }
    void keepsTheLastPicture()
    {
        Relay r;
        QVideoSink out;
        r.setProperty("to", QVariant::fromValue(&out));
        auto *in = r.property("sink").value<QVideoSink *>();
        QVERIFY(in);
        QVideoFrame a(QVideoFrameFormat(QSize(64, 32), QVideoFrameFormat::Format_BGRA8888));
        in->setVideoFrame(a);
        QTRY_VERIFY(out.videoFrame().isValid());
        in->setVideoFrame({});      // what the player sends when a video ends
        QTest::qWait(30);
        QVERIFY(out.videoFrame().isValid());
        r.wipe();
        QVERIFY(!out.videoFrame().isValid());
    }
};
QTEST_GUILESS_MAIN(TestRelay)
#include "test_relay.moc"
