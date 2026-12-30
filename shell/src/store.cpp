#include "store.h"
#include "prefs.h"
#include "run.h"
#include <QCryptographicHash>
#include <QDateTime>
#include <QDirIterator>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QImageReader>
#include <QImageWriter>
#include <QPainter>
#include <QPainterPath>
#include <QRawFont>
#include <QScreen>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThread>
#include <queue>

using namespace Qt::StringLiterals;

namespace {
QString home(const char *name) { return QDir::homePath() + u'/' + QString::fromUtf8(name); }
QString trash() { return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/Trash"_s; }
QString cache() { return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation); }
QString apps() { return qEnvironmentVariable("FLATPAK_USER_DIR", QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/flatpak"_s); }
QString fontFolder() { return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/fonts"_s; }

struct Big { qint64 bytes; QString path; bool operator>(const Big &o) const { return bytes > o.bytes; } };
struct Sum { QVariantList parts, large; };

qint64 weigh(const QString &folder, std::priority_queue<Big, std::vector<Big>, std::greater<>> *big)
{
    qint64 all = 0;
    QDirIterator it(folder, QDir::Files | QDir::Hidden | QDir::System | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext() && !QThread::currentThread()->isInterruptionRequested()) {
        it.next();
        const qint64 n = it.fileInfo().size();
        all += n;
        if (big && n > 20 * 1000 * 1000 && !it.filePath().contains(u"/.")) {
            big->push({n, it.filePath()});
            if (big->size() > 12)
                big->pop();
        }
    }
    return all;
}
}

Store::Store(Prefs *prefs, QObject *parent) : QObject(parent), m_prefs(prefs)
{
    readFonts();
    m_hourly.setInterval(3600 * 1000);
    connect(&m_hourly, &QTimer::timeout, this, &Store::sweepTrash);
    m_hourly.start();
}

QString Store::size(double b)
{
    for (const auto &[unit, name] : {std::pair{1e12, u"TB"_s}, {1e9, u"GB"_s}, {1e6, u"MB"_s}, {1e3, u"KB"_s}})
        if (b >= unit)
            return QString::number(b / unit, 'f', b / unit < 10 && unit >= 1e9 ? 1 : 0) + u' ' + name;
    return QString::number(qint64(b)) + u" B"_s;
}

void Store::room()
{
    const QStorageInfo disk(QDir::homePath());
    const qint64 left = disk.bytesAvailable();
    if (disk.isValid() && left < qMin<qint64>(disk.bytesTotal() / 12, 5'000'000'000))
        Q_EMIT low(size(double(left)));
}

void Store::look()
{
    const QStorageInfo disk(QDir::homePath());
    m_total = double(disk.bytesTotal());
    m_left = double(disk.bytesAvailable());
    if (m_busy) {
        Q_EMIT changed();
        return;
    }
    m_busy = true;
    Q_EMIT changed();
    // Counting can take a while, so it never happens on the desktop's own thread.
    auto *t = QThread::create([this] {
        auto sum = std::make_shared<Sum>();
        std::priority_queue<Big, std::vector<Big>, std::greater<>> big;
        const QList<std::tuple<QString, QString, QString>> places{
            {u"videos"_s, tr("Videos"), home("Videos")}, {u"pictures"_s, tr("Pictures"), home("Pictures")}, {u"music"_s, tr("Music"), home("Music")},
            {u"documents"_s, tr("Documents"), home("Documents")}, {u"downloads"_s, tr("Downloads"), home("Downloads")}, {u"desktop"_s, tr("Desktop"), home("Desktop")},
            {u"apps"_s, tr("Apps"), apps()}, {u"trash"_s, tr("Trash"), trash()}, {u"cache"_s, tr("Temporary files"), cache()}};
        for (const auto &[id, name, path] : places)
            sum->parts << QVariantMap{{u"id"_s, id}, {u"name"_s, name}, {u"path"_s, path}, {u"bytes"_s, double(weigh(path, id == u"apps" || id == u"cache" || id == u"trash" ? nullptr : &big))}};
        std::stable_sort(sum->parts.begin(), sum->parts.end(), [](const QVariant &a, const QVariant &b) { return a.toMap()[u"bytes"_s].toDouble() > b.toMap()[u"bytes"_s].toDouble(); });
        while (!big.empty()) {
            sum->large.prepend(QVariantMap{{u"name"_s, big.top().path.section(u'/', -1)}, {u"path"_s, big.top().path}, {u"bytes"_s, double(big.top().bytes)}});
            big.pop();
        }
        QMetaObject::invokeMethod(this, [this, sum] { m_parts = sum->parts; m_large = sum->large; m_busy = false; Q_EMIT changed(); });
    });
    t->setPriority(QThread::LowestPriority);
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    connect(this, &QObject::destroyed, t, [t] { t->requestInterruption(); t->wait(); }, Qt::DirectConnection);
    t->start();
}

void Store::clean(const QString &id)
{
    if (id == u"cache") {
        // Only what apps make again by themselves. Our own running files stay.
        for (const QFileInfo &f : QDir(cache()).entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot))
            if (f.fileName() != u"BMC" && !f.isSymLink())
                f.isDir() ? (void)QDir(f.absoluteFilePath()).removeRecursively() : (void)QFile::remove(f.absoluteFilePath());
        look();
    } else if (id == u"apps") {
        Run::start(this, u"flatpak"_s, {u"uninstall"_s, u"--user"_s, u"--unused"_s, u"-y"_s, u"--noninteractive"_s}, [this](int, const QString &) { look(); }, {}, 300000);
    }
}

int Store::sweep(const QString &folder, int days, const QDateTime &now)
{
    int gone = 0;
    if (days <= 0)
        return 0;
    const QDir info(folder + u"/info"_s);
    for (const QFileInfo &f : info.entryInfoList({u"*.trashinfo"_s}, QDir::Files)) {
        QFile file(f.absoluteFilePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        QDateTime when;
        for (const QByteArray &l : file.readAll().split('\n'))
            if (l.startsWith("DeletionDate="))
                when = QDateTime::fromString(QString::fromLatin1(l.mid(13).trimmed()), Qt::ISODate);
        if (!when.isValid() || when.daysTo(now) < days)
            continue;
        const QFileInfo what(folder + u"/files/"_s + f.completeBaseName());
        const bool ok = what.isDir() && !what.isSymLink() ? QDir(what.absoluteFilePath()).removeRecursively() : QFile::remove(what.absoluteFilePath()) || !what.exists();
        if (ok) {
            file.remove();
            ++gone;
        }
    }
    return gone;
}

void Store::sweepTrash()
{
    if (const int n = sweep(trash(), m_prefs->value(u"trashDays"_s).toInt(), QDateTime::currentDateTime()))
        Q_EMIT swept(n);
}

QString Store::wallFolder() { return QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + u"/Backgrounds"_s; }

QString Store::keepPicture(const QString &from, const QString &folder, int widest, QString *problem)
{
    QImageReader r(from);
    r.setAutoTransform(true);          // phone photos carry which way is up
    r.setDecideFormatFromContent(true);
    const QSize real = r.size();
    if (!r.canRead() || real.isEmpty()) {
        *problem = tr("“%1” isn’t a picture bmcOS can open.").arg(QFileInfo(from).fileName());
        return {};
    }
    if (real.width() * qint64(real.height()) > 200000000) {
        *problem = tr("“%1” is too large.").arg(QFileInfo(from).fileName());
        return {};
    }
    // A picture far wider than the screen only costs memory, and this laptop has little.
    if (qMax(real.width(), real.height()) > widest)
        r.setScaledSize(real.scaled(widest, widest, Qt::KeepAspectRatio));
    const QImage img = r.read();
    if (img.isNull()) {
        *problem = tr("“%1” couldn’t be read.").arg(QFileInfo(from).fileName());
        return {};
    }
    QDir().mkpath(folder);
    const bool clear = img.hasAlphaChannel();
    QCryptographicHash h(QCryptographicHash::Sha1);
    h.addData(QByteArrayView(reinterpret_cast<const char *>(img.constBits()), img.sizeInBytes()));
    QString base = QFileInfo(from).completeBaseName().left(60);
    base.replace(u'/', u' ');
    const QString to = folder + u"/%1 %2.%3"_s.arg(base, QString::fromLatin1(h.result().toHex().left(6)), clear ? u"png"_s : u"jpg"_s);
    if (QFile::exists(to))
        return to;   // the same picture was brought in before
    QImageWriter w(to);
    w.setQuality(93);
    if (!w.write(img)) {
        *problem = tr("There isn’t room to keep that picture.");
        QFile::remove(to);
        return {};
    }
    return to;
}

void Store::addWalls(const QStringList &files)
{
    // The largest screen decides, with a little extra for the slow drift.
    int widest = 1920;
    for (QScreen *s : QGuiApplication::screens())
        widest = qMax(widest, int(qMax(s->size().width(), s->size().height()) * s->devicePixelRatio()));
    widest = qMin(4096, widest * 11 / 10);
    auto *t = QThread::create([this, files, widest] {
        QStringList out;
        QString problem;
        for (const QString &f : files.mid(0, 50))
            if (const QString kept = keepPicture(f, wallFolder(), widest, &problem); !kept.isEmpty())
                out << kept;
        QMetaObject::invokeMethod(this, [this, out, problem] {
            QStringList all = m_prefs->value(u"ownWalls"_s).toStringList();
            for (const QString &p : out)
                if (!all.contains(p))
                    all << p;
            m_prefs->put(u"ownWalls"_s, all);
            Q_EMIT wallsAdded(out, problem);
        });
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    t->start();
}

void Store::dropWall(const QString &path)
{
    QStringList all = m_prefs->value(u"ownWalls"_s).toStringList();
    if (!all.removeOne(path))
        return;
    m_prefs->put(u"ownWalls"_s, all);
    if (QFileInfo(path).absolutePath() == wallFolder())   // only our copy, never the picture it came from
        QFile::remove(path);
}

QStringList Store::choices(const QString &folder) const
{
    QStringList out;
    const QDir d(folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) : folder);
    for (const QFileInfo &f : d.entryInfoList({u"*.jpg"_s, u"*.jpeg"_s, u"*.png"_s, u"*.webp"_s, u"*.bmp"_s, u"*.gif"_s, u"*.avif"_s, u"*.heic"_s, u"*.tif"_s, u"*.tiff"_s}, QDir::Files, QDir::Time))
        out << f.absoluteFilePath();
    return out;
}

QString Store::addAppPicture(const QString &file)
{
    QImageReader r(file);
    r.setAutoTransform(true);
    r.setDecideFormatFromContent(true);
    if (!r.canRead())
        return {};
    if (const QSize s = r.size(); s.isValid())
        r.setScaledSize(s.scaled(512, 512, Qt::KeepAspectRatioByExpanding));
    QImage img = r.read();
    if (img.isNull())
        return {};
    const int side = qMin(img.width(), img.height());
    img = img.copy((img.width() - side) / 2, (img.height() - side) / 2, side, side).scaled(256, 256, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_ARGB32_Premultiplied);
    if (!r.supportsAnimation() && !img.hasAlphaChannel())
        img = img.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    // A photo gets the same rounded corners as every other tile. A picture with its own shape keeps it.
    if (qAlpha(img.pixel(0, 0)) == 255) {
        QImage round(img.size(), QImage::Format_ARGB32_Premultiplied);
        round.fill(Qt::transparent);
        QPainter p(&round);
        p.setRenderHint(QPainter::Antialiasing);
        QPainterPath path;
        path.addRoundedRect(QRectF(0, 0, 256, 256), 60, 60);
        p.setClipPath(path);
        p.drawImage(0, 0, img);
        p.end();
        img = round;
    }
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmcplus/icons"_s;
    QDir().mkpath(folder);
    const QString to = folder + u'/' + QString::number(QDateTime::currentMSecsSinceEpoch(), 36) + u".png"_s;
    return img.save(to) ? to : QString();
}

void Store::readFonts()
{
    // Fonts a founder installed. The Fonts app puts them there.
    static QSet<QString> had;
    m_fonts.clear();
    QDirIterator it(fontFolder(), {u"*.ttf"_s, u"*.otf"_s}, QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString f = it.next();
        const QString family = QRawFont(f, 12).familyName();
        if (family.isEmpty() || m_fonts.contains(family))
            continue;
        if (!had.contains(f) && !QFontDatabase::hasFamily(family))
            QFontDatabase::addApplicationFont(f);
        had.insert(f);
        m_fonts << family;
    }
    m_fonts.sort();
    Q_EMIT fontsChanged();
}
