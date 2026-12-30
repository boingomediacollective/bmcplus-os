#include "prefs.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSValue>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace {
using Rule = Prefs::Rule;
const QStringList kLevels{u"all"_s, u"quiet"_s, u"list"_s, u"off"_s};
Rule word(const char *k, const char *normal, const char *only) { return {k, QString::fromLatin1(normal), QString::fromLatin1(only).split(u' ')}; }
Rule text(const char *k, const char *normal = "") { return {k, QString::fromLatin1(normal), {}}; }
Rule yes(const char *k, bool normal) { return {k, normal, {}}; }
Rule number(const char *k, int normal, int least, int most) { return {k, normal, {}, double(least), double(most)}; }
Rule list(const char *k, QStringList normal = {}) { return {k, normal, {}}; }
Rule map(const char *k) { return {k, QVariantMap(), {}}; }
Rule here(Rule r) { r.here = true; return r; }
constexpr qint64 kBiggest = 1 << 20;
const QStringList kLook{u"look"_s, u"effects"_s, u"wall"_s, u"highlight"_s, u"moving"_s, u"motion"_s, u"dockLeft"_s, u"dockSize"_s, u"dockGrows"_s};
}

const QList<Rule> &Prefs::rules()
{
    static const QList<Rule> all{
        // Appearance
        text("accent"), word("autoLook", "off", "off hours"), number("lightFrom", 7, 0, 23), number("darkFrom", 19, 0, 23),
        number("glassDark", 100, 40, 160), number("round", 100, 0, 180), text("font", "Geist"), number("textScale", 100, 85, 150),
        word("iconStyle", "platinum", "platinum line blue color"), word("iconTile", "dark", "dark light accent none"), number("iconRound", 100, 0, 210),
        word("folderColor", "platinum", "platinum blue gold red green violet"), map("appPics"), here(map("folderPics")),
        // Background
        text("ownWall"), list("ownWalls"), text("plainColor", "#0a1222"), number("wallDim", 0, 0, 80), number("wallBlur", 0, 0, 40), number("wallColor", 100, 0, 160),
        word("wallFit", "fill", "fill fit center"), word("wallTurn", "off", "off hour day start"),
        // Desktop and widgets
        yes("deskFiles", true), yes("deskTrash", true), yes("deskApps", true), number("deskIcon", 100, 80, 150), number("widgetSize", 100, 80, 140), yes("widgetLock", false),
        word("widgetGrid", "0", "0 10 20 40"), yes("weekMonday", false),
        // Dock
        yes("dockTips", true), yes("dockDots", true), number("dockGrow", 116, 100, 180), yes("dockGlass", true), yes("dockAlone", false), number("dockGap", 4, 0, 16),
        // Top bar
        word("barShape", "joined", "joined full floating"), yes("barApp", true), yes("barSearch", true), yes("barPower", true), yes("barPercent", true),
        word("barDate", "day", "none day date"), yes("barSeconds", false),
        // Windows and workspaces
        word("winButtons", "right", "right left"), word("winFocus", "click", "click hover"), yes("snap", true), yes("snapTop", true),
        word("winDouble", "fill", "fill minimize nothing"), word("winPlace", "center", "center smart mouse"),
        word("cornerTL", "none", "none all desktop lock search"), word("cornerTR", "none", "none all desktop lock search"),
        word("cornerBL", "none", "none all desktop lock search"), word("cornerBR", "none", "none all desktop lock search"),
        number("spaces", 1, 1, 9), word("altTab", "thumbnail_grid", "thumbnail_grid compact big_icons"), word("newScreen", "ask", "ask extend mirror only"),
        // Notifications
        number("noteTime", 6, 2, 30), word("noteCorner", "top", "top bottom"), yes("noteSound", true), yes("noteLocked", false), yes("quietRecording", true), yes("quietFull", false),
        yes("quietNight", false), number("quietFrom", 22, 0, 23), number("quietTo", 7, 0, 23), map("noteApps"),
        // Lock screen
        word("lockClock", "small", "small thin big none"), yes("lockName", true), word("lockLogo", "white", "white platinum none"), yes("lockEdition", true),
        word("lockWall", "own", "own desktop black"),
        // Sound
        number("alertLevel", 100, 0, 100), yes("clickSounds", true), yes("over100", false), here(number("rate", 0, 0, 192000)), here(number("buffer", 0, 0, 4096)),
        // Display
        here(word("night", "off", "off always hours")), number("nightWarm", 45, 5, 100), number("nightFrom", 21, 0, 23), number("nightTo", 7, 0, 23),
        // Keyboard and pointer
        list("layouts", {u"us"_s}), word("capsKey", "caps", "caps ctrl esc off"), number("keyDelay", 400, 150, 1000), number("keyRate", 30, 2, 80), yes("numLock", true),
        map("shortcuts"), number("cursorSize", 24, 24, 96),
        // Accessibility
        yes("contrast", false), yes("solid", false), yes("focusRing", false), word("filter", "off", "off gray red green blue invert"), number("filterStrength", 100, 10, 100),
        yes("zoomKeys", true), number("zoomStep", 125, 105, 200), yes("magnifier", false), yes("sticky", false), yes("stickyLatch", true), yes("slowKeys", false),
        number("slowDelay", 300, 50, 1500), yes("bounceKeys", false), number("bounceDelay", 300, 50, 1500), yes("mouseKeys", false), yes("toggleBeep", false), yes("mono", false),
        yes("flash", false), yes("screenKeys", false), yes("reader", false), yes("findPointer", false),
        // Power
        here(number("offAfter", 10, 0, 120)), here(number("sleepAfter", 20, 0, 240)), here(number("offAfterPlug", 15, 0, 120)), here(number("sleepAfterPlug", 0, 0, 240)),
        here(word("powerKey", "menu", "menu sleep lock off nothing")),
        yes("awakeBusy", true), number("lowAt", 15, 5, 40), word("lowDo", "warn", "warn quiet"),
        // Apps, storage, time, privacy
        list("startApps"), here(number("trashDays", 30, 0, 90)), yes("spaceWarn", true), word("dateStyle", "words", "words us iso eu"), yes("recents", true),
        word("usb", "ask", "ask open nothing"), yes("clips", true), yes("clipPaste", true), yes("cameraCards", true),
        // Phones
        yes("phoneReceive", true), text("phoneName"), word("phoneFolder", "Downloads", "Downloads Desktop Pictures Videos Documents"),
        // Developer tools
        here(yes("dev", false)), here(yes("fps", false)), here(yes("paint", false)), here(yes("slowMotion", false)), number("termSize", 11, 7, 24),
        word("termColors", "bmc", "bmc black paper matrix"), here(list("undo")),
    };
    return all;
}

