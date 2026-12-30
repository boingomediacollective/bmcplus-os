#include "hub.h"
#include "session.h"
#include <QImage>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTest>
#include <QUrlQuery>

using namespace Qt::StringLiterals;

// A pretend BMC+ and bmcplus.tv in one, with the same rules for uploads as the real site.
class PretendSite : public QTcpServer {
public:
    struct Ask { QByteArray verb, path, head, body; };
    static constexpr qint64 kPiece = 10 * 1024 * 1024;
    QList<Ask> asked;
    QMap<QByteArray, QByteArray> says;      // "GET /path" -> "200 body"
    QByteArray video;                       // what has been put together so far
    int cutPieces = 0, loseJoin = 0, brokenPieces = 0;
    bool joined = false;

    PretendSite()
    {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *s = nextPendingConnection();
            auto all = std::make_shared<QByteArray>();
            connect(s, &QTcpSocket::readyRead, this, [this, s, all] {
                *all += s->readAll();
                const qsizetype end = all->first(qMin<qsizetype>(all->size(), 8192)).indexOf("\r\n\r\n");
                if (end < 0)
                    return;
                all->reserve(PretendSite::kPiece + 8192);
                const QByteArray head = all->left(end);
                const qsizetype l = head.toLower().indexOf("content-length: ");
                const qint64 size = l < 0 ? 0 : head.mid(l + 16).split('\r')[0].toLongLong();
                if (all->size() < end + 4 + size)
                    return;
                const auto line = head.split('\r')[0].split(' ');
                const Ask a{line[0], line[1], head, all->mid(end + 4, size)};
                all->clear();
                answer(s, a);
            });
        });
    }
    void reply(QTcpSocket *s, const QByteArray &status, const QByteArray &body)
    {
        s->write("HTTP/1.1 " + status + " x\r\nContent-Type: application/json\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
    }
    void answer(QTcpSocket *s, const Ask &a)
    {
        if (a.path.startsWith("/auth/v1/token"))
            return reply(s, "200", R"({"access_token":"tok","refresh_token":"r","expires_in":3600,"user":{"id":"11111111-2222-3333-4444-555555555555"}})");
        if (a.path.startsWith("/rest/v1/profiles"))
            return reply(s, "200", R"([{"role":"admin","display_name":"Tester"}])");
        asked << a;
        if (says.contains(a.verb + ' ' + a.path)) {
            const QByteArray r = says[a.verb + ' ' + a.path];
            return reply(s, r.left(3), r.mid(4));
        }
        if (a.path.startsWith("/video/library")) {
            const QUrlQuery q(QUrl::fromEncoded(a.path));
            if (a.verb == "PUT") {
                const qint64 offset = q.queryItemValue(u"offset"_s).toLongLong(), size = q.queryItemValue(u"size"_s).toLongLong();
                if (cutPieces > 0) { --cutPieces; s->abort(); return; }
                if (brokenPieces > 0) { --brokenPieces; return reply(s, "503", "<html>busy</html>"); }
                if (offset % kPiece || a.body.size() != qMin(kPiece, size - offset) || offset != video.size() || (offset && q.queryItemValue(u"upload"_s) != u"up+1"_s && !a.path.contains("upload=up%2B1")))
                    return reply(s, "400", "Bad upload.");
                video += a.body;
                return reply(s, "200", QJsonDocument(QJsonObject{{u"offset"_s, video.size()}, {u"upload"_s, u"up+1"_s}, {u"key"_s, u"Shows/A & B + 1.mp4"_s},
                                                                 {u"part"_s, QJsonObject{{u"partNumber"_s, offset / kPiece + 1}, {u"etag"_s, u"e"_s}}}}).toJson());
            }
            if (a.verb == "POST") {
                joined = true;
                if (loseJoin > 0) { --loseJoin; s->abort(); return; }
                return reply(s, "200", R"({"name":"Shows/A & B + 1.mp4"})");
            }
            if (a.verb == "GET")
                return reply(s, "200", joined ? "{\"files\":[{\"name\":\"Shows/A & B + 1.mp4\",\"size\":" + QByteArray::number(video.size()) + "}]}" : QByteArray("{\"files\":[]}"));
            return reply(s, "204", {});
        }
        reply(s, "200", "[]");
    }
    QUrl url() const { return QUrl(u"http://127.0.0.1:%1"_s.arg(serverPort())); }
};

