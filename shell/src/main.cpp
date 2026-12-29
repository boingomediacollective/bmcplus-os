#include "account.h"
#include "audio.h"
#include "browser.h"
#include "capture.h"
#include "desk.h"
#include "drives.h"
#include "files.h"
#include "glow.h"
#include "glyphs.h"
#include "network.h"
#include "programs.h"
#include "session.h"
#include "share.h"
#include "system.h"
#include "toolbox.h"
#include <QFontDatabase>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>

using namespace Qt::StringLiterals;

int main(int argc, char **argv)
{
    QCoreApplication::setOrganizationName(u"BMC"_s);
    QCoreApplication::setApplicationName(u"shell"_s);
    QGuiApplication::setDesktopFileName(u"tv.bmcplus.shell"_s);
    QQuickWindow::setDefaultAlphaBuffer(true);
    QGuiApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);
    QQuickStyle::setStyle(u"Basic"_s);

    const QString brand = qEnvironmentVariable("BMC_BRAND", u"/usr/share/bmcplus"_s);
    for (const char *w : {"Regular", "Medium", "SemiBold"})
        QFontDatabase::addApplicationFont(brand + u"/fonts/Geist-%1.ttf"_s.arg(QLatin1StringView(w)));
    QFont font(u"Geist"_s);
    font.setPixelSize(14);
    font.setHintingPreference(QFont::PreferNoHinting);
    app.setFont(font);

    Account account;
    Session session;
    System system;
    Network network;
    Audio audio;
    Desk desk;
    Files files;
    Programs programs;
    programs.connectWindows();
    Toolbox toolbox(&programs);
    Share share(&programs);
    Drives drives;
    Capture capture;
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Account", &account);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Session", &session);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Sys", &system);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Net", &network);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Audio", &audio);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Desk", &desk);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Files", &files);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Programs", &programs);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Toolbox", &toolbox);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Share", &share);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Drives", &drives);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Capture", &capture);
    qmlRegisterType<Browser>("BMC.System", 1, 0, "Browser");

    QQmlApplicationEngine engine;
    engine.addImageProvider(u"glyph"_s, new Glyphs);
    engine.addImageProvider(u"glow"_s, new Glow);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); },
                     Qt::QueuedConnection);
    engine.loadFromModule("BMC", "Main");
    return app.exec();
}
