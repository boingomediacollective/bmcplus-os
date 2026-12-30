// Asks the real Steam and ProtonDB about the games the Toolbox shows first, as the Gateway would. Only when BMC_LIVE is set,
// because it needs the internet and their answers change. The "Stores" workflow runs it.
#include "../shell/src/games.h"
#include <QSignalSpy>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestLive : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void initTestCase()
    {
        if (!qEnvironmentVariableIsSet("BMC_LIVE"))
            QSKIP("Needs the internet.");
    }
    void games()
    {
        Games small(u"Intel UHD Graphics 605"_s, 3.7, false), big(u"NVIDIA GeForce RTX 4060"_s, 16, true);
        const QHash<QString, QString> names{{u"413150"_s, u"Stardew Valley"_s}, {u"105600"_s, u"Terraria"_s}, {u"391540"_s, u"Undertale"_s}, {u"220"_s, u"Half-Life 2"_s}, {u"620"_s, u"Portal 2"_s},
                                            {u"550"_s, u"Left 4 Dead 2"_s}, {u"367520"_s, u"Hollow Knight"_s}, {u"1794680"_s, u"Vampire Survivors"_s}, {u"730"_s, u"Counter-Strike 2"_s},
                                            {u"1245620"_s, u"Elden Ring"_s}, {u"1091500"_s, u"Cyberpunk 2077"_s}, {u"1172470"_s, u"Apex Legends"_s}};
        const auto state = [](Games &g, const QString &id) { return g.property("answers").toMap()[id].toMap()[u"state"_s].toString(); };
        for (auto it = names.cbegin(); it != names.cend(); ++it)
            for (Games *g : {&small, &big}) {
                g->check(it.key());
                QTRY_VERIFY_WITH_TIMEOUT(!state(*g, it.key()).isEmpty() && state(*g, it.key()) != "checking"_L1, 15000);
                qInfo().noquote() << (g == &small ? "Gateway " : "Strong  ") << it.value() << ":" << state(*g, it.key()) << "-" << g->property("answers").toMap()[it.key()].toMap()[u"why"_s].toString();
                QVERIFY(state(*g, it.key()) != "offline"_L1);
            }
        for (const auto &id : {u"1245620"_s, u"1091500"_s, u"1172470"_s})
            QCOMPARE(state(small, id), u"no"_s);
        QVERIFY(state(big, u"1091500"_s) != "no"_L1);
        QVERIFY(state(small, u"391540"_s) != "no"_L1);
    }
    void search()
    {
        Games g(u"Intel UHD Graphics 605"_s, 3.7, false);
        g.setProperty("search", u"half-life 2"_s);
        QTRY_VERIFY_WITH_TIMEOUT(!g.property("found").toList().isEmpty(), 15000);
        QCOMPARE(g.property("found").toList().first().toMap()[u"id"_s].toString(), u"220"_s);
    }
};
QTEST_GUILESS_MAIN(TestLive)
#include "test_live.moc"
