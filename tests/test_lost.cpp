#include "lost.h"
#include "session.h"
#include <QJSEngine>
#include <QJsonDocument>
#include <QLocalServer>
#include <QLocalSocket>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// A pretend BMC+ that writes down every question, and who asked it.
class Pretend : public QTcpServer {
public:
    QStringList asked;                       // "question by key: body"
    QMap<QString, QByteArray> says;          // question -> "status body"
    int signIns = 0;
    Pretend()
    {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *s = nextPendingConnection();
            connect(s, &QTcpSocket::readyRead, this, [this, s] {
                const QByteArray all = s->property("all").toByteArray() + s->readAll();
                s->setProperty("all", all);
                const qsizetype end = all.indexOf("\r\n\r\n");
                const QByteArray head = all.left(end).toLower();
                const qsizetype l = head.indexOf("content-length: ");
                const int size = l < 0 ? 0 : head.mid(l + 16).split('\r')[0].toInt();
                if (end < 0 || all.size() < end + 4 + size)
                    return;
                s->setProperty("all", {});
                const QString path = QString::fromUtf8(all.split(' ')[1]);
                const QByteArray body = all.mid(end + 4), key = head.mid(head.indexOf("bearer ") + 7).split('\r')[0];
                QByteArray out = "200 {}";
                if (path.contains(u"grant_type=password"_s)) {
                    ++signIns;
                    out = body.contains("\"right\"") ? QByteArray("200 {\"access_token\":\"fresh\",\"refresh_token\":\"r\",\"expires_in\":3600,\"user\":{\"id\":\"u1\"}}") : QByteArray("400 {}");
                } else if (path.contains(u"/profiles"_s)) {
                    out = "200 [{\"role\":\"admin\",\"display_name\":\"Sam\"}]";
                } else {
                    const QString what = path.split(u'/').last();
                    asked << what + u" by "_s + QString::fromUtf8(key) + u": "_s + QString::fromUtf8(body);
                    out = says.value(what, "200 null");
                }
                s->write("HTTP/1.1 " + out.left(3) + " X\r\nContent-Type: application/json\r\nContent-Length: " + QByteArray::number(out.size() - 4) + "\r\n\r\n" + out.mid(4));
            });
        });
    }
    QUrl url() const { return QUrl(u"http://127.0.0.1:%1"_s.arg(serverPort())); }
};

// A pretend root service.
class Service : public QLocalServer {
public:
    QStringList heard;
    explicit Service(const QString &folder)
    {
        listen(folder + u"/lost.sock"_s);
        connect(this, &QLocalServer::newConnection, this, [this] {
            QLocalSocket *s = nextPendingConnection();
            connect(s, &QLocalSocket::readyRead, this, [this, s] {
                heard << QJsonDocument::fromJson(s->readLine())[u"do"].toString();
                s->write(heard.last() == u"who" ? "{\"id\":\"me\",\"print\":\"abc\",\"known\":false,\"kind\":\"laptop\"}\n" : "{}\n");
                s->flush();
                s->disconnectFromServer();
            });
        });
    }
};

class TestLost : public QObject {
    Q_OBJECT
    static void put(const QString &folder, const QByteArray &text)
    {
        QFile f(folder + u"/new"_s);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text);
        f.close();
        QVERIFY(::rename(qPrintable(folder + u"/new"_s), qPrintable(folder + u"/lost.json"_s)) == 0);
    }
