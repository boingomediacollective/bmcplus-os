#include "browser.h"
#include "shared.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QHash>
#include <QLocale>
#include <QStorageInfo>
#include <QThread>
#include <functional>

using namespace Qt::StringLiterals;

namespace {
constexpr int kMostFound = 400;

struct Clip {
    QStringList paths;
    bool move = false;
};
Clip g_clip;   // shared by every Files window

QObject *clipBell()
{
    static auto *bell = new QObject(qApp);
    return bell;
}

QString freeName(const QDir &dir, const QString &name)
{
    if (!QFileInfo::exists(dir.filePath(name)))
        return name;
    const QFileInfo f(name);
    const QString tail = f.completeSuffix().isEmpty() || f.baseName().isEmpty() ? QString() : u'.' + f.completeSuffix();
    const QString base = tail.isEmpty() ? name : f.baseName();
    for (int i = 2;; ++i)
        if (const QString n = u"%1 %2%3"_s.arg(base).arg(i).arg(tail); !QFileInfo::exists(dir.filePath(n)))
            return n;
}

// Returns a problem, or nothing. Links are copied as links, never followed.
QString copyTree(const QString &from, const QString &to, std::atomic_bool &stop)
{
    if (stop)
        return {};
    const QFileInfo f(from);
    if (f.isSymLink())
        return QFile::link(f.readSymLink(), to) ? QString() : Browser::tr("Couldn’t copy %1.").arg(f.fileName());
    if (f.isDir()) {
        if (!QDir().mkdir(to))
            return Browser::tr("Couldn’t make the folder %1.").arg(f.fileName());
        for (const QFileInfo &c : QDir(from).entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot))
            if (const QString p = copyTree(c.filePath(), to + u'/' + c.fileName(), stop); !p.isEmpty())
                return p;
        return {};
    }
    if (!f.isFile())
        return {};
    QFile in(from), out(to);
    if (!in.open(QIODevice::ReadOnly))
        return Browser::tr("Couldn’t read %1.").arg(f.fileName());
    if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly))
        return Browser::tr("Couldn’t save %1 there.").arg(f.fileName());
    QByteArray part(1 << 20, Qt::Uninitialized);
    for (qint64 n; (n = in.read(part.data(), part.size())) > 0;) {
        if (stop || out.write(part.constData(), n) != n) {
            const bool full = !stop;
            out.remove();
            return full ? Browser::tr("There isn’t enough room for %1.").arg(f.fileName()) : QString();
        }
    }
    if (in.error() != QFileDevice::NoError || !out.flush()) {
        out.remove();
        return Browser::tr("Couldn’t finish copying %1.").arg(f.fileName());
    }
    out.setFileTime(f.lastModified(), QFileDevice::FileModificationTime);
    return {};
}

bool removeTree(const QString &path)
{
    const QFileInfo f(path);
    return f.isDir() && !f.isSymLink() ? QDir(path).removeRecursively() : QFile::remove(path);
}

QVariantMap entry(const QFileInfo &f)
{
    const bool folder = f.isDir();
    return {{u"name"_s, f.fileName()}, {u"path"_s, f.absoluteFilePath()}, {u"folder"_s, folder},
            {u"kind"_s, Browser::kind(f.fileName(), folder)}, {u"size"_s, folder ? QString() : QLocale().formattedDataSize(f.size(), 1, QLocale::DataSizeTraditionalFormat)},
            {u"changed"_s, QLocale().toString(f.lastModified(), u"MMM d, h:mm AP"_s)}};
}
}

struct Browser::Work {
    std::atomic_bool stop = false;
    QThread *thread = nullptr;
};

Browser::Browser(QObject *parent, const QString &home) : QObject(parent), m_home(home.isEmpty() ? QDir::homePath() : home)
{
    m_soon.setSingleShot(true);
    m_soon.setInterval(120);
    connect(&m_soon, &QTimer::timeout, this, &Browser::refresh);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, &m_soon, qOverload<>(&QTimer::start));
    connect(clipBell(), &QObject::objectNameChanged, this, &Browser::clipChanged);
    show(m_home);
}

