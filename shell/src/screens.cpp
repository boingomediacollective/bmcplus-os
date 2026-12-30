#include "screens.h"
#include "run.h"
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QScreen>
#include <QStandardPaths>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace {
const QString kTool = u"kscreen-doctor"_s;
int degrees(int flag) { return flag == 2 ? 90 : flag == 4 ? 180 : flag == 8 ? 270 : 0; }
QString word(int degrees) { return degrees == 90 ? u"left"_s : degrees == 180 ? u"inverted"_s : degrees == 270 ? u"right"_s : u"none"_s; }
}

Screens::Screens(QObject *parent) : QObject(parent)
{
    m_soon.setSingleShot(true);
    m_soon.setInterval(400);
    connect(&m_soon, &QTimer::timeout, this, &Screens::refresh);
    m_count.setInterval(1000);
    connect(&m_count, &QTimer::timeout, this, [this] {
        if (--m_left <= 0)
            undo();
        else
            Q_EMIT tryingChanged();
    });
    if (qGuiApp) {
        const auto watch = [this](QScreen *s) { connect(s, &QScreen::geometryChanged, &m_soon, qOverload<>(&QTimer::start)); m_soon.start(); };
        for (QScreen *s : QGuiApplication::screens())
            watch(s);
        connect(qGuiApp, &QGuiApplication::screenAdded, this, watch);
        connect(qGuiApp, &QGuiApplication::screenRemoved, &m_soon, qOverload<>(&QTimer::start));
    }
}

QVariantList Screens::read(const QByteArray &json)
{
    QVariantList out;
    const QJsonArray outputs = QJsonDocument::fromJson(json).object()[u"outputs"].toArray();
    QHash<int, QString> names;
    for (const auto &v : outputs)
        names[v[u"id"].toInt()] = v[u"name"].toString();
    for (const auto &v : outputs) {
        const QJsonObject o = v.toObject();
        if (!o[u"connected"].toBool())
            continue;
        const QString name = o[u"name"].toString(), now = o[u"currentModeId"].toString();
        const bool built = name.startsWith(u"eDP") || name.startsWith(u"LVDS") || name.startsWith(u"DSI");
        QStringList best;
        for (const auto &p : o[u"preferredModes"].toArray())
            best << p.toString();
        QVariantMap s{{u"name"_s, name}, {u"built"_s, built}, {u"on"_s, o[u"enabled"].toBool()}, {u"main"_s, o[u"enabled"].toBool() && o[u"priority"].toInt() == 1},
                      {u"scale"_s, o[u"scale"].toDouble(1)}, {u"turn"_s, degrees(o[u"rotation"].toInt(1))}, {u"x"_s, o[u"pos"][u"x"].toInt()}, {u"y"_s, o[u"pos"][u"y"].toInt()},
                      {u"mirrors"_s, names.value(o[u"replicationSource"].toInt())}, {u"mode"_s, now}, {u"best"_s, best.value(0)},
                      {u"hasHdr"_s, o.contains(u"hdr")}, {u"hdr"_s, o[u"hdr"].toBool()}, {u"hasVrr"_s, o.contains(u"vrrPolicy")}, {u"vrr"_s, o[u"vrrPolicy"].toInt()},
                      {u"hasProfile"_s, o.contains(u"iccProfilePath")}, {u"profile"_s, o[u"iccProfilePath"].toString()},
                      {u"bright"_s, o.contains(u"brightness") ? o[u"brightness"].toDouble() : -1.}};
        const QString maker = (o[u"vendor"].toString() + u' ' + o[u"model"].toString()).trimmed();
        s[u"title"_s] = built ? tr("Built-in screen") : !maker.isEmpty() ? maker : name;
        QVariantList sizes;
        for (const auto &m : o[u"modes"].toArray()) {
            const int w = m[u"size"][u"width"].toInt(), h = m[u"size"][u"height"].toInt();
            const double hz = m[u"refreshRate"].toDouble();
            const QString id = m[u"id"].toString();
            if (id == now) {
                s[u"width"_s] = w;
                s[u"height"_s] = h;
                s[u"hz"_s] = hz;
            }
            auto it = std::find_if(sizes.begin(), sizes.end(), [&](const QVariant &e) { const auto x = e.toMap(); return x[u"w"_s] == w && x[u"h"_s] == h; });
            if (it == sizes.end())
                it = sizes.insert(sizes.end(), QVariantMap{{u"w"_s, w}, {u"h"_s, h}, {u"best"_s, false}, {u"rates"_s, QVariantList()}});
            QVariantMap e = it->toMap();
            QVariantList rates = e[u"rates"_s].toList();
            const bool twice = std::any_of(rates.begin(), rates.end(), [&](const QVariant &r) { return qAbs(r.toMap()[u"hz"_s].toDouble() - hz) < .3 && r.toMap()[u"id"_s] != now; });
            if (!twice || id == now)
                rates << QVariantMap{{u"id"_s, id}, {u"hz"_s, hz}};
            std::sort(rates.begin(), rates.end(), [](const QVariant &a, const QVariant &b) { return a.toMap()[u"hz"_s].toDouble() > b.toMap()[u"hz"_s].toDouble(); });
            e[u"rates"_s] = rates;
            if (best.contains(id))
                e[u"best"_s] = true;
            *it = e;
        }
        std::sort(sizes.begin(), sizes.end(), [](const QVariant &a, const QVariant &b) {
            const auto x = a.toMap(), y = b.toMap();
            return x[u"w"_s].toInt() * x[u"h"_s].toInt() > y[u"w"_s].toInt() * y[u"h"_s].toInt();
        });
        s[u"sizes"_s] = sizes;
        // What it takes up on the desktop, turned and scaled.
        const bool side = s[u"turn"_s].toInt() % 180 != 0;
        const double k = qMax(.25, s[u"scale"_s].toDouble());
        s[u"w"_s] = qRound((side ? s[u"height"_s] : s[u"width"_s]).toInt() / k);
        s[u"h"_s] = qRound((side ? s[u"width"_s] : s[u"height"_s]).toInt() / k);
        out << s;
    }
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) { return a.toMap()[u"built"_s].toBool() > b.toMap()[u"built"_s].toBool(); });
    return out;
}

