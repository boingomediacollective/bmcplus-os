#include "zip.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QStorageInfo>
#include <QTemporaryDir>
#include <archive.h>
#include <archive_entry.h>
#include <fcntl.h>
#include <memory>
#include <sys/stat.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace {
QString tr(const char *s) { return QCoreApplication::translate("Zip", s); }
constexpr qint64 kSpare = 64 << 20;      // room that always stays free
constexpr int kMostFiles = 500'000;

QString freeSpot(const QString &path)
{
    if (!QFileInfo::exists(path) && !QFileInfo(path).isSymLink())
        return path;
    const QFileInfo f(path);
    const QString tail = f.isDir() || f.suffix().isEmpty() ? QString() : u'.' + f.suffix();
    const QString base = path.left(path.size() - tail.size());
    for (int i = 2;; ++i)
        if (const QString p = u"%1 %2%3"_s.arg(base).arg(i).arg(tail); !QFileInfo::exists(p))
            return p;
}

// "a/b" out of an archive as a safe path, or nothing. Absolute paths and .. never get through.
QString safe(const QString &raw)
{
    QStringList out;
    const QString flat = QString(raw).replace(u'\\', u'/');
    for (const QString &part : flat.split(u'/', Qt::SkipEmptyParts)) {
        if (part == u".")
            continue;
        if (part == u".." || part.contains(QChar(0)))
            return {};
        out << part;
    }
    return out.join(u'/');
}
}

bool Zip::opens(const QString &name)
{
    static const QStringList tails{u".zip"_s, u".7z"_s, u".rar"_s, u".tar"_s, u".gz"_s, u".tgz"_s, u".xz"_s, u".txz"_s, u".zst"_s, u".bz2"_s, u".tbz2"_s, u".cab"_s, u".iso"_s};
    const QString n = name.toLower();
    return std::any_of(tails.begin(), tails.end(), [&](const QString &t) { return n.endsWith(t); });
}

Zip::Result Zip::pack(const QStringList &paths, const QString &to, const QString &password, std::atomic_bool &stop)
{
    if (paths.isEmpty())
        return {};
    const QString out = freeSpot(to);
    std::unique_ptr<archive, decltype(&archive_write_free)> a(archive_write_new(), archive_write_free);
    archive_write_set_format_zip(a.get());
    archive_write_set_options(a.get(), "hdrcharset=UTF-8");
    if (!password.isEmpty() && (archive_write_set_options(a.get(), "zip:encryption=aes256") != ARCHIVE_OK
                                || archive_write_set_passphrase(a.get(), password.toUtf8().constData()) != ARCHIVE_OK))
        return {tr("This laptop can’t lock ZIP files."), false, {}};
    if (archive_write_open_filename(a.get(), QFile::encodeName(out).constData()) != ARCHIVE_OK)
        return {tr("Couldn’t save the ZIP there."), false, {}};
    const auto fail = [&](const QString &why) {
        a.reset();
        QFile::remove(out);
        return Result{why, false, {}};
    };
    QByteArray part(1 << 18, Qt::Uninitialized);
    const auto put = [&](const QString &path, const QString &name) -> QString {
        const QFileInfo f(path);
        if (f.isSymLink() || (!f.isDir() && !f.isFile()) || f.absoluteFilePath() == out)
            return {};
        std::unique_ptr<archive_entry, decltype(&archive_entry_free)> e(archive_entry_new2(a.get()), archive_entry_free);
        archive_entry_set_pathname_utf8(e.get(), (f.isDir() ? name + u'/' : name).toUtf8().constData());
        archive_entry_set_filetype(e.get(), f.isDir() ? AE_IFDIR : AE_IFREG);
        archive_entry_set_perm(e.get(), f.isDir() || f.isExecutable() ? 0755 : 0644);
        archive_entry_set_mtime(e.get(), f.lastModified().toSecsSinceEpoch(), 0);
        QFile in(path);
        if (f.isFile()) {
            if (!in.open(QIODevice::ReadOnly))
                return tr("Couldn’t read %1.").arg(f.fileName());
            archive_entry_set_size(e.get(), in.size());
        }
        if (archive_write_header(a.get(), e.get()) < ARCHIVE_WARN)
            return tr("There isn’t enough room for the ZIP.");
        for (qint64 n; f.isFile() && !stop && (n = in.read(part.data(), part.size())) > 0;)
            if (archive_write_data(a.get(), part.constData(), n) < 0)
                return tr("There isn’t enough room for the ZIP.");
        return in.error() == QFileDevice::NoError ? QString() : tr("Couldn’t read %1.").arg(f.fileName());
    };
    for (const QString &p : paths) {
        const QFileInfo top(p);
        if (const QString why = put(p, top.fileName()); !why.isEmpty())
            return fail(why);
        if (!top.isDir() || top.isSymLink())
            continue;
        QDirIterator it(p, QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext() && !stop) {
            const QString inside = it.next();
            if (const QString why = put(inside, top.fileName() + inside.mid(p.size())); !why.isEmpty())
                return fail(why);
        }
    }
    if (stop)
        return fail({});
    if (archive_write_close(a.get()) != ARCHIVE_OK)
        return fail(tr("There isn’t enough room for the ZIP."));
    return {{}, false, out};
}

