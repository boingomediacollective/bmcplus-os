#include "fontbox.h"
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QSet>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace {
constexpr qint64 kLargest = 64 * 1024 * 1024;
bool same(const QString &a, const QString &b)
{
    QFile x(a), y(b);
    return x.size() == y.size() && x.open(QIODevice::ReadOnly) && y.open(QIODevice::ReadOnly) && x.readAll() == y.readAll();
}
}

FontBox::FontBox(QObject *parent, const QString &folder)
    : QObject(parent)
    , m_dir(folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/fonts"_s : folder)
{
    for (const QFileInfo &f : m_dir.entryInfoList(QDir::Files))
        if (fits(f.filePath()))
            load(f.absoluteFilePath());
}

bool FontBox::fits(const QString &path)
{
    static const QSet<QString> kinds{u"ttf"_s, u"otf"_s, u"ttc"_s, u"otc"_s};
    const QFileInfo f(path);
    return f.isFile() && f.size() <= kLargest && kinds.contains(f.suffix().toLower());
}

void FontBox::load(const QString &file)
{
    const int id = QFontDatabase::addApplicationFont(file);
    if (id >= 0)
        m_mine.insert(file, {id, QFontDatabase::applicationFontFamilies(id)});
}

QVariantList FontBox::families() const
{
    QSet<QString> mine;
    for (const Mine &m : m_mine)
        for (const QString &n : m.names)
            mine << n;
    QVariantList out;
    const QStringList all = QFontDatabase::families();
    for (const QString &f : all)
        if (!f.startsWith(u'.') && !QFontDatabase::isPrivateFamily(f))
            out << QVariantMap{{u"name"_s, f}, {u"mine"_s, mine.contains(f)}, {u"styles"_s, int(QFontDatabase::styles(f).size())}};
    return out;
}

QStringList FontBox::styles(const QString &family) const { return QFontDatabase::styles(family); }

QStringList FontBox::peek(const QString &path)
{
    if (m_peek >= 0)
        QFontDatabase::removeApplicationFont(std::exchange(m_peek, -1));
    if (!fits(path))
        return {};
    m_peek = QFontDatabase::addApplicationFont(path);
    return m_peek < 0 ? QStringList() : QFontDatabase::applicationFontFamilies(m_peek);
}

bool FontBox::has(const QString &path) const
{
    for (auto it = m_mine.cbegin(); it != m_mine.cend(); ++it)
        if (same(it.key(), path))
            return true;
    return false;
}

QString FontBox::add(const QStringList &paths)
{
    m_dir.mkpath(u"."_s);
    QString problem;
    for (const QString &p : paths) {
        const int id = fits(p) ? QFontDatabase::addApplicationFont(p) : -1;
        if (id < 0) {
            problem = tr("%1 isn’t a font bmcOS can use.").arg(QFileInfo(p).fileName());
            continue;
        }
        QFontDatabase::removeApplicationFont(id);
        if (has(p))
            continue;
        const QFileInfo f(p);
        QString to = m_dir.absoluteFilePath(f.fileName());
        for (int i = 2; QFile::exists(to); ++i)
            to = m_dir.absoluteFilePath(u"%1 %2.%3"_s.arg(f.completeBaseName()).arg(i).arg(f.suffix()));
        if (!QFile::copy(p, to)) {
            problem = tr("%1 couldn’t be added. Is there room left?").arg(f.fileName());
            continue;
        }
        QFile::setPermissions(to, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther);
        load(to);
    }
    Q_EMIT changed();
    return problem;
}

QString FontBox::remove(const QString &family)
{
    QString problem;
    const QStringList files = m_mine.keys();
    for (const QString &file : files) {
        if (!m_mine[file].names.contains(family))
            continue;
        if (!QFile::moveToTrash(file) && !QFile::remove(file)) {
            problem = tr("%1 couldn’t be removed.").arg(family);
            continue;
        }
        QFontDatabase::removeApplicationFont(m_mine.take(file).id);
    }
    Q_EMIT changed();
    return problem;
}
