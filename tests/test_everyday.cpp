// Task Manager, Notes, Clock, Calendar, Fonts and Voice Recorder.
#include "alarms.h"
#include "dates.h"
#include "fontbox.h"
#include "notebook.h"
#include "tasks.h"
#include "voice.h"
#include <QTemporaryDir>
#include <QtTest>
#include <unistd.h>

using namespace Qt::StringLiterals;

class TestEveryday : public QObject {
    Q_OBJECT
    static void put(const QString &path, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text);
    }
    static QDateTime at(const char *t) { return QDateTime::fromString(QString::fromLatin1(t), u"yyyy-MM-dd HH:mm"_s); }

private Q_SLOTS:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    // Task Manager
    void tasksReadEveryProgram()
    {
        QTemporaryDir d;
        const auto proc = [&](int pid, int parent, const QByteArray &name, int ticks) {
            const QString p = d.filePath(u"proc/%1/"_s.arg(pid));
            put(p + u"stat"_s, QByteArray::number(pid) + " (" + name + ") S " + QByteArray::number(parent) + " 1 1 0 -1 0 0 0 0 0 " + QByteArray::number(ticks) + " 0 0 0 20 0 1 0 777 0 0 0 0\n");
            put(p + u"statm"_s, "1000 500 100 0 0 0 0\n");
            put(p + u"cmdline"_s, "/usr/bin/x\0--y\0");
        };
        proc(1, 0, "systemd", 1);
        proc(2, 0, "kthreadd", 1);
        proc(30, 2, "kworker/0:1", 1);
        proc(100, 1, "a) (b c", 0);
        put(d.filePath(u"proc/uptime"_s), "3600.5 100\n");
        put(d.filePath(u"proc/net/dev"_s), "h\nh\n    lo: 999 0 0 0 0 0 0 0 999 0\n  wlan0: 1000 0 0 0 0 0 0 0 1000 0\n");
        put(d.filePath(u"proc/diskstats"_s), " 8 0 sda 1 0 10 0 1 0 10 0 0 0 0\n 8 1 sda1 1 0 10 0 1 0 10 0 0 0 0\n");
        Tasks t(nullptr, d.path());
        t.look(1000);
        QCOMPARE(t.found().size(), 2);
        put(d.filePath(u"proc/net/dev"_s), "  wlan0: 5000 0 0 0 0 0 0 0 1000 0\n");
        put(d.filePath(u"proc/diskstats"_s), " 8 0 sda 1 0 14 0 1 0 10 0 0 0 0\n 8 1 sda1 1 0 99 0 1 0 99 0 0 0 0\n");
        proc(100, 1, "a) (b c", int(sysconf(_SC_CLK_TCK)));
        t.look(3000);
        const auto all = t.found();
        const auto it = std::find_if(all.begin(), all.end(), [](const Tasks::One &o) { return o.pid == 100; });
        QVERIFY(it != all.end());
        QCOMPARE(it->name, u"a) (b c"_s);
        QCOMPARE(it->parent, 1);
        QCOMPARE(it->mem, 400 * sysconf(_SC_PAGESIZE));
        QVERIFY(qAbs(it->cpu - .5 / double(sysconf(_SC_NPROCESSORS_ONLN))) < .001);
        QCOMPARE(t.property("net").toDouble(), 2000.);
        QCOMPARE(t.property("disk").toDouble(), 1024.);
        QCOMPARE(t.property("up").toInt(), 3600);
    }
    void appsOwnWhatTheyStart()
    {
        QHash<int, Tasks::One> all;
        const auto one = [&](int pid, int parent, const QString &name) { Tasks::One o; o.pid = pid; o.parent = parent; o.name = name; all[pid] = o; };
        one(1, 0, u"systemd"_s); one(5, 1, u"bmc-shell"_s); one(10, 5, u"brave"_s); one(11, 10, u"brave"_s); one(12, 11, u"brave"_s); one(20, 10, u"foot"_s); one(21, 20, u"bash"_s); one(30, 5, u"other"_s);
        auto g = Tasks::gather(all, {{u"brave"_s, {10}}, {u"terminal"_s, {20}}, {u"odd"_s, {5, 999}}});
        std::sort(g[u"brave"_s].begin(), g[u"brave"_s].end());
        std::sort(g[u"terminal"_s].begin(), g[u"terminal"_s].end());
        QCOMPARE(g[u"brave"_s], QList<int>({10, 11, 12}));
        QCOMPARE(g[u"terminal"_s], QList<int>({20, 21}));
        QVERIFY(!g.contains(u"odd"_s));   // the desktop itself is never an app that can be closed
    }
    void endingIsCareful()
    {
        QProcess p;
        p.start(u"sleep"_s, {u"60"_s});
        QVERIFY(p.waitForStarted());
        Tasks t;
        t.look(1000);
        const int pid = int(p.processId());
        const auto all = t.found();
        const auto it = std::find_if(all.begin(), all.end(), [&](const Tasks::One &o) { return o.pid == pid; });
        QVERIFY(it != all.end());
        QVERIFY(!t.end(1, 0, true).isEmpty());
        QCOMPARE(t.end(pid, it->since + 1, true), QString());   // somebody else has that number now
        QVERIFY(!p.waitForFinished(300));
        QCOMPARE(t.end(pid, it->since, false), QString());
        QVERIFY(p.waitForFinished(3000));
        for (const char *n : {"bmc-shell", "kwin_wayland", "pipewire", "systemd"})
            QVERIFY(Tasks::keepsRunning(QString::fromLatin1(n)));
    }

    // Notes
    void notesStayPlainFiles()
    {
        QTemporaryDir d;
        NoteBook b(nullptr, d.path());
        const QString a = b.create(), c = b.create();
        QVERIFY(!a.isEmpty() && a != c);
        QCOMPARE(b.keep(a, u"\n  Shot list: day/one\nwide\n"_s), QString());
        const QString now = b.settle(a);
        QCOMPARE(now, u"Shot list day one.txt"_s);
        QCOMPARE(b.settle(now), now);
        QCOMPARE(b.read(now), u"\n  Shot list: day/one\nwide\n"_s);
        QCOMPARE(b.keep(c, u"Shot list: day/one"_s), QString());
        const QString second = b.settle(c);
        QCOMPARE(second, u"Shot list day one 2.txt"_s);
        QCOMPARE(b.settle(second), second);
        QCOMPARE(b.notes().size(), 2);
        bool seen = false;
        for (const QVariant &v : b.notes())
            if (v.toMap()[u"id"_s] == now) {
                seen = true;
                QCOMPARE(v.toMap()[u"title"_s].toString(), u"Shot list: day/one"_s);
                QCOMPARE(v.toMap()[u"line"_s].toString(), u"wide"_s);
            }
        QVERIFY(seen);
    }
    void notesStayInTheirFolder()
    {
        QTemporaryDir d;
        put(d.filePath(u"secret.txt"_s), "no");
        NoteBook b(nullptr, d.filePath(u"in"_s));
        for (const QString &bad : {u"../secret.txt"_s, u".hidden.txt"_s, u"x"_s, QString()}) {
            QVERIFY(b.read(bad).isEmpty());
            QVERIFY(!b.keep(bad, u"x"_s).isEmpty());
            QCOMPARE(b.settle(bad), bad);
        }
        QCOMPARE(NoteBook::nameFor(u"..//..\\x"_s), u"x"_s);
        QCOMPARE(NoteBook::nameFor(u"☐ milk"_s), u"milk"_s);
        QCOMPARE(NoteBook::nameFor(u" \n\n"_s), QString());
    }

    // Clock
    void alarmsRingOnTheirDays()
    {
        const QVariantMap week{{u"hour"_s, 7}, {u"minute"_s, 30}, {u"days"_s, QVariantList{1, 5}}};    // Monday and Friday
        QCOMPARE(Alarms::next(week, at("2026-12-30 12:00")), at("2027-01-01 07:30"));                    // a Wednesday
        QCOMPARE(Alarms::next(week, at("2027-01-01 07:30")), at("2027-01-04 07:30"));
        const QVariantMap once{{u"hour"_s, 7}, {u"minute"_s, 30}};
        QCOMPARE(Alarms::next(once, at("2026-12-30 07:29")), at("2026-12-30 07:30"));
        QCOMPARE(Alarms::next(once, at("2026-12-30 07:30")), at("2026-12-31 07:30"));
    }
    void alarmsRingOnceAndSnooze()
    {
        QTemporaryDir d;
        QDateTime now = at("2026-12-30 07:00");
        Alarms a(nullptr, d.filePath(u"c.json"_s), d.filePath(u"ring"_s), d.filePath(u"wake"_s));
        put(d.filePath(u"wake"_s), "");
        a.clock = [&] { return now; };
        a.check();
        now = now.addSecs(3600);
        a.setAlarm({{u"hour"_s, 7}, {u"minute"_s, 30}});       // half an hour ago, so it's for tomorrow
        QVERIFY(a.ringing().isEmpty());
        a.setAlarm({{u"hour"_s, 8}, {u"minute"_s, 5}, {u"name"_s, u"Premiere"_s}});
        QFile w(d.filePath(u"wake"_s));
        QVERIFY(w.open(QIODevice::ReadOnly));
        QCOMPARE(w.readAll().trimmed().toLongLong(), at("2026-12-30 08:05").toSecsSinceEpoch());
        now = at("2026-12-30 08:05");
        a.check();
        QCOMPARE(a.ringing()[u"title"_s].toString(), u"Premiere"_s);
        QVERIFY(QFile::exists(d.filePath(u"ring"_s)));
        a.check();
        a.snooze(9);
        QVERIFY(a.ringing().isEmpty());
        QVERIFY(!QFile::exists(d.filePath(u"ring"_s)));
        now = at("2026-12-30 08:13"); a.check();
        QVERIFY(a.ringing().isEmpty());
        now = at("2026-12-30 08:14"); a.check();
        QCOMPARE(a.ringing()[u"title"_s].toString(), u"Premiere"_s);
        a.stop();
        QVERIFY(a.ringing().isEmpty());
        for (const QVariant &v : a.alarms())
            if (v.toMap()[u"name"_s] == u"Premiere"_s)
                QCOMPARE(v.toMap()[u"on"_s].toBool(), false);  // no days chosen, so it was for once
    }
    void alarmsSayWhatWasMissed()
    {
        QTemporaryDir d;
        QDateTime now = at("2026-12-30 07:00");
        {
            Alarms a(nullptr, d.filePath(u"c.json"_s), d.filePath(u"ring"_s), d.filePath(u"wake"_s));
            a.clock = [&] { return now; };
            a.setAlarm({{u"hour"_s, 8}, {u"minute"_s, 0}, {u"name"_s, u"Call"_s}, {u"days"_s, QVariantList{0, 1, 2, 3, 4, 5, 6}}});
        }
        now = at("2026-12-30 09:00");
        Alarms a(nullptr, d.filePath(u"c.json"_s), d.filePath(u"ring"_s), d.filePath(u"wake"_s));
        a.clock = [&] { return now; };
        QSignalSpy missed(&a, &Alarms::missed);
        a.check();
        QCOMPARE(missed.size(), 1);
        QVERIFY(a.ringing().isEmpty());
        now = at("2026-12-31 08:01"); a.check();               // a minute late is still worth ringing
        QCOMPARE(a.ringing()[u"title"_s].toString(), u"Call"_s);
    }
    void timersPauseAndTheWatchCounts()
    {
        QTemporaryDir d;
        QDateTime now = at("2026-12-30 07:00");
        Alarms a(nullptr, d.filePath(u"c.json"_s), d.filePath(u"ring"_s), d.filePath(u"wake"_s));
        a.clock = [&] { return now; };
        const QString id = a.startTimer(300, {});
        now = now.addSecs(100); a.holdTimer(id);
        QCOMPARE(a.timers().first().toMap()[u"left"_s].toLongLong(), 200000LL);
        now = now.addSecs(1000); a.check();
        QVERIFY(a.ringing().isEmpty());
        a.holdTimer(id);
        now = now.addSecs(199); a.check();
        QVERIFY(a.ringing().isEmpty());
        now = now.addSecs(1); a.check();
        QCOMPARE(a.ringing()[u"kind"_s].toString(), u"timer"_s);
        QVERIFY(a.timers().isEmpty());
        a.stop();
        QCOMPARE(a.startTimer(0, {}), QString());
        a.flipWatch(); now = now.addSecs(10); a.lap(); now = now.addSecs(5); a.flipWatch();
        now = now.addSecs(500);
        QCOMPARE(a.watch()[u"held"_s].toDouble(), 15000.);
        QCOMPARE(a.watch()[u"laps"_s].toList(), QVariantList{10000.});
    }
    void citiesAreFound()
    {
        QTemporaryDir d;
        Alarms a(nullptr, d.filePath(u"c.json"_s), d.filePath(u"ring"_s), d.filePath(u"wake"_s));
        QVERIFY(a.findZones(u"new y"_s).contains(u"America/New_York"_s));
        QCOMPARE(a.findZones(u"tok"_s).first(), u"Asia/Tokyo"_s);
        QVERIFY(a.findZones({}).isEmpty());
        a.setCities({u"Asia/Tokyo"_s, u"Nowhere/Else"_s, u"Asia/Tokyo"_s});
        QCOMPARE(a.cities(), QStringList{u"Asia/Tokyo"_s});
        QCOMPARE(a.timeIn(u"Asia/Tokyo"_s)[u"name"_s].toString(), u"Tokyo"_s);
    }

    // Calendar
    void eventsRepeat()
    {
        QTemporaryDir d;
        const QString file = d.filePath(u"c.ics"_s);
        {
            Dates c(nullptr, file);
            QCOMPARE(c.put({{u"title"_s, u"Edit day"_s}, {u"from"_s, at("2027-01-04 09:00")}, {u"to"_s, at("2027-01-04 10:30")}, {u"repeat"_s, u"week"_s}, {u"remind"_s, 30}}), QString());
            QCOMPARE(c.put({{u"title"_s, u"Shoot"_s}, {u"from"_s, at("2027-01-29 00:00")}, {u"to"_s, at("2027-02-02 00:00")}, {u"whole"_s, true}}), QString());
        }
        Dates c(nullptr, file);
        const QVariantList jan = c.between({2027, 1, 1}, {2027, 1, 31});
        QCOMPARE(jan.size(), 5);                                // four Mondays and the shoot
        QCOMPARE(jan.at(1).toMap()[u"from"_s].toDateTime(), at("2027-01-11 09:00"));
        QCOMPARE(jan.at(1).toMap()[u"repeat"_s].toString(), u"week"_s);
        QCOMPARE(jan.at(1).toMap()[u"remind"_s].toInt(), 30);
        const QVariantList feb = c.between({2027, 2, 2}, {2027, 2, 3});
        QCOMPARE(feb.size(), 1);                                // the last day of the shoot
        QCOMPARE(feb.first().toMap()[u"title"_s].toString(), u"Shoot"_s);
        QCOMPARE(c.between({2027, 2, 3}, {2027, 2, 3}).size(), 0);
        c.skip(jan.at(1).toMap()[u"id"_s].toString(), at("2027-01-11 09:00"));
        QCOMPARE(c.between({2027, 1, 1}, {2027, 1, 31}).size(), 4);
        const QVariantList r = c.reminders(at("2027-01-04 00:00"), at("2027-01-05 00:00"));
        QCOMPARE(r.size(), 1);
        QCOMPARE(r.first().toMap()[u"at"_s].toLongLong(), at("2027-01-04 08:30").toMSecsSinceEpoch());
    }
    void eventsAreChecked()
    {
        QTemporaryDir d;
        Dates c(nullptr, d.filePath(u"c.ics"_s));
        QVERIFY(!c.put({{u"title"_s, u" "_s}, {u"from"_s, at("2027-01-04 09:00")}, {u"to"_s, at("2027-01-04 10:00")}}).isEmpty());
        QVERIFY(!c.put({{u"title"_s, u"x"_s}, {u"from"_s, at("2027-01-04 09:00")}, {u"to"_s, at("2027-01-04 08:00")}}).isEmpty());
        QCOMPARE(c.put({{u"title"_s, u"Late show"_s}, {u"from"_s, at("2027-01-04 22:00")}, {u"to"_s, at("2027-01-05 00:00")}}), QString());
        QCOMPARE(c.between({2027, 1, 5}, {2027, 1, 5}).size(), 0);
        QVariantMap e = c.between({2027, 1, 4}, {2027, 1, 4}).first().toMap();
        e[u"title"_s] = u"Later show"_s;
        QCOMPARE(c.put(e), QString());
        QCOMPARE(c.between({2027, 1, 1}, {2027, 1, 31}).size(), 1);
        QCOMPARE(c.find(u"later"_s).size(), 1);
        c.drop(e[u"id"_s].toString());
        QVERIFY(c.between({2027, 1, 1}, {2027, 1, 31}).isEmpty());
    }
    void calendarFilesComeIn()
    {
        QTemporaryDir d;
        Dates c(nullptr, d.filePath(u"c.ics"_s));
        put(d.filePath(u"in.ics"_s), "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:x\r\nBEGIN:VEVENT\r\nUID:one\r\nDTSTART:20270110T180000Z\r\nDTEND:20270110T190000Z\r\nSUMMARY:Live\r\n"
            "BEGIN:VALARM\r\nACTION:PROCEDURE\r\nATTACH;FMTTYPE=application/binary:/bin/sh\r\nTRIGGER:-PT5M\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n");
        QCOMPARE(c.bringIn(d.filePath(u"in.ics"_s)), QString());
        QCOMPARE(c.lastBrought(), 1);
        QCOMPARE(c.bringIn(d.filePath(u"in.ics"_s)), QString());   // twice doesn't double it
        const QVariantList l = c.between({2027, 1, 9}, {2027, 1, 12});
        QCOMPARE(l.size(), 1);
        QCOMPARE(l.first().toMap()[u"remind"_s].toInt(), -1);      // a program to run is not a reminder
        put(d.filePath(u"bad.ics"_s), "hello");
        QVERIFY(!c.bringIn(d.filePath(u"bad.ics"_s)).isEmpty());
    }
    void damagedCalendarIsKept()
    {
        QTemporaryDir d;
        const QString file = d.filePath(u"c.ics"_s);
        put(file, "BEGIN:VCALENDAR nonsense");
        Dates c(nullptr, file);
        QCOMPARE(c.put({{u"title"_s, u"x"_s}, {u"from"_s, at("2027-01-04 09:00")}, {u"to"_s, at("2027-01-04 10:00")}}), QString());
        QFile kept(file + u".damaged"_s);
        QVERIFY(kept.open(QIODevice::ReadOnly));
        QCOMPARE(kept.readAll(), "BEGIN:VCALENDAR nonsense");
    }

    // Fonts
    void fontsComeAndGo()
    {
        QTemporaryDir d;
        const QString geist = QFINDTESTDATA("../branding/fonts/Geist-Regular.ttf");
        QVERIFY(!geist.isEmpty());
        FontBox f(nullptr, d.filePath(u"fonts"_s));
        QCOMPARE(f.peek(geist), QStringList{u"Geist"_s});
        QVERIFY(!f.has(geist));
        QCOMPARE(f.add({geist}), QString());
        QVERIFY(f.has(geist));
        QCOMPARE(f.add({geist}), QString());
        QCOMPARE(QDir(d.filePath(u"fonts"_s)).entryList(QDir::Files).size(), 1);
        put(d.filePath(u"fake.ttf"_s), "not a font");
        QVERIFY(!f.add({d.filePath(u"fake.ttf"_s)}).isEmpty());
        QVERIFY(f.peek(d.filePath(u"fake.ttf"_s)).isEmpty());
        QCOMPARE(QDir(d.filePath(u"fonts"_s)).entryList(QDir::Files).size(), 1);
        QCOMPARE(f.remove(u"Geist"_s), QString());
        QCOMPARE(QDir(d.filePath(u"fonts"_s)).entryList(QDir::Files).size(), 0);
    }

    // Voice Recorder
    void soundHasALevel()
    {
        const QByteArray quiet(2000, 0);
        QByteArray loud(2000, 0);
        for (int i = 0; i < loud.size(); i += 2)
            qToLittleEndian<qint16>((i / 2) % 2 ? 20000 : -20000, loud.data() + i);
        QCOMPARE(Voice::loudness(quiet.constData(), quiet.size()), 0.);
        QCOMPARE(Voice::loudness(nullptr, 0), 0.);
        QVERIFY(Voice::loudness(loud.constData(), loud.size()) > .9);
    }
    void aCutOffRecordingStillPlays()
    {
        QTemporaryDir d;
        put(d.filePath(u"One.wav.part"_s), Voice::head(0, 48000, 2) + QByteArray(9600, 'x'));       // its length was never filled in
        put(d.filePath(u"Empty.wav.part"_s), Voice::head(0, 48000, 1));
        put(d.filePath(u"Two.wav"_s), "kept");
        put(d.filePath(u"Two.wav.part"_s), Voice::head(0, 44100, 1) + "abcd");
        QCOMPARE(Voice::rescue(d.path()), 1);
        QFile f(d.filePath(u"One.wav"_s));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray all = f.readAll();
        QCOMPARE(all.left(44), Voice::head(9600, 48000, 2));
        QCOMPARE(all.size(), 9644);
        QVERIFY(!QFile::exists(d.filePath(u"Empty.wav.part"_s)));
        QFile two(d.filePath(u"Two.wav"_s));
        QVERIFY(two.open(QIODevice::ReadOnly));
        QCOMPARE(two.readAll(), "kept");        // never over another one
    }
};
QTEST_MAIN(TestEveryday)
#include "test_everyday.moc"
