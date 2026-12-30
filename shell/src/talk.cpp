#include "talk.h"
#include "cast.h"
#include "session.h"
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/fakeinput.h>
#include <KWayland/Client/registry.h>
#include <QClipboard>
#include <QDBusConnection>
#include <QDateTime>
#include <QDir>
#include <QGuiApplication>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeData>
#include <QScreen>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QtEndian>
#include <QVideoFrame>
#include <QUrl>
#include <QtGui/qscreen_platform.h>
#include <atomic>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

// ---- The conversation ----

QVariant TalkList::data(const QModelIndex &i, int role) const
{
    if (!i.isValid() || i.row() >= m_all.size())
        return {};
    if (role == Item)
        return m_all[i.row()];
    return role == Before && i.row() > 0 ? QVariant(m_all[i.row() - 1]) : QVariant(QVariantMap());
}

void TalkList::fill(const QVariantList &items)
{
    beginResetModel();
    m_all.clear();
    for (const QVariant &i : items)
        m_all << i.toMap();
    endResetModel();
    Q_EMIT countChanged();
}

int TalkList::place(const QString &id) const
{
    for (qsizetype i = m_all.size() - 1; i >= 0; --i)
        if (m_all[i][u"id"_s] == id)
            return int(i);
    return -1;
}

QVariantMap TalkList::find(const QString &id) const { return m_all.value(place(id)); }

void TalkList::put(const QVariantMap &item)
{
    const int at = place(item[u"id"_s].toString());
    if (at >= 0) {
        m_all[at] = item;
        Q_EMIT dataChanged(index(at), index(qMin(at + 1, count() - 1)));
        return;
    }
    // Written while the other laptop was off, it may belong above what is here.
    int to = count();
    while (to > 0 && m_all[to - 1][u"at"_s].toDouble() > item[u"at"_s].toDouble())
        --to;
    beginInsertRows({}, to, to);
    m_all.insert(to, item);
    endInsertRows();
    if (to + 1 < count())
        Q_EMIT dataChanged(index(to + 1), index(to + 1));
    Q_EMIT countChanged();
}

QList<int> TalkList::search(const QString &words) const
{
    const QStringList want = words.simplified().split(u' ', Qt::SkipEmptyParts);
    QList<int> out;
    for (int i = count() - 1; i >= 0 && !want.isEmpty(); --i) {
        QString text = m_all[i][u"text"_s].toString() + u' ' + m_all[i][u"card"_s].toMap()[u"name"_s].toString();
        for (const QVariant &f : m_all[i][u"files"_s].toList())
            text += u' ' + f.toMap()[u"name"_s].toString();
        if (std::all_of(want.begin(), want.end(), [&](const QString &w) { return text.contains(w, Qt::CaseInsensitive); }))
            out << i;
    }
    return out;
}

QVariantList TalkList::shared() const
{
    QVariantList out;
    for (qsizetype i = m_all.size() - 1; i >= 0 && out.size() < 500; --i) {
        const QVariantList files = m_all[i][u"files"_s].toList();
        for (int n = 0; n < files.size(); ++n)
            out << QVariantMap{{u"item"_s, m_all[i]}, {u"about"_s, files[n]}, {u"n"_s, n}};
    }
    return out;
}

// ---- The program behind it ----

QStringList Talk::words(const QString &dir, const QString &run, const QString &downloads, const QString &name)
{
    return {u"--dir"_s, dir, u"--run"_s, run, u"--downloads"_s, downloads, u"--name"_s, name};
}

