#include "cards.h"
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QPointer>
#include <fcntl.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

Cards::~Cards()
{
    m_stop = true;
    if (m_work)
        m_work->wait();
}

QStringList Cards::media(const QString &root)
{
    static const QSet<QString> kinds{u"jpg"_s, u"jpeg"_s, u"heic"_s, u"heif"_s, u"hif"_s, u"png"_s, u"tif"_s, u"tiff"_s, u"dng"_s, u"raw"_s, u"cr2"_s, u"cr3"_s, u"nef"_s, u"nrw"_s, u"arw"_s, u"raf"_s, u"orf"_s,
                                     u"rw2"_s, u"pef"_s, u"srw"_s, u"gpr"_s, u"mp4"_s, u"mov"_s, u"mts"_s, u"m2ts"_s, u"mxf"_s, u"avi"_s, u"mkv"_s, u"m4v"_s, u"3gp"_s, u"insv"_s, u"braw"_s, u"r3d"_s, u"wav"_s};
    QStringList out;
    if (!QDir(root + u"/DCIM"_s).exists() && !QDir(root + u"/PRIVATE"_s).exists() && !QDir(root + u"/CONTENTS"_s).exists() && !QDir(root + u"/XDROOT"_s).exists())
        return out;
    for (const char *place : {"DCIM", "PRIVATE", "CONTENTS", "XDROOT", "CLIP", "MP_ROOT"}) {
        QDirIterator it(root + u'/' + QLatin1String(place), QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
        while (it.hasNext() && out.size() < 100000) {
            it.next();
            if (kinds.contains(it.fileInfo().suffix().toLower()) && !it.fileName().startsWith(u'.'))
                out << it.filePath();
        }
    }
    out.sort();
    return out;
}

void Cards::look(const QString &id, const QString &root)
{
    auto *t = QThread::create([this, id, root] {
        const QStringList all = media(root);
        double bytes = 0;
        for (const QString &f : all)
            bytes += QFileInfo(f).size();
        QMetaObject::invokeMethod(this, [this, id, root, n = int(all.size()), bytes] { Q_EMIT found(id, root, n, bytes); }, Qt::QueuedConnection);
    });
    t->setParent(this);
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    t->start();
}

static bool sameInside(const QString &a, const QString &b)
{
    QFile x(a), y(b);
    if (x.size() != y.size() || !x.open(QIODevice::ReadOnly) || !y.open(QIODevice::ReadOnly))
        return false;
    while (!x.atEnd()) {
        const QByteArray p = x.read(1 << 20);
        if (p.isEmpty() || p != y.read(1 << 20))
            return false;
    }
    return x.error() == QFile::NoError && y.error() == QFile::NoError;
}

Cards::Result Cards::bring(const QString &from, const QString &into, std::atomic<bool> &stop, const std::function<void(qint64)> &moved)
{
    const QFileInfo about(from);
    const QString day = into + u'/' + about.lastModified().toString(u"yyyy-MM-dd"_s);
    if (!QDir().mkpath(day))
        return Failed;
    QString to = day + u'/' + about.fileName();
    for (int n = 2; QFile::exists(to); ++n) {
        if (sameInside(from, to)) {
            moved(about.size());
            return There;
        }
        to = u"%1/%2 (%3).%4"_s.arg(day, about.completeBaseName()).arg(n).arg(about.suffix());
    }
    const QString half = to + u".part"_s;
    QFile in(from), out(half);
    if (!in.open(QIODevice::ReadOnly) || !out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return Failed;
    QCryptographicHash sent(QCryptographicHash::Blake2b_256);
    bool good = true;
    qint64 all = 0;
    while (good && !stop) {
        const QByteArray p = in.read(1 << 20);
        if (p.isEmpty())
            break;
        good = out.write(p) == p.size();
        sent.addData(p);
        all += p.size();
        moved(p.size());
    }
    good = good && !stop && in.error() == QFile::NoError && all == about.size() && out.flush() && fsync(out.handle()) == 0;
    if (good) {
        out.setFileTime(about.lastModified(), QFileDevice::FileModificationTime);
        posix_fadvise(out.handle(), 0, 0, POSIX_FADV_DONTNEED);      // so the check reads the drive, not memory
        out.close();
        QFile back(half);
        QCryptographicHash got(QCryptographicHash::Blake2b_256);
        good = back.open(QIODevice::ReadOnly) && got.addData(&back) && got.result() == sent.result();
    }
    out.close();
    if (!good || !QFile::rename(half, to)) {
        QFile::remove(half);
        return Failed;
    }
    return Copied;
}

void Cards::copy(const QString &id, const QString &root, const QString &into)
{
    if (m_work)
        return;
    m_stop = false;
    m_part = 0;
    m_work = QThread::create([this, id, root, into] {
        const QStringList all = media(root);
        double whole = 1, gone = 0, told = 0;
        for (const QString &f : all)
            whole += QFileInfo(f).size();
        int n[3] = {};
        for (const QString &f : all) {
            if (m_stop)
                break;
            const auto say = [&](qint64 more) {
                gone += more;
                if (gone - told < 4e6 && gone < whole - 1)
                    return;
                told = gone;
                QMetaObject::invokeMethod(this, [this, p = gone / whole, name = QFileInfo(f).fileName()] { m_part = p; m_doing = name; Q_EMIT changed(); }, Qt::QueuedConnection);
            };
            ++n[bring(f, into, m_stop, say)];
        }
        if (m_stop && n[Failed] > 0)
            --n[Failed];      // the one it was in the middle of
        QMetaObject::invokeMethod(this, [this, id, into, c = n[Copied], t = n[There], f = n[Failed], s = bool(m_stop)] {
            m_work->wait();
            m_work->deleteLater();
            m_work = nullptr;
            Q_EMIT changed();
            Q_EMIT finished(id, c, t, f, into, s);
        }, Qt::QueuedConnection);
    });
    m_work->start();
    Q_EMIT changed();
}