Browser::~Browser()
{
    if (m_work) {
        m_work->stop = true;
        m_work->thread->wait();
    }
}

QString Browser::kind(const QString &name, bool folder)
{
    if (folder)
        return u"folder"_s;
    static const QHash<QString, QString> kinds = [] {
        QHash<QString, QString> k;
        const auto add = [&k](const QString &kind, const char *list) {
            for (const QString &e : QString::fromLatin1(list).split(u' '))
                k.insert(e, kind);
        };
        add(u"picture"_s, "jpg jpeg png webp gif bmp svg tif tiff ico");
        add(u"video"_s, "mp4 mov mkv webm avi m4v mts");
        add(u"sound"_s, "mp3 wav flac ogg opus m4a aac aif aiff");
        add(u"text"_s, "txt md log json csv xml yml yaml ini conf srt html css js py sh");
        add(u"pdf"_s, "pdf");
        add(u"zip"_s, "zip 7z rar tar gz xz zst");
        add(u"program"_s, "exe msi bat");
        return k;
    }();
    return kinds.value(QFileInfo(name).suffix().toLower(), u"other"_s);
}

bool Browser::fixed(const QString &path, const QString &home)
{
    static const QStringList names{u"Desktop"_s, u"Documents"_s, u"Downloads"_s, u"Music"_s, u"Pictures"_s, u"Videos"_s};
    const QFileInfo f(path);
    return path == home || (f.path() == home && names.contains(f.fileName()));
}

QString Browser::title() const
{
    if (m_path == m_home)
        return tr("Home");
    return QFileInfo(m_path).fileName();
}

QVariantList Browser::crumbs() const
{
    QVariantList out;
    QString root = m_home;
    if (m_path != m_home && !m_path.startsWith(m_home + u'/')) {
        // On another drive: start from where it is attached.
        root = QStorageInfo(m_path).rootPath();
    }
    out << QVariantMap{{u"name"_s, root == m_home ? tr("Home") : QFileInfo(root).fileName()}, {u"path"_s, root}};
    QString at = root;
    for (const QString &part : m_path.mid(root.size()).split(u'/', Qt::SkipEmptyParts)) {
        at += u'/' + part;
        out << QVariantMap{{u"name"_s, part}, {u"path"_s, at}};
    }
    return out;
}

bool Browser::canUp() const
{
    return crumbs().size() > 1;
}

QString Browser::room() const
{
    const QStorageInfo s(m_path);
    return tr("%1 free").arg(QLocale().formattedDataSize(qMax<qint64>(0, s.bytesAvailable()), 1, QLocale::DataSizeTraditionalFormat));
}

bool Browser::canPaste() const
{
    return !g_clip.paths.isEmpty();
}

void Browser::setSort(const QString &s)
{
    m_sort = s;
    refresh();
}

void Browser::say(const QString &problem)
{
    m_problem = problem;
    Q_EMIT problemChanged();
}

void Browser::show(const QString &path)
{
    if (!m_watch.directories().isEmpty())
        m_watch.removePaths(m_watch.directories());
    m_path = path;
    m_query.clear();
    if (Shared::inside(path) && !m_items.isEmpty()) {   // don't show the last folder's things while waiting
        m_items.clear();
        Q_EMIT itemsChanged();
    }
    if (!Shared::inside(path))
        m_watch.addPath(path);
    say({});
    Q_EMIT moved();
    refresh();
}

void Browser::go(const QString &raw)
{
    const QString path = QDir::cleanPath(raw);
    const QFileInfo f(path);
    if (path != Shared::at() && (!f.isDir() || !f.isReadable())) {
        say(tr("That folder can’t be opened."));
        return;
    }
    if (path == m_path && m_query.isEmpty())
        return;
    m_back << m_path;
    m_forward.clear();
    show(path);
}

void Browser::back()
{
    if (m_back.isEmpty())
        return;
    m_forward << m_path;
    const QString to = m_back.takeLast();
    show(QFileInfo(to).isDir() ? to : m_home);
}

