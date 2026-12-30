#include "files.h"
#include "browser.h"
#include <QDateTime>
#include <QDirIterator>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStringDecoder>
#include <QTextStream>
#include <QUrl>
#include <cstdio>

using namespace Qt::StringLiterals;

Files::Files(QObject *parent, const QString &desktop, const QString &trash)
    : QObject(parent)
    , m_desktop(desktop.isEmpty() ? QDir::homePath() + u"/Desktop"_s : desktop)
    , m_trash(trash.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/Trash"_s : trash)
{
    m_desktop.mkpath(u"."_s);
    m_trash.mkpath(u"files"_s);
    m_trash.mkpath(u"info"_s);
    m_watch.addPaths({m_desktop.path(), m_trash.filePath(u"files"_s)});
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, &Files::changed);
}

bool Files::plain(const QString &name)
{
    return !name.isEmpty() && name != u"." && name != u".." && !name.contains(u'/') && !name.contains(QChar(0));
}

QString Files::freeName(const QDir &dir, const QString &name)
{
    if (!dir.exists(name))
        return name;
    const QFileInfo f(name);
    const QString tail = f.completeSuffix().isEmpty() ? QString() : u'.' + f.completeSuffix();
    for (int i = 2;; ++i)
        if (const QString n = u"%1 %2%3"_s.arg(f.baseName()).arg(i).arg(tail); !dir.exists(n))
            return n;
}

QVariantList Files::items() const
{
    QVariantList out;
    for (const QFileInfo &f : m_desktop.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot, QDir::DirsFirst | QDir::Name))
        out << QVariantMap{{u"name"_s, f.fileName()}, {u"path"_s, f.absoluteFilePath()}, {u"folder"_s, f.isDir()}, {u"kind"_s, Browser::kind(f.fileName(), f.isDir())}};
    return out;
}

QVariantList Files::trashed() const
{
    QVariantList out;
    const QDir files(m_trash.filePath(u"files"_s));
    for (const QFileInfo &f : files.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot, QDir::Time))
        out << QVariantMap{{u"name"_s, f.fileName()}, {u"folder"_s, f.isDir()}};
    return out;
}

QString Files::newFolder()
{
    const QString name = freeName(m_desktop, tr("New folder"));
    if (!m_desktop.mkdir(name))
        return {};
    Q_EMIT changed();
    return name;
}

QString Files::rename(const QString &from, const QString &raw)
{
    const QString to = raw.trimmed();
    if (to == from)
        return {};
    if (!plain(to) || !plain(from))
        return tr("A name can’t be empty or contain /.");
    if (to.toUtf8().size() > 255)
        return tr("That name is too long.");
    if (m_desktop.exists(to))
        return tr("There is already something called %1.").arg(to);
    if (!m_desktop.rename(from, to))
        return tr("Couldn’t rename it.");
    Q_EMIT changed();
    return {};
}

bool Files::moveToTrash(const QString &name)
{
    const bool whole = name.startsWith(u'/');
    const QString from = whole ? QDir::cleanPath(name) : m_desktop.absoluteFilePath(name);
    const QFileInfo f(from);
    if ((!whole && !plain(name)) || (!f.exists() && !f.isSymLink()) || Browser::fixed(from, QDir::homePath()))
        return false;
    const QString spot = freeName(QDir(m_trash.filePath(u"files"_s)), f.fileName());
    QFile info(m_trash.filePath(u"info/"_s + spot + u".trashinfo"_s));
    if (!info.open(QIODevice::WriteOnly))
        return false;
    QTextStream(&info) << "[Trash Info]\nPath=" << QUrl::toPercentEncoding(from, "/")
                       << "\nDeletionDate=" << QDateTime::currentDateTime().toString(u"yyyy-MM-ddTHH:mm:ss"_s) << '\n';
    info.close();
    if (!std::rename(QFile::encodeName(from).constData(), QFile::encodeName(m_trash.filePath(u"files/"_s + spot)).constData()) == 0) {
        info.remove();
        return false;
    }
    Q_EMIT changed();
    return true;
}

bool Files::putBack(const QString &name)
{
    if (!plain(name))
        return false;
    // Back to the folder it came from, or the desktop when that folder is gone.
    QFile info(m_trash.filePath(u"info/"_s + name + u".trashinfo"_s));
    QString first = name;
    QDir home = m_desktop;
    if (info.open(QIODevice::ReadOnly))
        for (const QByteArray &line : info.readAll().split('\n'))
            if (line.startsWith("Path="))
                if (const QFileInfo was(QUrl::fromPercentEncoding(line.mid(5))); true) {
                    first = was.fileName();
                    if (was.isAbsolute() && was.dir().exists())
                        home = was.dir();
                }
    if (!plain(first))
        first = name;
    if (!QFile::rename(m_trash.filePath(u"files/"_s + name), home.absoluteFilePath(freeName(home, first))))
        return false;
    info.close();
    info.remove();
    Q_EMIT changed();
    return true;
}

