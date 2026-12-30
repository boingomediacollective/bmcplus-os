#include "cast.h"
#include "account.h"
#include "alarms.h"
#include "appcare.h"
#include "audio.h"
#include "blue.h"
#include "browser.h"
#include "capture.h"
#include "cards.h"
#include "dates.h"
#include "care.h"
#include "clips.h"
#include "desk.h"
#include "disks.h"
#include "drives.h"
#include "files.h"
#include "fontbox.h"
#include "games.h"
#include "glow.h"
#include "glyphs.h"
#include "health.h"
#include "hub.h"
#include "laptop.h"
#include "guard.h"
#include "links.h"
#include "lost.h"
#include "machine.h"
#include "mailbox.h"
#include "mixer.h"
#include "network.h"
#include "notebook.h"
#include "phones.h"
#include "playing.h"
#include "posts.h"
#include "prefs.h"
#include "printers.h"
#include "programs.h"
#include "relay.h"
#include "rest.h"
#include "screens.h"
#include "session.h"
#include "shared.h"
#include "share.h"
#include "spaces.h"
#include "store.h"
#include "system.h"
#include "talk.h"
#include "windows.h"
#include "tasks.h"
#include "toolbox.h"
#include "voice.h"
#include "tuner.h"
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
    if (argc == 4 && QByteArrayView(argv[1]) == "--cast")
        return runCast(argc, argv);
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
    // The camera's videos are made by the processor. Small graphics chips make broken ones without saying so.
    if (!qEnvironmentVariableIsSet("QT_FFMPEG_ENCODING_HW_DEVICE_TYPES"))
        qputenv("QT_FFMPEG_ENCODING_HW_DEVICE_TYPES", ",");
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

    Prefs prefs(greeting);   // the lock screen reads the same choices, and may not change them
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Pref", &prefs);
    Account account;
    System system(greeting);
    Audio audio;
    Desk desk(greeting);
    Files files;
    Programs programs;
    if (!greeting)
        programs.connectWindows();
    Capture capture;
    Laptop laptop;
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Account", &account);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Sys", &system);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Audio", &audio);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Desk", &desk);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Files", &files);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Pref", &prefs);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Programs", &programs);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Capture", &capture);
    qmlRegisterSingletonInstance("BMC.System", 1, 0, "Laptop", &laptop);
    // Parts the lock screen has no use for stay out of it. New parts register here too.
    std::optional<Session> session;
    std::optional<Lost> lost;
    std::optional<Health> health;
    std::optional<Network> network;
    std::optional<Drives> drives;
    std::optional<Hub> hub;
    std::optional<Windows> windows;
    std::optional<Shared> shared;
    std::optional<Toolbox> toolbox;
    std::optional<Share> share;
    std::optional<Guard> guard;
    std::optional<Alarms> alarms;
    std::optional<Dates> dates;
    std::optional<Tasks> tasks;
    QTimer remind;
    std::optional<Care> care;
    // What Settings changes. Pref holds the choices; these carry them out.
    std::optional<Tuner> tuner;
    std::optional<Rest> rest;
    std::optional<Screens> screens;
    std::optional<Mixer> mixer;
    std::optional<Blue> blue;
    std::optional<Links> links;
    std::optional<Store> store;
    std::optional<AppCare> appCare;
    std::optional<Printers> printers;
    std::optional<Machine> machine;
    std::optional<Posts> posts;
    std::optional<Phones> phones;
    std::optional<Playing> playing;
    std::optional<Talk> talk;
    std::optional<Spaces> spaces;
    std::optional<Clips> clips;
    std::optional<Cards> cards;
    std::optional<Games> games;
    if (greeting) {   // a lost laptop opens with a founder's sign-in, which may need Wi-Fi first
        qmlRegisterSingletonType<Network>("BMC.System", 1, 0, "Net", [](QQmlEngine *, QJSEngine *) -> QObject * { return new Network; });
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Lost", &lost.emplace());
    }
    if (!greeting) {
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Session", &session.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Lost", &lost.emplace(&*session));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Health", &health.emplace(&*lost));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Net", &network.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Drives", &drives.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Hub", &hub.emplace(&*session));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Windows", &windows.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Shared", &shared.emplace(&*session));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Toolbox", &toolbox.emplace(&programs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Share", &share.emplace(&programs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Guard", &guard.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Alarms", &alarms.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Dates", &dates.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Tasks", &tasks.emplace(&programs));
        QObject::connect(&system, &System::wokeUp, &*alarms, &Alarms::check);
        // The calendar's reminders ring through the same clock, a week at a time.
        const auto feed = [&alarms, &dates] {
            const QDateTime now = QDateTime::currentDateTime();
            alarms->setReminders(dates->reminders(now, now.addDays(7)));
        };
        QObject::connect(&*dates, &Dates::changed, &*alarms, feed);
        QObject::connect(&remind, &QTimer::timeout, &*alarms, feed);
        remind.start(6 * 3600 * 1000);
        feed();
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Care", &care.emplace(&programs, &*share, &system));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Tune", &tuner.emplace(&prefs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Rest", &rest.emplace(&prefs, &system));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Screens", &screens.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Mixer", &mixer.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Blue", &blue.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Links", &links.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Store", &store.emplace(&prefs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "AppCare", &appCare.emplace(&programs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Printers", &printers.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Machine", &machine.emplace(&prefs));
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Posts", &posts.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Phones", &phones.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Playing", &playing.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Talk", &talk.emplace(&*session));
        talk->connectInput();
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Spaces", &spaces.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Clips", &clips.emplace());
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Cards", &cards.emplace());
    }
    if (!greeting) {
        const QVariantMap parts = system.property("hardware").toMap();
        qmlRegisterSingletonInstance("BMC.System", 1, 0, "Games", &games.emplace(parts[u"graphics"_s].toString(), parts[u"memory"_s].toDouble(), Readings().hasAvx()));
    }
    qmlRegisterType<Browser>("BMC.System", 1, 0, "Browser");
    qmlRegisterType<NoteBook>("BMC.System", 1, 0, "NoteBook");
    qmlRegisterType<FontBox>("BMC.System", 1, 0, "FontBox");
    qmlRegisterType<Disks>("BMC.System", 1, 0, "Disks");
    qmlRegisterType<MailBox>("BMC.System", 1, 0, "MailBox");
    qmlRegisterType<Voice>("BMC.System", 1, 0, "Voice");
    qmlRegisterType<Relay>("BMC.System", 1, 0, "Relay");
    qmlRegisterType<TalkView>("BMC.System", 1, 0, "TalkView");

    QQmlApplicationEngine engine;
    engine.addImageProvider(u"glyph"_s, new Glyphs);
    engine.addImageProvider(u"glow"_s, new Glow);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); },
                     Qt::QueuedConnection);
    engine.loadFromModule("BMC", greeting ? "Greeter" : "Main");
    return app.exec();
}