void Browser::forward()
{
    if (m_forward.isEmpty())
        return;
    m_back << m_path;
    const QString to = m_forward.takeLast();
    show(QFileInfo(to).isDir() ? to : m_home);
}

void Browser::up()
{
    if (canUp())
        go(QFileInfo(m_path).path());
}

static QVariantList lookAround(const QString &path, const QString &query, const QString &sort, const std::atomic_bool &stop)
{
    QFileInfoList found;
    if (query.isEmpty()) {
        found = QDir(path).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot);
    } else {
        QDirIterator it(path, QDir::AllEntries | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (!stop && it.hasNext() && found.size() < kMostFound)
            if (const QFileInfo f = it.nextFileInfo(); f.fileName().contains(query, Qt::CaseInsensitive))
                found << f;
    }
    std::stable_sort(found.begin(), found.end(), [&sort](const QFileInfo &a, const QFileInfo &b) {
        if (a.isDir() != b.isDir())
            return a.isDir();
        if (sort == u"changed" && a.lastModified() != b.lastModified())
            return a.lastModified() > b.lastModified();
        if (sort == u"size" && a.size() != b.size())
            return a.size() > b.size();
        return QString::localeAwareCompare(a.fileName().toLower(), b.fileName().toLower()) < 0;
    });
    QVariantList items;
    for (const QFileInfo &f : found)
        items << entry(f);
    return items;
}

void Browser::refresh()
{
    if (m_look)
        *std::exchange(m_look, nullptr) = true;
    if (Shared::inside(m_path)) {
        lookLater();
        return;
    }
    if (std::exchange(m_looking, false))
        Q_EMIT lookingChanged();
    if (!QFileInfo(m_path).isDir()) {   // the drive was pulled out, or the folder was removed
        show(m_home);
        return;
    }
    m_items = lookAround(m_path, m_query, m_sort, false);
    Q_EMIT itemsChanged();
}

