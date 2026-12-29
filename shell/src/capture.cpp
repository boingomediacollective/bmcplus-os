#include "capture.h"
#include "reel.h"
#include "qwayland-zkde-screencast-unstable-v1.h"
#include <QClipboard>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusUnixFileDescriptor>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QScreen>
#include <QtGui/qscreen_platform.h>
#include <QThread>
#include <QtWaylandClient/QWaylandClientExtension>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

class CastStream : public QObject, public QtWayland::zkde_screencast_stream_unstable_v1 {
    Q_OBJECT
public:
    explicit CastStream(::zkde_screencast_stream_unstable_v1 *s) : QtWayland::zkde_screencast_stream_unstable_v1(s) {}
    ~CastStream() override { close(); }
Q_SIGNALS:
    void ready(uint node);
    void broke();
protected:
    void zkde_screencast_stream_unstable_v1_created(uint32_t node) override { Q_EMIT ready(node); }
    void zkde_screencast_stream_unstable_v1_failed(const QString &why) override { qWarning("recording: %s", qPrintable(why)); Q_EMIT broke(); }
    void zkde_screencast_stream_unstable_v1_closed() override { Q_EMIT broke(); }
};

class CastManager : public QWaylandClientExtensionTemplate<CastManager>, public QtWayland::zkde_screencast_unstable_v1 {
    Q_OBJECT
public:
    CastManager() : QWaylandClientExtensionTemplate(1) { initialize(); }
};

Capture::Capture(QObject *parent) : QObject(parent)
{
    m_clock.setInterval(1000);
    connect(&m_clock, &QTimer::timeout, this, [this] {
        ++m_seconds;
        Q_EMIT changed();
    });
}

Capture::~Capture()
{
    for (QProcess *p : std::as_const(m_sounds))
        p->kill();
}

QString Capture::place(QStandardPaths::StandardLocation where, const QString &folder, const QString &stem, const QString &tail)
{
    const QDir d(QStandardPaths::writableLocation(where) + u'/' + folder);
    d.mkpath(u"."_s);
    const QString name = stem + QDateTime::currentDateTime().toString(u" yyyy-MM-dd HH.mm.ss"_s);
    QString path = d.filePath(name + tail);
    for (int i = 2; QFile::exists(path); ++i)
        path = d.filePath(name + u" (%1)"_s.arg(i) + tail);
    return path;
}

void Capture::screen(bool choose) { ask(u"CaptureActiveScreen"_s, {}, choose, {}); }

void Capture::part(qreal x, qreal y, qreal w, qreal h) { ask(u"CaptureActiveScreen"_s, {}, false, QRectF(x, y, w, h)); }

void Capture::window(const QString &id) { ask(u"CaptureWindow"_s, id, false, {}); }

void Capture::ask(const QString &call, const QString &window, bool choose, const QRectF &part)
{
    int ends[2];
    if (pipe2(ends, O_CLOEXEC) != 0)
        return;
    auto m = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/org/kde/KWin/ScreenShot2"_s, u"org.kde.KWin.ScreenShot2"_s, call);
    if (!window.isEmpty())
        m << window;
    m << QVariantMap{{u"native-resolution"_s, true}, {u"hide-caller-windows"_s, false}, {u"include-decoration"_s, true}, {u"include-shadow"_s, false}}
      << QVariant::fromValue(QDBusUnixFileDescriptor(ends[1]));
    ::close(ends[1]);
    const auto pending = QDBusConnection::sessionBus().asyncCall(m, 8000);
    // The picture's size comes first, then the picture through a pipe. Qt keeps its own copy of the
    // other end open, so the pipe never says it is done: read exactly as much as was promised.
    auto *w = new QDBusPendingCallWatcher(pending, this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, fd = ends[0], choose, part] {
        w->deleteLater();
        const QDBusPendingReply<QVariantMap> r = *w;
        const QVariantMap about = r.isError() ? QVariantMap() : r.value();
        const qint64 size = qint64(about.value(u"stride"_s).toInt()) * about.value(u"height"_s).toInt();
        if (size <= 0 || size > (1 << 29)) {
            ::close(fd);
            qWarning("screenshot: %s", qPrintable(r.error().message()));
            Q_EMIT failed(tr("The screenshot didn’t work."));
            return;
        }
        read(fd, size, about, choose, part);
    });
}