Talk::Talk(Session *session, QObject *parent) : QObject(parent), m_session(session)
{
    m_work.setProcessChannelMode(QProcess::ForwardedErrorChannel);
    connect(&m_work, &QProcess::readyReadStandardOutput, this, [this] {
        m_rest += m_work.readAllStandardOutput();
        qsizetype from = 0;
        for (qsizetype end; (end = m_rest.indexOf('\n', from)) >= 0; from = end + 1)
            take(m_rest.sliced(from, end - from));
        m_rest.remove(0, from);
    });
    connect(&m_work, &QProcess::stateChanged, this, &Talk::runningChanged);
    connect(&m_work, &QProcess::finished, this, [this](int code, QProcess::ExitStatus how) {
        const bool fell = how == QProcess::CrashExit || code != 0;
        const bool talked = !m_call.isEmpty();
        quiet();
        if (fell && !m_who.isEmpty()) {
            qWarning("talk: it stopped by itself");
            if (talked)
                Q_EMIT oops(tr("The call stopped because of a problem on this laptop. Call again."));
            m_again.start(qMin(60, 2 << qMin(m_falls++, 5)) * 1000);
        }
    });
    m_again.setSingleShot(true);
    connect(&m_again, &QTimer::timeout, this, &Talk::follow);
    m_still.setSingleShot(true);
    m_still.setInterval(6000);
    connect(&m_still, &QTimer::timeout, this, [this] { m_typing = false; Q_EMIT typingChanged(); });
    if (session) {
        connect(session, &Session::changed, this, &Talk::follow);
        QMetaObject::invokeMethod(this, &Talk::follow, Qt::QueuedConnection);
    }
    // Nobody shares or controls a locked laptop. The call itself goes on.
    QDBusConnection::sessionBus().connect(u"org.freedesktop.ScreenSaver"_s, u"/ScreenSaver"_s, u"org.freedesktop.ScreenSaver"_s, u"ActiveChanged"_s, this, SLOT(locked(bool)));
}

Talk::~Talk()
{
    m_work.disconnect(this);
    m_work.closeWriteChannel();
    if (!m_work.waitForFinished(2500))
        m_work.kill();
}

