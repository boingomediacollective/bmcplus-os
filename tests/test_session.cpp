#include "session.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// A pretend BMC+ on this computer.
class Pretend : public QTcpServer {
public:
    QString role = u"admin"_s;
    int refreshes = 0, refreshStatus = 200;
    QByteArray good = "r0";
    QList<QByteArray> asked;
    Pretend()
    {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *s = nextPendingConnection();
            connect(s, &QTcpSocket::readyRead, this, [this, s] {
                QByteArray all = s->property("all").toByteArray() + s->readAll();
                s->setProperty("all", all);
                const qsizetype end = all.indexOf("\r\n\r\n");
                if (end < 0)
                    return;
                const QByteArray head = all.left(end).toLower();
                const qsizetype l = head.indexOf("content-length: ");
                const int size = l < 0 ? 0 : head.mid(l + 16, head.indexOf("\r\n", l) - l - 16 < 0 ? -1 : head.indexOf("\r\n", l) - l - 16).toInt();
                if (all.size() < end + 4 + size)
                    return;
                answer(s, all.left(all.indexOf("\r\n")), QJsonDocument::fromJson(all.mid(end + 4)).object(), head);
            });
        });
    }
    void answer(QTcpSocket *s, const QByteArray &line, const QJsonObject &in, const QByteArray &head)
    {
        asked << line;
        int status = 200;
        QByteArray out = "{}";
        if (line.contains("grant_type=password")) {
            if (in[u"password"].toString() == u"right")
                out = R"({"access_token":"a0","refresh_token":"r0","expires_in":3600,"user":{"id":"u1"}})", good = "r0";
            else
                status = 400, out = R"({"error_code":"invalid_credentials"})";
        } else if (line.contains("grant_type=refresh_token")) {
            ++refreshes;
            status = in[u"refresh_token"].toString().toUtf8() == good ? refreshStatus : 400;
            if (status == 200) {
                good = "r" + QByteArray::number(refreshes);
                out = "{\"access_token\":\"a" + QByteArray::number(refreshes) + "\",\"refresh_token\":\"" + good + "\",\"expires_in\":3600}";
            }
        } else if (line.contains("/profiles")) {
            if (!head.contains("authorization: bearer a0"))
                status = 401;
            out = "[{\"role\":\"" + role.toUtf8() + "\",\"display_name\":\"Sam\"}]";
        }
        s->write("HTTP/1.1 " + QByteArray::number(status) + " X\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: " + QByteArray::number(out.size()) + "\r\n\r\n" + out);
        s->disconnectFromHost();
    }
    QUrl url() const { return QUrl(u"http://127.0.0.1:%1"_s.arg(serverPort())); }
};

class TestSession : public QObject {
    Q_OBJECT
    static QString enter(Session &s, const QString &password = u"right"_s)
    {
        QSignalSpy spy(&s, &Session::entered);
        s.signIn(u" Sam@Example.com "_s, password);
        if (spy.isEmpty())
            spy.wait();
        return spy.value(0).value(0).toString();
    }
private Q_SLOTS:
    void signsInAndRemembers()
    {
        Pretend p;
        QTemporaryDir d;
        const QString keep = d.filePath(u"deep/session"_s);
        {
            Session s(p.url(), keep);
            QVERIFY(!s.signedIn());
            QVERIFY(enter(s, u"wrong"_s).contains(u"don’t match"));
            QVERIFY(!s.signedIn() && !QFile::exists(keep));
            QCOMPARE(enter(s), QString());
            QVERIFY(s.signedIn() && !s.busy());
            QCOMPARE(s.email(), u"sam@example.com"_s);
            QCOMPARE(s.name(), u"Sam"_s);
        }
        QFile f(keep);
        QCOMPARE(f.permissions() & (QFile::ReadGroup | QFile::ReadOther | QFile::WriteGroup | QFile::WriteOther), QFile::Permissions());
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray kept = f.readAll();
        QVERIFY(!kept.contains("right") && !kept.contains("a0"));

        Session again(p.url(), keep);
        QVERIFY(again.signedIn());
        QCOMPARE(again.userId(), u"u1"_s);
        QString token;
        again.withToken(this, [&](const QString &t, const QString &) { token = t; });
        QTRY_COMPARE(token, u"a1"_s);
        again.signOut();
        QVERIFY(!again.signedIn() && !QFile::exists(keep));
    }
    void onlyFounders()
    {
        Pretend p;
        p.role = u"viewer"_s;
        Session s(p.url(), {});
        QVERIFY(enter(s).contains(u"isn’t a founder"));
        QVERIFY(!s.signedIn());
    }
    void swapsOnceForEveryone()
    {
        Pretend p;
        Session s(p.url(), {});
        QCOMPARE(enter(s), QString());
        QDateTime now = QDateTime::currentDateTimeUtc();
        s.clock = [&] { return now; };
        QString direct;
        s.withToken(this, [&](const QString &t, const QString &) { direct = t; });
        QCOMPARE(direct, u"a0"_s);
        now = now.addSecs(3590);
        QStringList got;
        auto *gone = new QObject;
        s.withToken(gone, [&](const QString &, const QString &) { got << u"gone"_s; });
        for (int i = 0; i < 3; ++i)
            s.withToken(this, [&](const QString &t, const QString &) { got << t; });
        delete gone;
        QTRY_COMPARE(got.size(), 3);
        QCOMPARE(got, QStringList(3, u"a1"_s));
        QCOMPARE(p.refreshes, 1);
    }
    void staysSignedInWithoutInternet()
    {
        Pretend p;
        Session s(p.url(), {});
        QCOMPARE(enter(s), QString());
        s.clock = [] { return QDateTime::currentDateTimeUtc().addDays(1); };
        p.refreshStatus = 503;
        QString why;
        s.withToken(this, [&](const QString &, const QString &w) { why = w; });
        QTRY_VERIFY(why.contains(u"Can’t reach"));
        QVERIFY(s.signedIn());
        p.refreshStatus = 200; p.good = "someone else used it";
        why.clear();
        s.withToken(this, [&](const QString &, const QString &w) { why = w; });
        QTRY_VERIFY(why.contains(u"again"));
        QVERIFY(!s.signedIn());
    }
    void onlyThisComputerStandsIn()
    {
        qputenv("BMC_API", "http://example.com");
        QCOMPARE(Session::live().scheme(), u"https"_s);
        qputenv("BMC_API", "http://127.0.0.1:9/");
        QCOMPARE(Session::live().port(), 9);
        qunsetenv("BMC_API");
    }
};
QTEST_GUILESS_MAIN(TestSession)
#include "test_session.moc"
