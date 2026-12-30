#include "../shell/src/games.h"
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QtTest>

using namespace Qt::StringLiterals;

static const char *kSmall = "<strong>Minimum:</strong><br><ul class=\"bb_ul\"><li><strong>OS *:</strong> Windows Vista or greater<br></li><li><strong>Processor:</strong> 2 Ghz<br></li>"
                            "<li><strong>Memory:</strong> 2 GB RAM<br></li><li><strong>Graphics:</strong> 256 mb video memory, shader model 3.0+<br></li><li><strong>Storage:</strong> 500 MB available space</li></ul>";
static const char *kBig = "<strong>Minimum:</strong><br><ul class=\"bb_ul\"><li><strong>Processor:</strong> INTEL CORE I5-8400 or AMD RYZEN 3 3300X (AVX required)<br></li><li><strong>Memory:</strong> 12 GB RAM<br></li>"
                          "<li><strong>Graphics:</strong> NVIDIA GEFORCE GTX 1060 3 GB or AMD RADEON RX 580 4 GB<br></li></ul>";

class TestGames : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void chips_data()
    {
        QTest::addColumn<QString>("name");
        QTest::addColumn<double>("strength");
        QTest::newRow("Gateway") << u"Intel UHD Graphics 605"_s << 1.;
        QTest::newRow("office laptop") << u"Intel UHD Graphics 620"_s << 2.3;
        QTest::newRow("Xe") << u"Intel Iris Xe Graphics"_s << 5.;
        QTest::newRow("Ti") << u"Nvidia GeForce GTX 1050 Ti"_s << 14.;
        QTest::newRow("glued") << u"NVIDIA® GTX560"_s << 6.;
        QTest::newRow("mobile") << u"Nvidia GeForce RTX 4060M"_s << 43.;
        QTest::newRow("either") << u"GeForce GTX 1060 3 GB or Radeon RX 580 4 GB"_s << 17.;
        QTest::newRow("Radeon HD") << u"AMD Radeon HD4850"_s << 2.5;
        QTest::newRow("no chip") << u"Basic graphics"_s << 0.;
        QTest::newRow("virtual") << u"Virtio 1.0 GPU"_s << 0.;
    }
    void chips()
    {
        QFETCH(QString, name);
        QTEST(Games::strengthOf(name), "strength");
    }

    void readsWhatMakersWrite()
    {
        const auto s = Games::readWants(QString::fromLatin1(kSmall));
        QCOMPARE(s.memory, 2.);
        QCOMPARE(s.strength, .6);
        QVERIFY(!s.avx);
        const auto b = Games::readWants(QString::fromLatin1(kBig));
        QCOMPARE(b.memory, 12.);
        QCOMPARE(b.strength, 17.);
        QVERIFY(b.avx);
        const auto old = Games::readWants(u"<strong>Minimum:</strong> 1.7 GHz Processor, 512MB RAM, DirectX® 8.1 level Graphics Card, Windows XP"_s);
        QCOMPARE(old.memory, .5);
        const auto none = Games::readWants({});
        QCOMPARE(none.memory, -1.);
        QCOMPARE(none.strength, -1.);
    }

    void judges()
    {
        const Games::Laptop gateway{1, 4, false}, strong{40, 16, true};
        const auto small = Games::readWants(QString::fromLatin1(kSmall)), big = Games::readWants(QString::fromLatin1(kBig));
        QCOMPARE(Games::judge(gateway, small, {}, true, {}).state, u"well"_s);
        QCOMPARE(Games::judge(gateway, big, {}, true, {}).state, u"no"_s);
        QCOMPARE(Games::judge(strong, big, {}, false, u"gold"_s).state, u"well"_s);
        QCOMPARE(Games::judge(strong, big, {}, false, u"borked"_s).state, u"no"_s);       // strong enough, and still blocked
        QCOMPARE(Games::judge(strong, big, {}, false, u"bronze"_s).state, u"low"_s);
        QCOMPARE(Games::judge(strong, small, {}, false, {}).state, u"unsure"_s);
        QCOMPARE(Games::judge(gateway, {1, 4}, {}, true, {}).state, u"low"_s);
        QCOMPARE(Games::judge(gateway, {1, 8}, {}, true, {}).why, u"Needs 8 GB of memory. This laptop has 4 GB."_s);
        QCOMPARE(Games::judge(gateway, {}, {}, true, {}).state, u"unsure"_s);
        QCOMPARE(Games::judge({0, 4, true}, small, {}, true, {}).state, u"unsure"_s);
    }

    void searchAnswersAreChecked()
    {
        const auto f = Games::readFound("{\"total\":3,\"items\":[{\"type\":\"app\",\"name\":\"Portal 2\",\"id\":620,\"tiny_image\":\"https://shared.akamai.steamstatic.com/a.jpg\"},"
                                        "{\"type\":\"sub\",\"name\":\"Bundle\",\"id\":7},{\"type\":\"app\",\"name\":\"Odd\",\"id\":8,\"tiny_image\":\"https://elsewhere.example/steamstatic.com/a.jpg\"}]}");
        QCOMPARE(f.size(), 2);
        QCOMPARE(f[0].toMap().value(u"id"_s).toString(), u"620"_s);
        QVERIFY(!f[0].toMap().value(u"picture"_s).toString().isEmpty());
        QVERIFY(f[1].toMap().value(u"picture"_s).toString().isEmpty());
        QVERIFY(Games::readFound("<html>").isEmpty());
    }

    void asksBothPlaces()
    {
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            QTcpSocket *c = server.nextPendingConnection();
            connect(c, &QTcpSocket::readyRead, c, [c] {
                const QByteArray asked = c->readAll();
                QByteArray body = "{\"tier\":\"pending\",\"provisionalTier\":\"gold\"}";
                if (asked.contains("appdetails"))
                    body = QByteArray("{\"9\":{\"success\":true,\"data\":{\"platforms\":{\"linux\":false},\"pc_requirements\":{\"minimum\":\"") + QByteArray(kSmall).replace('"', "\\\"") + "\"}}}}";
                c->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                c->disconnectFromHost();
            });
        });
        const QByteArray here = "http://127.0.0.1:" + QByteArray::number(server.serverPort());
        qputenv("BMC_STEAM", here);
        qputenv("BMC_PROTONDB", here);
        Games g(u"Intel UHD Graphics 605"_s, 4, false);
        auto state = [&](const QString &id) { return g.property("answers").toMap().value(id).toMap().value(u"state"_s).toString(); };
        g.check(u"9"_s);
        QCOMPARE(state(u"9"_s), u"checking"_s);
        QTRY_COMPARE(state(u"9"_s), u"well"_s);
        g.check(u"9&x=1"_s);
        QVERIFY(state(u"9&x=1"_s).isEmpty());
        server.close();
        qputenv("BMC_STEAM", "http://127.0.0.1:9");
        g.check(u"10"_s);
        QTRY_COMPARE(state(u"10"_s), u"offline"_s);
    }
};

QTEST_GUILESS_MAIN(TestGames)
#include "test_games.moc"
