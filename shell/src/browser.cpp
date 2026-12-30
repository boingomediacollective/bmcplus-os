#include "browser.h"
#include "prefs.h"
#include "shared.h"
#include "zip.h"
#include <QClipboard>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QLocale>
#include <QMimeData>
#include <QStorageInfo>
#include <QPointer>
#include <QThread>
#include <functional>
#include <sys/syscall.h>
#include <unistd.h>
#include <linux/fs.h>
#include <fcntl.h>

using namespace Qt::StringLiterals;

namespace {
constexpr int kMostFound = 400;

// Copied files sit on the clipboard the way every Linux app keeps them, so they can be pasted into Brave and back.
constexpr auto kGnome = "x-special/gnome-copied-files", kCut = "application/x-kde-cutselection", kList = "text/uri-list";

struct Clip {
    QStringList paths;
    bool move = false;
};

Clip clipNow()
{
    const QMimeData *d = qGuiApp ? QGuiApplication::clipboard()->mimeData() : nullptr;
    Clip c;
    if (!d || !d->hasUrls())
        return c;
    for (const QUrl &u : d->urls())
        if (u.isLocalFile())
            c.paths << QDir::cleanPath(u.toLocalFile());
    c.move = d->data(QLatin1StringView(kCut)).startsWith('1') || d->data(QLatin1StringView(kGnome)).startsWith("cut");
    return c;
}

// Moves and new names, newest last: where each thing is, and where it was. Shared by every window.
using Step = QList<QPair<QString, QString>>;
QList<Step> g_steps;

// Never lands on top of something that is already there.
bool shift(const QString &from, const QString &to)
{
    return syscall(SYS_renameat2, AT_FDCWD, QFile::encodeName(from).constData(), AT_FDCWD, QFile::encodeName(to).constData(), RENAME_NOREPLACE) == 0
        || (errno == EINVAL && !QFileInfo::exists(to) && ::rename(QFile::encodeName(from).constData(), QFile::encodeName(to).constData()) == 0);
}

QObject *undoBell()
{
    static auto *bell = new QObject(qApp);
    return bell;
}

void ring()
{
    static int times = 0;
    undoBell()->setObjectName(QString::number(++times));
}

void remember(const Step &s)
{
    if (s.isEmpty())
        return;
    g_steps << s;
    if (g_steps.size() > 40)
        g_steps.removeFirst();
    ring();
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
            {u"changed"_s, Prefs::day(f.lastModified())}};
}

// Folders first, then the way the person sorts. Off the desktop's thread for slow drives.
QVariantList lined(QFileInfoList found, const QString &sort)
{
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
    for (const QFileInfo &f : std::as_const(found))
        items << entry(f);
    return items;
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
    if (qGuiApp)
        connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, &Browser::clipChanged);
    connect(undoBell(), &QObject::objectNameChanged, this, &Browser::undoChanged);
    show(m_home);
}

Browser::~Browser()
{
    if (m_seek)
        m_seek->stop = true;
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
        add(u"font"_s, "ttf otf ttc otc");
        add(u"calendar"_s, "ics");
        add(u"zip"_s, "zip 7z rar tar gz xz zst");
        add(u"program"_s, "exe msi bat cmd");
        add(u"app"_s, "shortcut");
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
    const QMimeData *d = qGuiApp ? QGuiApplication::clipboard()->mimeData() : nullptr;
    return d && d->hasUrls();
}

QStringList Browser::cut() const
{
    const Clip c = clipNow();
    return c.move ? c.paths : QStringList();
}

bool Browser::canUndo() const { return !g_steps.isEmpty(); }

void Browser::undo()
{
    if (g_steps.isEmpty())
        return;
    const Step step = g_steps.takeLast();
    ring();
    say({});
    for (auto it = step.crbegin(); it != step.crend(); ++it) {
        const auto &[now, was] = *it;
        if (!QFileInfo::exists(now) && !QFileInfo(now).isSymLink())
            say(tr("%1 isn’t there anymore.").arg(QFileInfo(now).fileName()));
        else if (!shift(now, was))
            say(tr("%1 couldn’t go back, because something is in its place.").arg(QFileInfo(was).fileName()));
    }
    refresh();
}

