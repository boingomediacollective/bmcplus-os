#include "spaces.h"
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QUuid>

using namespace Qt::StringLiterals;

namespace {
const QString kKWin = u"org.kde.KWin"_s;

// What is open, told back over the session bus.
const char kLook[] = R"js(
(function () {
    const desks = workspace.desktops, out = [];
    for (const w of workspace.stackingOrder) {
        if (!w.normalWindow || w.skipTaskbar) continue;
        const a = workspace.clientArea(KWin.MaximizeArea, w), g = w.frameGeometry;
        out.push({ id: String(w.internalId), pid: w.pid, app: String(w.desktopFileName || w.resourceClass || ""), title: String(w.caption),
                   space: w.desktops.length ? desks.indexOf(w.desktops[0]) : -1, x: g.x - a.x, y: g.y - a.y, w: g.width, h: g.height, aw: a.width, ah: a.height,
                   full: w.fullScreen, small: w.minimized, screen: w.output ? String(w.output.name) : "" });
    }
    callDBus("tv.bmcplus.Shell", "/Spaces", "tv.bmcplus.Spaces", "tell", "%1", JSON.stringify({ count: desks.length, now: desks.indexOf(workspace.currentDesktop), windows: out }));
})();
)js";

const char kPut[] = R"js(
(function (list) {
    const desks = workspace.desktops;
    for (const m of list) {
        const w = workspace.stackingOrder.find(x => String(x.internalId) === m.id);
        if (!w) continue;
        if (m.space >= 0 && desks[m.space]) w.desktops = [desks[m.space]];
        if (m.w === undefined) continue;
        w.fullScreen = false;
        w.minimized = false;
        const s = workspace.screens.find(o => o.name === m.screen);
        const a = workspace.clientArea(KWin.MaximizeArea, s || w.output, desks[m.space] || workspace.currentDesktop);
        w.setMaximize(false, false);
        w.frameGeometry = { x: Math.round(a.x + m.x * a.width), y: Math.round(a.y + m.y * a.height), width: Math.round(m.w * a.width), height: Math.round(m.h * a.height) };
        if (m.big) w.setMaximize(true, true);
        if (m.full) w.fullScreen = true;
        if (m.small) w.minimized = true; else if (workspace.raiseWindow) workspace.raiseWindow(w);
    }
})(%1);
)js";

bool isId(const QString &s)
{
    static const QRegularExpression id(uR"(^\{[0-9a-fA-F-]{36}\}$)"_s);
    return id.match(s).hasMatch();
}
}

Spaces::Spaces(QObject *parent) : QObject(parent)
{
    QDBusConnection::sessionBus().registerObject(u"/Spaces"_s, this, QDBusConnection::ExportScriptableSlots);
}

void Spaces::run(const QString &script)
{
    const QString name = u"bmc-spaces-%1"_s.arg(++m_made), file = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + u'/' + name + u".js"_s;
    QSaveFile f(file);
    if (!f.open(QIODevice::WriteOnly) || f.write(script.toUtf8()) < 0 || !f.commit())
        return;
    auto load = QDBusMessage::createMethodCall(kKWin, u"/Scripting"_s, u"org.kde.kwin.Scripting"_s, u"loadScript"_s);
    load << file << name;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(load), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, name, file] {
        w->deleteLater();
        const QDBusPendingReply<int> id = *w;
        if (!id.isError() && id.value() >= 0)
            QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(kKWin, u"/Scripting/Script%1"_s.arg(id.value()), u"org.kde.kwin.Script"_s, u"run"_s));
        QTimer::singleShot(3000, this, [name, file] {
            auto end = QDBusMessage::createMethodCall(kKWin, u"/Scripting"_s, u"org.kde.kwin.Scripting"_s, u"unloadScript"_s);
            end << name;
            QDBusConnection::sessionBus().asyncCall(end);
            QFile::remove(file);
        });
    });
}

void Spaces::look()
{
    m_ticket = QUuid::createUuid().toString(QUuid::WithoutBraces);
    run(QString::fromLatin1(kLook).replace(u"%1"_s, m_ticket));
}

void Spaces::tell(const QString &ticket, const QString &json)
{
    if (m_ticket.isEmpty() || ticket != m_ticket || json.size() > 1'000'000)
        return;
    m_ticket.clear();
    const QVariantMap r = read(json.toUtf8(), QCoreApplication::applicationPid());
    m_count = qMax(1, r[u"count"_s].toInt());
    m_now = qBound(0, r[u"now"_s].toInt(), m_count - 1);
    m_windows = r[u"windows"_s].toList();
    Q_EMIT seen();
}