// The shared drive is on another computer, so asking it never holds up the desktop.
void Browser::lookLater()
{
    auto stop = std::make_shared<std::atomic_bool>(false);
    m_look = stop;
    if (!std::exchange(m_looking, true))
        Q_EMIT lookingChanged();
    struct Seen { bool there = false; QVariantList items; };
    auto seen = std::make_shared<Seen>();
    QThread *t = QThread::create([stop, seen, path = m_path, query = m_query, sort = m_sort] {
        seen->there = QFileInfo(path).isDir();
        if (seen->there)
            seen->items = lookAround(path, query, sort, *stop);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    connect(t, &QThread::finished, this, [this, stop, seen] {
        if (m_look != stop)
            return;
        m_look.reset();
        m_looking = false;
        Q_EMIT lookingChanged();
        if (!seen->there && m_path != Shared::at()) {
            show(Shared::at());
            return;
        }
        m_items = seen->items;
        Q_EMIT itemsChanged();
    });
    t->start();
}

void Browser::touched(const QString &folder)
{
    if (Shared::inside(m_path) && (folder.isEmpty() || folder == m_path || !m_query.isEmpty()))
        m_soon.start();
}

void Browser::search(const QString &text)
{
    m_query = text.trimmed();
    refresh();
}

QString Browser::newFolder()
{
    const QDir d(m_path);
    const QString name = freeName(d, tr("New folder"));
    if (!d.mkdir(name)) {
        say(tr("You can’t make a folder here."));
        return {};
    }
    refresh();
    return d.filePath(name);
}

QString Browser::rename(const QString &path, const QString &raw)
{
    const QString to = raw.trimmed();
    const QFileInfo f(path);
    if (to == f.fileName())
        return {};
    if (to.isEmpty() || to == u"." || to == u".." || to.contains(u'/') || to.contains(QChar(0)))
        return tr("A name can’t be empty or contain /.");
    if (to.toUtf8().size() > 255)
        return tr("That name is too long.");
    if (QFileInfo::exists(f.dir().filePath(to)))
        return tr("There is already something called %1.").arg(to);
    if (!QFile::rename(path, f.dir().filePath(to)))
        return tr("Couldn’t rename it.");
    refresh();
    return {};
}

void Browser::hold(const QStringList &paths, bool move)
{
    g_clip = {paths, move};
    clipBell()->setObjectName(QString::number(QDateTime::currentMSecsSinceEpoch()));
}

void Browser::start(const QString &doing, std::function<QString(std::atomic_bool &)> job)
{
    if (m_work)
        return;
    say({});
    m_doing = doing;
    m_work = std::make_shared<Work>();
    auto work = m_work;
    auto result = std::make_shared<QString>();
    work->thread = QThread::create([work, result, job = std::move(job)] { *result = job(work->stop); });
    connect(work->thread, &QThread::finished, this, [this, work, result] {
        work->thread->deleteLater();
        m_work.reset();
        m_doing.clear();
        Q_EMIT busyChanged();
        if (!result->isEmpty())
            say(*result);
        refresh();
    });
    Q_EMIT busyChanged();
    work->thread->start();
}

void Browser::stop()
{
    if (m_work)
        m_work->stop = true;
}

void Browser::paste()
{
    const Clip clip = g_clip;
    if (carry(clip.paths, m_path, clip.move) && clip.move)
        hold({}, false);
}

bool Browser::bring(const QList<QUrl> &files, const QString &to, bool copy, bool ours)
{
    QStringList paths;
    for (const QUrl &u : files)
        if (u.isLocalFile())
            paths << QDir::cleanPath(u.toLocalFile());
    // Letting go where it already was isn't a mistake.
    paths.removeIf([&](const QString &p) { return p == to || (!copy && ours && QFileInfo(p).path() == to); });
    if (paths.isEmpty())
        return false;
    if (ours && !copy)
        for (const QString &p : std::as_const(paths))
            if (fixed(p, m_home)) {
                say(tr("%1 is one of your main folders, so it stays where it is.").arg(QFileInfo(p).fileName()));
                return false;
            }
    // Another program's file is never taken away from it, and neither is one on another drive.
    const bool move = ours && !copy && QStorageInfo(paths.first()).device() == QStorageInfo(to).device();
    return carry(paths, to, move);
}

bool Browser::carry(const QStringList &paths, const QString &here, bool move)
{
    if (paths.isEmpty())
        return false;
    if (m_work) {
        say(tr("Something is still being moved or copied. Try again when it’s done."));
        return false;
    }
    if (!QFileInfo(here).isDir()) {
        say(tr("That folder can’t be opened."));
        return false;
    }
    for (const QString &p : paths)
        if (here == p || here.startsWith(p + u'/')) {
            say(tr("A folder can’t go inside itself."));
            return false;
        }
    start(move ? tr("Moving…") : tr("Copying…"), [paths, here, move](std::atomic_bool &stop) -> QString {
        for (const QString &from : paths) {
            if (stop)
                return {};
            const QFileInfo f(from);
            if (!f.exists() && !f.isSymLink())
                return tr("%1 isn’t there anymore.").arg(f.fileName());
            if (move && f.path() == here)
                continue;
            const QString to = here + u'/' + freeName(QDir(here), f.fileName());
            if (move && ::rename(QFile::encodeName(from).constData(), QFile::encodeName(to).constData()) == 0)
                continue;
            if (const QString p = copyTree(from, to, stop); !p.isEmpty() || stop) {
                removeTree(to);
                return p;
            }
            if (move && !removeTree(from))
                return tr("Copied %1, but couldn’t remove the original.").arg(f.fileName());
        }
        return {};
    });
    return true;
}

void Browser::remove(const QStringList &paths)
{
    start(tr("Deleting…"), [paths](std::atomic_bool &stop) -> QString {
        for (const QString &p : paths)
            if (!stop && !removeTree(p))
                return tr("Couldn’t delete %1.").arg(QFileInfo(p).fileName());
        return {};
    });
}