const QList<Rule> &Prefs::shellRules()
{
    static const QList<Rule> all{
        word("look", "dark", "dark light"), here(word("effects", "", "light full")), word("wall", "dark", "dark crystal monolith silk eclipse deep formation pearl ice own plain"),
        word("highlight", "blue", "blue platinum sky red gold own"), yes("moving", true), {"motion", QString(), {QString(), u"off"_s, u"quick"_s, u"smooth"_s}},
        yes("dockGrows", true), yes("dockLeft", false), number("dockSize", 100, 70, 140), yes("dockHides", true), yes("clock24", false), number("lockAfter", 10, 0, 240),
        yes("sounds", true), yes("startSound", true), list("widgets", {u"perf"_s, u"export"_s, u"cal"_s}), yes("recSound", true),
        list("docked", {u"hub"_s, u"files"_s, u"toolbox"_s, u"settings"_s, u"brave"_s, u"obs"_s, u"photoshop"_s, u"shared"_s}),
    };
    return all;
}

bool Prefs::fits(const Rule &r, QVariant &v)
{
    if (v.canConvert<QJSValue>())
        v = v.value<QJSValue>().toVariant();
    switch (r.normal.typeId()) {
    case QMetaType::Bool:
        if (v.typeId() == QMetaType::QString)
            v = v.toString() == u"true";
        else if (v.typeId() != QMetaType::Bool)
            return false;
        return true;
    case QMetaType::Int: {
        bool ok = false;
        const double n = v.toDouble(&ok);
        if (!ok || v.typeId() == QMetaType::Bool || !(n >= r.least && n <= r.most))
            return false;
        v = qRound(n);
        return true;
    }
    case QMetaType::QStringList: {
        if (v.typeId() != QMetaType::QStringList && v.typeId() != QMetaType::QVariantList && v.typeId() != QMetaType::QString)
            return false;
        const QStringList l = v.typeId() == QMetaType::QString && v.toString().isEmpty() ? QStringList() : v.toStringList();
        if (l.size() > 200 || std::any_of(l.begin(), l.end(), [](const QString &s) { return s.size() > 4096; }))
            return false;
        v = l;
        return true;
    }
    case QMetaType::QVariantMap: {
        if (v.typeId() != QMetaType::QVariantMap)
            return false;
        const QVariantMap m = v.toMap();
        return m.size() <= 500 && std::all_of(m.begin(), m.end(), [](const QVariant &e) { return e.toString().size() <= 4096; });
    }
    default:
        if (v.typeId() != QMetaType::QString || v.toString().size() > 4096)
            return false;
        return r.only.isEmpty() || r.only.contains(v.toString());
    }
}