QVariantMap Spaces::read(const QByteArray &json, qint64 ownPid)
{
    const QJsonObject o = QJsonDocument::fromJson(json).object();
    QVariantList out;
    for (const QJsonValue &v : o[u"windows"].toArray()) {
        const QJsonObject w = v.toObject();
        const double aw = w[u"aw"].toDouble(), ah = w[u"ah"].toDouble();
        if (aw <= 0 || ah <= 0 || !isId(w[u"id"].toString()))
            continue;
        static const QRegularExpression twin(uR"( <\d+>$)"_s);      // added when two windows have the same name
        const double x = w[u"x"].toDouble() / aw, y = w[u"y"].toDouble() / ah, ww = w[u"w"].toDouble() / aw, h = w[u"h"].toDouble() / ah;
        out << QVariantMap{{u"id"_s, w[u"id"].toString()}, {u"app"_s, w[u"app"].toString()}, {u"title"_s, w[u"title"].toString().remove(twin)}, {u"own"_s, w[u"pid"].toInteger() == ownPid},
                           {u"space"_s, w[u"space"].toInt(-1)}, {u"x"_s, x}, {u"y"_s, y}, {u"w"_s, ww}, {u"h"_s, h}, {u"full"_s, w[u"full"].toBool()}, {u"small"_s, w[u"small"].toBool()},
                           {u"big"_s, qAbs(x) < .004 && qAbs(y) < .004 && ww > .996 && h > .996}, {u"screen"_s, w[u"screen"].toString()}};
    }
    return {{u"count"_s, o[u"count"].toInt(1)}, {u"now"_s, o[u"now"].toInt()}, {u"windows"_s, out}};
}

QString Spaces::putting(const QVariantList &moves)
{
    QJsonArray list;
    for (const QVariant &v : moves) {
        const QVariantMap m = v.toMap();
        if (!isId(m[u"id"_s].toString()))
            continue;
        QJsonObject o{{u"id"_s, m[u"id"_s].toString()}, {u"space"_s, qBound(-1, m.value(u"space"_s, -1).toInt(), 30)}};
        if (m.contains(u"w"_s)) {
            const double w = qBound(.05, m[u"w"_s].toDouble(), 1.), h = qBound(.05, m[u"h"_s].toDouble(), 1.);
            o[u"w"] = w;
            o[u"h"] = h;
            o[u"x"] = qBound(-w + .05, m[u"x"_s].toDouble(), .95);     // some of it always stays in sight
            o[u"y"] = qBound(0., m[u"y"_s].toDouble(), .95);
            o[u"full"] = m[u"full"_s].toBool();
            o[u"big"] = m[u"big"_s].toBool();
            o[u"small"] = m[u"small"_s].toBool();
            static const QRegularExpression odd(uR"([^\w.: -])"_s);
            o[u"screen"] = m[u"screen"_s].toString().remove(odd).left(60);
        }
        list << o;
    }
    return list.isEmpty() ? QString() : QString::fromLatin1(kPut).replace(u"%1"_s, QString::fromUtf8(QJsonDocument(list).toJson(QJsonDocument::Compact)));
}

void Spaces::put(const QVariantList &moves)
{
    if (const QString s = putting(moves); !s.isEmpty())
        run(s);
}

void Spaces::go(int space)
{
    if (space >= 0 && space < 30)
        run(u"if (workspace.desktops[%1]) workspace.currentDesktop = workspace.desktops[%1];"_s.arg(space));
}

QVariantList Spaces::match(const QVariantList &places, const QVariantList &open)
{
    QVariantList out;
    QSet<int> done;
    QSet<QString> used;
    for (const bool exact : {true, false})
        for (int i = 0; i < places.size(); ++i) {
            const QVariantMap p = places[i].toMap();
            if (done.contains(i))
                continue;
            for (const QVariant &v : open) {
                const QVariantMap w = v.toMap();
                const QString id = w[u"id"_s].toString();
                if (used.contains(id) || w[u"app"_s] != p[u"app"_s] || (exact && w[u"title"_s] != p[u"title"_s]))
                    continue;
                used << id;
                done << i;
                out << QVariantMap{{u"place"_s, i}, {u"id"_s, id}};
                break;
            }
        }
    return out;
}
