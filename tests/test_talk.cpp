// Messages and calls, without bmc-talk: what the desktop makes of its lines and pictures.
#include "session.h"
#include "talk.h"
#include <QFile>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTest>
#include <QtEndian>

using namespace Qt::StringLiterals;

class TestTalk : public QObject {
    Q_OBJECT
    static void hear(Talk &t, const char *line) { t.take(QByteArray(line)); }

private Q_SLOTS:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void messagesKeepTheirOrder()
    {
        TalkList l;
        l.put({{u"id"_s, u"a"_s}, {u"at"_s, 10.0}, {u"text"_s, u"First cut of the trailer"_s}});
        l.put({{u"id"_s, u"c"_s}, {u"at"_s, 30.0}, {u"text"_s, u"Looks good"_s}, {u"files"_s, QVariantList{QVariantMap{{u"name"_s, u"Trailer.mp4"_s}}}}});
        l.put({{u"id"_s, u"b"_s}, {u"at"_s, 20.0}, {u"text"_s, u"Written while away"_s}});
        QCOMPARE(l.count(), 3);
        QCOMPARE(l.place(u"b"_s), 1);
        QCOMPARE(l.data(l.index(2), TalkList::Before).toMap()[u"id"_s].toString(), u"b"_s);
        QVERIFY(l.data(l.index(0), TalkList::Before).toMap().isEmpty());

        QSignalSpy changed(&l, &TalkList::dataChanged);
        l.put({{u"id"_s, u"b"_s}, {u"at"_s, 20.0}, {u"gone"_s, true}});
        QCOMPARE(l.count(), 3);
        QCOMPARE(changed[0][1].toModelIndex().row(), 2); // the one below shows its neighbour too
        QCOMPARE(l.search(u" TRAILER "_s), (QList<int>{2, 0}));
        QCOMPARE(l.search(u"good trailer"_s), QList<int>{2});
        QVERIFY(l.search(u"  "_s).isEmpty());
        QCOMPARE(l.shared().size(), 1);
        QVERIFY(l.find(u"nothing"_s).isEmpty());
    }

    void onlyNewWordsFromTheOtherSideAreAnnounced()
    {
        Session s(QUrl(u"http://127.0.0.1:1"_s), {});
        Talk t(&s);
        QSignalSpy said(&t, &Talk::said), wrote(&t, &Talk::wrote);
        hear(t, R"({"chat":[{"id":"1m1","at":1,"text":"Old"}]})");
        QCOMPARE(said.size(), 0);
        hear(t, R"({"item":{"id":"1t1","at":2,"text":"Hi"}})");
        hear(t, R"({"item":{"id":"1t1","at":2,"text":"Hi, changed"}})");
        hear(t, R"({"item":{"id":"1t2","at":3,"call":"missed"}})");
        QCOMPARE(said.size(), 1);
        hear(t, R"({"item":{"id":"1m2","at":4,"mine":true,"text":"Hello"}})");
        QCOMPARE(wrote.size(), 1);
        QCOMPARE(t.messages()->count(), 4);
        hear(t, R"({"marks":{"have":2,"read":1,"unread":3}})");
        QCOMPARE(t.property("unread").toInt(), 3);
    }

    void aCallBeginsAndEnds()
    {
        Session s(QUrl(u"http://127.0.0.1:1"_s), {});
        Talk t(&s);
        QSignalSpy over(&t, &Talk::over);
        hear(t, R"({"call":null,"over":"missed"})");
        QCOMPARE(over.size(), 0);
        hear(t, R"({"call":{"stage":"talking","mine":true,"help":""}})");
        hear(t, R"({"level":{"mine":true,"at":0.5}})");
        QCOMPARE(t.property("myLevel").toDouble(), 0.5);
        hear(t, R"({"call":null,"over":"lost","mine":true,"stage":"talking"})");
        QCOMPARE(over.size(), 1);
        QCOMPARE(over[0], (QVariantList{u"lost"_s, true, true}));
        QCOMPARE(t.property("myLevel").toDouble(), 0.);
        QVERIFY(t.property("call").toMap().isEmpty());
    }