Prefs::Prefs(bool readOnly, QObject *parent) : QQmlPropertyMap(this, parent), m_readOnly(readOnly)
{
    QSettings s;
    for (const Rule &r : rules()) {
        const QString key = QString::fromLatin1(r.key);
        QVariant v = s.value(u"pref/"_s + key, r.normal);
        insert(key, fits(r, v) ? v : r.normal);
    }
    connect(this, &QQmlPropertyMap::valueChanged, this, &Prefs::turned);
    freeze();
}

QVariant Prefs::updateValue(const QString &key, const QVariant &input)
{
    for (const Rule &r : rules()) {
        if (key != QLatin1StringView(r.key))
            continue;
        QVariant v = input;
        if (!fits(r, v))
            return value(key);
        if (!m_readOnly)
            QSettings().setValue(u"pref/"_s + key, v);
        return v;
    }
    return value(key);
}

void Prefs::put(const QString &key, const QVariant &v)
{
    const QVariant now = updateValue(key, v);
    if (now == value(key))
        return;
    insert(key, now);
    Q_EMIT turned(key, now);
}

QVariant Prefs::normal(const QString &key) const
{
    for (const auto *table : {&rules(), &shellRules()})
        for (const Rule &r : *table)
            if (key == QLatin1StringView(r.key))
                return r.normal;
    return {};
}

void Prefs::reset(const QStringList &keys)
{
    QSettings s;
    bool shell = false;
    for (const QString &k : keys) {
        if (contains(k)) {
            put(k, normal(k));
        } else if (std::any_of(shellRules().begin(), shellRules().end(), [&](const Rule &r) { return k == QLatin1StringView(r.key); })) {
            s.remove(k);
            shell = true;
        }
    }
    s.sync();
    if (shell)
        Q_EMIT shellReset();
}

void Prefs::resetAll()
{
    QStringList all;
    for (const auto *table : {&rules(), &shellRules()})
        for (const Rule &r : *table)
            all << QString::fromLatin1(r.key);
    all.removeAll(u"undo"_s);   // the way back from risky changes stays
    reset(all);
}

QVariantMap Prefs::all() const
{
    QVariantMap out;
    for (const Rule &r : rules())
        if (!r.here)
            out[QString::fromLatin1(r.key)] = value(QString::fromLatin1(r.key));
    const QSettings s;
    for (const Rule &r : shellRules()) {
        const QString k = QString::fromLatin1(r.key);
        if (QVariant v = s.value(k, r.normal); !r.here && fits(r, v))
            out[k] = v;
    }
    return out;
}

void Prefs::take(const QVariantMap &values)
{
    for (const Rule &r : rules()) {
        const QString k = QString::fromLatin1(r.key);
        if (!r.here && values.contains(k))
            put(k, values[k]);
    }
    QSettings s;
    for (const Rule &r : shellRules()) {
        const QString k = QString::fromLatin1(r.key);
        if (QVariant v = values.value(k); !r.here && values.contains(k) && fits(r, v))
            s.setValue(k, v);
    }
    s.sync();
    Q_EMIT shellReset();
}

QString Prefs::exportTo(const QString &path)
{
    QVariantMap values = all();
    // Pictures and apps on this laptop mean nothing on another one.
    for (const char *k : {"ownWall", "ownWalls", "appPics", "folderPics"})
        values.remove(QString::fromLatin1(k));
    if (values[u"wall"_s] == u"own"_s)
        values[u"wall"_s] = u"dark"_s;
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return tr("The file couldn’t be saved there.");
    f.write(QJsonDocument(QJsonObject{{u"bmcOS"_s, u"setup"_s}, {u"version"_s, 1}, {u"choices"_s, QJsonObject::fromVariantMap(values)}}).toJson());
    return f.commit() ? QString() : tr("The file couldn’t be saved there.");
}

QString Prefs::importFrom(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > kBiggest)
        return tr("That file couldn’t be opened.");
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    if (o[u"bmcOS"].toString() != u"setup" || !o[u"choices"].isObject())
        return tr("That isn’t a bmcOS setup file.");
    QVariantMap values = o[u"choices"].toObject().toVariantMap();
    // A file from somewhere else may never start programs or point at files here.
    for (const char *k : {"startApps", "openers", "ownWall", "ownWalls", "appPics", "folderPics"})
        values.remove(QString::fromLatin1(k));
    take(values);
    return {};
}

QVariantList Prefs::looks() const
{
    QSettings s;
    s.beginGroup(u"looks"_s);
    QVariantList out;
    for (const QString &k : s.childKeys())
        out << QVariantMap{{u"name"_s, QString::fromUtf8(QByteArray::fromHex(k.toLatin1()))}, {u"choices"_s, s.value(k)}};
    return out;
}

