#include "account.h"
#include "audio.h"
#include "blue.h"
#include "browser.h"
#include "capture.h"
#include "care.h"
#include "desk.h"
#include "drives.h"
#include "files.h"
#include "games.h"
#include "glow.h"
#include "glyphs.h"
#include "links.h"
#include "mixer.h"
#include "network.h"
#include "playing.h"
#include "prefs.h"
#include "programs.h"
#include "relay.h"
#include "screens.h"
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
#include <optional>
#include <sys/prctl.h>

using namespace Qt::StringLiterals;

int main(int argc, char **argv)
{
    // The window manager starts this same program as the lock screen, under its own name.
    const bool greeting = QByteArrayView(argv[0]).endsWith("kscreenlocker_greet");
#ifdef PR_SET_DUMPABLE
    if (greeting)
        prctl(PR_SET_DUMPABLE, 0);   // no other program may look inside while a PIN is typed
#endif
    if (greeting)
        qunsetenv("QT_WAYLAND_RECONNECT");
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
    System system(greeting);
    Audio audio;
    Desk desk(greeting);
    Files files;
    Prefs prefs(greeting);
    Programs programs;
    if (!greeting)
        programs.connectWindows();
    Capture capture;
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Account", &account);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Sys", &system);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Audio", &audio);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Desk", &desk);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Files", &files);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Pref", &prefs);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Programs", &programs);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Capture", &capture);
    // Parts the lock screen has no use for stay out of it. New parts register here too.
    std::optional<Session> session;
    std::optional<Network> network;
    std::optional<Drives> drives;
    std::optional<Toolbox> toolbox;
    std::optional<Share> share;
    std::optional<Care> care;
    std::optional<Games> games;
    std::optional<Blue> blue;
    std::optional<Links> links;
    std::optional<Mixer> mixer;
    std::optional<Screens> screens;
    std::optional<Playing> playing;
    if (!greeting) {
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Session", &session.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Net", &network.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Drives", &drives.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Toolbox", &toolbox.emplace(&programs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Share", &share.emplace(&programs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Care", &care.emplace(&programs, &*share, &system));
        const QVariantMap parts = system.property("hardware").toMap();
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Games", &games.emplace(parts[u"graphics"_s].toString(), parts[u"memory"_s].toDouble(), Readings().hasAvx()));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Blue", &blue.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Links", &links.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Mixer", &mixer.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Screens", &screens.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Playing", &playing.emplace());
    }
    qmlRegisterType<Browser>("BMC.System", 1, 0, "Browser");
    qmlRegisterType<Relay>("BMC.System", 1, 0, "Relay");

    QQmlApplicationEngine engine;
    engine.addImageProvider(u"glyph"_s, new Glyphs);
    engine.addImageProvider(u"glow"_s, new Glow);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); },
                     Qt::QueuedConnection);
    engine.loadFromModule("BMC", greeting ? "Greeter" : "Main");
    return app.exec();
}
