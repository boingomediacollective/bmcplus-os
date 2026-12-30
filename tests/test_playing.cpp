#include "playing.h"
#include <QTest>
using namespace Qt::StringLiterals;
class TestPlaying : public QObject {
    Q_OBJECT
    static QVariantMap song(const QString &state, const QString &art) {
        return {{u"PlaybackStatus"_s, state}, {u"CanGoNext"_s, true},
                {u"Metadata"_s, QVariantMap{{u"xesam:title"_s, u"Anthem\n one"_s}, {u"xesam:artist"_s, QStringList{u"A"_s, u"B"_s}}, {u"mpris:artUrl"_s, art}}}};
    }
private Q_SLOTS:
    void readsASong() {
        const auto s = Playing::read(song(u"Playing"_s, u"file:///tmp/a.png"_s), u"org.mpris.MediaPlayer2.brave.instance7"_s);
        QCOMPARE(s.title, u"Anthem one"_s); QCOMPARE(s.artist, u"A, B"_s); QCOMPARE(s.app, u"Brave"_s);
        QVERIFY(s.going && s.next && !s.previous); QVERIFY(s.art.isLocalFile());
    }
    void neverFetchesPictures() { QVERIFY(Playing::read(song(u"Paused"_s, u"https://x.test/a.png"_s), u"org.mpris.MediaPlayer2.x"_s).art.isEmpty()); }
    void stoppedIsNothing() { QVERIFY(Playing::read(song(u"Stopped"_s, {}), u"org.mpris.MediaPlayer2.x"_s).title.isEmpty()); }
    void picksTheRightOne() {
        const Playing::Song a{u"a"_s, {}, u"A"_s, {}, {}, false}, b{u"b"_s, {}, u"B"_s, {}, {}, true}, none{u"c"_s, {}, {}, {}, {}, true};
        QCOMPARE(Playing::choose({a, b, none}, u"a"_s).service, u"b"_s);
        QCOMPARE(Playing::choose({none, a}, u"b"_s).service, u"a"_s);
        QVERIFY(Playing::choose({none}, {}).title.isEmpty());
    }
    void ourPlayerIsAsked() {
        Playing p; QStringList got; connect(&p, &Playing::asked, this, [&](const QString &w) { got << w; });
        p.ours(u"clip.mp4"_s, true, false); QVERIFY(p.any() && p.going() && !p.canNext()); p.toggle(); QCOMPARE(got, QStringList{u"PlayPause"_s});
        p.ours({}, false, false); QVERIFY(!p.any());
    }
};
QTEST_GUILESS_MAIN(TestPlaying)
#include "test_playing.moc"