// Beside the desktop, never in it.
void Capture::read(int fd, qint64 size, const QVariantMap &about, bool choose, const QRectF &part)
{
    auto bytes = std::make_shared<QByteArray>();
    auto *reader = QThread::create([bytes, fd, size] {
        bytes->resize(size);
        qint64 have = 0;
        pollfd ready{fd, POLLIN, 0};
        while (have < size && poll(&ready, 1, 4000) > 0) {
            const ssize_t n = ::read(fd, bytes->data() + have, size - have);
            if (n <= 0)
                break;
            have += n;
        }
        ::close(fd);
        bytes->truncate(have);
    });
    connect(reader, &QThread::finished, this, [this, bytes, reader, about, choose, part] {
        reader->deleteLater();
        const int w = about.value(u"width"_s).toInt(), h = about.value(u"height"_s).toInt(), stride = about.value(u"stride"_s).toInt();
        const auto format = QImage::Format(about.value(u"format"_s).toInt());
        if (w <= 0 || h <= 0 || stride <= 0 || format <= QImage::Format_Invalid || format >= QImage::NImageFormats || bytes->size() < qsizetype(stride) * h) {
            Q_EMIT failed(tr("The screenshot didn’t work."));
            return;
        }
        const QImage img = QImage(reinterpret_cast<const uchar *>(bytes->constData()), w, h, stride, format).convertToFormat(QImage::Format_RGB32);
        if (!choose) {
            save(part.isEmpty() ? img : img.copy(pixels(img.size(), part)));
            return;
        }
        m_shot = img;
        const QString file = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + u"/bmc-shot-%1.bmp"_s.arg(QDateTime::currentMSecsSinceEpoch());
        if (img.save(file))
            Q_EMIT choosing(file);
    });
    reader->start();
}

QRect Capture::pixels(const QSize &whole, const QRectF &part)
{
    return QRectF(part.x() * whole.width(), part.y() * whole.height(), part.width() * whole.width(), part.height() * whole.height()).toAlignedRect() & QRect(QPoint(), whole);
}

void Capture::keep(qreal x, qreal y, qreal w, qreal h)
{
    if (m_shot.isNull())
        return;
    const QRect r = pixels(m_shot.size(), QRectF(x, y, w, h));
    const QImage part = r.width() > 3 && r.height() > 3 ? m_shot.copy(r) : QImage();
    forget();
    if (!part.isNull())
        save(part);
}

void Capture::forget()
{
    m_shot = {};
    QDir run(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation));
    for (const QString &f : run.entryList({u"bmc-shot-*.bmp"_s}))
        run.remove(f);
}

void Capture::save(const QImage &img)
{
    const QString path = place(QStandardPaths::PicturesLocation, u"Screenshots"_s, u"Screenshot"_s, u".png"_s);
    if (auto *board = QGuiApplication::clipboard())
        board->setImage(img);
    auto good = std::make_shared<bool>(false);
    auto *writer = QThread::create([img, path, good] { *good = img.save(path); });
    connect(writer, &QThread::finished, this, [this, writer, path, good] {
        writer->deleteLater();
        *good ? Q_EMIT saved(path, false) : Q_EMIT failed(tr("There isn’t enough room to save the screenshot."));
    });
    writer->start();
}

void Capture::record(const QVariantMap &what, bool sound, const QString &mic)
{
    if (m_state != Off)
        return;
    const QString window = what.value(u"window"_s).toString();
    const QRectF part(what.value(u"x"_s).toReal(), what.value(u"y"_s).toReal(), what.value(u"w"_s).toReal(), what.value(u"h"_s).toReal());
    const auto screens = QGuiApplication::screens();
    auto *way = screens.value(what.value(u"screen"_s).toInt(), QGuiApplication::primaryScreen())->nativeInterface<QNativeInterface::QWaylandScreen>();
    if (!m_casts)
        m_casts = std::make_unique<CastManager>();
    if (!way || !m_casts->isActive()) {
        Q_EMIT failed(tr("Screen recording isn’t available right now."));
        return;
    }
    m_state = Starting;
    m_work = std::make_unique<QTemporaryDir>(QStandardPaths::writableLocation(QStandardPaths::MoviesLocation) + u"/.recording-XXXXXX"_s);
    constexpr int withPointer = 2;
    m_cast = std::make_unique<CastStream>(window.isEmpty() ? m_casts->stream_output(way->output(), withPointer) : m_casts->stream_window(window, withPointer));
    connect(m_cast.get(), &CastStream::broke, this, [this] {
        if (m_state == On)   // the window was closed: keep what there is
            stopRecording();
        else if (m_state == Starting)
            giveUp(tr("Screen recording couldn’t start."));
    }, Qt::QueuedConnection);
    QTimer::singleShot(10000, m_cast.get(), [this] {
        if (m_state == Starting)
            giveUp(tr("Screen recording couldn’t start."));
    });
    connect(m_cast.get(), &CastStream::ready, this, [this, part, sound, mic](uint node) {
        m_reel = std::make_unique<Reel>();
        connect(m_reel.get(), &Reel::rolling, this, [this, sound, mic] { begin(sound, mic); });
        connect(m_reel.get(), &Reel::finished, this, [this](bool good) {
            if (m_state == Starting)
                giveUp(tr("Screen recording couldn’t start."));
            else if (good)
                finish();
            else
                giveUp(tr("The recording couldn’t be saved."));
        }, Qt::QueuedConnection);
        m_reel->start(node, part, m_work->filePath(u"video.mkv"_s));
    }, Qt::QueuedConnection);
}

