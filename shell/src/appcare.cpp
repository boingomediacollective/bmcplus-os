#include "appcare.h"
#include "installed.h"
#include "programs.h"
#include "run.h"
#include <QDir>
#include <QFile>
#include <QMimeDatabase>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace {
struct Kind { const char *id, *name; QStringList types; };
const QList<Kind> &kinds()
{
    static const QList<Kind> all{
        {"web", QT_TRANSLATE_NOOP("AppCare", "Web pages"), {u"x-scheme-handler/https"_s, u"x-scheme-handler/http"_s, u"text/html"_s}},
        {"mail", QT_TRANSLATE_NOOP("AppCare", "Email links"), {u"x-scheme-handler/mailto"_s}},
        {"picture", QT_TRANSLATE_NOOP("AppCare", "Pictures"), {u"image/png"_s, u"image/jpeg"_s, u"image/webp"_s, u"image/gif"_s, u"image/avif"_s, u"image/svg+xml"_s}},
        {"video", QT_TRANSLATE_NOOP("AppCare", "Videos"), {u"video/mp4"_s, u"video/x-matroska"_s, u"video/quicktime"_s, u"video/webm"_s}},
        {"sound", QT_TRANSLATE_NOOP("AppCare", "Music and sound"), {u"audio/mpeg"_s, u"audio/flac"_s, u"audio/x-wav"_s, u"audio/vnd.wave"_s, u"audio/ogg"_s, u"audio/mp4"_s}},
        {"text", QT_TRANSLATE_NOOP("AppCare", "Text files"), {u"text/plain"_s, u"text/markdown"_s}},
        {"pdf", QT_TRANSLATE_NOOP("AppCare", "PDF files"), {u"application/pdf"_s}},
        {"zip", QT_TRANSLATE_NOOP("AppCare", "ZIP files"), {u"application/zip"_s, u"application/x-7z-compressed"_s, u"application/vnd.rar"_s}},
        {"psd", QT_TRANSLATE_NOOP("AppCare", "Photoshop files"), {u"image/vnd.adobe.photoshop"_s}},
    };
    return all;
}
bool isFlatpak(const QString &id)
{
    static const QRegularExpression re(u"^[A-Za-z_][A-Za-z0-9_-]*(\\.[A-Za-z_][A-Za-z0-9_-]*){2,}$"_s);
    return id.size() < 200 && re.match(id).hasMatch();
}
struct Right { const char *id, *name, *info, *group, *key, *yes, *no; QStringList values; };
const QList<Right> &rights()
{
    static const QList<Right> all{
        {"files", QT_TRANSLATE_NOOP("AppCare", "All your files"), QT_TRANSLATE_NOOP("AppCare", "Without it, the app only gets files you open in it."), "Context", "filesystems", "--filesystem=host", "--nofilesystem=host", {u"host"_s, u"home"_s}},
        {"net", QT_TRANSLATE_NOOP("AppCare", "Internet and network"), "", "Context", "shared", "--share=network", "--unshare=network", {u"network"_s}},
        {"devices", QT_TRANSLATE_NOOP("AppCare", "Cameras and other devices"), QT_TRANSLATE_NOOP("AppCare", "Webcams, capture cards and game controllers."), "Context", "devices", "--device=all", "--nodevice=all", {u"all"_s}},
        {"sound", QT_TRANSLATE_NOOP("AppCare", "Sound and microphone"), "", "Context", "sockets", "--socket=pulseaudio", "--nosocket=pulseaudio", {u"pulseaudio"_s}},
        {"x11", QT_TRANSLATE_NOOP("AppCare", "Older window system"), QT_TRANSLATE_NOOP("AppCare", "Some older apps need it. It lets them see what other older apps show."), "Context", "sockets", "--socket=x11", "--nosocket=x11", {u"x11"_s}},
        {"print", QT_TRANSLATE_NOOP("AppCare", "Printers"), "", "Context", "sockets", "--socket=cups", "--nosocket=cups", {u"cups"_s}},
    };
    return all;
}
}

AppCare::AppCare(Programs *programs, const QString &file, QObject *parent) : QObject(parent), m_programs(programs), m_file(file)
{
    if (programs)
        connect(programs, &Programs::installedChanged, this, &AppCare::refresh);
    refresh();
}

