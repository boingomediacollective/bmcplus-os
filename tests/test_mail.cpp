// Mail: what gets through from a message, what is written, and whole trips against a real mail server
// when tests/mail.sh starts one (BMC_TEST_MAIL).
#include "drawer.h"
#include "mailbox.h"
#include "mailtext.h"
#include <QJsonDocument>
#include <QLocalServer>
#include <QLocalSocket>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestMail : public QObject {
    Q_OBJECT
    QTemporaryDir home;
    QLocalServer keeper;
    static KMime::Message::Ptr parsed(const QByteArray &raw)
    {
        KMime::Message::Ptr m(new KMime::Message);
        m->setContent(raw);
        m->parse();
        return m;
    }
    static QVariantMap at(MailBox &b, const QString &subject)
    {
        for (const QVariant &x : b.property("list").toList())
            if (x.toMap()[u"subject"_s] == subject)
                return x.toMap();
        return {};
    }
    static QString path(MailBox &b, const QString &role)
    {
        for (const QVariant &x : b.property("folders").toList())
            if (x.toMap()[u"role"_s] == role)
                return x.toMap()[u"path"_s].toString();
        return {};
    }
    QVariantMap box(const QString &password) const
    {
        const QVariantMap in{{u"host"_s, u"127.0.0.1"_s}, {u"port"_s, 1143}, {u"tls"_s, u"start"_s}}, out{{u"host"_s, u"127.0.0.1"_s}, {u"port"_s, 1587}, {u"tls"_s, u"start"_s}};
        return {{u"address"_s, u"ada@studio.test"_s}, {u"name"_s, u"Ada Bell"_s}, {u"password"_s, password}, {u"imap"_s, in}, {u"smtp"_s, out}};
    }