void Capture::begin(bool sound, const QString &mic)
{
    if (m_state != Starting)
        return;
    // Sound and microphone stay on their own tracks, so either can be turned down later.
    const auto listen = [this](const QString &file, const QStringList &extra) {
        auto *p = new QProcess(this);
        p->start(u"pw-record"_s, QStringList{u"--rate"_s, u"48000"_s} + extra + QStringList{m_work->filePath(file)});
        m_sounds << p;
    };
    if (sound)
        listen(u"sound.wav"_s, {u"-P"_s, u"{ stream.capture.sink = true }"_s});
    if (!mic.isEmpty())
        listen(u"mic.wav"_s, mic == u"default" ? QStringList() : QStringList{u"--target"_s, mic});
    m_seconds = 0;
    m_state = On;
    m_clock.start();
    Q_EMIT changed();
}

// Back to rest. Never called from inside the reel or the stream it throws away.
void Capture::giveUp(const QString &why)
{
    qWarning("recording: gave up: %s", qPrintable(why));
    for (QProcess *p : std::as_const(m_sounds)) {
        p->kill();
        p->deleteLater();
    }
    m_sounds.clear();
    m_clock.stop();
    if (m_reel) {
        m_reel->disconnect(this);
        m_reel.release()->deleteLater();
    }
    if (m_cast) {
        m_cast->disconnect(this);
        m_cast.release()->deleteLater();
    }
    m_work.reset();
    m_state = Off;
    Q_EMIT changed();
    if (!why.isEmpty())
        Q_EMIT failed(why);
}

void Capture::stopRecording()
{
    if (m_state != On)
        return;
    m_state = Finishing;
    m_clock.stop();
    for (QProcess *p : std::as_const(m_sounds))
        if (p->processId() > 0)
            ::kill(pid_t(p->processId()), SIGINT);   // lets it finish the file
    m_reel->stop();
    Q_EMIT changed();
}

void Capture::finish()
{
    if (m_state != Finishing || !m_reel)
        return;
    for (QProcess *p : std::as_const(m_sounds)) {
        if (!p->waitForFinished(1500))
            p->kill();
        p->deleteLater();
    }
    m_sounds.clear();
    if (!m_reel->sawPicture())
        qWarning("recording: every frame was black");
    m_reel->disconnect(this);
    m_reel.release()->deleteLater();
    m_cast.reset();

    QStringList in{u"-i"_s, m_work->filePath(u"video.mkv"_s)}, map{u"-map"_s, u"0:v"_s};
    int n = 1, track = 0;
    for (const auto &[file, title] : {std::pair{u"sound.wav"_s, u"Computer sound"_s}, std::pair{u"mic.wav"_s, u"Microphone"_s}})
        if (QFileInfo(m_work->filePath(file)).size() > 4096) {
            in << u"-i"_s << m_work->filePath(file);
            map << u"-map"_s << u"%1:a"_s.arg(n++) << u"-metadata:s:a:%1"_s.arg(track++) << u"title="_s + title;
        }
    const QString path = place(QStandardPaths::MoviesLocation, u"Recordings"_s, u"Recording"_s, u".mp4"_s);
    auto *join = new QProcess(this);
    connect(join, &QProcess::finished, this, [this, join, path](int code) {
        join->deleteLater();
        const bool good = code == 0 && QFileInfo(path).size() > 0;
        m_work.reset();
        m_state = Off;
        Q_EMIT changed();
        good ? Q_EMIT saved(path, true) : Q_EMIT failed(tr("The recording couldn’t be saved."));
    });
    connect(join, &QProcess::errorOccurred, this, [this, join](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        join->deleteLater();
        m_state = Off;
        Q_EMIT changed();
        Q_EMIT failed(tr("The recording couldn’t be saved."));
    });
    join->start(u"ffmpeg"_s, QStringList{u"-nostdin"_s, u"-loglevel"_s, u"error"_s, u"-y"_s} + in + map
                                 + QStringList{u"-c:v"_s, u"copy"_s, u"-c:a"_s, u"aac"_s, u"-b:a"_s, u"192k"_s, u"-movflags"_s, u"+faststart"_s, path});
}

#include "capture.moc"