    void nonsenseIsIgnored()
    {
        Session s(QUrl(u"http://127.0.0.1:1"_s), {});
        Talk t(&s);
        for (const char *l : {"", "nonsense", "[]", "{}", R"({"item":5})", R"({"input":{"key":30,"on":true}})", R"({"call":"x"})", R"({"file":[]})"})
            hear(t, l);
        QVERIFY(t.property("call").toMap().isEmpty());
    }

    void aCodeIsShownUntilItIsUsed()
    {
        Session s(QUrl(u"http://127.0.0.1:1"_s), {});
        Talk t(&s);
        QSignalSpy linked(&t, &Talk::linked);
        hear(t, R"({"code":"ABCD EFGH","until":99})");
        QCOMPARE(t.property("code").toString(), u"ABCD EFGH"_s);
        hear(t, R"({"linking":false,"why":"The code ran out."})");
        QVERIFY(t.property("code").toString().isEmpty());
        QCOMPARE(t.property("linkProblem").toString(), u"The code ran out."_s);
        hear(t, R"({"linked":"Sam"})");
        QCOMPARE(linked.size(), 1);
        QVERIFY(t.property("linkProblem").toString().isEmpty());
    }

    // The same layout as talk/src/frames.rs.
    void picturesComeOutWhole()
    {
        constexpr qint64 room = 1920 * 1200 * 3 / 2;
        QByteArray all(64 + 3 * room, 0);
        auto *b = reinterpret_cast<uchar *>(all.data());
        auto newest = [&] { return TalkView::newest(b, all.size()); };
        QVERIFY(!newest().isValid());
        qToLittleEndian<quint32>(0x31434d42, b);
        QVERIFY(!newest().isValid()); // no picture yet
        qToLittleEndian<quint64>(2, b + 8);
        qToLittleEndian<qint32>(6, b + 32);
        qToLittleEndian<qint32>(4, b + 36);
        for (int i = 0; i < 36; ++i)
            b[64 + room + i] = uchar(i + 1);
        QVideoFrame f = newest();
        QCOMPARE(f.size(), QSize(6, 4));
        QVERIFY(f.map(QVideoFrame::ReadOnly));
        QCOMPARE(int(f.bits(0)[f.bytesPerLine(0) * 3 + 5]), 24);
        QCOMPARE(int(f.bits(1)[f.bytesPerLine(1) + 2]), 30);
        QCOMPARE(int(f.bits(2)[f.bytesPerLine(2) + 2]), 36);
        f.unmap();
        for (qint32 bad : {0, -2, 5, 100000}) {
            qToLittleEndian<qint32>(bad, b + 32);
            QVERIFY(!newest().isValid());
        }
        QVERIFY(!TalkView::newest(b, all.size() - 1).isValid());
    }

    void words()
    {
        const auto read = [](const char *n) {
            QFile f(QStringLiteral(SHELL_QML) + QString::fromLatin1(n));
            return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).remove(u".pragma library"_s) : QString();
        };
        // What talk.js uses of hub.js.
        const QString all = u"const Hub = (function () {\n"_s + read("/hub.js") + u"\nreturn { clock, midnight, lengthText } })();\n"_s + read("/talk.js").remove(u".import \"hub.js\" as Hub"_s) + u"\n;"_s;
        QFile t(QStringLiteral(SHELL_QML "/../../tests/talk_words.js"));
        QVERIFY(t.open(QIODevice::ReadOnly));
        QJSEngine js;
        const QJSValue r = js.evaluate(all + QString::fromUtf8(t.readAll()));
        QVERIFY2(!r.isError(), qPrintable(r.toString() + u" line "_s + r.property(u"lineNumber"_s).toString()));
        QCOMPARE(r.toString(), QString());
    }
};
QTEST_MAIN(TestTalk)
#include "test_talk.moc"
