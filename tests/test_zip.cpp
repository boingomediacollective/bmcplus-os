#include "browser.h"
#include "zip.h"
#include <QTemporaryDir>
#include <QtTest>
#include <archive.h>
#include <archive_entry.h>
using namespace Qt::StringLiterals;
class TestZip : public QObject {
    Q_OBJECT
    std::atomic_bool stop = false;
    static void put(const QString &p, const QByteArray &t) { QDir().mkpath(QFileInfo(p).path()); QFile f(p); QVERIFY(f.open(QIODevice::WriteOnly)); f.write(t); }
    static QByteArray get(const QString &p) { QFile f(p); return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray("missing"); }
private Q_SLOTS:
    void thereAndBack() {
        QTemporaryDir t; put(t.filePath(u"Show/a é.txt"_s), "one"); put(t.filePath(u"Show/deep/b.bin"_s), QByteArray(700000, 'x')); put(t.filePath(u"c.txt"_s), "three");
        const auto z = Zip::pack({t.filePath(u"Show"_s), t.filePath(u"c.txt"_s)}, t.filePath(u"All.zip"_s), {}, stop);
        QCOMPARE(z.problem, QString()); QVERIFY(QFileInfo(z.made).size() < 100000);
        const auto o = Zip::unpack(z.made, t.path(), {}, stop);
        QCOMPARE(o.problem, QString()); QCOMPARE(o.made, t.filePath(u"All"_s));
        QCOMPARE(get(o.made + u"/Show/a é.txt"_s), "one"); QCOMPARE(get(o.made + u"/Show/deep/b.bin"_s).size(), 700000); QCOMPARE(get(o.made + u"/c.txt"_s), "three");
    }
    void passwords() {
        QTemporaryDir t; put(t.filePath(u"s.txt"_s), "secret words"); const auto z = Zip::pack({t.filePath(u"s.txt"_s)}, t.filePath(u"s.zip"_s), u"héllo 1"_s, stop);
        QCOMPARE(z.problem, QString()); QVERIFY(!get(z.made).contains("secret"));
        QVERIFY(Zip::unpack(z.made, t.path(), {}, stop).password); QVERIFY(Zip::unpack(z.made, t.path(), u"wrong"_s, stop).password);
        const auto o = Zip::unpack(z.made, t.path(), u"héllo 1"_s, stop); QCOMPARE(o.made, t.filePath(u"s 2.txt"_s)); QCOMPARE(get(o.made), "secret words");
        QCOMPARE(QDir(t.path()).entryList({u".opening*"_s}, QDir::Dirs | QDir::Hidden).size(), 0);
    }
    void nothingGetsOut() {
        QTemporaryDir t; const QString f = t.filePath(u"evil.tar"_s); QDir().mkdir(t.filePath(u"in"_s));
        auto *a = archive_write_new(); archive_write_set_format_pax_restricted(a); archive_write_open_filename(a, QFile::encodeName(f));
        const auto add = [&](const char *name, int type, const char *link) { auto *e = archive_entry_new(); archive_entry_set_pathname(e, name); archive_entry_set_filetype(e, type); archive_entry_set_perm(e, 0644); archive_entry_set_size(e, type == AE_IFREG ? 3 : 0); if (link) archive_entry_set_symlink(e, link); archive_write_header(a, e); if (type == AE_IFREG) archive_write_data(a, "bad", 3); archive_entry_free(e); };
        add("../../out.txt", AE_IFREG, nullptr); add("/tmp/bmc-out.txt", AE_IFREG, nullptr); add("way", AE_IFLNK, "/tmp"); add("way/x.txt", AE_IFREG, nullptr); add("ok.txt", AE_IFREG, nullptr);
        archive_write_close(a); archive_write_free(a);
        const auto o = Zip::unpack(f, t.filePath(u"in"_s), {}, stop); QCOMPARE(o.problem, QString());
        QVERIFY(!QFile::exists(t.filePath(u"out.txt"_s))); QVERIFY(!QFile::exists(u"/tmp/bmc-out.txt"_s)); QVERIFY(!QFile::exists(u"/tmp/x.txt"_s));
        QVERIFY(!QFileInfo(o.made + u"/way"_s).isSymLink()); QCOMPARE(get(o.made + u"/ok.txt"_s), "bad");
    }
    void brokenFiles() { QTemporaryDir t; put(t.filePath(u"x.zip"_s), "PK\x03\x04 nope nope"); const auto o = Zip::unpack(t.filePath(u"x.zip"_s), t.path(), {}, stop); QVERIFY(!o.problem.isEmpty()); QVERIFY(!o.password); }
    void undoPutsThingsBack() {
        QTemporaryDir t; put(t.filePath(u"a/x.txt"_s), "1"); QDir().mkdir(t.filePath(u"b"_s)); Browser b(nullptr, t.path());
        QVERIFY(b.bring({QUrl::fromLocalFile(t.filePath(u"a/x.txt"_s))}, t.filePath(u"b"_s), false, true)); QTRY_VERIFY(!b.busy());
        QVERIFY(QFile::exists(t.filePath(u"b/x.txt"_s))); QVERIFY(b.canUndo()); b.undo(); QVERIFY(QFile::exists(t.filePath(u"a/x.txt"_s)));
        b.rename(t.filePath(u"a/x.txt"_s), u"y.txt"_s); b.undo(); QVERIFY(QFile::exists(t.filePath(u"a/x.txt"_s)));
        put(t.filePath(u"a/z.txt"_s), "2"); b.rename(t.filePath(u"a/z.txt"_s), u"w.txt"_s); put(t.filePath(u"a/z.txt"_s), "3"); b.undo(); QCOMPARE(get(t.filePath(u"a/z.txt"_s)), "3");
    }
    void searchesDeep() {
        QTemporaryDir t; for (int i = 0; i < 300; ++i) put(t.filePath(u"d%1/plain%2.txt"_s.arg(i % 20).arg(i)), "x"); put(t.filePath(u"d3/more/Find Me.mov"_s), "x");
        Browser b(nullptr, t.path()); b.search(u"find me"_s); QTRY_COMPARE(b.items().size(), 1); b.search(u"plain"_s); QTRY_COMPARE(b.items().size(), 300); b.search({}); QTRY_COMPARE(b.items().size(), 20);
    }
};
QTEST_MAIN(TestZip)
#include "test_zip.moc"
