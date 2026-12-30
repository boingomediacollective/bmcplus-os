#include "cards.h"
#include "clips.h"
#include "spaces.h"
#include <QDir>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class TestSpaces : public QObject {
    Q_OBJECT
    const QString one = u"{00000000-0000-0000-0000-000000000001}"_s, two = u"{00000000-0000-0000-0000-000000000002}"_s;
    static void put(const QString &path, const QByteArray &data, const QDateTime &when = {})
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(data);
        f.flush();
        if (when.isValid())
            f.setFileTime(when, QFileDevice::FileModificationTime);
    }
private Q_SLOTS:
    void readsWhatIsOpen()
    {
        const QByteArray j = R"({"count":2,"now":1,"windows":[
            {"id":"{00000000-0000-0000-0000-000000000001}","pid":7,"app":"bmc","title":"Home <2>","space":1,"x":0,"y":0,"w":1000,"h":500,"aw":1000,"ah":500},
            {"id":"{00000000-0000-0000-0000-000000000002}","pid":8,"app":"foot","title":"foot","space":0,"x":500,"y":0,"w":500,"h":250,"aw":1000,"ah":500},
            {"id":"evil","aw":1,"ah":1}]})";
        const QVariantMap r = Spaces::read(j, 7);
        QCOMPARE(r[u"now"_s].toInt(), 1);
        const QVariantList w = r[u"windows"_s].toList();
        QCOMPARE(w.size(), 2);
        QCOMPARE(w[0].toMap()[u"title"_s].toString(), u"Home"_s);
        QVERIFY(w[0].toMap()[u"own"_s].toBool() && w[0].toMap()[u"big"_s].toBool());
        QVERIFY(!w[1].toMap()[u"own"_s].toBool() && !w[1].toMap()[u"big"_s].toBool());
        QCOMPARE(w[1].toMap()[u"x"_s].toDouble(), .5);
        QVERIFY(Spaces::read("nonsense", 1)[u"windows"_s].toList().isEmpty());
    }
    void nothingGetsIntoTheScript()
    {
        QVERIFY(Spaces::putting({QVariantMap{{u"id"_s, u"\"); evil(\""_s}, {u"space"_s, 1}}}).isEmpty());
        const QString s = Spaces::putting({QVariantMap{{u"id"_s, one}, {u"space"_s, 99}, {u"x"_s, 5.}, {u"y"_s, -3.}, {u"w"_s, 9.}, {u"h"_s, .5}, {u"screen"_s, u"eDP-1\"});evil();//"_s}}});
        QVERIFY(!s.contains(u"evil();"));
        QVERIFY(s.contains(u"\"space\":30") && s.contains(u"\"w\":1,") && s.contains(u"\"x\":0.95") && s.contains(u"\"y\":0"));
        QVERIFY(!Spaces::putting({QVariantMap{{u"id"_s, one}, {u"space"_s, 1}}}).contains(u"\"w\":"));
    }
    void sameTitleFirst()
    {
        const auto w = [](const char *app, const char *title, const QString &id = {}) { return QVariantMap{{u"app"_s, QLatin1String(app)}, {u"title"_s, QLatin1String(title)}, {u"id"_s, id}}; };
        const QVariantList m = Spaces::match({w("files", "Music"), w("files", "Home"), w("brave", "x")}, {w("files", "Home", one), w("files", "Else", two)});
        QCOMPARE(m.size(), 2);
        QCOMPARE(m[0].toMap()[u"place"_s].toInt(), 1);
        QCOMPARE(m[0].toMap()[u"id"_s].toString(), one);
        QCOMPARE(m[1].toMap()[u"place"_s].toInt(), 0);
        QCOMPARE(m[1].toMap()[u"id"_s].toString(), two);
    }

    void clipboardForgetsAndKeeps()
    {
        QTemporaryDir d;
        const QString keep = d.filePath(u"keep"_s), temp = d.filePath(u"temp"_s);
        {
            Clips c(nullptr, keep, temp);
            c.add(u"text"_s, "off");
            QVERIFY(c.list().isEmpty());      // nothing is kept while it is off
            c.setOn(true);
            c.add(u"text"_s, "one");
            c.add(u"text"_s, "two");
            c.add(u"text"_s, "one");
            c.add(u"text"_s, "  \n ");
            QCOMPARE(c.list().size(), 2);
            QCOMPARE(c.list()[0].toMap()[u"text"_s].toString(), u"one"_s);
            c.add(u"files"_s, "file:///a/Clip%201.mp4\r\nfile:///a/b.png\r\n");
            QCOMPARE(c.list()[0].toMap()[u"text"_s].toString(), u"Clip 1.mp4, b.png"_s);
            c.add(u"picture"_s, "PNG");
            const QVariantMap p = c.list()[0].toMap();
            QVERIFY(p[u"path"_s].toString().startsWith(temp));
            c.pin(p[u"id"_s].toInt(), true);
            QVERIFY(c.list()[0].toMap()[u"path"_s].toString().startsWith(keep));
            for (int i = 0; i < 100; ++i)
                c.add(u"text"_s, QByteArray::number(i) + " words");
            QCOMPARE(c.list().size(), Clips::kMost + 1);
            QVERIFY(!QFile::exists(keep + u"/nothing"_s));
            QCOMPARE(QFile::permissions(keep) & (QFile::ReadOther | QFile::ReadGroup), QFile::Permissions());
        }
        QVERIFY(!QDir(temp).exists());
        Clips again(nullptr, keep, temp);
        QCOMPARE(again.list().size(), 1);
        again.forget(again.list()[0].toMap()[u"id"_s].toInt());
        QCOMPARE(QDir(keep).entryList({u"*.png"_s}).size(), 0);
    }

    void cameraCard()
    {
        QTemporaryDir d;
        const QString card = d.filePath(u"card"_s), into = d.filePath(u"in"_s);
        QVERIFY(Cards::media(card).isEmpty());
        const QDateTime a(QDate(2026, 12, 24), QTime(12, 0)), b(QDate(2026, 12, 25), QTime(12, 0));
        put(card + u"/DCIM/100/A.JPG"_s, "first", a);
        put(card + u"/DCIM/101/A.JPG"_s, "other", a);
        put(card + u"/DCIM/100/M.MP4"_s, QByteArray(3'000'000, 'x'), b);
        put(card + u"/DCIM/100/M.THM"_s, "small", b);
        QCOMPARE(Cards::media(card).size(), 3);
        Cards c;
        QSignalSpy end(&c, &Cards::finished);
        c.copy(u"id"_s, card, into);
        QVERIFY(c.busy());
        QTRY_COMPARE(end.count(), 1);
        QCOMPARE(end[0][1].toInt(), 3);
        QCOMPARE(end[0][3].toInt(), 0);
        QVERIFY(QFile::exists(into + u"/2026-12-24/A.JPG"_s) && QFile::exists(into + u"/2026-12-24/A (2).JPG"_s));
        QCOMPARE(QFileInfo(into + u"/2026-12-25/M.MP4"_s).size(), 3'000'000);
        QCOMPARE(QFileInfo(into + u"/2026-12-25/M.MP4"_s).lastModified(), b);
        c.copy(u"id"_s, card, into);      // the same card again
        QTRY_COMPARE(end.count(), 2);
        QCOMPARE(end[1][1].toInt(), 0);
        QCOMPARE(end[1][2].toInt(), 3);
        QCOMPARE(Cards::media(card).size(), 3);
    }
};
QTEST_GUILESS_MAIN(TestSpaces)
#include "test_spaces.moc"