void Screens::refresh()
{
    Run::start(this, kTool, {u"-j"_s}, [this](int code, const QString &out) {
        if (code != 0)
            return;
        const QVariantList now = read(out.toUtf8());
        const bool first = !m_ready;
        QStringList names;
        for (const QVariant &v : now) {
            const QVariantMap s = v.toMap();
            names << s[u"name"_s].toString();
            if (!first && !m_seen.contains(names.last()))
                Q_EMIT arrived(names.last(), s[u"title"_s].toString());
        }
        m_seen = names;
        m_ready = true;
        if (now != m_list || first) {
            m_list = now;
            Q_EMIT changed();
        }
    });
}

const QVariantMap Screens::find(const QString &name) const
{
    for (const QVariant &v : m_list)
        if (v.toMap()[u"name"_s] == name)
            return v.toMap();
    return {};
}

void Screens::set(const QStringList &words, const QStringList &back)
{
    QStringList full;
    for (const QString &w : words)
        full << u"output."_s + w;
    Run::start(this, kTool, full, [this, back](int code, const QString &) {
        if (code != 0)
            Q_EMIT failed(tr("This screen didn’t take that."));
        else if (!back.isEmpty()) {
            m_back = back;
            m_trying = true;
            m_left = 15;
            m_count.start();
            Q_EMIT tryingChanged();
        }
        m_soon.start();
    });
}

void Screens::keep()
{
    m_count.stop();
    m_back.clear();
    m_trying = false;
    Q_EMIT tryingChanged();
}

void Screens::undo()
{
    const QStringList back = m_back;
    keep();
    if (!back.isEmpty())
        set(back);
}

void Screens::setMode(const QString &name, const QString &mode)
{
    const QString was = find(name)[u"mode"_s].toString();
    if (!was.isEmpty() && was != mode)
        set({name + u".mode."_s + mode}, {name + u".mode."_s + was});
}

void Screens::addSize(const QString &name, int w, int h, int hz)
{
    if (find(name).isEmpty() || w < 640 || h < 480 || w > 7680 || h > 4320 || hz < 24 || hz > 240) {
        Q_EMIT failed(tr("Use a size from 640 by 480 up to 7680 by 4320."));
        return;
    }
    set({u"%1.addCustomMode.%2.%3.%4.full"_s.arg(name).arg(w).arg(h).arg(hz * 1000)});
}

void Screens::setScale(const QString &name, double scale)
{
    const double was = find(name)[u"scale"_s].toDouble();
    if (was > 0 && scale >= .5 && scale <= 3 && !qFuzzyCompare(was, scale))
        set({name + u".scale."_s + QString::number(scale)}, {name + u".scale."_s + QString::number(was)});
}

void Screens::turn(const QString &name, int d)
{
    const QVariantMap s = find(name);
    if (!s.isEmpty() && d % 90 == 0)
        set({name + u".rotation."_s + word(d)}, {name + u".rotation."_s + word(s[u"turn"_s].toInt())});
}