private Q_SLOTS:
    void initTestCase()
    {
        // The keeper of secrets, played by a drawer in a folder.
        qputenv("XDG_DOWNLOAD_DIR", home.filePath(u"dl"_s).toUtf8());
        QVERIFY(keeper.listen(home.filePath(u"lock.sock"_s)));
        qputenv("BMC_LOCK_SOCKET", keeper.fullServerName().toUtf8());
        connect(&keeper, &QLocalServer::newConnection, this, [this] {
            auto *s = keeper.nextPendingConnection();
            connect(s, &QLocalSocket::readyRead, this, [this, s] {
                const auto q = QJsonDocument::fromJson(s->readLine()).object();
                const Drawer d(home.path());
                const QString n = q[u"name"].toString();
                s->write(QJsonDocument(q[u"do"] == u"keep"_s ? QJsonObject{{u"kept"_s, d.put(n, q[u"value"].toString())}} : QJsonObject{{u"value"_s, d.get(n)}}).toJson(QJsonDocument::Compact) + '\n');
                s->flush();
            });
        });
    }

    void drawerKeepsSecretsPrivate()
    {
        QTemporaryDir t;
        const Drawer d(t.path());
        QVERIFY(d.put(u"mail-1"_s, u"päss"_s));
        QCOMPARE(d.get(u"mail-1"_s), u"päss"_s);
        QCOMPARE(QFile::permissions(t.filePath(u"drawer.json"_s)) & (QFile::ReadGroup | QFile::ReadOther), QFile::Permissions());
        QVERIFY(!d.put(u"../x"_s, u"a"_s));
        QVERIFY(!d.put(u"x\n"_s, u"a"_s));
        QVERIFY(!d.put(u"big"_s, QString(3000, u'a')));
        QVERIFY(d.put(u"mail-1"_s, {}));
        QVERIFY(d.get(u"mail-1"_s).isEmpty());
    }

    void nothingLoadsOrRuns_data()
    {
        QTest::addColumn<QString>("html");
        QTest::newRow("script") << u"a<script>alert(1)</script>b"_s;
        QTest::newRow("script, odd end") << u"a<ScRiPt x='>'>if(a<b)</div>x</sCript >b"_s;
        QTest::newRow("style") << u"<style>@import url(http://e.test/x)</style>ab"_s;
        QTest::newRow("picture") << u"a<img src=\"http://e.test/p.png\" onerror=\"x()\">b"_s;
        QTest::newRow("picture, no quotes") << u"a<IMG SRC=http://e.test/p.png>b"_s;
        QTest::newRow("picture, inline") << u"a<img src=\"file:///etc/passwd\">b"_s;
        QTest::newRow("background") << u"<table background=\"http://e.test/b.png\"><tr><td style=\"background:url(http://e.test/c)\">ab</td></tr></table>"_s;
        QTest::newRow("frame") << u"a<iframe src=\"http://e.test/\"></iframe>b"_s;
        QTest::newRow("svg") << u"a<svg><image href=\"http://e.test/s\"/><script>1</script></svg>b"_s;
        QTest::newRow("comment") << u"a<!-- <img src=\"http://e.test/x\"> -->b"_s;
        QTest::newRow("broken comment") << u"ab<!-- <img src=\"http://e.test/x\">"_s;
        QTest::newRow("broken tag") << u"ab<img src=\"http://e.test/x"_s;
        QTest::newRow("escaped tag") << u"ab&lt;img src=http://e.test/ &gt;"_s;
        QTest::newRow("link tag") << u"<link rel=stylesheet href=\"http://e.test/x.css\">ab"_s;
        QTest::newRow("meta") << u"<head><meta http-equiv=refresh content=\"0;url=http://e.test\"></head><body>ab</body>"_s;
        QTest::newRow("javascript link") << u"<a href=\"java\nscript:x()\">ab</a>"_s;
        QTest::newRow("coded javascript link") << u"<a href=\"&#106;avascript:x()\">ab</a>"_s;
        QTest::newRow("file link") << u"<a href=\"file:///etc/passwd\">ab</a>"_s;
        QTest::newRow("split tag") << u"ab<<img src=\"http://e.test/\">img src=\"http://e.test/\">"_s;
    }
    void nothingLoadsOrRuns()
    {
        QFETCH(QString, html);
        const QString out = MailText::fromHtml(html).html;
        const auto tags = QRegularExpression(u"<[^>]*>"_s).globalMatch(out);
        static const QRegularExpression fine(u"\\A</?(b|strong|i|em|u|s|strike|del|code|sub|sup|h[1-6]|ul|ol|li|blockquote|pre|a)>\\z|\\A<br/>\\z|\\A<a href=\"(https?|mailto):[^\"<>]*\">\\z"_s);
        for (auto it = tags; it.hasNext();) {
            const QString t = it.next().captured();
            QVERIFY2(fine.match(t).hasMatch(), qPrintable(out));
        }
        QVERIFY(MailText::toPlain(out).contains(u'a'));
        QVERIFY(!out.contains(u"script:"_s) && !out.contains(u"file:"_s) && !out.contains(u"alert"_s));
    }
    void wordsKeepTheirShape()
    {
        const auto s = MailText::fromHtml(u"<html><head><title>T</title><style>p{}</style></head><body><div style=\"display:none\">secret <b>pre</b><div>x</div></div><p>Hi &amp; <b>welcome</b></p><p>Two</p><ul><li>one</li><li>two</li></ul>"
                                          "<a href=\"https://bmcplus.tv/a?b=1&amp;c=2\">Watch</a><img src=\"https://e.test/a.png\" alt=\"Poster\"><img src=\"https://e.test/o.gif\" width=1 height=1></body></html>"_s);
        QVERIFY(s.pictures);
        QVERIFY(!s.html.contains(u"secret"_s) && !s.html.contains(u"x"_s + u"<"_s));
        QVERIFY(s.html.contains(u"Hi &amp; <b>welcome</b>"_s));
        QVERIFY(s.html.contains(u"<a href=\"https://bmcplus.tv/a?b=1&amp;c=2\">Watch</a>"_s));
        QVERIFY(s.html.contains(u"Poster"_s));
        QVERIFY(!MailText::fromHtml(u"<img src=\"https://e.test/o.gif\" width=1>a"_s).pictures);
    }
    void plainTextGetsLinks()
    {
        const QString h = MailText::fromPlain(u"See https://bmcplus.tv/x?a=1&b=2, or <b>\n> old\n>> older\nmail me@studio.test."_s);
        QVERIFY2(h.contains(u"<a href=\"https://bmcplus.tv/x?a=1&amp;b=2\">"_s), qPrintable(h));
        QVERIFY(h.contains(u"&lt;b&gt;"_s));
        QVERIFY(h.contains(u"<blockquote>old<blockquote>older"_s));
        QVERIFY(h.contains(u"mailto:me@studio.test"_s));
    }
    void hugeMessagesStayQuick()
    {
        QElapsedTimer t;
        t.start();
        MailText::fromHtml(u"<div><b>"_s.repeated(200000));
        MailText::fromHtml(u"<"_s.repeated(1000000));
        MailText::fromHtml(u"<div hidden><!--"_s.repeated(50000));
        QVERIFY2(t.elapsed() < 5000, qPrintable(QString::number(t.elapsed())));
    }

    void readsAMessage()
    {
        const auto m = MailBox::read(parsed("From: =?utf-8?q?Zo=C3=AB?= <zoe@studio.test>\nTo: ada@studio.test, Bo <bo@studio.test>\nSubject: =?utf-8?b?Q2Fmw6k=?=\nDate: Tue, 29 Dec 2026 10:00:00 +0000\nMessage-ID: <1@studio.test>\n"
                                            "MIME-Version: 1.0\nContent-Type: multipart/mixed; boundary=\"b\"\n\n--b\nContent-Type: multipart/alternative; boundary=\"c\"\n\n--c\nContent-Type: text/plain\n\nplain\n--c\nContent-Type: text/html\n\n<p>rich</p>\n--c--\n"
                                            "--b\nContent-Type: application/pdf; name=\"../../script.pdf\"\nContent-Disposition: attachment; filename=\"../../script.pdf\"\nContent-Transfer-Encoding: base64\n\nSGVsbG8=\n--b--\n"));
        QCOMPARE(m[u"from"_s].toString(), u"Zoë"_s);
        QCOMPARE(m[u"subject"_s].toString(), u"Café"_s);
        QCOMPARE(m[u"html"_s].toString(), u"rich"_s);
        const auto files = m[u"files"_s].toList();
        QCOMPARE(files.size(), 1);
        QCOMPARE(files[0].toMap()[u"bytes"_s].toDouble(), 5.);
        QCOMPARE(m[u"messageId"_s].toString(), u"1@studio.test"_s);
    }
    void writesAMessage()
    {
        QFile f(home.filePath(u"Notes é.txt"_s));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("hello");
        f.close();
        const auto m = MailBox::build({{u"to"_s, u"Bo <bo@studio.test>; cy@studio.test"_s}, {u"bcc"_s, u"hidden@studio.test"_s}, {u"subject"_s, u"Hé\r\nBcc: evil@e.test"_s}, {u"text"_s, u"One\n.\nTwo é"_s},
                                      {u"files"_s, QVariantList{f.fileName()}}, {u"answers"_s, u"1@studio.test"_s}}, u"ada@studio.test"_s, u"Ada Bell"_s, nullptr);
        const QByteArray raw = m->encodedContent(true);
        QVERIFY(!raw.contains("hidden@") && !raw.contains("\nBcc:"));
        QVERIFY(!raw.toLower().contains("user-agent"));
        const auto back = MailBox::read(parsed(KMime::CRLFtoLF(raw)));
        QCOMPARE(back[u"toAll"_s].toString(), u"Bo <bo@studio.test>, cy@studio.test"_s);
        QCOMPARE(MailText::toPlain(back[u"html"_s].toString()), u"One\n.\nTwo é"_s);
        QCOMPARE(back[u"files"_s].toList()[0].toMap()[u"name"_s].toString(), u"Notes é.txt"_s);
    }
    void addressesAreChecked()
    {
        bool ok = false;
        QCOMPARE(MailBox::addresses(u"\"Bell, Ada\" <ada@studio.test>, bo@studio.test"_s, &ok), QStringList({u"ada@studio.test"_s, u"bo@studio.test"_s}));
        QVERIFY(ok);
        for (const QString &bad : {u"ada"_s, u"ada@"_s, u"ada@studio"_s, u"ada@studio.test, bo"_s}) {
            MailBox::addresses(bad, &ok);
            QVERIFY2(!ok, qPrintable(bad));
        }
    }
    void foldersAreKnown()
    {
        QCOMPARE(MailBox::roleOf(u"[Gmail]/Tous les messages"_s, u'/', {"\\All"}), u"archive"_s);
        QCOMPARE(MailBox::roleOf(u"[Gmail]"_s, u'/', {"\\Noselect"}), u"hide"_s);
        QCOMPARE(MailBox::roleOf(u"INBOX.Sent Items"_s, u'.', {}), u"sent"_s);
        QCOMPARE(MailBox::roleOf(u"Shoots"_s, u'/', {}), QString());
        QCOMPARE(MailBox::guess(u"a@Gmail.com"_s)[u"how"_s].toString(), u"app-password"_s);
        QCOMPARE(MailBox::guess(u"a@proton.me"_s)[u"how"_s].toString(), u"website"_s);
        QVERIFY(MailBox::guess(u"a"_s).isEmpty());
    }
    void onlySafeServers()
    {
        MailBox b(nullptr, home.filePath(u"none"_s));
        QSignalSpy added(&b, &MailBox::added);
        auto a = box(u"x"_s);
        a[u"imap"_s] = QVariantMap{{u"host"_s, u"mail.e.test"_s}, {u"port"_s, 143}, {u"tls"_s, u"none"_s}};     // the password would travel in the open
        b.add(a);
        QCOMPARE(added.size(), 1);
        QVERIFY(!added[0][0].toString().isEmpty());
    }

    void certificatesCount_data()
    {
        QTest::addColumn<QString>("which");
        QTest::newRow("reading") << u"imap"_s;
        QTest::newRow("sending") << u"smtp"_s;
    }
    void certificatesCount()
    {
        if (!qEnvironmentVariableIsSet("BMC_TEST_MAIL"))
            QSKIP("no mail server here; tests/mail.sh starts one");
        QFETCH(QString, which);
        MailBox b(nullptr, home.filePath(u"far"_s));
        QSignalSpy added(&b, &MailBox::added);
        auto a = box(u"right horse"_s);
        auto far = a[which].toMap();
        far[u"host"_s] = u"mail.test"_s;
        a[which] = far;
        b.add(a);
        QVERIFY(added.wait(30000));
        // BMC_TEST_TRUST: the laptop was told to trust that certificate, so now it has to work
        QCOMPARE(added[0][0].toString().isEmpty(), qEnvironmentVariableIsSet("BMC_TEST_TRUST"));
        QCOMPARE(b.accounts().isEmpty(), !qEnvironmentVariableIsSet("BMC_TEST_TRUST"));
    }

    void aWholeTrip()
    {
        if (!qEnvironmentVariableIsSet("BMC_TEST_MAIL"))
            QSKIP("no mail server here; tests/mail.sh starts one");
        const QString dir = home.filePath(u"trip"_s);
        {
            MailBox b(nullptr, dir);
            QSignalSpy added(&b, &MailBox::added), sent(&b, &MailBox::sent), failed(&b, &MailBox::failed), opened(&b, &MailBox::opened);
            b.add(box(u"wrong"_s));
            QVERIFY(added.wait(15000));
            QVERIFY(!added[0][0].toString().isEmpty());
            QVERIFY(b.accounts().isEmpty());
            b.add(box(u"right horse"_s));
            QVERIFY(added.wait(15000));
            QCOMPARE(added[1][0].toString(), QString());
            QFile kept(dir + u"/mail.json"_s);
            QVERIFY(kept.open(QIODevice::ReadOnly));
            QVERIFY(!kept.readAll().contains("horse"));

            QTRY_VERIFY_WITH_TIMEOUT(!at(b, u"Shoot on Friday"_s).isEmpty(), 10000);
            QTRY_VERIFY_WITH_TIMEOUT(!path(b, u"trash"_s).isEmpty(), 5000);
            QCOMPARE(b.property("list").toList().size(), 50);
            QVERIFY(b.more());
            b.loadMore();
            QTRY_COMPARE_WITH_TIMEOUT(b.property("list").toList().size(), 61, 8000);
            QVERIFY(!b.more());

            const double uid = at(b, u"Shoot on Friday"_s)[u"uid"_s].toDouble();
            b.open(uid);
            QVERIFY(opened.wait(8000));
            QVERIFY(opened[0][0].toMap()[u"html"_s].toString().contains(u"bridge"_s));
            b.mark(uid, u"seen"_s, true);
            b.mark(uid, u"star"_s, true);

            QVariantMap mail = b.answer(opened[0][0].toMap(), u"reply"_s);
            QCOMPARE(mail[u"subject"_s].toString(), u"Re: Shoot on Friday"_s);
            mail[u"text"_s] = u"On my way"_s + mail[u"text"_s].toString();
            b.send(mail);
            QVERIFY2(sent.wait(15000), failed.isEmpty() ? "nothing" : qPrintable(failed[0][0].toString()));
            QFile got(qEnvironmentVariable("BMC_TEST_MAIL") + u"/sent.txt"_s);
            QVERIFY(got.open(QIODevice::ReadOnly));
            const QByteArray raw = got.readAll();
            QVERIFY(raw.contains("RCPT TO:<zoe@studio.test>") && raw.contains("On my way") && raw.contains("In-Reply-To:"));

            b.setFolder(path(b, u"sent"_s));
            QTRY_VERIFY_WITH_TIMEOUT(!at(b, u"Re: Shoot on Friday"_s).isEmpty(), 8000);
            b.saveDraft({{u"to"_s, u"bo@studio.test"_s}, {u"subject"_s, u"Unfinished"_s}, {u"text"_s, u"x"_s}});
            b.setFolder(path(b, u"drafts"_s));
            QTRY_VERIFY_WITH_TIMEOUT(!at(b, u"Unfinished"_s).isEmpty(), 8000);

            b.setFolder(u"INBOX"_s);
            QTRY_VERIFY_WITH_TIMEOUT(at(b, u"Shoot on Friday"_s)[u"star"_s].toBool(), 8000);
            b.search(u"bridge"_s);
            QTRY_COMPARE_WITH_TIMEOUT(b.property("list").toList().size(), 1, 8000);
            b.search({});
            QTRY_VERIFY_WITH_TIMEOUT(b.property("list").toList().size() == 50, 8000);
            b.move(uid, u"trash"_s);
            b.setFolder(path(b, u"trash"_s));
            QTRY_VERIFY_WITH_TIMEOUT(!at(b, u"Shoot on Friday"_s).isEmpty(), 8000);
            QCOMPARE(failed.size(), 0);
        }
        MailBox again(nullptr, dir);        // opened another day: it gets in by itself
        QTRY_COMPARE_WITH_TIMEOUT(again.property("state").toString(), u"on"_s, 10000);
        again.remove(again.account());
        QTRY_COMPARE(again.property("state").toString(), u"none"_s);
        QTRY_VERIFY(!QFile::exists(home.filePath(u"drawer.json"_s)) || !Drawer(home.path()).get(u"mail-"_s + QString()).size());
    }
};

QTEST_GUILESS_MAIN(TestMail)
#include "test_mail.moc"
