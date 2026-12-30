#include "notebook.h"
#include <QDateTime>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace {
constexpr qint64 kLongest = 2 * 1024 * 1024;
}

NoteBook::NoteBook(QObject *parent, const QString &folder)
    : QObject(parent)
    , m_dir(folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + u"/Notes"_s : folder)
{
    m_dir.mkpath(u"."_s);
    m_soon.setSingleShot(true);
    m_soon.setInterval(250);
    connect(&m_soon, &QTimer::timeout, this, &NoteBook::look);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, &m_soon, qOverload<>(&QTimer::start));
    m_watch.addPath(m_dir.path());
    look();
}

bool NoteBook::ours(const QString &id) const
{
    return id.endsWith(u".txt"_s) && !id.contains(u'/') && !id.startsWith(u'.');
}

QString NoteBook::path(const QString &id) const { return ours(id) ? m_dir.absoluteFilePath(id) : QString(); }

void NoteBook::look()
{
    QVariantList now;
    for (const QFileInfo &f : m_dir.entryInfoList({u"*.txt"_s}, QDir::Files, QDir::Time)) {
        if (f.size() > kLongest)
            continue;
        const QString text = read(f.fileName());
        const QStringList lines = text.split(u'\n', Qt::SkipEmptyParts);
        QString title, line;
        for (const QString &l : lines) {
            if (l.trimmed().isEmpty())
                continue;
            if (title.isEmpty())
                title = l.trimmed().left(120);
            else {
                line = l.trimmed().left(160);
                break;
            }
        }
        now << QVariantMap{{u"id"_s, f.fileName()}, {u"title"_s, title}, {u"line"_s, line}, {u"when"_s, f.lastModified()}, {u"text"_s, text}};
    }
    if (now == m_notes)
        return;
    m_notes = now;
    Q_EMIT changed();
}

QString NoteBook::read(const QString &id) const
{
    QFile f(path(id));
    return ours(id) && f.size() <= kLongest && f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}

QString NoteBook::create()
{
    const QString stem = tr("New note");
    for (int i = 1; i < 10000; ++i) {
        const QString id = (i == 1 ? stem : u"%1 %2"_s.arg(stem).arg(i)) + u".txt"_s;
        QFile f(m_dir.absoluteFilePath(id));
        if (f.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
            f.close();
            look();
            return id;
        }
        if (!f.exists())
            break;
    }
    return {};
}

QString NoteBook::keep(const QString &id, const QString &text)
{
    if (!ours(id))
        return tr("That isn’t a note.");
    const QByteArray raw = text.toUtf8();
    if (raw.size() > kLongest)
        return tr("This note is too long to save. Split it in two.");
    QSaveFile f(path(id));
    f.setDirectWriteFallback(true);
    if (!f.open(QIODevice::WriteOnly) || f.write(raw) != raw.size() || !f.commit())
        return tr("It couldn’t be saved. %1").arg(f.errorString());
    look();
    return {};
}

QString NoteBook::nameFor(const QString &text)
{
    QString first;
    for (const QString &l : text.split(u'\n'))
        if (first = l.trimmed(); !first.isEmpty())
            break;
    static const QRegularExpression odd(u"[/\\\\:*?\"<>|\\x00-\\x1f☐☑]"_s);
    first.replace(odd, u" "_s);
    first = first.simplified().left(60).trimmed();
    static const QRegularExpression ends(u"^[. ]+|[. ]+$"_s);
    return first.remove(ends);
}

QString NoteBook::settle(const QString &id)
{
    if (!ours(id))
        return id;
    const QString want = nameFor(read(id));
    if (want.isEmpty())
        return id;
    static const QRegularExpression counted(u" \\d+$"_s);
    const QString now = id.chopped(4);
    if (now == want || QString(now).remove(counted) == want)
        return id;
    for (int i = 1; i < 1000; ++i) {
        const QString next = (i == 1 ? want : u"%1 %2"_s.arg(want).arg(i)) + u".txt"_s;
        if (m_dir.exists(next))
            continue;
        if (!m_dir.rename(id, next))
            return id;
        look();
        return next;
    }
    return id;
}