class TestHub : public QObject {
    Q_OBJECT
    QTemporaryDir room;
    QString file(const QString &name, qint64 size)
    {
        QFile f(room.filePath(name));
        if (!f.open(QIODevice::WriteOnly))
            qFatal("no room");
        QByteArray b(size, 'x');
        for (qint64 i = 0; i < size; i += 4096)
            b[i] = char('a' + (i / 4096) % 26);
        f.write(b);
        return f.fileName();
    }
    static void enter(Session &s)
    {
        QSignalSpy in(&s, &Session::entered);
        s.signIn(u"founder@example.com"_s, u"secret"_s);
        QVERIFY(in.wait());
        QCOMPARE(in[0][0].toString(), QString());
    }
    // What the callback was given.
    static QJSValue listen(QJSEngine &js) { js.evaluate(u"var got = null; function done(...a) { got = a }"_s); return js.evaluate(u"done"_s); }
    static QString said(QJSEngine &js, int n = 0) { return js.evaluate(u"got === null || got[%1] === undefined ? '' : String(got[%1])"_s.arg(n)).toString(); }
    static bool heard(QJSEngine &js) { return js.evaluate(u"got !== null"_s).toBool(); }
private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
    }
    void asksAsTheFounder()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        QJSEngine js;
        const QJSValue done = listen(js);
        hub.ask(u"GET"_s, u"rest/v1/series"_s, {}, done);
        QCOMPARE(said(js), u"Sign in to BMC+ first."_s);
        QVERIFY(site.asked.isEmpty());

        enter(s);
        site.says["GET /rest/v1/series"] = R"(200 [{"name":"Café"}])";
        listen(js);
        hub.ask(u"GET"_s, u"rest/v1/series"_s, {}, done);
        QTRY_VERIFY(heard(js));
        QCOMPARE(said(js), QString());
        QCOMPARE(said(js, 1), u"[{\"name\":\"Café\"}]"_s);
        QVERIFY(site.asked.last().head.contains("Bearer tok"));
        QVERIFY(!site.asked.last().head.contains("bmc-token"));
        // The site gets no app key, and reads the sign-in from its cookie.
        listen(js);
        hub.ask(u"GET"_s, u"site:video/library"_s, {}, done);
        QTRY_VERIFY(heard(js));
        QVERIFY(site.asked.last().head.contains("bmc-token=tok"));
        QVERIFY(!site.asked.last().head.toLower().contains("apikey"));
    }
    void neverFollowsARedirect()
    {
        PretendSite site, elsewhere;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        site.says["GET /rest/v1/away"] = "302 ";
        QJSEngine js;
        hub.ask(u"GET"_s, u"rest/v1/away"_s, {}, listen(js));
        QTRY_VERIFY(heard(js));
        QVERIFY(!said(js).isEmpty());
        QVERIFY(elsewhere.asked.isEmpty());
    }
    void answersForSomeoneWhoLeftAreDropped()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        QJSEngine js;
        hub.ask(u"GET"_s, u"rest/v1/scripts"_s, {}, listen(js));
        s.signOut();
        QTest::qWait(150);
        QVERIFY(!heard(js));
    }
    void words()
    {
        QCOMPARE(Hub::explain(409, R"({"code":"23505","message":"duplicate key"})"), u"That name or number is already taken."_s);
        QCOMPARE(Hub::explain(403, "Not allowed."), u"Your BMC+ account isn’t allowed to do that."_s);
        QCOMPARE(Hub::explain(400, "Bad upload."), u"Bad upload."_s);
        QVERIFY(!Hub::explain(502, "<html>oops</html>").contains(u'<'));
        QCOMPARE(Hub::plainName(u"../../.bashrc"_s, u"x"_s), u"bashrc"_s);
        QCOMPARE(Hub::plainName(u" .. "_s, u"Script"_s), u"Script"_s);
        QCOMPARE(Hub::plainName(u"evil\u202Efdp.exe"_s, u"x"_s), u"evilfdp.exe"_s);
    }
    void uploadsInPieces_data()
    {
        QTest::addColumn<qint64>("size");
        QTest::addColumn<int>("cut");
        QTest::addColumn<int>("broken");
        QTest::addColumn<int>("lost");
        QTest::newRow("small") << qint64(5000) << 0 << 0 << 0;
        QTest::newRow("exactly two pieces") << 2 * PretendSite::kPiece << 0 << 0 << 0;
        QTest::newRow("three pieces") << 2 * PretendSite::kPiece + 77 << 0 << 0 << 0;
        QTest::newRow("dropped connection") << PretendSite::kPiece + 9 << 3 << 0 << 0;
        QTest::newRow("busy server") << PretendSite::kPiece + 9 << 0 << 2 << 0;
        QTest::newRow("last answer lost") << qint64(5000) << 0 << 0 << 1;
    }
    void uploadsInPieces()
    {
        QFETCH(qint64, size); QFETCH(int, cut); QFETCH(int, broken); QFETCH(int, lost);
        PretendSite site;
        site.cutPieces = cut; site.brokenPieces = broken; site.loseJoin = lost;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        hub.retryMs = 5;
        enter(s);
        const QString f = file(u"A & B + 1.mp4"_s, size);
        QSignalSpy up(&hub, &Hub::uploaded);
        const QString id = hub.upload(f, u"Shows"_s);
        QTRY_COMPARE_WITH_TIMEOUT(up.count(), 1, 60000);
        QCOMPARE(up[0][0].toString(), id);
        QCOMPARE(up[0][1].toString(), u"Shows/A & B + 1.mp4"_s);
        QFile same(f);
        QVERIFY(same.open(QIODevice::ReadOnly));
        QVERIFY(site.video == same.readAll());
        QVERIFY(!hub.uploading());
        for (const auto &a : site.asked)
            if (a.verb == "PUT")
                QVERIFY2(a.path.contains("name=A%20%26%20B%20%2B%201.mp4"), a.path.constData());
    }
    void refusesTheWrongFiles()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        hub.upload(file(u"notes.txt"_s, 10), {});
        hub.upload(file(u"empty.mp4"_s, 0), {});
        hub.upload(room.filePath(u"gone.mp4"_s), {});
        for (const QVariant &u : hub.uploads())
            QCOMPARE(u.toMap()[u"state"_s].toString(), u"failed"_s);
        QVERIFY(!hub.uploading());
        hub.clearUploads();
        QVERIFY(hub.uploads().isEmpty());
        QVERIFY(site.asked.isEmpty());
    }
    void aRefusedUploadStopsAndTheNextOneGoesOn()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        site.video = "already here";   // the pretend site now refuses the first piece
        QSignalSpy bad(&hub, &Hub::uploadFailed), good(&hub, &Hub::uploaded);
        const QString id = hub.upload(file(u"one.mp4"_s, 100), {});
        hub.upload(file(u"two.mp4"_s, 100), {});
        QTRY_COMPARE(bad.count(), 1);
        site.video.clear();
        QTRY_VERIFY(good.count() + bad.count() == 2);
        site.video.clear();
        hub.retryUpload(id);
        QTRY_VERIFY(good.count() >= 1);
    }
    void cancelTellsTheSite()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        const QString id = hub.upload(file(u"long.mp4"_s, 5 * PretendSite::kPiece), {});
        // Waiting in a test naps 10 ms between bits, so a piece takes seconds here; in the app it takes a tenth of one. More than one piece, so the site has named the upload.
        QTRY_VERIFY_WITH_TIMEOUT(hub.uploads().at(0).toMap()[u"done"_s].toLongLong() > PretendSite::kPiece, 60000);
        hub.cancelUpload(id);
        QVERIFY(hub.uploads().isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(std::ranges::any_of(site.asked, [](const auto &a) { return a.verb == "DELETE" && a.path.contains("upload=up%2B1") && a.path.contains("key=Shows%2FA%20%26%20B%20%2B%201.mp4"); }), 20000);
    }
    void picturesAreShrunk()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        QImage big(4000, 2000, QImage::Format_ARGB32);
        big.fill(Qt::transparent);
        QVERIFY(big.save(room.filePath(u"big.png"_s)));
        QJSEngine js;
        hub.storePicture(u"art"_s, {}, room.filePath(u"big.png"_s), 1920, 1920, false, listen(js));
        QTRY_VERIFY(heard(js));
        QCOMPARE(said(js), QString());
        QVERIFY(said(js, 1).endsWith(u".jpg"_s));
        QCOMPARE(QImage::fromData(site.asked.last().body).size(), QSize(1920, 960));
        hub.storePicture(u"art"_s, {}, room.filePath(u"big.png"_s), 800, 1200, true, listen(js));
        QTRY_VERIFY(heard(js));
        QCOMPARE(QImage::fromData(site.asked.last().body).size(), QSize(800, 1200));
        hub.storePicture(u"art"_s, {}, file(u"fake.png"_s, 50), 800, 1200, true, listen(js));
        QTRY_VERIFY(heard(js));
        QVERIFY(said(js).startsWith(u"That picture"_s));
    }
    void scriptsComeAndGo()
    {
        PretendSite site;
        Session s(site.url(), {});
        Hub hub(&s, site.url());
        enter(s);
        QJSEngine js;
        hub.storePdf(file(u"not.pdf"_s, 50), listen(js));
        QCOMPARE(said(js), u"Scripts have to be PDF files."_s);
        QFile f(room.filePath(u"real.pdf"_s));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("%PDF-1.7 hello");
        f.close();
        hub.storePdf(f.fileName(), listen(js));
        QTRY_VERIFY(heard(js));
        QVERIFY(said(js, 1).startsWith(u"11111111-2222-3333-4444-555555555555/"_s));

        site.says["GET /storage/v1/object/authenticated/scripts/a/b.pdf"] = "200 %PDF-1.7 hello";
        hub.download(u"scripts"_s, u"a/b.pdf"_s, u"../../.config/autostart/x.desktop"_s, listen(js));
        QTRY_VERIFY(heard(js));
        QCOMPARE(said(js), QString());
        const QString to = said(js, 1), downloads = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        QCOMPARE(QFileInfo(to).path(), downloads);
        QVERIFY(to.endsWith(u".pdf"_s));
        QFile::remove(to);
    }
    void obsKnowsWhereToSend()
    {
        Session s(QUrl(u"http://127.0.0.1:1"_s), {});
        Hub hub(&s);
        QVERIFY(!hub.setUpObs(u"  "_s).isEmpty());
        QCOMPARE(hub.setUpObs(u" k&y=1 "_s), QString());
        QFile f(QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + u"/obs-studio/basic/profiles/BMC/service.json"_s);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.permissions() & (QFile::ReadGroup | QFile::ReadOther), QFile::Permissions());
        QCOMPARE(QJsonDocument::fromJson(f.readAll())[u"settings"_s][u"key"_s].toString(), u"studio?user=bmc&pass=k%26y%3D1"_s);
    }
    void thinking()
    {
        QFile f(QStringLiteral(SHELL_QML "/hub.js"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QJSEngine js;
        QFile t(QStringLiteral(SHELL_QML "/../../tests/hub_words.js"));
        QVERIFY(t.open(QIODevice::ReadOnly));
        const QJSValue r = js.evaluate(QString::fromUtf8(f.readAll()).remove(u".pragma library"_s) + u"\n;"_s + QString::fromUtf8(t.readAll()));
        QVERIFY2(!r.isError(), qPrintable(r.toString() + u" line "_s + r.property(u"lineNumber"_s).toString()));
        QCOMPARE(r.toString(), QString());
    }
};
QTEST_GUILESS_MAIN(TestHub)
#include "test_hub.moc"
