#include "reel.h"
#include <QTest>

class TestReel : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void pieces_data()
    {
        QTest::addColumn<QSize>("whole");
        QTest::addColumn<QRectF>("part");
        QTest::addColumn<QRect>("want");
        QTest::newRow("everything") << QSize(1920, 1080) << QRectF() << QRect(0, 0, 1920, 1080);
        QTest::newRow("odd window") << QSize(801, 603) << QRectF() << QRect(0, 0, 800, 602);
        QTest::newRow("quarter") << QSize(1920, 1080) << QRectF(.5, .5, .5, .5) << QRect(960, 540, 960, 540);
        QTest::newRow("odd piece") << QSize(1000, 1000) << QRectF(.1, .1, .333, .333) << QRect(100, 100, 332, 332);
        QTest::newRow("sliver at the edge") << QSize(1000, 1000) << QRectF(.999, .999, .001, .001) << QRect(984, 984, 16, 16);
        QTest::newRow("past the edge") << QSize(1000, 1000) << QRectF(.9, .9, .5, .5) << QRect(900, 900, 100, 100);
    }
    void pieces()
    {
        QFETCH(QSize, whole);
        QFETCH(QRectF, part);
        QTEST(Reel::piece(whole, part), "want");
    }
    // With no picture service to talk to it must say so, not hang or crash.
    void noService()
    {
        qputenv("PIPEWIRE_REMOTE", "nothing-here");
        Reel r;
        bool done = false, good = true;
        connect(&r, &Reel::finished, this, [&](bool g) { done = true; good = g; });
        r.start(1, {}, QStringLiteral("/tmp/none.mkv"));
        QTRY_VERIFY(done);
        QVERIFY(!good);
    }
};
QTEST_GUILESS_MAIN(TestReel)
#include "test_reel.moc"