Zip::Result Zip::unpack(const QString &file, const QString &into, const QString &password, std::atomic_bool &stop)
{
    std::unique_ptr<archive, decltype(&archive_read_free)> a(archive_read_new(), archive_read_free);
    archive_read_support_format_all(a.get());
    archive_read_support_filter_all(a.get());
    archive_read_support_format_raw(a.get());      // a single squeezed file, such as notes.txt.gz
    if (!password.isEmpty())
        archive_read_add_passphrase(a.get(), password.toUtf8().constData());
    const auto locked = [&] {
        const QString why = QString::fromUtf8(archive_error_string(a.get())).toLower();
        return why.contains(u"passphrase") || why.contains(u"encrypt");
    };
    const QString bad = tr("This file is damaged, or it isn’t something bmcOS can open.");
    if (archive_read_open_filename(a.get(), QFile::encodeName(file).constData(), 1 << 18) != ARCHIVE_OK)
        return {bad, false, {}};
    // Built up beside where it goes, so a stopped or broken one leaves nothing half done.
    QTemporaryDir work(into + u"/.opening-XXXXXX"_s);
    if (!work.isValid())
        return {tr("You can’t save in that folder."), false, {}};
    QString base = QFileInfo(file).fileName();
    for (bool cut = true; cut && Zip::opens(base);) {
        cut = base.lastIndexOf(u'.') > 0;
        if (cut)
            base.truncate(base.lastIndexOf(u'.'));
    }
    const QString root = work.path() + u"/all"_s;
    QDir().mkdir(root);
    int count = 0;
    qint64 sinceCheck = 0;
    for (archive_entry *e = nullptr;;) {
        const int r = archive_read_next_header(a.get(), &e);
        if (r == ARCHIVE_EOF)
            break;
        if (r < ARCHIVE_WARN)
            return {locked() ? QString() : bad, locked(), {}};
        if (stop)
            return {};
        if (++count > kMostFiles)
            return {tr("There are too many files inside to open safely."), false, {}};
        if (archive_entry_is_encrypted(e) && password.isEmpty())
            return {{}, true, {}};
        const char *utf = archive_entry_pathname_utf8(e);
        QString name = safe(utf ? QString::fromUtf8(utf) : QString::fromLocal8Bit(archive_entry_pathname(e)));
        if (archive_format(a.get()) == ARCHIVE_FORMAT_RAW)
            name = base;
        const auto type = archive_entry_filetype(e);
        if (name.isEmpty() || (type != AE_IFREG && type != AE_IFDIR) || archive_entry_hardlink(e))
            continue;          // links and devices are left out
        const QString to = root + u'/' + name;
        if (type == AE_IFDIR) {
            QDir().mkpath(to);
            continue;
        }
        QDir().mkpath(QFileInfo(to).path());
        QFile out(to);
        if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate))
            return {tr("Couldn’t save %1.").arg(QFileInfo(name).fileName()), false, {}};
        QByteArray part(1 << 18, Qt::Uninitialized);
        for (la_ssize_t n; (n = archive_read_data(a.get(), part.data(), part.size())) != 0;) {
            if (stop)
                return {};
            if (n < 0)
                return {locked() ? QString() : bad, locked(), {}};
            sinceCheck += n;
            if (sinceCheck > (32 << 20)) {       // a tiny file can hold an enormous one
                sinceCheck = 0;
                if (QStorageInfo(into).bytesAvailable() < kSpare)
                    return {tr("There isn’t enough room to open it."), false, {}};
            }
            if (out.write(part.constData(), n) != n)
                return {tr("There isn’t enough room to open it."), false, {}};
        }
        out.close();
        if (archive_entry_perm(e) & 0100)
            out.setPermissions(out.permissions() | QFileDevice::ExeOwner);
        const auto when = archive_entry_mtime(e);
        if (when > 0 && out.open(QIODevice::ReadWrite))
            out.setFileTime(QDateTime::fromSecsSinceEpoch(when), QFileDevice::FileModificationTime);
    }
    const QStringList tops = QDir(root).entryList(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot);
    if (tops.isEmpty())
        return {tr("There is nothing inside."), false, {}};
    // One thing inside comes out by itself; more than one gets a folder.
    const QString from = tops.size() == 1 ? root + u'/' + tops.first() : root;
    const QString to = freeSpot(into + u'/' + (tops.size() == 1 ? tops.first() : base));
    if (!QDir().rename(from, to))
        return {tr("You can’t save in that folder."), false, {}};
    return {{}, false, to};
}
