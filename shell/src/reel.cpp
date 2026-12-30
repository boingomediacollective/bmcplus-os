#include "reel.h"
#include <QImage>
#include <QThread>
#include <QTimer>
#include <condition_variable>
#include <fcntl.h>
#include <mutex>
#include <pipewire/pipewire.h>
#include <signal.h>
#include <spa/param/buffers-types.h>
#include <spa/param/video/format-utils.h>
#include <thread>
#include <unistd.h>

using namespace Qt::StringLiterals;

struct ReelWorks {
    Reel *reel = nullptr;
    pw_thread_loop *loop = nullptr;
    pw_context *context = nullptr;
    pw_core *core = nullptr;
    pw_stream *stream = nullptr;
    spa_hook hook{};
    QRectF part;
    QSize whole;              // the picture right now
    bool redFirst = false;    // red and blue swapped
    QSize size;               // the file, settled once

    std::mutex lock;
    std::condition_variable wake;
    QByteArray next;          // newest frame, not written yet
    bool fresh = false, over = false, any = false, light = false;
    std::thread hand;

    void take(const uint8_t *from, int stride);
    void write(int fd);
};

QRect Reel::piece(const QSize &whole, const QRectF &part)
{
    const QRect all(QPoint(), whole);
    QRect r = part.isEmpty() ? all : QRectF(part.x() * whole.width(), part.y() * whole.height(), part.width() * whole.width(), part.height() * whole.height()).toRect() & all;
    r.setSize({qMax(16, r.width() & ~1), qMax(16, r.height() & ~1)});
    if (r.right() >= whole.width())
        r.moveLeft(qMax(0, whole.width() - r.width()));
    if (r.bottom() >= whole.height())
        r.moveTop(qMax(0, whole.height() - r.height()));
    return r;
}

namespace {
void onFormat(void *data, uint32_t id, const spa_pod *param)
{
    auto *d = static_cast<ReelWorks *>(data);
    spa_video_info_raw info{};
    if (!param || id != SPA_PARAM_Format || spa_format_video_raw_parse(param, &info) < 0)
        return;
    d->whole = {int(info.size.width), int(info.size.height)};
    d->redFirst = info.format == SPA_VIDEO_FORMAT_RGBx || info.format == SPA_VIDEO_FORMAT_RGBA;
    uint8_t room[512];
    spa_pod_builder b = SPA_POD_BUILDER_INIT(room, sizeof room);
    const auto *want = static_cast<const spa_pod *>(spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
        SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(4, 2, 8),
        SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int((1 << SPA_DATA_MemPtr) | (1 << SPA_DATA_MemFd))));
    pw_stream_update_params(d->stream, &want, 1);
    if (d->size.isEmpty()) {
        d->size = Reel::piece(d->whole, d->part).size();
        Q_EMIT d->reel->sized(d->size);
    }
}

void onFrame(void *data)
{
    auto *d = static_cast<ReelWorks *>(data);
    pw_buffer *b = nullptr;
    while (pw_buffer *later = pw_stream_dequeue_buffer(d->stream)) {   // only the newest matters
        if (b)
            pw_stream_queue_buffer(d->stream, b);
        b = later;
    }
    if (!b)
        return;
    const spa_data &s = b->buffer->datas[0];
    if (s.data && s.chunk->size && !(s.chunk->flags & SPA_CHUNK_FLAG_CORRUPTED) && s.chunk->stride > 0
        && s.chunk->offset + size_t(s.chunk->stride) * d->whole.height() <= s.maxsize)
        d->take(static_cast<const uint8_t *>(s.data) + s.chunk->offset, s.chunk->stride);
    pw_stream_queue_buffer(d->stream, b);
}

void onState(void *data, pw_stream_state, pw_stream_state now, const char *why)
{
    if (now == PW_STREAM_STATE_ERROR) {
        qWarning("recording: %s", why ? why : "the picture stopped");
        QMetaObject::invokeMethod(static_cast<ReelWorks *>(data)->reel, &Reel::stop, Qt::QueuedConnection);
    }
}

const pw_stream_events kEvents = [] {
    pw_stream_events e{};
    e.version = PW_VERSION_STREAM_EVENTS;
    e.state_changed = onState;
    e.param_changed = onFormat;
    e.process = onFrame;
    return e;
}();
}