QString Screens::placing(const QVariantList &list, const QString &name, const QString &side)
{
    QVariantMap main, me;
    for (const QVariant &v : list) {
        const QVariantMap s = v.toMap();
        if (s[u"name"_s] == name)
            me = s;
        else if (s[u"main"_s].toBool() || (main.isEmpty() && s[u"on"_s].toBool()))
            main = s;
    }
    if (main.isEmpty() || me.isEmpty())
        return {};
    const int x = main[u"x"_s].toInt(), y = main[u"y"_s].toInt();
    if (side == u"left")
        return u"%1,%2"_s.arg(x - me[u"w"_s].toInt()).arg(y);
    if (side == u"right")
        return u"%1,%2"_s.arg(x + main[u"w"_s].toInt()).arg(y);
    if (side == u"above")
        return u"%1,%2"_s.arg(x).arg(y - me[u"h"_s].toInt());
    if (side == u"below")
        return u"%1,%2"_s.arg(x).arg(y + main[u"h"_s].toInt());
    return {};
}

void Screens::place(const QString &name, const QString &side)
{
    const QString at = placing(m_list, name, side);
    if (at.isEmpty())
        return;
    // The tool only takes places from 0 up, so everything moves over when needed.
    const int x = at.section(u',', 0, 0).toInt(), y = at.section(u',', 1, 1).toInt(), dx = qMax(0, -x), dy = qMax(0, -y);
    QStringList words;
    for (const QVariant &v : m_list) {
        const QVariantMap s = v.toMap();
        const bool me = s[u"name"_s] == name;
        if (s[u"on"_s].toBool() || me)
            words << u"%1.position.%2,%3"_s.arg(s[u"name"_s].toString()).arg((me ? x : s[u"x"_s].toInt()) + dx).arg((me ? y : s[u"y"_s].toInt()) + dy);
    }
    set(words);
}

void Screens::setMain(const QString &name) { set({name + u".primary"_s}); }

void Screens::setOn(const QString &name, bool on)
{
    const qsizetype lit = std::count_if(m_list.begin(), m_list.end(), [](const QVariant &v) { return v.toMap()[u"on"_s].toBool(); });
    if (!on && lit < 2) {
        Q_EMIT failed(tr("One screen has to stay on."));
        return;
    }
    set({name + (on ? u".enable"_s : u".disable"_s)}, on ? QStringList() : QStringList{name + u".enable"_s});
}

void Screens::mirror(const QString &name, const QString &source) 
{
    if (source.isEmpty()) {
        set({name + u".mirror.none"_s});
        place(name, u"right"_s);
    } else if (source != name && !find(source).isEmpty()) {
        set({source + u".position.0,0"_s, name + u".position.0,0"_s, name + u".mirror."_s + source});
    }
}
void Screens::setHdr(const QString &name, bool on) { set({name + (on ? u".hdr.enable"_s : u".hdr.disable"_s), name + (on ? u".wcg.enable"_s : u".wcg.disable"_s)}); }

void Screens::setVrr(const QString &name, const QString &when)
{
    if (QStringList{u"never"_s, u"always"_s, u"automatic"_s}.contains(when))
        set({name + u".vrrpolicy."_s + when});
}

QString Screens::keepProfile(const QString &file, const QString &folder)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly) || f.size() < 132 || f.size() > 32 * 1024 * 1024)
        return {};
    const QByteArray all = f.readAll();
    if (all.mid(36, 4) != "acsp" || all.mid(12, 4) != "mntr")
        return {};
    const QString to = folder + u'/' + QString::fromLatin1(QCryptographicHash::hash(all, QCryptographicHash::Sha256).toHex().left(16)) + u".icc"_s;
    if (QFile::exists(to))
        return to;
    QDir().mkpath(folder);
    QSaveFile out(to);
    return out.open(QIODevice::WriteOnly) && out.write(all) == all.size() && out.commit() ? to : QString();
}

void Screens::setProfile(const QString &name, const QString &file)
{
    if (file.isEmpty()) {
        set({name + u".colorProfileSource.sRGB"_s});
        return;
    }
    // A copy of our own: the file may be on a USB stick, and the tool can't read names with spaces.
    const QString kept = keepProfile(file, QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/icc"_s);
    if (kept.isEmpty())
        Q_EMIT failed(tr("That file isn’t a color profile for a screen."));
    else
        set({name + u".iccprofile."_s + kept, name + u".colorProfileSource.ICC"_s});
}

void Screens::bright(const QString &name, int percent) { set({u"%1.brightness.%2"_s.arg(name).arg(qBound(5, percent, 100))}); }

void Screens::off()
{
    // The click that asked for it would wake the screen straight away.
    QTimer::singleShot(500, this, [this] { Run::start(this, kTool, {u"--dpms"_s, u"off"_s}); });
}

QVariantList Screens::scales(int width, int height)
{
    QVariantList out;
    for (const double s : {1., 1.1, 1.2, 1.25, 1.35, 1.5, 1.75, 2., 2.25, 2.5, 3.})
        if (s == 1 || (qMax(width, height) / s >= 1000 && qMin(width, height) / s >= 560))
            out << s;
    return out;
}
