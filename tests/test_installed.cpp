#include "installed.h"
#include "programs.h"
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestInstalled : public QObject {
    Q_OBJECT
    static void put(const QString &path, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text);
    }
private Q_SLOTS:
    void wordsOfACommand()
    {
        QCOMPARE(Installed::words(u"/usr/bin/flatpak run --command=krita --file-forwarding org.kde.krita @@u %U @@"_s),
                 QStringList({u"/usr/bin/flatpak"_s, u"run"_s, u"--command=krita"_s, u"--file-forwarding"_s, u"org.kde.krita"_s}));
        QCOMPARE(Installed::words(uR"(wine "C:\\\\Program Files\\\\Adobe\\\\Photoshop.exe" 100%%)"_s),
                 QStringList({u"wine"_s, uR"(C:\Program Files\Adobe\Photoshop.exe)"_s, u"100%"_s}));
        QCOMPARE(Installed::words(u"app \"\" x"_s), QStringList({u"app"_s, QString(), u"x"_s}));
        QVERIFY(Installed::words(u"app \"never closed"_s).isEmpty());
        QVERIFY(Installed::words({}).isEmpty());
    }
    void readsWhatInstallersLeave()
    {
        QTemporaryDir t;
        const QString own = t.filePath(u"applications"_s), pak = t.filePath(u"flatpak/exports/share/applications"_s);
        put(own + u"/bmcwin-adobe-photoshop.desktop"_s, "[Desktop Entry]\nType=Application\nName=Adobe Photoshop 2023\nExec=bmc-windows run adobe\nIcon=/none.png\nStartupWMClass=Photoshop.exe\nX-BMC-Windows=adobe\n");
        put(pak + u"/com.obsproject.Studio.desktop"_s, "[Desktop Entry]\nType=Application\nName=OBS Studio\nExec=flatpak run com.obsproject.Studio\nIcon=com.obsproject.Studio\nX-Flatpak=com.obsproject.Studio\n[Desktop Action new]\nName=Wrong\n");
        put(t.filePath(u"flatpak/exports/share/icons/hicolor/128x128/apps/com.obsproject.Studio.png"_s), "x");
        put(pak + u"/org.office.writer.desktop"_s, "[Desktop Entry]\nType=Application\nName=Writer\nExec=flatpak run org.office\nStartupWMClass=photoshop.exe\nX-Flatpak=org.office\n");
        put(own + u"/hidden.desktop"_s, "[Desktop Entry]\nType=Application\nName=H\nExec=h\nNoDisplay=true\n");
        put(own + u"/broken.desktop"_s, "\xff\xfe nonsense");
        put(own + u"/link.desktop"_s, "[Desktop Entry]\nType=Link\nName=L\nURL=https://x\n");
        const auto all = Installed::read({own, pak, t.filePath(u"nothing"_s)});
        QCOMPARE(all.size(), 3);
        QCOMPARE(all[0].id, u"photoshop"_s);
        QCOMPARE(all[0].windows, u"adobe"_s);
        QCOMPARE(all[0].file, u"bmcwin-adobe-photoshop"_s);
        QVERIFY(all[0].icon.isEmpty());
        QCOMPARE(all[1].id, u"obs"_s);
        QCOMPARE(all[1].name, u"OBS Studio"_s);
        QVERIFY(all[1].icon.endsWith(u"com.obsproject.Studio.png"_s));
        QVERIFY(all[1].main);
        QVERIFY(!all[2].main);
        // Without the real one there, an app from the store still can't pass itself off as it.
        QCOMPARE(Installed::read({pak}).last().id, u"org.office.writer"_s);
    }
    void newAppsAreNoticed()
    {
        QTemporaryDir t;
        qputenv("XDG_DATA_HOME", t.path().toUtf8());
        Programs p;
        QSignalSpy news(&p, &Programs::arrived);
        QVERIFY(!p.has(u"org.x.App"_s));
        put(t.filePath(u"applications/org.x.App.desktop"_s), "[Desktop Entry]\nType=Application\nName=X\nExec=true\n");
        QVERIFY(news.wait(4000));
        QCOMPARE(news.first().at(0).toString(), u"org.x.App"_s);
        QVERIFY(p.has(u"org.x.App"_s));
        QFile::remove(t.filePath(u"applications/org.x.App.desktop"_s));
        QTRY_VERIFY(!p.has(u"org.x.App"_s));
        QCOMPARE(news.size(), 1);
    }
};
QTEST_GUILESS_MAIN(TestInstalled)
#include "test_installed.moc"