QString AppCare::file() const { return m_file.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/mimeapps.list"_s : m_file; }

QStringList AppCare::types(const QString &kind)
{
    for (const Kind &k : kinds())
        if (kind == QLatin1StringView(k.id))
            return k.types;
    return {};
}

QHash<QString, QString> AppCare::read() const
{
    QHash<QString, QString> out;
    QFile f(file());
    if (!f.open(QIODevice::ReadOnly))
        return out;
    bool here = false;
    for (const QByteArray &raw : f.readAll().split('\n')) {
        const QString line = QString::fromUtf8(raw).trimmed();
        if (line.startsWith(u'['))
            here = line == u"[Default Applications]";
        else if (here && line.contains(u'='))
            out[line.section(u'=', 0, 0).trimmed()] = line.section(u'=', 1).section(u';', 0, 0).trimmed();
    }
    return out;
}

void AppCare::refresh()
{
    // Every installed app says in its .desktop file which types it opens.
    QHash<QString, QStringList> opens;     // .desktop name -> types
    for (const QString &folder : Installed::folders()) {
        QDir d(folder);
        for (const QString &n : d.entryList({u"*.desktop"_s}, QDir::Files)) {
            QFile f(d.filePath(n));
            if (opens.contains(n) || !f.open(QIODevice::ReadOnly))
                continue;
            for (const QByteArray &l : f.readAll().split('\n'))
                if (l.startsWith("MimeType="))
                    opens[n] = QString::fromUtf8(l.mid(9)).trimmed().split(u';', Qt::SkipEmptyParts);
        }
    }
    const auto now = read();
    m_openers.clear();
    const QVariantList apps = m_programs ? m_programs->installed() : QVariantList();
    for (const Kind &k : kinds()) {
        QVariantList choices;
        QString current;
        if (QStringList{u"picture"_s, u"video"_s, u"sound"_s, u"text"_s, u"pdf"_s, u"zip"_s}.contains(QLatin1StringView(k.id)))
            choices << QVariantMap{{u"id"_s, QString()}, {u"name"_s, tr("bmcOS")}};
        for (const QVariant &v : apps) {
            const QVariantMap a = v.toMap();
            const QString desk = a[u"file"_s].toString() + u".desktop"_s;
            const QStringList can = opens.value(desk);
            if (!std::any_of(k.types.begin(), k.types.end(), [&](const QString &t) { return can.contains(t); }))
                continue;
            choices << QVariantMap{{u"id"_s, a[u"id"_s]}, {u"name"_s, a[u"name"_s]}};
            if (now.value(k.types.first()) == desk)
                current = a[u"id"_s].toString();
        }
        if (current.isEmpty() && !choices.isEmpty())
            current = choices.first().toMap()[u"id"_s].toString();
        m_openers << QVariantMap{{u"id"_s, QString::fromLatin1(k.id)}, {u"name"_s, tr(k.name)}, {u"now"_s, current}, {u"choices"_s, choices}};
    }
    Q_EMIT changed();
}

void AppCare::setOpener(const QString &kind, const QString &app)
{
    const QStringList want = types(kind);
    if (want.isEmpty())
        return;
    QString desk;
    for (const QVariant &v : m_programs ? m_programs->installed() : QVariantList())
        if (v.toMap()[u"id"_s] == app)
            desk = v.toMap()[u"file"_s].toString() + u".desktop"_s;
    if (desk.isEmpty() && !app.isEmpty())
        return;
    // Other apps read and write this file too, so only our lines change.
    QStringList lines;
    if (QFile f(file()); f.open(QIODevice::ReadOnly))
        lines = QString::fromUtf8(f.readAll()).trimmed().split(u'\n');
    qsizetype at = lines.indexOf(u"[Default Applications]"_s);
    if (at < 0) {
        lines << u"[Default Applications]"_s;
        at = lines.size() - 1;
    }
    qsizetype i = at + 1;
    while (i < lines.size() && !lines[i].startsWith(u'['))
        want.contains(lines[i].section(u'=', 0, 0).trimmed()) ? lines.removeAt(i) : (void)++i;
    if (!desk.isEmpty())
        for (const QString &t : want)
            lines.insert(at + 1, t + u'=' + desk);
    lines.removeAll(QString());
    QDir().mkpath(QFileInfo(file()).path());
    QSaveFile f(file());
    if (f.open(QIODevice::WriteOnly)) {
        f.write(lines.join(u'\n').toUtf8() + '\n');
        f.commit();
    }
    refresh();
}

QString AppCare::opener(const QString &kind, const QString &path) const
{
    QString type = types(kind).value(0);
    if (type.isEmpty() && !path.isEmpty())
        type = QMimeDatabase().mimeTypeForFile(path).name();
    const QString desk = read().value(type);
    if (!desk.isEmpty() && m_programs)
        for (const QVariant &v : m_programs->installed())
            if (v.toMap()[u"file"_s].toString() + u".desktop"_s == desk)
                return v.toMap()[u"id"_s].toString();
    return {};
}

QVariantList AppCare::readRights(const QString &text)
{
    QHash<QString, QStringList> has;
    for (const QString &l : text.split(u'\n'))
        if (l.contains(u'='))
            has[l.section(u'=', 0, 0).trimmed()] += l.section(u'=', 1).trimmed().split(u';', Qt::SkipEmptyParts);
    QVariantList out;
    for (const Right &r : rights()) {
        const QStringList now = has.value(QString::fromLatin1(r.key));
        const bool on = std::any_of(r.values.begin(), r.values.end(), [&](const QString &v) { return now.contains(v) || now.contains(v + u":ro"_s); });
        out << QVariantMap{{u"id"_s, QString::fromLatin1(r.id)}, {u"name"_s, tr(r.name)}, {u"info"_s, *r.info ? tr(r.info) : QString()}, {u"on"_s, on}};
    }
    return out;
}

void AppCare::look(const QString &app)
{
    m_looking = isFlatpak(app) ? app : QString();
    m_rights.clear();
    Q_EMIT rightsChanged();
    if (!m_looking.isEmpty())
        Run::start(this, u"flatpak"_s, {u"info"_s, u"--user"_s, u"--show-permissions"_s, app}, [this, app](int code, const QString &out) {
            if (code == 0 && app == m_looking) {
                m_rights = readRights(out);
                Q_EMIT rightsChanged();
            }
        });
}

void AppCare::allow(const QString &app, const QString &right, bool on)
{
    if (!isFlatpak(app))
        return;
    for (const Right &r : rights())
        if (right == QLatin1StringView(r.id)) {
            QStringList args{u"override"_s, u"--user"_s, QString::fromLatin1(on ? r.yes : r.no)};
            if (right == u"files" && !on)
                args << u"--nofilesystem=home"_s;
            Run::start(this, u"flatpak"_s, args << app, [this, app](int, const QString &) { look(app); });
        }
}

void AppCare::resetRights(const QString &app)
{
    if (isFlatpak(app))
        Run::start(this, u"flatpak"_s, {u"override"_s, u"--user"_s, u"--reset"_s, app}, [this, app](int, const QString &) { look(app); });
}
