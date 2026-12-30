#include "windows.h"
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtEndian>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestWindows : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QString put(const QString &name, const QByteArray &body)
    {
        QFile f(m_dir.filePath(name));
        if (!f.open(QIODevice::WriteOnly))
            qFatal("no file");
        f.write(body);
        return f.fileName();
    }
    static QByteArray program(quint16 machine)
    {
        QByteArray b(70, 0);
        b.replace(0, 2, "MZ");
        b[60] = 64;
        b.replace(64, 4, QByteArray("PE\0\0", 4));
        qToLittleEndian(machine, b.data() + 68);
        return b;
    }
    QString helper(const QByteArray &body)
    {
        const QString p = put(u"helper"_s, "#!/bin/sh\n" + body);
        QFile::setPermissions(p, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        return p;
    }
private Q_SLOTS:
    void init()
    {
        QCoreApplication::setOrganizationName(u"BMCtest"_s);
        qputenv("XDG_CONFIG_HOME", m_dir.path().toUtf8());
        QSettings().clear();
    }
    void sortsOutFiles()
    {
        Windows w(nullptr, helper("exit 0"));
        QCOMPARE(w.problemWith(put(u"a.exe"_s, program(0x8664))), QString());
        QCOMPARE(w.problemWith(put(u"b.exe"_s, program(0x14c))), QString());
        QVERIFY(w.problemWith(put(u"c.exe"_s, program(0xaa64))).contains(u"ARM"_s));
        QVERIFY(!w.problemWith(put(u"d.exe"_s, "<html>not found</html>")).isEmpty());
        QVERIFY(!w.problemWith(put(u"e.exe"_s, {})).isEmpty());
        QVERIFY(!w.problemWith(put(u"f.msi"_s, "nope")).isEmpty());
        QCOMPARE(w.problemWith(put(u"g.msi"_s, "\xd0\xcf\x11\xe0rest")), QString());
        QVERIFY(!w.problemWith(m_dir.filePath(u"gone.exe"_s)).isEmpty());
    }
    void asksOnceForEachFile()
    {
        const QString exe = put(u"my app.exe"_s, program(0x8664));
        Windows w(nullptr, helper("echo \"$2\" > \"$0.ran\"; echo installed bmcwin-my-app-my-app My App; echo failed Too bad."));
        QSignalSpy ask(&w, &Windows::ask), installed(&w, &Windows::installed), failed(&w, &Windows::failed), running(&w, &Windows::runningChanged);
        w.run(exe);
        QCOMPARE(ask.count(), 1);
        QVERIFY(!QFile::exists(m_dir.filePath(u"helper.ran"_s)));
        w.trust(exe);
        QTRY_COMPARE(running.count(), 2);
        QCOMPARE(installed.first().at(1).toStringList(), QStringList{u"My App"_s});
        QCOMPARE(failed.first().at(1).toString(), u"Too bad."_s);
        QCOMPARE(w.running(), 0);
        QFile ran(m_dir.filePath(u"helper.ran"_s));
        QVERIFY(ran.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(ran.readAll()).trimmed(), QFileInfo(exe).canonicalFilePath());

        Windows later(nullptr, m_dir.filePath(u"helper"_s));   // remembered
        QSignalSpy again(&later, &Windows::ask), done(&later, &Windows::runningChanged);
        later.run(exe);
        QCOMPARE(again.count(), 0);
        QTRY_COMPARE(done.count(), 2);
        put(u"my app.exe"_s, program(0x14c) + "changed");      // a changed file is a new file
        later.run(exe);
        QCOMPARE(again.count(), 1);
    }
    void saysSoWithoutTheLayer()
    {
        Windows w(nullptr, m_dir.filePath(u"missing"_s));
        QSignalSpy failed(&w, &Windows::failed);
        QVERIFY(!w.available());
        w.run(put(u"a.exe"_s, program(0x8664)));
        QCOMPARE(failed.count(), 1);
    }
};
QTEST_GUILESS_MAIN(TestWindows)
#include "test_windows.moc"