void ReelWorks::take(const uint8_t *from, int stride)
{
    const QRect r = Reel::piece(whole, part);
    // A window that changed size is kept at the size it began with.
    const int w = qMin(r.width(), size.width()), h = qMin(r.height(), size.height());
    if (stride < (r.x() + w) * 4)
        return;
    {
        std::lock_guard hold(lock);
        const qsizetype line = qsizetype(size.width()) * 4;
        next.resize(line * size.height());
        if (w < size.width() || h < size.height())
            next.fill(0);
        for (int y = 0; y < h; ++y) {
            const uint8_t *src = from + qsizetype(r.y() + y) * stride + r.x() * 4;
            auto *out = reinterpret_cast<uint8_t *>(next.data()) + y * line;
            if (redFirst)
                for (int x = 0; x < w * 4; x += 4) {
                    out[x] = src[x + 2];
                    out[x + 1] = src[x + 1];
                    out[x + 2] = src[x];
                    out[x + 3] = 0;
                }
            else
                memcpy(out, src, w * 4);
            if (!light)
                for (int x = (y * 7 % 32) * 4; x < w * 4 && !light; x += 32 * 4)
                    light = out[x] > 4 || out[x + 1] > 4 || out[x + 2] > 4;
        }
        fresh = any = true;
    }
    wake.notify_one();
}

// A slow file never holds up the screen: frames that come too fast are replaced, not queued.
void ReelWorks::write(int fd)
{
    sigset_t pipe;
    sigemptyset(&pipe);
    sigaddset(&pipe, SIGPIPE);
    pthread_sigmask(SIG_BLOCK, &pipe, nullptr);
    QByteArray now;
    bool told = false, last = false;
    while (!last) {
        {
            std::unique_lock hold(lock);
            // The window manager sends nothing while nothing moves, so the last frame goes in again.
            wake.wait_for(hold, std::chrono::milliseconds(500), [this] { return fresh || over; });
            last = over;
            if (!any)
                continue;
            if (fresh)
                std::swap(now, next);
            fresh = false;
        }
        for (qsizetype at = 0; at < now.size();) {
            const ssize_t n = ::write(fd, now.constData() + at, now.size() - at);
            if (n < 0 && errno == EINTR)
                continue;
            if (n <= 0) {
                last = true;
                break;
            }
            at += n;
        }
        if (!told && !last) {
            told = true;
            Q_EMIT reel->rolling();
        }
    }
    ::close(fd);
}

Reel::Reel(QObject *parent) : QObject(parent), d(new ReelWorks)
{
    d->reel = this;
    connect(this, &Reel::sized, this, &Reel::openFile, Qt::QueuedConnection);
    connect(&m_writer, &QProcess::finished, this, [this](int code) { end(code == 0 && d->any); });
    connect(&m_writer, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            end(false);
    });
    connect(&m_writer, &QProcess::readyReadStandardError, this, [this] { qWarning("recording: %s", m_writer.readAllStandardError().trimmed().constData()); });
}

Reel::~Reel()
{
    m_writer.disconnect(this);
    stop();
    if (d->hand.joinable())
        d->hand.join();
    m_writer.waitForFinished(3000);
}

bool Reel::sawPicture() const { return d->light; }

