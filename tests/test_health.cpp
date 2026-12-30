#include "health.h"
#include <QFile>
#include <QJSEngine>
#include <QLocalServer>
#include <QLocalSocket>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class TestHealth : public QObject {
    Q_OBJECT
    QJSEngine js;
    QString say(const char *what) { const QJSValue v = js.evaluate(QLatin1StringView(what)); return v.isError() ? u"error: "_s + v.toString() : v.toString(); }
private Q_SLOTS:
    void initTestCase()
    {
        QFile f(QStringLiteral(SHELL_QML "/health.js"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QJSValue r = js.evaluate(QString::fromUtf8(f.readAll()).remove(u".pragma library"_s) + u"\n;const tone = (id, f) => { const c = checks(f).find(c => c.id === id); return c ? c.tone + '|' + c.value : 'none' }"_s);
        QVERIFY2(!r.isError(), qPrintable(r.toString()));
    }
    void judgesEachPart()
    {
        QCOMPARE(say("tone('battery', {battery:{health:93,cycles:12}})"), u"good|Holds 93% of when it was new, 12 charges"_s);
        QCOMPARE(say("tone('battery', {battery:{health:49}})"), u"live|Holds 49% of when it was new"_s);
        QCOMPARE(say("tone('battery', {battery:{percent:80}})").left(4), u"good"_s);
        QCOMPARE(say("tone('drive', {drive:{kind:'mmc',used:10}})"), u"good|Up to 10% of its life used"_s);
        QCOMPARE(say("tone('drive', {drive:{kind:'nvme',used:85}})"), u"wait|85% of its life used"_s);
        QCOMPARE(say("tone('drive', {drive:{kind:'mmc',used:110}})").left(4), u"live"_s);
        QCOMPARE(say("tone('drive', {drive:{kind:'disk',failing:true,used:1}})").left(4), u"live"_s);
        QCOMPARE(say("tone('space', {space:{total:118e9,free:71e9}})"), u"good|71 GB free of 118 GB"_s);
        QCOMPARE(say("tone('space', {space:{total:118e9,free:9e9}})").left(4), u"wait"_s);
        QCOMPARE(say("tone('space', {space:{total:20e9,free:1.5e9}})"), u"live|1.5 GB free of 20 GB"_s);
        QCOMPARE(say("tone('memory', {memory:{total:3.9e9,free:1e8,waits:12}})"), u"wait|Too full"_s);
        QCOMPARE(say("tone('heat', {heat:{now:60,top:101}})").left(4), u"live"_s);
        QCOMPARE(say("tone('safe', {safe:{firewall:true,defender:false}})"), u"wait|Defender not running"_s);
        QCOMPARE(say("tone('safe', {safe:{firewall:false,defender:false}})"), u"wait|Firewall and defender not running"_s);
    }
    void oddFactsAreLeftOut()
    {
        QCOMPARE(say("checks(null).length + checks({}).length + checks({heat:{now:'<b>'},space:{total:'x'},memory:{}}).length"), u"0"_s);
        QCOMPARE(say("mood(checks({battery:{health:60},heat:{now:50,top:60}}))"), u"wait"_s);
    }
    void namesACrash()
    {
        QCOMPARE(say("title({kind:'program',program:'bmc-shell'})"), u"The desktop crashed"_s);
        QCOMPARE(say("title({kind:'memory',program:'gimp'})"), u"Gimp was closed, because memory ran out"_s);
        QCOMPARE(say("title({kind:'service',program:'bmcplus-guard'})"), u"The defender stopped working"_s);
        QCOMPARE(say("title({kind:'program',program:''})"), u"A program crashed"_s);
        QVERIFY(say("whole({kind:'stop',program:'',what:'',trace:'',version:'1',times:2}, 'Sam')").contains(u"Laptop: Sam"_s));
    }
    void talksToTheService()
    {
        QTemporaryDir dir;
        const QString at = dir.filePath(u"s"_s);
        QByteArrayList heard;
        QLocalServer server;
        QVERIFY(server.listen(at));
        connect(&server, &QLocalServer::newConnection, &server, [&] {
            QLocalSocket *s = server.nextPendingConnection();
            connect(s, &QLocalSocket::readyRead, s, [&, s] { heard << s->readLine().trimmed(); s->write(R"({"facts":{"heat":{"now":50}},"reports":[],"sends":{"reports":false}})" "\n"); });
        });
        Health h(nullptr, at);
        h.setLooking(true);
        QTRY_VERIFY(h.now().contains(u"facts"_s));
        QCOMPARE(heard.value(0), QByteArray(R"({"do":"now"})"));
        h.setSends(u"reports"_s, false);
        QTRY_COMPARE(heard.size(), 2);
        QCOMPARE(heard[1], QByteArray(R"({"do":"switch","on":false,"what":"reports"})"));
        h.setLooking(false);
        Health none(nullptr, dir.filePath(u"nobody"_s));
        none.setLooking(true);
        QTRY_VERIFY(!none.answering());
    }
};
QTEST_GUILESS_MAIN(TestHealth)
#include "test_health.moc"