void Prefs::saveLook(const QString &raw)
{
    const QString name = raw.trimmed().left(40);
    if (name.isEmpty())
        return;
    QVariantMap keep, every = all();
    for (const QString &k : kLook)
        if (every.contains(k))
            keep[k] = every[k];
    for (const char *k : {"accent", "glassDark", "round", "font", "iconStyle", "iconTile", "iconRound", "folderColor", "ownWall", "plainColor", "wallDim", "wallBlur",
                          "wallColor", "wallFit", "dockGlass", "dockGap", "dockGrow", "barShape"})
        keep[QString::fromLatin1(k)] = every[QString::fromLatin1(k)];
    QSettings().setValue(u"looks/"_s + QString::fromLatin1(name.toUtf8().toHex()), keep);
    Q_EMIT looksChanged();
}

void Prefs::useLook(const QString &name) { take(QSettings().value(u"looks/"_s + QString::fromLatin1(name.toUtf8().toHex())).toMap()); }

void Prefs::dropLook(const QString &name)
{
    QSettings().remove(u"looks/"_s + QString::fromLatin1(name.toUtf8().toHex()));
    Q_EMIT looksChanged();
}

QVariantList Prefs::readPage(const QString &source, const QString &page, const QString &name, const QString &icon)
{
    // Rows are written as  title: "…"  with an optional  info: "…"  and  find: "…"  on the same line.
    static const QRegularExpression title(uR"re(\btitle: "([^"\n]+)")re"_s), info(uR"re(\binfo: "([^"\n]+)")re"_s), words(uR"re(\bfind: "([^"\n]+)")re"_s);
    QVariantList out;
    for (const QStringView line : QStringView(source).split(u'\n')) {
        qsizetype from = 0;
        QList<QRegularExpressionMatch> hits;
        while (true) {
            const auto m = title.matchView(line, from);
            if (!m.hasMatch())
                break;
            hits << m;
            from = m.capturedEnd();
        }
        for (qsizetype i = 0; i < hits.size(); ++i) {
            const QStringView rest = line.mid(hits[i].capturedEnd(), (i + 1 < hits.size() ? hits[i + 1].capturedStart() : line.size()) - hits[i].capturedEnd());
            out << QVariantMap{{u"title"_s, hits[i].captured(1)}, {u"info"_s, info.matchView(rest).captured(1)}, {u"find"_s, words.matchView(rest).captured(1)},
                               {u"page"_s, page}, {u"pageName"_s, name}, {u"icon"_s, icon}};
        }
    }
    return out;
}

QString Prefs::day(const QDateTime &when, bool full)
{
    const QString style = QSettings().value(u"pref/dateStyle"_s).toString();
    return QLocale().toString(when, style == u"us" ? u"M/d/yyyy"_s : style == u"eu" ? u"d/M/yyyy"_s : style == u"iso" ? u"yyyy-MM-dd"_s : full ? u"MMMM d, yyyy"_s : u"MMM d, yyyy"_s)
        + u", "_s + QLocale().toString(when, QSettings().value(u"clock24"_s).toString() == u"true" ? u"HH:mm"_s : u"h:mm AP"_s);
}

void Prefs::index(const QVariantList &pages)
{
    m_index.clear();
    for (const QVariant &v : pages) {
        const QVariantMap p = v.toMap();
        const QString id = p[u"id"_s].toString(), name = p[u"name"_s].toString(), icon = p[u"icon"_s].toString();
        m_index << QVariantMap{{u"title"_s, name}, {u"info"_s, QString()}, {u"find"_s, p[u"find"_s]}, {u"page"_s, id}, {u"pageName"_s, name}, {u"icon"_s, icon}, {u"whole"_s, true}};
        QFile f(u":/qt/qml/BMC/"_s + p[u"file"_s].toString());
        if (f.open(QIODevice::ReadOnly))
            m_index += readPage(QString::fromUtf8(f.readAll()), id, name, icon);
    }
}

QVariantList Prefs::find(const QString &raw) const
{
    const QStringList words = raw.toLower().split(u' ', Qt::SkipEmptyParts);
    if (words.isEmpty())
        return {};
    struct Hit { int score; QVariantMap row; };
    QList<Hit> hits;
    for (const QVariant &v : m_index) {
        const QVariantMap r = v.toMap();
        const QString title = r[u"title"_s].toString().toLower(), more = (r[u"info"_s].toString() + u' ' + r[u"find"_s].toString()).toLower(), page = r[u"pageName"_s].toString().toLower();
        int score = 0;
        for (const QString &w : words) {
            const int s = title.startsWith(w) ? 40 : title.contains(u' ' + w) ? 30 : title.contains(w) ? 14 : more.contains(w) ? 8 : page.contains(w) ? 3 : 0;
            if (!s) {
                score = 0;
                break;
            }
            score += s;
        }
        if (score)
            hits << Hit{score + (r[u"whole"_s].toBool() ? 25 : 0), r};
    }
    std::stable_sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) { return a.score > b.score; });
    QVariantList out;
    for (const Hit &h : hits.mid(0, 40))
        out << h.row;
    return out;
}