void Reel::start(uint node, const QRectF &part, const QString &file, int rate)
{
    m_file = file;
    m_rate = rate;
    d->part = part;
    pw_init(nullptr, nullptr);
    d->loop = pw_thread_loop_new("bmc-recording", nullptr);
    d->context = d->loop ? pw_context_new(pw_thread_loop_get_loop(d->loop), nullptr, 0) : nullptr;
    d->core = d->context ? pw_context_connect(d->context, nullptr, 0) : nullptr;
    if (!d->core) {
        QMetaObject::invokeMethod(this, [this] { end(false); }, Qt::QueuedConnection);
        return;
    }
    d->stream = pw_stream_new(d->core, "bmcOS recording", pw_properties_new(PW_KEY_MEDIA_TYPE, "Video", PW_KEY_MEDIA_CATEGORY, "Capture", PW_KEY_MEDIA_ROLE, "Screen", nullptr));
    pw_stream_add_listener(d->stream, &d->hook, &kEvents, d.get());
    uint8_t room[1024];
    spa_pod_builder b = SPA_POD_BUILDER_INIT(room, sizeof room);
    const spa_rectangle usual{1920, 1080}, least{1, 1}, most{16384, 16384};
    const spa_fraction any{0, 1}, top{uint32_t(rate), 1}, one{1, 1};
    // No layout is named here, which is what asks for plain memory instead of the graphics chip's own.
    const auto *want = static_cast<const spa_pod *>(spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
        SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
        SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
        SPA_FORMAT_VIDEO_format, SPA_POD_CHOICE_ENUM_Id(5, SPA_VIDEO_FORMAT_BGRx, SPA_VIDEO_FORMAT_BGRx, SPA_VIDEO_FORMAT_BGRA, SPA_VIDEO_FORMAT_RGBx, SPA_VIDEO_FORMAT_RGBA),
        SPA_FORMAT_VIDEO_size, SPA_POD_CHOICE_RANGE_Rectangle(&usual, &least, &most),
        SPA_FORMAT_VIDEO_framerate, SPA_POD_Fraction(&any),
        SPA_FORMAT_VIDEO_maxFramerate, SPA_POD_CHOICE_RANGE_Fraction(&top, &one, &top)));
    pw_stream_connect(d->stream, PW_DIRECTION_INPUT, node, pw_stream_flags(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS), &want, 1);
    pw_thread_loop_start(d->loop);
    QTimer::singleShot(8000, this, [this] {
        if (d->size.isEmpty() && !m_over)
            stop();
    });
}

void Reel::openFile(const QSize &size)
{
    int ends[2];
    if (m_over || d->hand.joinable() || pipe2(ends, O_CLOEXEC) != 0)
        return;
    fcntl(ends[1], F_SETPIPE_SZ, 1 << 20);
    m_writer.setStandardInputFile(u"/proc/self/fd/%1"_s.arg(ends[0]));
    // A steady rate, because video editors trip over files whose rate changes.
    m_writer.start(u"nice"_s, {u"-n"_s, u"2"_s, u"ffmpeg"_s, u"-nostdin"_s, u"-loglevel"_s, u"error"_s, u"-y"_s,
        u"-use_wallclock_as_timestamps"_s, u"1"_s, u"-f"_s, u"rawvideo"_s, u"-pixel_format"_s, u"bgr0"_s, u"-video_size"_s, u"%1x%2"_s.arg(size.width()).arg(size.height()),
        u"-framerate"_s, QString::number(m_rate), u"-i"_s, u"pipe:0"_s,
        u"-vf"_s, u"scale=out_color_matrix=bt709:out_range=tv,format=yuv420p"_s, u"-fps_mode"_s, u"cfr"_s, u"-r"_s, QString::number(m_rate),
        u"-c:v"_s, u"libx264"_s, u"-preset"_s, QThread::idealThreadCount() < 6 ? u"ultrafast"_s : u"veryfast"_s, u"-crf"_s, u"21"_s, u"-g"_s, QString::number(m_rate * 4),
        u"-colorspace"_s, u"bt709"_s, u"-color_primaries"_s, u"bt709"_s, u"-color_trc"_s, u"bt709"_s, u"-color_range"_s, u"tv"_s, m_file});
    m_writer.waitForStarted(2000);
    ::close(ends[0]);
    d->hand = std::thread([works = d.get(), fd = ends[1]] { works->write(fd); });
}

void Reel::stop()
{
    if (d->loop) {
        pw_thread_loop_stop(d->loop);
        if (d->stream)
            pw_stream_destroy(d->stream);
        if (d->core)
            pw_core_disconnect(d->core);
        if (d->context)
            pw_context_destroy(d->context);
        pw_thread_loop_destroy(d->loop);
        d->stream = nullptr;
        d->core = nullptr;
        d->context = nullptr;
        d->loop = nullptr;
    }
    {
        std::lock_guard hold(d->lock);
        d->over = true;
    }
    d->wake.notify_one();
    if (!d->hand.joinable())
        QMetaObject::invokeMethod(this, [this] { end(false); }, Qt::QueuedConnection);
}

void Reel::end(bool good)
{
    if (std::exchange(m_over, true))
        return;
    if (d->loop)
        stop();
    Q_EMIT finished(good);
}