void Files::emptyTrash()
{
    for (const QString &part : {u"files"_s, u"info"_s}) {
        QDir(m_trash.filePath(part)).removeRecursively();
        m_trash.mkpath(part);
    }
    m_watch.addPath(m_trash.filePath(u"files"_s));
    Q_EMIT changed();
}

QString Files::appAt(const QString &path)
{
    QFile f(path);
    if (Browser::kind(path, false) != u"app" || f.size() > 1024 || !f.open(QIODevice::ReadOnly))
        return {};
    const QString first = QString::fromUtf8(f.readLine(300)).trimmed();
    return first.startsWith("app="_L1) ? first.mid(4) : QString();
}

QStringList Files::links() const
{
    QStringList out;
    QDirIterator it(m_desktop.path(), {u"*.shortcut"_s}, QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext())
        out << it.next();
    return out;
}

QStringList Files::shortcuts() const
{
    QStringList out;
    for (const QString &path : links())
        if (const QString id = appAt(path); !id.isEmpty())
            out << id;
    return out;
}

bool Files::putApp(const QString &id, const QString &name)
{
    if (id.isEmpty() || id.contains(u'\n') || shortcuts().contains(id))
        return false;
    QString base = name.simplified().left(80).replace(u'/', u' ');
    while (base.startsWith(u'.'))   // a dot in front would hide it
        base.remove(0, 1);
    if (base.isEmpty())
        base = tr("App");
    QString file = base + u".shortcut"_s;
    for (int i = 2; m_desktop.exists(file); ++i)
        file = u"%1 %2.shortcut"_s.arg(base).arg(i);
    QSaveFile f(m_desktop.filePath(file));
    if (!f.open(QIODevice::WriteOnly) || f.write("app=" + id.toUtf8() + '\n') < 0 || !f.commit())
        return false;
    Q_EMIT changed();
    return true;
}

void Files::takeApp(const QString &id)
{
    bool any = false;
    for (const QString &path : links())
        if (appAt(path) == id)
            any |= QFile::remove(path);
    if (any)
        Q_EMIT changed();
}

QVariantMap Files::readText(const QString &path) const
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {{u"problem"_s, tr("That file couldn’t be opened.")}};
    if (f.size() > 4 * 1024 * 1024)
        return {{u"problem"_s, tr("That file is too big for the text editor.")}};
    const QByteArray raw = f.readAll();
    QStringDecoder utf8(QStringDecoder::Utf8);
    const QString text = utf8(raw);
    // Saving something that isn't plain text would damage it, so it isn't opened at all.
    if (utf8.hasError() || raw.contains('\0'))
        return {{u"problem"_s, tr("That file isn’t plain text.")}};
    return {{u"text"_s, text}};
}

QString Files::saveText(const QString &path, const QString &text)
{
    QSaveFile f(path);   // the old file stays until the new one is complete
    f.setDirectWriteFallback(true);
    const QByteArray raw = text.toUtf8();
    if (!f.open(QIODevice::WriteOnly) || f.write(raw) != raw.size() || !f.commit())
        return tr("It couldn’t be saved there. %1").arg(f.errorString());
    return {};
}

QString Files::freshPath(const QString &folder, const QString &name) const
{
    const QDir d(folder);
    d.mkpath(u"."_s);
    return d.filePath(freeName(d, plain(name) ? name : tr("Untitled.txt")));
}

QStringList Files::beside(const QString &path) const
{
    const QFileInfo f(path);
    const QString kind = Browser::kind(f.fileName(), false);
    QStringList out;
    for (const QFileInfo &o : f.dir().entryInfoList(QDir::Files, QDir::Name | QDir::IgnoreCase))
        if (Browser::kind(o.fileName(), false) == kind)
            out << o.absoluteFilePath();
    return out;
}

QString Files::kindAt(const QString &path) const
{
    const QFileInfo f(path);
    return f.exists() ? Browser::kind(f.fileName(), f.isDir()) : QString();
}

QStringList Files::locals(const QList<QUrl> &files) const
{
    QStringList out;
    for (const QUrl &u : files)
        if (u.isLocalFile() && QFileInfo::exists(u.toLocalFile()))
            out << QDir::cleanPath(u.toLocalFile());
    return out;
}
