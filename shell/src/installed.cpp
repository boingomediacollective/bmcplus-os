#include "installed.h"
#include <QDir>
#include <QFile>
#include <QHash>
#include <QStandardPaths>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace {
// These have a place of their own in the dock before they are installed.
const QHash<QString, QString> kPlaces{{u"com.obsproject.studio"_s, u"obs"_s}, {u"photoshop.exe"_s, u"photoshop"_s}};

QHash<QString, QString> entry(const QString &path)
{
    QHash<QString, QString> out;
    QFile f(path);
    if (f.size() > 1 << 20 || !f.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    bool inside = false;
    for (const QString &raw : QString::fromUtf8(f.readAll()).split(u'\n')) {
        const QString line = raw.trimmed();
        if (line.startsWith(u'[')) {
            if (inside)
                break;
            inside = line == "[Desktop Entry]"_L1;
        } else if (const auto at = line.indexOf(u'='); inside && at > 0 && !line.startsWith(u'#')) {
            out.insert(line.left(at).trimmed(), line.mid(at + 1).trimmed());
        }
    }
    return out;
}

// \s, \n, \t, \r and \\ in any value.
QString plain(const QString &v)
{
    QString out;
    for (qsizetype i = 0; i < v.size(); ++i) {
        if (v[i] != u'\\' || i + 1 == v.size()) {
            out += v[i];
            continue;
        }
        const QChar c = v[++i];
        out += c == u's' ? u' ' : c == u'n' ? u'\n' : c == u't' ? u'\t' : c == u'r' ? u'\r' : c;
    }
    return out;
}

QString findIcon(const QString &name, const QString &share)
{
    if (name.startsWith(u'/'))
        return QFile::exists(name) ? name : QString();
    if (name.isEmpty() || name.contains(u'/'))
        return {};
    for (const auto *size : {"256x256", "128x128", "scalable", "512x512", "96x96", "64x64", "48x48"})
        for (const auto *end : {".png", ".svg"}) {
            const QString p = share + u"/icons/hicolor/"_s + QLatin1StringView(size) + u"/apps/"_s + name + QLatin1StringView(end);
            if (QFile::exists(p))
                return p;
        }
    return {};
}
}

QString Installed::dockName(const QString &window) { return kPlaces.value(window.toLower()); }

QString Installed::flatpakFolder()
{
    const QString own = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/flatpak"_s;
    return qEnvironmentVariable("FLATPAK_USER_DIR", own);
}

QStringList Installed::folders()
{
    const QString share = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    return {share + u"/applications"_s, flatpakFolder() + u"/exports/share/applications"_s};
}

QStringList Installed::words(const QString &exec)
{
    QStringList out;
    QString word;
    bool any = false, quoted = false;
    const QString line = plain(exec);
    const auto done = [&] {
        // %f and friends stand for a file to open. Flatpak wraps them in @@ marks.
        if (any && word != "@@"_L1 && word != "@@u"_L1 && !(word.size() == 2 && word[0] == u'%' && word[1] != u'%'))
            out << word.replace(u"%%"_s, u"%"_s);
        word.clear();
        any = false;
    };
    for (qsizetype i = 0; i < line.size(); ++i) {
        const QChar c = line[i];
        if (c == u'"') {
            quoted = !quoted;
            any = true;
        } else if (quoted && c == u'\\' && i + 1 < line.size()) {
            word += line[++i];
        } else if (!quoted && c.isSpace()) {
            done();
        } else {
            word += c;
            any = true;
        }
    }
    done();
    return quoted ? QStringList() : out;
}

QList<InstalledApp> Installed::read(const QStringList &folders)
{
    QList<InstalledApp> out;
    QStringList seen;
    for (const QString &folder : folders)
        for (const QString &file : QDir(folder).entryList({u"*.desktop"_s}, QDir::Files, QDir::Name)) {
            const QString id = file.chopped(8);
            if (seen.contains(id))
                continue;
            seen << id;
            const auto e = entry(folder + u'/' + file);
            InstalledApp a;
            a.file = id;
            a.name = plain(e.value(u"Name"_s)).simplified();
            a.run = words(e.value(u"Exec"_s));
            if (e.value(u"Type"_s) != "Application"_L1 || a.name.isEmpty() || a.run.isEmpty()
                || e.value(u"NoDisplay"_s) == "true"_L1 || e.value(u"Hidden"_s) == "true"_L1 || e.value(u"Terminal"_s) == "true"_L1)
                continue;
            a.icon = findIcon(plain(e.value(u"Icon"_s)), QFileInfo(folder).path());
            a.window = e.value(u"StartupWMClass"_s, id).toLower();
            a.flatpak = e.value(u"X-Flatpak"_s);
            a.windows = e.value(u"X-BMC-Windows"_s);
            a.main = a.flatpak.isEmpty() || a.flatpak == id;
            // An app from the store can write any window name in its file, but not a different id. Only the real one gets the place.
            const QString place = a.flatpak.isEmpty() && !dockName(a.window).isEmpty() ? dockName(a.window) : dockName(id);
            const bool taken = std::any_of(out.cbegin(), out.cend(), [&](const InstalledApp &o) { return o.id == place; });
            a.id = place.isEmpty() || taken ? id : place;
            out << a;
        }
    std::sort(out.begin(), out.end(), [](const auto &a, const auto &b) { return a.name.localeAwareCompare(b.name) < 0; });
    return out;
}
