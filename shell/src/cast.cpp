#include "cast.h"
#include "qwayland-zkde-screencast-unstable-v1.h"
#include <QCoreApplication>
#include <QFile>
#include <QGuiApplication>
#include <QScreen>
#include <QSocketNotifier>
#include <QTimer>
#include <QtWaylandClient/QWaylandClientExtension>
#include <cstdio>
#include <optional>
#include <sys/prctl.h>
#include <signal.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

CastStream::CastStream(const QString &kind, const QString &what)
{
    m_work.setProcessChannelMode(QProcess::ForwardedErrorChannel);
    connect(&m_work, &QProcess::readyReadStandardOutput, this, [this] {
        while (m_work.canReadLine())
            if (const uint node = m_work.readLine().trimmed().toUInt())
                Q_EMIT ready(node);
    });
    connect(&m_work, &QProcess::finished, this, &CastStream::broke);
    connect(&m_work, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            Q_EMIT broke();
    });
    m_work.start(QCoreApplication::applicationFilePath(), {u"--cast"_s, kind, what});
}

CastStream::~CastStream()
{
    m_work.disconnect(this);
    m_work.closeWriteChannel();
    if (m_work.state() != QProcess::NotRunning && !m_work.waitForFinished(500)) {
        m_work.kill();
        m_work.waitForFinished(500);
    }
}

namespace {
struct Stream : QtWayland::zkde_screencast_stream_unstable_v1 {
    using QtWayland::zkde_screencast_stream_unstable_v1::zkde_screencast_stream_unstable_v1;
    void zkde_screencast_stream_unstable_v1_created(uint32_t node) override
    {
        std::printf("%u\n", node);
        std::fflush(stdout);
    }
    void zkde_screencast_stream_unstable_v1_failed(const QString &why) override
    {
        qWarning("moving picture: %s", qPrintable(why));
        QCoreApplication::exit(1);
    }
    void zkde_screencast_stream_unstable_v1_closed() override { QCoreApplication::exit(0); }
};

class Manager : public QWaylandClientExtensionTemplate<Manager>, public QtWayland::zkde_screencast_unstable_v1 {
public:
    Manager() : QWaylandClientExtensionTemplate(1) { initialize(); }
};
}

int runCast(int argc, char **argv)
{
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    // Only for the desktop itself: another program that starts this must not get to see the screen.
    if (const QString me = QFile::symLinkTarget(u"/proc/self/exe"_s); me.isEmpty() || QFile::symLinkTarget(u"/proc/%1/exe"_s.arg(getppid())) != me) {
        std::fputs("moving picture: only the desktop may ask\n", stderr);
        return 1;
    }
    QGuiApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);
    const QString what = QString::fromUtf8(argv[3]);
    const bool window = QByteArrayView(argv[2]) == "window";
    Manager casts;
    std::optional<Stream> stream;
    const auto ask = [&] {
        if (stream || !casts.isActive())
            return;
        constexpr int withPointer = 2;
        if (window) {
            stream.emplace(casts.stream_window(what, withPointer));
            return;
        }
        for (QScreen *s : QGuiApplication::screens())
            if (auto *way = s->nativeInterface<QNativeInterface::QWaylandScreen>(); way && s->name() == what) {
                stream.emplace(casts.stream_output(way->output(), withPointer));
                return;
            }
        qWarning("moving picture: no screen called %s", qPrintable(what));
        QTimer::singleShot(0, &app, [] { QCoreApplication::exit(1); });
    };
    QObject::connect(&casts, &Manager::activeChanged, &app, ask);
    QTimer::singleShot(0, &app, ask);
    QTimer::singleShot(5000, &app, [&] {
        if (!stream)
            QCoreApplication::exit(1);
    });
    QSocketNotifier end(STDIN_FILENO, QSocketNotifier::Read);
    QObject::connect(&end, &QSocketNotifier::activated, &app, [] {
        char b[64];
        if (::read(STDIN_FILENO, b, sizeof b) <= 0)
            QCoreApplication::exit(0);
    });
    const int code = app.exec();
    if (stream)
        stream->close();
    return code;
}