void Browser::setHidden(bool on)
{
    m_hidden = on;
    refresh();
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

void Browser::refresh()
{
    if (m_seek)
        m_seek->stop = true;
    m_seek.reset();
    if (Shared::inside(m_path))
        return look();
    if (!QFileInfo(m_path).isDir()) {   // the drive was pulled out, or the folder was removed
        show(m_home);
        return;
    }
    if (!m_query.isEmpty())
        return look();
    m_items = lined(QDir(m_path).entryInfoList(shown()), m_sort);
    Q_EMIT itemsChanged();
}

QDir::Filters Browser::shown() const
{
    return QDir::AllEntries | QDir::NoDotAndDotDot | (m_hidden ? QDir::Hidden : QDir::Filter());
}

// Searches beside the desktop and shows what it has every now and then. The shared drive is on another
// computer, so asking it for a list never holds up the desktop either.
void Browser::look()
{
    m_seek = std::make_shared<Work>();
    auto work = m_seek;
    work->thread = QThread::create([alive = QPointer(this), work, path = m_path, words = m_query.split(u' ', Qt::SkipEmptyParts), flags = shown(), sort = m_sort] {
        QFileInfoList found;
        QElapsedTimer since;
        since.start();
        const bool there = QFileInfo(path).isDir();
        if (there && words.isEmpty())
            found = QDir(path).entryInfoList(flags);
        QDirIterator it(path, flags, QDirIterator::Subdirectories);
        while (there && !words.isEmpty() && !work->stop && it.hasNext() && found.size() < kMostFound) {
            const QFileInfo f = it.nextFileInfo();
            const QString name = f.fileName();
            if (std::all_of(words.begin(), words.end(), [&](const QString &w) { return name.contains(w, Qt::CaseInsensitive); }))
                found << f;
            if (since.elapsed() > 200 && !found.isEmpty()) {
                QMetaObject::invokeMethod(qApp, [alive, work, items = lined(found, sort)] {
                    if (alive && alive->m_seek == work) {
                        alive->m_items = items;
                        Q_EMIT alive->itemsChanged();
                    }
                });
                since.restart();
            }
        }
        QMetaObject::invokeMethod(qApp, [alive, work, there, items = lined(found, sort)] {
            if (!alive || alive->m_seek != work)
                return;
            alive->m_seek.reset();
            if (!there && alive->m_path != Shared::at()) {
                alive->show(Shared::inside(alive->m_path) ? Shared::at() : alive->m_home);
                return;
            }
            alive->m_items = items;
            Q_EMIT alive->itemsChanged();
        });
    });
    connect(work->thread, &QThread::finished, work->thread, &QObject::deleteLater);
    work->thread->start(QThread::LowPriority);
    Q_EMIT itemsChanged();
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
    QString to = raw.trimmed();
    const QFileInfo f(path);
    // Nobody sees the ending of a shortcut, so it can't get lost by typing a new name.
    if (kind(f.fileName(), f.isDir()) == u"app" && !to.isEmpty() && kind(to, false) != u"app")
        to += u".shortcut"_s;
    if (to == f.fileName())
        return {};
    if (to.isEmpty() || to == u"." || to == u".." || to.contains(u'/') || to.contains(QChar(0)))
        return tr("A name can’t be empty or contain /.");
    if (to.toUtf8().size() > 255)
        return tr("That name is too long.");
    if (QFileInfo::exists(f.dir().filePath(to)))
        return tr("There is already something called %1.").arg(to);
    if (!shift(path, f.dir().filePath(to)))
        return tr("Couldn’t rename it.");
    remember({{f.dir().filePath(to), path}});
    refresh();
    return {};
}

void Browser::hold(const QStringList &paths, bool move)
{
    if (!qGuiApp || paths.isEmpty())
        return;
    auto *d = new QMimeData;
    QList<QUrl> urls;
    QByteArray gnome = move ? "cut" : "copy";
    for (const QString &p : paths) {
        urls << QUrl::fromLocalFile(p);
        gnome += '\n' + urls.last().toEncoded();
    }
    d->setUrls(urls);
    d->setText(paths.join(u'\n'));
    d->setData(QLatin1StringView(kGnome), gnome);
    d->setData(QLatin1StringView(kCut), move ? "1" : "0");
    QGuiApplication::clipboard()->setMimeData(d);
}

void Browser::start(const QString &doing, std::function<QString(std::atomic_bool &)> job, std::function<void()> after)
{
    if (m_work)
        return;
    say({});
    m_doing = doing;
    m_work = std::make_shared<Work>();
    auto work = m_work;
    auto result = std::make_shared<QString>();
    work->thread = QThread::create([work, result, job = std::move(job)] { *result = job(work->stop); });
    connect(work->thread, &QThread::finished, this, [this, work, result, after = std::move(after)] {
        work->thread->deleteLater();
        m_work.reset();
        m_doing.clear();
        Q_EMIT busyChanged();
        if (!result->isEmpty())
            say(*result);
        refresh();
        if (after)
            after();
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
    Clip clip = clipNow();
    if (clip.move)
        for (const QString &p : std::as_const(clip.paths))
            if (fixed(p, m_home)) {
                say(tr("%1 is one of your main folders, so it stays where it is.").arg(QFileInfo(p).fileName()));
                return;
            }
    if (carry(clip.paths, m_path, clip.move) && clip.move)
        QGuiApplication::clipboard()->clear();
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
    auto step = std::make_shared<Step>();
    start(move ? tr("Moving…") : tr("Copying…"), [paths, here, move, step](std::atomic_bool &stop) -> QString {
        for (const QString &from : paths) {
            if (stop)
                return {};
            const QFileInfo f(from);
            if (!f.exists() && !f.isSymLink())
                return tr("%1 isn’t there anymore.").arg(f.fileName());
            if (move && f.path() == here)
                continue;
            const QString to = here + u'/' + freeName(QDir(here), f.fileName());
            if (move && shift(from, to)) {
                *step << qMakePair(to, from);
                continue;
            }
            if (const QString p = copyTree(from, to, stop); !p.isEmpty() || stop) {
                removeTree(to);
                return p;
            }
            if (move && !removeTree(from))
                return tr("Copied %1, but couldn’t remove the original.").arg(f.fileName());
        }
        return {};
    }, [step] { remember(*step); });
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

void Browser::duplicate(const QStringList &paths)
{
    if (!paths.isEmpty())
        carry(paths, QFileInfo(paths.first()).path(), false);
}

QString Browser::newText()
{
    const QString path = m_path + u'/' + freeName(QDir(m_path), tr("New text.txt"));
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
        say(tr("You can’t make a file here."));
        return {};
    }
    f.close();
    refresh();
    return path;
}

void Browser::pack(const QStringList &paths, const QString &password)
{
    if (paths.isEmpty() || m_work)
        return;
    const QFileInfo first(paths.first());
    const QString to = first.path() + u'/' + (paths.size() > 1 ? tr("Files") : first.isDir() ? first.fileName() : first.completeBaseName()) + u".zip"_s;
    auto out = std::make_shared<Zip::Result>();
    start(tr("Making a ZIP…"), [=](std::atomic_bool &stop) { *out = Zip::pack(paths, to, password, stop); return out->problem; },
          [this, out] { if (!out->made.isEmpty()) Q_EMIT made(out->made); });
}

void Browser::unpack(const QString &file, const QString &password)
{
    if (m_work)
        return;
    const QString beside = QFileInfo(file).path();
    const QString into = QFileInfo(beside).isWritable() ? beside : m_home + u"/Downloads"_s;
    auto out = std::make_shared<Zip::Result>();
    start(tr("Opening the ZIP…"), [=](std::atomic_bool &stop) { *out = Zip::unpack(file, into, password, stop); return out->problem; }, [this, out, file, password] {
        if (out->password)
            Q_EMIT locked(file, !password.isEmpty());
        else if (!out->made.isEmpty())
            Q_EMIT made(out->made);
    });
}

void Browser::measure(const QStringList &paths)
{
    if (paths.isEmpty())
        return;
    auto *t = QThread::create([paths, alive = QPointer(this)] {
        qint64 bytes = 0;
        int files = 0, folders = 0;
        for (const QString &p : paths) {
            const QFileInfo f(p);
            if (!f.isDir() || f.isSymLink()) {
                bytes += f.size();
                ++files;
                continue;
            }
            QDirIterator it(p, QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                const QFileInfo c = it.nextFileInfo();
                c.isDir() ? ++folders : ++files;
                if (!c.isDir())
                    bytes += c.size();
            }
        }
        const QFileInfo one(paths.first());
        const QVariantMap about{{u"size"_s, QLocale().formattedDataSize(bytes, 1, QLocale::DataSizeTraditionalFormat)}, {u"files"_s, files}, {u"folders"_s, folders},
                                {u"changed"_s, Prefs::day(one.lastModified(), true)}, {u"made"_s, one.birthTime().isValid() ? Prefs::day(one.birthTime(), true) : QString()},
                                {u"locked"_s, !one.isWritable()}, {u"where"_s, one.path()}};
        QMetaObject::invokeMethod(qApp, [alive, paths, about] { if (alive) Q_EMIT alive->measured(paths, about); });
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    t->start(QThread::LowPriority);
}
