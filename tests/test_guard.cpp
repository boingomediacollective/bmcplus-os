#include "../shell/src/guard.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

// The desktop's side only. The service has tests of its own in guard/tests.
class TestGuard : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QLocalServer m_server;
    QLocalSocket *m_watch = nullptr;
    QList<QJsonObject> m_asked;
    static QByteArray state(const char *id, bool home) { return QByteArray("{\"state\":{\"defender\":true,\"networks\":[{\"id\":\"") + id + "\",\"name\":\"Studio\",\"home\":" + (home ? "true" : "false") + "}]}}\n"; }
    void serve()
    {
        QVERIFY(m_server.listen(m_dir.filePath(u"guard.sock"_s)));
        connect(&m_server, &QLocalServer::newConnection, this, [this] {
            QLocalSocket *s = m_server.nextPendingConnection();
            connect(s, &QLocalSocket::readyRead, this, [this, s] {
                const QJsonObject q = QJsonDocument::fromJson(s->readLine()).object();
                if (q[u"do"] == u"watch"_s) {
                    m_watch = s;
                    s->write(state("a", false));
                    return;
                }
                m_asked << q;
                if (q[u"do"] != u"silent"_s)
                    s->write(q[u"do"] == u"firewall"_s && !q.contains(u"secret") ? "{\"need\":true}\n" : "{\"ok\":true,\"blocked\":7}\n");
                s->flush();
                s->disconnectFromServer();
            });
        });
    }
private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        qputenv("BMC_GUARD_SOCKET", m_dir.filePath(u"guard.sock"_s).toUtf8());
        serve();
    }
    void hearsTheService()
    {
        Guard g;
        QTRY_VERIFY(g.answering());
        QCOMPARE(g.network()[u"name"_s].toString(), u"Studio"_s);
        QVERIFY(!g.home());
        QSignalSpy said(&g, &Guard::said);
        m_watch->write(state("a", true) + "{\"note\":{\"kind\":\"aside\",\"title\":\"x.exe was set aside\",\"body\":\"why\"}}\nnonsense\n");
        QTRY_COMPARE(said.size(), 1);
        QCOMPARE(said[0][1].toString(), u"x.exe was set aside"_s);
        QVERIFY(g.home());
        g.setHome(false);
        QTRY_VERIFY(!m_asked.isEmpty());
        QCOMPARE(m_asked.last()[u"id"].toString(), u"a"_s);
        QCOMPARE(m_asked.last()[u"value"].toBool(true), false);
        g.setLooking(true);
        QTRY_COMPARE(g.property("blocked").toInt(), 7);
        g.setLooking(false);
    }
    void answersInQml()
    {
        QQmlEngine e;
        Guard g;
        qmlRegisterSingletonInstance("T", 1, 0, "Guard", &g);
        QQmlComponent c(&e);
        c.setData("import QtQml; import T; QtObject { property string a; property string b; property string c\n"
                  "Component.onCompleted: { Guard.ask({ do: 'firewall', value: false }, r => a = r.need ? 'need' : '?'); Guard.ask({ do: 'firewall', secret: '1', value: false }, r => b = r.ok ? 'ok' : '?'); Guard.ask({ do: 'silent' }, r => c = r.problem) } }", QUrl());
        std::unique_ptr<QObject> o(c.create());
        QVERIFY2(o, qPrintable(c.errorString()));
        QTRY_COMPARE(o->property("a").toString(), u"need"_s);
        QTRY_COMPARE(o->property("b").toString(), u"ok"_s);
        QTRY_VERIFY(!o->property("c").toString().isEmpty());
    }
    void comesBackWhenTheServiceRestarts()
    {
        Guard g;
        QTRY_VERIFY(g.answering());
        m_watch->abort();
        QTRY_VERIFY(!g.answering());
        QTRY_VERIFY_WITH_TIMEOUT(g.answering(), 6000);
    }
    void keepsAppsOffline()
    {
        Guard g;
        QVERIFY(Guard::offline().isEmpty());
        g.setOffline(u"adobe"_s, true);
        g.setOffline(u"org.a.One"_s, true);
        g.setOffline(u"bad\nname"_s, true);
        QCOMPARE(Guard::offline(), QStringList({u"adobe"_s, u"org.a.One"_s}));
        g.setOffline(u"adobe"_s, false);
        QCOMPARE(Guard::offline(), QStringList{u"org.a.One"_s});
        g.setOffline(u"org.a.One"_s, false);
        QVERIFY(Guard::offline().isEmpty());
    }
};
QTEST_GUILESS_MAIN(TestGuard)
#include "test_guard.moc"