private Q_SLOTS:
    void followsTheService()
    {
        QTemporaryDir d;
        Lost l(nullptr, d.path());
        QVERIFY(!l.locked());
        put(d.path(), R"({"locked":true,"erasing":false,"message":"Call us"})");
        QTRY_VERIFY(l.locked());
        QCOMPARE(l.message(), u"Call us"_s);
        // A missing or broken file never opens a locked laptop.
        put(d.path(), "oops");
        QFile::remove(d.path() + u"/lost.json"_s);
        QTest::qWait(100);
        QVERIFY(l.locked());
        put(d.path(), R"({"locked":false,"erasing":false,"message":""})");
        QTRY_VERIFY(!l.locked());
    }
    void joinsOnceAsTheSignedInFounder()
    {
        QTemporaryDir d;
        Pretend site;
        Service service(d.path());
        Session s(site.url(), {});
        Lost l(&s, d.path());
        l.join(u"Sam"_s, u"Gateway"_s);
        QTest::qWait(50);
        QVERIFY(site.asked.isEmpty());           // nobody is signed in
        s.signIn(u"sam@example.com"_s, u"right"_s);
        QTRY_VERIFY(s.signedIn());
        l.join(u"Sam"_s, u"Gateway"_s);
        QTRY_COMPARE(l.id(), u"me"_s);
        QTRY_VERIFY(service.heard.contains(u"look"_s));
        l.join(u"Sam"_s, u"Gateway"_s);
        QTest::qWait(50);
        QCOMPARE(site.asked.size(), 1);
        QVERIFY(site.asked[0].startsWith(u"os_laptop_join by fresh"_s));
        QVERIFY(site.asked[0].contains(u"Sam’s laptop"_s) && site.asked[0].contains(u"\"new_print\":\"abc\""_s));
    }
    void anEraseNeedsThePasswordEachTime()
    {
        QTemporaryDir d;
        Pretend site;
        Session s(site.url(), {});
        s.signIn(u"sam@example.com"_s, u"right"_s);
        QTRY_VERIFY(s.signedIn());
        Lost l(&s, d.path());
        QJSEngine js;
        js.globalObject().setProperty(u"out"_s, js.newArray());
        const QJSValue done = js.evaluate(u"(function(bad, answer) { out.push(bad + '|' + answer) })"_s);
        l.sure(u"sam@example.com"_s, u"wrong"_s, u"os_laptop_erase_ask"_s, u"{\"laptop\":\"x\"}"_s, done);
        QTRY_VERIFY(!l.busy());
        QVERIFY(site.asked.isEmpty());
        QVERIFY(js.evaluate(u"out[0]"_s).toString().startsWith(u"That email and password"_s));
        site.says[u"os_laptop_erase_ask"_s] = "200 \"ticket\"";
        l.sure(u"sam@example.com"_s, u"right"_s, u"os_laptop_erase_ask"_s, u"{\"laptop\":\"x\"}"_s, done);
        QTRY_VERIFY(!l.busy());
        QCOMPARE(js.evaluate(u"out[1]"_s).toString(), u"|\"ticket\""_s);
        QCOMPARE(site.signIns, 3);
        QVERIFY(s.signedIn());                   // the everyday sign-in is left alone
    }
    void unlocksFromTheLockedLaptop()
    {
        QTemporaryDir d;
        Pretend site;
        qputenv("BMC_API", site.url().toString().toUtf8());
        Service service(d.path());
        Lost l(nullptr, d.path());
        QSignalSpy out(&l, &Lost::released);
        l.release(u"sam@example.com"_s, u"wrong"_s);
        QTRY_COMPARE(out.size(), 1);
        QVERIFY(!out[0][0].toString().isEmpty() && !service.heard.contains(u"look"_s));
        l.release(u"sam@example.com"_s, u"right"_s);
        QTRY_COMPARE(out.size(), 2);
        QCOMPARE(out[1][0].toString(), QString());
        QVERIFY(site.asked.contains(u"os_laptop_release by fresh: {\"laptop\":\"me\"}"_s));
        QTRY_VERIFY(service.heard.contains(u"look"_s));
        // Taken off the list while it was locked and offline: joining again is what opens it.
        site.asked.clear();
        site.says[u"os_laptop_release"_s] = R"(400 {"code":"P0001","message":"That laptop is no longer on the list."})";
        l.release(u"sam@example.com"_s, u"right"_s);
        QTRY_COMPARE(out.size(), 3);
        QCOMPARE(out[2][0].toString(), QString());
        QVERIFY(site.asked.filter(u"os_laptop_join by fresh"_s).size() == 1);
        qunsetenv("BMC_API");
    }
    void saysTheRightThingAboutALaptop()
    {
        QFile f(QStringLiteral(SHELL_QML "/laptops.js"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QJSEngine js;
        js.evaluate(QString::fromUtf8(f.readAll()).remove(u".pragma library"_s));
        const auto say = [&](const char *row) { return js.evaluate(u"(l => { const s = status(l, 1000000, t => 'then'); return s.text + '|' + choices(l, false).join() })(%1)"_s.arg(QLatin1StringView(row))).toString(); };
        QCOMPARE(say("{state:'fine',did:'',last_seen:950000}"), u"Online|lock,erase,name"_s);
        QCOMPARE(say("{state:'fine',did:'',last_seen:0}"), u"Not online yet|lock,erase,name"_s);
        QCOMPARE(say("{state:'lock',did:'',last_seen:950000}"), u"Waiting to lock|unlock,lock,erase"_s);
        QCOMPARE(say("{state:'lock',did:'locked',last_seen:950000}"), u"Locked|unlock,lock,erase"_s);
        QCOMPARE(say("{state:'erase',did:'',last_seen:950000}"), u"Waiting to erase|unlock"_s);
        QCOMPARE(say("{state:'erase',did:'erasing',last_seen:950000}"), u"Erasing|"_s);
        QCOMPARE(say("{state:'erase',did:'failed',last_seen:950000}"), u"Not erased yet|unlock"_s);
        QCOMPARE(say("{state:'erase',did:'erased',last_seen:950000}"), u"Erased|forget"_s);
        const auto is = [&](const QString &typed) { return js.evaluate(u"isName"_s).call({typed, u"Sam’s laptop"_s}).toBool(); };
        QVERIFY(is(u"sam's laptop "_s) && is(u"Sam’s laptop"_s));      // keyboards type a straight apostrophe
        QVERIFY(!is(u"Sams laptop"_s) && !is(QString()));
    }
};

QTEST_GUILESS_MAIN(TestLost)
#include "test_lost.moc"
