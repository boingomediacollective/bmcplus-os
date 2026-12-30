#include "windows.h"
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QtEndian>

using namespace Qt::StringLiterals;

namespace {
// The same place image/parts/windows uses: the roomy folder when there is one.
QString root()
{
    const QString roomy = u"/var/lib/bmcplus/space"_s;
    return QFileInfo(roomy).isWritable() ? roomy : QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmcplus"_s;
}
}

Windows::Windows(QObject *parent, const QString &helper)
    : QObject(parent)
    , m_helper(helper.isEmpty() ? u"/usr/lib/bmcplus/windows"_s : helper)
    , m_available(QFileInfo(m_helper).isExecutable() && (!helper.isEmpty() || QFileInfo::exists(u"/usr/lib/bmcplus/wine/bin/wine"_s)))
{
    const QStringList list = QSettings().value(u"windowsTrusted"_s).toStringList();
    m_trusted = QSet<QString>(list.begin(), list.end());
}

// A file that changed since is a new file.
QString Windows::markOf(const QString &path)
{
    const QFileInfo f(path);
    return u"%1|%2|%3"_s.arg(f.size()).arg(f.lastModified().toMSecsSinceEpoch()).arg(f.canonicalFilePath());
}

QString Windows::problemWith(const QString &path) const
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return tr("That file couldn’t be opened.");
    const QString end = QFileInfo(path).suffix().toLower();
    if (f.size() == 0)
        return tr("The file is empty. Download it again.");
    if (end == "msi"_L1)
        return f.read(4) == QByteArrayView("\xd0\xcf\x11\xe0", 4) ? QString() : tr("This isn’t a complete installer. Download it again.");
    if (end != "exe"_L1)
        return {};
    const QByteArray top = f.read(64);
    if (!top.startsWith("MZ"))
        return tr("This isn’t a complete Windows program. Download it again.");
    if (top.size() < 64)
        return {};
    const quint32 at = qFromLittleEndian<quint32>(top.constData() + 60);
    if (!f.seek(at))
        return {};
    const QByteArray head = f.read(6);
    if (head.startsWith(QByteArrayView("PE\0\0", 4)) && head.size() == 6 && qFromLittleEndian<quint16>(head.constData() + 4) == 0xaa64)
        return tr("This program is made for ARM laptops. Look for the “x64” or “64-bit” download.");
    return {};
}

void Windows::run(const QString &path)
{
    const QFileInfo f(path);
    const QString name = f.fileName();
    if (!m_available)
        return void(Q_EMIT failed(name, tr("This version of bmcOS can’t open Windows programs.")));
    if (const QString why = problemWith(path); !why.isEmpty())
        return void(Q_EMIT failed(name, why));
    if (!m_trusted.contains(markOf(path)) && !f.canonicalFilePath().startsWith(root() + u"/windows/"))
        return void(Q_EMIT ask(path, name));
    go({u"run"_s, f.canonicalFilePath()}, name);
}

void Windows::trust(const QString &path)
{
    if (!m_available || !QFileInfo(path).isFile())
        return void(Q_EMIT failed(QFileInfo(path).fileName(), tr("That file isn’t there anymore.")));
    m_trusted.insert(markOf(path));
    QSettings().setValue(u"windowsTrusted"_s, QStringList(m_trusted.begin(), m_trusted.end()));
    run(path);
}

void Windows::remove(const QString &id)
{
    go({u"remove"_s, id}, id, id);
}

void Windows::stopAll()
{
    QProcess::startDetached(m_helper, {u"stop"_s});
}

QString Windows::room() const
{
    return QLocale().formattedDataSize(qMax<qint64>(0, QStorageInfo(QDir(root()).exists() ? root() : QDir::homePath()).bytesAvailable()), 1, QLocale::DataSizeTraditionalFormat);
}

void Windows::go(const QStringList &words, const QString &name, const QString &id)
{
    // Left running when the desktop closes; the helper finishes on its own.
    auto *p = new QProcess(this);
    p->setProcessChannelMode(QProcess::ForwardedErrorChannel);
    connect(p, &QProcess::readyReadStandardOutput, this, [this, p, name] {
        QStringList ids, names;
        while (p->canReadLine()) {
            const QString line = QString::fromUtf8(p->readLine()).trimmed();
            if (line.startsWith(u"installed ")) {
                ids << line.section(u' ', 1, 1);
                names << line.section(u' ', 2);
            } else if (line.startsWith(u"failed ")) {
                Q_EMIT failed(name, line.mid(7));
            } else if (line.startsWith(u"removed ")) {
                Q_EMIT removed(line.mid(8));
            }
        }
        if (!ids.isEmpty())
            Q_EMIT installed(ids, names);
    });
    const auto over = [this, p] {
        p->deleteLater();
        --m_running;
        Q_EMIT runningChanged();
    };
    connect(p, &QProcess::finished, this, [this, over, name, id](int code) {
        if (!id.isEmpty() && code != 0)
            Q_EMIT failed(name, tr("It wasn’t removed."));
        over();
    });
    connect(p, &QProcess::errorOccurred, this, [this, over, name](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        Q_EMIT failed(name, tr("It couldn’t be started."));
        over();
    });
    ++m_running;
    Q_EMIT runningChanged();
    if (words.first() == "run"_L1)
        Q_EMIT started(name);
    // A group of its own, so a program that misbehaves can't take the desktop with it.
    if (QStandardPaths::findExecutable(u"systemd-run"_s).isEmpty() || !m_helper.startsWith(u"/usr/lib/bmcplus"))
        p->start(m_helper, words);
    else
        p->start(u"systemd-run"_s, QStringList{u"--user"_s, u"--scope"_s, u"--quiet"_s, u"--collect"_s, u"--"_s, m_helper} + words);
}