void Talk::follow()
{
    // Each founder has their own conversation, also when both use one laptop.
    const QString who = m_session->signedIn() ? m_session->userId() : QString();
    static const QRegularExpression safe(u"^[A-Za-z0-9-]{1,64}$"_s);
    if (who == m_who && (who.isEmpty() || running()))
        return;
    m_who = safe.match(who).hasMatch() ? who : QString();
    if (running()) {
        m_work.closeWriteChannel();
        if (!m_work.waitForFinished(2500))
            m_work.kill();
    }
    quiet();
    if (m_who.isEmpty())
        return;
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc/talk/"_s + m_who;
    QDir().mkpath(dir);
    QFile::setPermissions(dir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    const QString name = m_session->name().isEmpty() ? m_session->email().section(u'@', 0, 0) : m_session->name();
    m_rest.clear();
    m_work.start(qEnvironmentVariable("BMC_TALK", u"/usr/bin/bmc-talk"_s), words(dir, TalkView::folder(), QStandardPaths::writableLocation(QStandardPaths::DownloadLocation), name));
}

void Talk::quiet()
{
    letGo();
    m_cast.reset();
    m_sharing.clear();
    m_friend.clear();
    m_call.clear();
    m_files.clear();
    m_code.clear();
    m_linking = m_typing = m_yes = m_offer = false;
    m_unread = m_have = m_read = 0;
    m_list.fill({});
    Q_EMIT friendChanged();
    Q_EMIT callChanged();
    Q_EMIT filesChanged();
    Q_EMIT linkChanged();
    Q_EMIT marksChanged();
    Q_EMIT typingChanged();
}

void Talk::tell(const QString &what, const QVariantMap &more)
{
    if (!running())
        return;
    QJsonObject o = QJsonObject::fromVariantMap(more);
    o[u"do"] = what;
    if (what == u"code" || what == u"link")
        m_linkProblem.clear();
    m_work.write(QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n');
}

void Talk::sendFiles(const QStringList &paths, const QString &text, const QString &reply)
{
    tell(u"say"_s, {{u"text"_s, text}, {u"files"_s, paths}, {u"reply"_s, reply}});
}

void Talk::copy(const QString &text) { QGuiApplication::clipboard()->setText(text); }

QStringList Talk::pasted() const
{
    const QMimeData *m = QGuiApplication::clipboard()->mimeData();
    QStringList out;
    if (!m)
        return out;
    for (const QUrl &u : m->urls())
        if (u.isLocalFile())
            out << u.toLocalFile();
    if (!out.isEmpty() || m->hasText() || !m->hasImage() || m_who.isEmpty())
        return out;
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc/talk/"_s + m_who + u"/pasted"_s;
    const QString file = dir + QDateTime::currentDateTime().toString(u"'/Picture 'yyyy-MM-dd HH.mm.ss.zzz'.png'"_s);
    if (QDir().mkpath(dir) && qvariant_cast<QImage>(m->imageData()).save(file))
        out << file;
    return out;
}

void Talk::take(const QByteArray &line)
{
    const QVariantMap v = QJsonDocument::fromJson(line).object().toVariantMap();
    if (v.contains(u"frame"_s)) {
        Q_EMIT frame(v[u"frame"_s].toString());
        return;
    }
    if (v.contains(u"level"_s)) {
        const QVariantMap l = v[u"level"_s].toMap();
        (l[u"mine"_s].toBool() ? m_mine : m_theirs) = l[u"at"_s].toDouble();
        Q_EMIT levelChanged();
        return;
    }
    if (v.contains(u"input"_s)) {
        press(v[u"input"_s].toMap());
        return;
    }
    if (v.contains(u"chat"_s)) {
        m_files.clear();
        m_list.fill(v[u"chat"_s].toList());
        Q_EMIT filesChanged();
    } else if (v.contains(u"item"_s)) {
        const QVariantMap i = v[u"item"_s].toMap();
        const bool known = m_list.place(i[u"id"_s].toString()) >= 0;
        m_list.put(i);
        if (!known && !i[u"mine"_s].toBool()) {
            m_typing = false;
            Q_EMIT typingChanged();
            if (i[u"call"_s].toString().isEmpty())
                Q_EMIT said(i);
        } else if (!known) {
            Q_EMIT wrote();
        }
    } else if (v.contains(u"file"_s)) {
        const QVariantMap f = v[u"file"_s].toMap();
        m_files[f[u"id"_s].toString() + u'/' + QString::number(f[u"n"_s].toInt())] = f;
        Q_EMIT filesChanged();
        if (f[u"kept"_s].toBool())
            Q_EMIT fetched(f[u"path"_s].toString());
    } else if (v.contains(u"marks"_s)) {
        const QVariantMap m = v[u"marks"_s].toMap();
        m_have = m[u"have"_s].toInt();
        m_read = m[u"read"_s].toInt();
        m_unread = m[u"unread"_s].toInt();
        Q_EMIT marksChanged();
    } else if (v.contains(u"friend"_s)) {
        m_falls = 0;
        m_friend = v[u"friend"_s].toMap();
        if (!m_friend.value(u"on"_s).toBool() && m_typing) {
            m_typing = false;
            Q_EMIT typingChanged();
        }
        Q_EMIT friendChanged();
    } else if (v.contains(u"call"_s)) {
        const bool was = !m_call.isEmpty();
        m_call = v[u"call"_s].toMap();
        if (m_call.value(u"help"_s).toString() != u"mine") // value(): [] would put it in, and an empty call must stay empty
            letGo();
        if (m_call.isEmpty()) {
            m_cast.reset();
            m_sharing.clear();
            m_yes = m_offer = false;
            m_mine = m_theirs = 0;
            if (was)
                Q_EMIT over(v[u"over"_s].toString(), v[u"mine"_s].toBool(), v[u"stage"_s].toString() == u"talking");
        }
        Q_EMIT callChanged();
    } else if (v.contains(u"code"_s)) {
        m_code = v[u"code"_s].toString();
        m_until = v[u"until"_s].toDouble();
        Q_EMIT linkChanged();
    } else if (v.contains(u"linking"_s)) {
        m_linking = v[u"linking"_s].toBool();
        m_linkProblem = v[u"why"_s].toString();
        if (!m_linking)
            m_code.clear();
        Q_EMIT linkChanged();
    } else if (v.contains(u"linked"_s)) {
        m_linking = false;
        m_code.clear();
        m_linkProblem.clear();
        Q_EMIT linkChanged();
        Q_EMIT linked(v[u"linked"_s].toString());
    } else if (v.contains(u"removed"_s)) {
        Q_EMIT removed(v[u"removed"_s].toString());
    } else if (v.contains(u"typing"_s)) {
        m_typing = v[u"typing"_s].toBool();
        m_typing ? m_still.start() : m_still.stop();
        Q_EMIT typingChanged();
    } else if (v.contains(u"devices"_s)) {
        m_devices = v[u"devices"_s].toMap();
        Q_EMIT devicesChanged();
    } else if (v.contains(u"helpover"_s)) {
        Q_EMIT helpOver(v[u"helpover"_s].toString() == u"no");
    } else if (v.contains(u"oops"_s)) {
        Q_EMIT oops(v[u"oops"_s].toString());
    }
}

// ---- Showing my screen ----

QVariantList Talk::screens()
{
    QVariantList out;
    for (const QScreen *s : QGuiApplication::screens()) {
        QString maker = (s->manufacturer() + u' ' + s->model()).remove(u"unknown"_s, Qt::CaseInsensitive).simplified();
        const QSize size = s->size() * s->devicePixelRatio();
        out << QVariantMap{{u"name"_s, s->name().startsWith(u"eDP"_s) ? tr("This laptop’s screen") : maker.isEmpty() ? tr("Screen %1").arg(out.size() + 1) : maker}, {u"width"_s, size.width()}, {u"height"_s, size.height()}};
    }
    return out;
}

void Talk::showScreen(int screen, bool sound)
{
    QScreen *s = QGuiApplication::screens().value(screen, QGuiApplication::primaryScreen());
    auto *way = s->nativeInterface<QNativeInterface::QWaylandScreen>();
    if (!way || !m_casts || !m_casts->isActive()) {
        m_yes = m_offer = false;
        Q_EMIT oops(tr("Screen sharing isn’t available right now."));
        return;
    }
    const QVariantMap about = screens().value(screen).toMap();
    constexpr int withPointer = 2;
    show(new CastStream(m_casts->stream_output(way->output(), withPointer)), about[u"name"_s].toString(), about[u"width"_s].toInt(), about[u"height"_s].toInt(), true, sound);
    m_screen = s;
}

void Talk::showWindow(const QString &id, const QString &name, int width, int height, bool sound)
{
    if (!m_casts || !m_casts->isActive()) {
        Q_EMIT oops(tr("Screen sharing isn’t available right now."));
        return;
    }
    const qreal by = qGuiApp->devicePixelRatio();
    constexpr int withPointer = 2;
    show(new CastStream(m_casts->stream_window(id, withPointer)), name, int(width * by), int(height * by), false, sound);
}

void Talk::show(CastStream *cast, const QString &name, int width, int height, bool whole, bool sound)
{
    m_screen = nullptr;
    m_cast.reset(cast);
    connect(cast, &CastStream::broke, this, [this] {   // the window was closed, or the window manager said no
        const bool was = !m_sharing.isEmpty();
        stopShowing();
        Q_EMIT oops(was ? tr("Sharing stopped.") : tr("Screen sharing isn’t available right now."));
    }, Qt::QueuedConnection);
    connect(cast, &CastStream::ready, this, [this, name, width, height, whole, sound](uint node) {
        m_sharing = name;
        tell(u"screen"_s, {{u"node"_s, node}, {u"width"_s, width}, {u"height"_s, height}, {u"whole"_s, whole}});
        tell(u"sound"_s, {{u"on"_s, sound}});
        // A yes that waited until there was a screen to see.
        if (std::exchange(m_yes, false))
            tell(u"help"_s, {{u"say"_s, u"yes"_s}});
        if (std::exchange(m_offer, false))
            tell(u"help"_s, {{u"say"_s, u"offer"_s}});
    }, Qt::QueuedConnection);
}

void Talk::stopShowing()
{
    m_yes = m_offer = false;
    m_screen = nullptr;
    if (m_call.value(u"help"_s).toString() == u"mine")
        tell(u"help"_s, {{u"say"_s, u"stop"_s}});
    tell(u"noscreen"_s);
    m_sharing.clear();
    if (m_cast) {
        m_cast->disconnect(this);
        m_cast.release()->deleteLater();
    }
    letGo();
    Q_EMIT callChanged();
}

// ---- Helping ----

void Talk::letIn()
{
    if (m_screen && m_call.value(u"me"_s).toMap().value(u"screen"_s).toBool()) {
        tell(u"help"_s, {{u"say"_s, u"yes"_s}});
        return;
    }
    m_yes = true;
    showScreen(qMax(0, int(QGuiApplication::screens().indexOf(QGuiApplication::primaryScreen()))), false);
}

void Talk::offer()
{
    if (m_screen && m_call.value(u"me"_s).toMap().value(u"screen"_s).toBool()) {
        tell(u"help"_s, {{u"say"_s, u"offer"_s}});
        return;
    }
    m_offer = true;
    showScreen(qMax(0, int(QGuiApplication::screens().indexOf(QGuiApplication::primaryScreen()))), false);
}

void Talk::connectInput()
{
    using namespace KWayland::Client;
    auto *link = ConnectionThread::fromApplication(this);
    if (!link)
        return;
    auto *names = new Registry(this);
    names->create(link);
    connect(names, &Registry::fakeInputAnnounced, this, [this, names](quint32 name, quint32 version) {
        m_hand = names->createFakeInput(name, qMin(version, 4u), this);
        m_hand->authenticate(u"bmcOS"_s, u"Helping from the other founder’s laptop"_s);
    });
    names->setup();
    m_casts = std::make_unique<CastManager>();   // now, because it takes a moment before it can be used
}

void Talk::press(const QVariantMap &input)
{
    // bmc-talk lets nothing through without a yes; this is the second lock on the same door.
    if (m_call.value(u"help"_s).toString() != u"mine" || !m_screen || !m_hand)
        return;
    const auto two = [&](const QString &k) { const QVariantList l = input[k].toList(); return std::pair{l.value(0), l.value(1)}; };
    if (input.contains(u"move"_s)) {
        const auto [x, y] = two(u"move"_s);
        const QRectF on = m_screen->geometry();
        m_hand->requestPointerMoveAbsolute(QPointF(on.x() + qBound(0., x.toDouble(), 1.) * (on.width() - 1), on.y() + qBound(0., y.toDouble(), 1.) * (on.height() - 1)));
    } else if (input.contains(u"button"_s)) {
        const auto [b, down] = two(u"button"_s);
        down.toBool() ? m_hand->requestPointerButtonPress(b.toUInt()) : m_hand->requestPointerButtonRelease(b.toUInt());
        m_buttons.removeAll(b.toInt());
        if (down.toBool())
            m_buttons << b.toInt();
    } else if (input.contains(u"wheel"_s)) {
        const auto [x, y] = two(u"wheel"_s);
        if (x.toDouble() != 0)
            m_hand->requestPointerAxis(Qt::Horizontal, x.toDouble());
        if (y.toDouble() != 0)
            m_hand->requestPointerAxis(Qt::Vertical, y.toDouble());
    } else if (input.contains(u"key"_s)) {
        const auto [k, down] = two(u"key"_s);
        down.toBool() ? m_hand->requestKeyboardKeyPress(k.toUInt()) : m_hand->requestKeyboardKeyRelease(k.toUInt());
        m_keys.removeAll(k.toInt());
        if (down.toBool())
            m_keys << k.toInt();
    }
}

// Nothing may stay pressed when a helper leaves in the middle of something.
void Talk::letGo()
{
    if (m_hand) {
        for (int k : std::as_const(m_keys))
            m_hand->requestKeyboardKeyRelease(quint32(k));
        for (int b : std::as_const(m_buttons))
            m_hand->requestPointerButtonRelease(quint32(b));
    }
    m_keys.clear();
    m_buttons.clear();
}

void Talk::locked(bool on)
{
    if (on && (m_cast || m_call.value(u"help"_s).toString() != QString())) {
        tell(u"help"_s, {{u"say"_s, u"stop"_s}});
        stopShowing();
    }
}

// ---- Moving pictures ----

namespace {
constexpr int kWidest = 1920, kTallest = 1200, kHead = 64;
constexpr qint64 kRoom = qint64(kWidest) * kTallest * 3 / 2;
}

QString TalkView::folder() { return QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + u"/bmc-talk"_s; }

QVideoFrame TalkView::newest(const uchar *map, qint64 size)
{
    if (!map || size < kHead + 3 * kRoom || qFromLittleEndian<quint32>(map) != 0x31434d42)
        return {};
    auto *counter = reinterpret_cast<const std::atomic<quint64> *>(map + 8);
    const quint64 n = counter->load(std::memory_order_acquire);
    if (n == 0)
        return {};
    const int place = int((n - 1) % 3);
    const int w = qFromLittleEndian<qint32>(map + 16 + place * 16), h = qFromLittleEndian<qint32>(map + 20 + place * 16);
    if (w < 2 || h < 2 || w > kWidest || h > kTallest || w % 2 || h % 2)
        return {};
    QVideoFrame f(QVideoFrameFormat({w, h}, QVideoFrameFormat::Format_YUV420P));
    if (!f.map(QVideoFrame::WriteOnly))
        return {};
    const uchar *from = map + kHead + place * kRoom;
    for (int p = 0; p < 3; ++p) {
        const int pw = p ? w / 2 : w, ph = p ? h / 2 : h, line = f.bytesPerLine(p);
        for (int y = 0; y < ph; ++y, from += pw)
            memcpy(f.bits(p) + qsizetype(y) * line, from, pw);
    }
    f.unmap();
    // Two newer ones came while this one was copied: it may be half of each.
    return counter->load(std::memory_order_acquire) - n < 2 ? f : QVideoFrame();
}

TalkView::~TalkView() { close(); }

void TalkView::close()
{
    if (m_map)
        munmap(const_cast<uchar *>(m_map), size_t(m_long));
    m_map = nullptr;
    m_long = 0;
}

void TalkView::setTalk(Talk *talk)
{
    if (m_talk == talk)
        return;
    if (m_talk)
        m_talk->disconnect(this);
    m_talk = talk;
    if (talk)
        connect(talk, &Talk::frame, this, [this](const QString &name) { if (name == m_source) draw(); });
    Q_EMIT changed();
}

void TalkView::draw()
{
    if (!m_to)
        return;
    const QByteArray file = QFile::encodeName(folder() + u'/' + m_source);
    struct stat now{};
    if (::stat(file.constData(), &now) != 0)
        return;
    if (!m_map || now.st_ino != m_file) {
        close();
        const int fd = ::open(file.constData(), O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
        if (fd < 0)
            return;
        struct stat about{};
        if (::fstat(fd, &about) == 0 && about.st_size >= kHead + 3 * kRoom) {
            void *at = mmap(nullptr, size_t(about.st_size), PROT_READ, MAP_SHARED, fd, 0);
            if (at != MAP_FAILED) {
                m_map = static_cast<const uchar *>(at);
                m_long = about.st_size;
                m_file = about.st_ino;
            }
        }
        ::close(fd);
    }
    const QVideoFrame f = newest(m_map, m_long);
    if (!f.isValid())
        return;
    m_to->setVideoFrame(f);
    if (f.size() != m_size) {
        m_size = f.size();
        Q_EMIT sized();
    }
}
