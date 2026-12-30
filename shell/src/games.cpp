#include "games.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>
#include <memory>

using namespace Qt::StringLiterals;

namespace {
struct Card {
    const char *name;
    double strength;
};
// Rough speed of graphics chips, with the Gateway's UHD 605 as 1. The first match counts, so narrow names come first.
constexpr Card kCards[] = {
    // Intel
    {"UHD Graphics 60[05]|HD Graphics 50[05]", 1}, {"HD Graphics [56]10|HD Graphics 4[02]00", 1.4}, {"HD Graphics (4000|4400|4600|5000|5500)", 1.7},
    {"HD Graphics [23]000", .8}, {"U?HD Graphics [56][23]0|HD Graphics [56]15", 2.3}, {"UHD Graphics 7[3-7]0", 3.2}, {"Iris Xe", 5}, {"Iris", 3.5},
    {"Arc A3\\d\\d", 14}, {"Arc A5\\d\\d", 28}, {"Arc [AB][57]\\d\\d", 38}, {"Arc", 9}, {"U?HD Graphics(?! ?\\d)", 2.3},
    // Nvidia
    {"MX ?[45]\\d\\d", 9}, {"MX ?\\d\\d\\d", 6}, {"RTX 50[89]0", 120}, {"RTX 5070", 85}, {"RTX 50[56]0", 50}, {"RTX 40[89]0", 105}, {"RTX 4070", 75},
    {"RTX 40[56]0", 43}, {"RTX 30[89]0", 78}, {"RTX 3070", 55}, {"RTX 3060", 40}, {"RTX 3050", 24}, {"RTX 2080", 50}, {"RTX 2070", 40}, {"RTX 2060", 33},
    {"RTX 2050", 20}, {"GTX 16[678]0", 26}, {"GTX 1650", 17}, {"GTX 1630", 10}, {"GTX 1080", 40}, {"GTX 1070", 33}, {"GTX 1060", 22}, {"GTX 1050", 14},
    {"GT 1030", 6}, {"GTX 980", 25}, {"GTX 970", 21}, {"GTX 960", 13}, {"GTX 950", 11}, {"GTX 780", 18}, {"GTX 770", 14}, {"GTX 760", 11}, {"GTX 750", 8},
    {"GTX 6[678]0", 9}, {"GTX 650", 5}, {"GTX 5[678]0", 6}, {"GTX 5[05]0", 3.5}, {"GTX 4[678]0", 5}, {"GTX 4[0-5]0", 3}, {"GTX 2\\d\\d", 2.5}, {"GT [67][34]0|GT 6[34]0", 2}, {"GT [2-9]\\d0", 1.3},
    {"(GeForce )?(8800|9800)", 1.8}, {"GeForce [6-9]\\d00", .7},
    // AMD
    {"RX 90\\d0", 65}, {"RX 79\\d0", 80}, {"RX 7[78]00", 55}, {"RX 7600", 33}, {"RX 6[89]\\d0", 55}, {"RX 67\\d0", 40}, {"RX 66\\d0", 30}, {"RX 6[45]00", 15},
    {"RX 57\\d0", 30}, {"RX 56\\d0", 26}, {"RX 5[35]00", 17}, {"RX (4[78]0|5[789]0)", 17}, {"RX [45][56]0", 9}, {"RX Vega", 30}, {"Vega (9|1[01])", 5}, {"Vega 8", 4.5}, {"Vega [3-7]", 3},
    {"(Radeon )?[78][89]0M", 9}, {"(Radeon )?[67][46]0M", 5}, {"R9 (2[89]0|3[89]0|Fury)", 22}, {"R9 \\d+", 14}, {"R7 (26|36|37)\\d", 9}, {"R7", 2.5}, {"R[3-6]", 1.3},
    {"HD 7[89]\\d\\d", 11}, {"HD 77\\d\\d", 7}, {"HD 6[89]\\d\\d", 7}, {"HD 5[78]\\d\\d", 6}, {"HD [5-8][4-6]\\d\\d", 1.8}, {"HD 4\\d\\d\\d", 2.5}, {"HD [23]\\d\\d\\d", 1}, {"Radeon X?\\d+", .7}};

const QRegularExpression &cardsAt(int i)
{
    static const QList<QRegularExpression> all = [] {
        QList<QRegularExpression> out;
        for (const Card &c : kCards)
            out << QRegularExpression(u"\\b(?:"_s + QLatin1StringView(c.name) + u")(?=\\b|Ti|[MX]\\b)"_s, QRegularExpression::CaseInsensitiveOption);
        return out;
    }();
    return all[i];
}

// Makers write "GTX560", "GeForce® 8600" and "Radeon HD4850".
QString tidy(QString t)
{
    static const QRegularExpression tags(u"<[^>]*>"_s), marks(u"[®™]|\\((?:R|TM)\\)|&[a-z]+;"_s, QRegularExpression::CaseInsensitiveOption),
        glued(u"\\b(GTX|GTS|GT|RTX|RX|HD|MX|Vega|Arc|R[579])(?=[A-Z]?\\d{3})"_s, QRegularExpression::CaseInsensitiveOption);
    t.replace(tags, u" "_s).remove(marks).replace(glued, u"\\1 "_s);
    return t.simplified();
}

// The weakest chip a text names, because makers list the ones that are each enough. Every name counts once.
double weakest(QString t)
{
    double least = -1;
    for (int i = 0; i < int(std::size(kCards)); ++i) {
        const QRegularExpression &re = cardsAt(i);
        if (!re.match(t).hasMatch())
            continue;
        t.replace(re, u" , "_s);
        least = least < 0 ? kCards[i].strength : qMin(least, kCards[i].strength);
    }
    return least;
}
}

Games::Games(const QString &graphics, double memory, bool avx, QObject *parent) : QObject(parent), m_mine{strengthOf(graphics), memory, avx}, m_strength(m_mine.strength)
{
    m_net.setRedirectPolicy(QNetworkRequest::SameOriginRedirectPolicy);
    m_net.setTransferTimeout(12000);
    m_soon.setSingleShot(true);
    m_soon.setInterval(400);
    connect(&m_soon, &QTimer::timeout, this, [this] {
        QUrlQuery q;
        q.addQueryItem(u"term"_s, QString::fromLatin1(QUrl::toPercentEncoding(m_search)));
        m_reply = get(qEnvironmentVariable("BMC_STEAM", u"https://store.steampowered.com"_s) + u"/api/storesearch/?l=english&cc=US&"_s + q.toString(QUrl::FullyEncoded));
        connect(m_reply, &QNetworkReply::finished, this, [this, reply = m_reply] {
            reply->deleteLater();
            if (reply != m_reply)
                return;
            m_searching = false;
            m_offline = reply->error() != QNetworkReply::NoError;
            m_found = m_offline ? QVariantList() : readFound(reply->readAll());
            Q_EMIT foundChanged();
        });
    });
}

QNetworkReply *Games::get(const QString &url)
{
    QNetworkRequest r{QUrl(url)};
    r.setHeader(QNetworkRequest::UserAgentHeader, u"bmcOS"_s);
    r.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    r.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    return m_net.get(r);
}

void Games::setSearch(const QString &text)
{
    const QString q = text.simplified().left(80);
    if (q == m_search)
        return;
    m_search = q;
    m_offline = false;
    if (m_reply) {
        QNetworkReply *old = m_reply;
        m_reply = nullptr;
        old->abort();
    }
    m_searching = q.size() > 1;
    if (!m_searching)
        m_found.clear();
    m_searching ? m_soon.start() : m_soon.stop();
    Q_EMIT foundChanged();
}

QVariantList Games::readFound(const QByteArray &json)
{
    static const QRegularExpression picture(u"^https://[a-z0-9.-]+\\.steamstatic\\.com/"_s);
    QVariantList out;
    const QJsonArray items = QJsonDocument::fromJson(json).object().value("items"_L1).toArray();
    for (const QJsonValue &v : items) {
        const QJsonObject o = v.toObject();
        const qint64 id = o.value("id"_L1).toInteger();
        const QString name = o.value("name"_L1).toString().simplified().left(100), pic = o.value("tiny_image"_L1).toString();
        if (id <= 0 || name.isEmpty() || o.value("type"_L1).toString(u"app"_s) != "app"_L1)
            continue;
        out << QVariantMap{{u"id"_s, QString::number(id)}, {u"name"_s, name}, {u"picture"_s, picture.match(pic).hasMatch() ? pic : QString()}};
        if (out.size() == 10)
            break;
    }
    return out;
}

void Games::tell(const QString &id, const Answer &a)
{
    m_answers[id] = QVariantMap{{u"state"_s, a.state}, {u"why"_s, a.why}};
    Q_EMIT answersChanged();
}

void Games::check(const QString &id)
{
    static const QRegularExpression number(u"^\\d{1,10}\\z"_s);
    const QString now = m_answers.value(id).toMap().value(u"state"_s).toString();
    if (!number.match(id).hasMatch() || (!now.isEmpty() && now != "offline"_L1))
        return;
    tell(id, {u"checking"_s, {}});
    struct Parts {
        QByteArray game, reports;
        bool gameThere = false, askedAll = false, reportsThere = false;
        int left = 2;
    };
    const auto p = std::make_shared<Parts>();
    auto end = [this, id, p] {
        if (--p->left)
            return;
        const QJsonObject game = QJsonDocument::fromJson(p->game).object().value(id).toObject().value("data"_L1).toObject();
        if (!p->gameThere) {
            tell(id, {u"offline"_s, u"Can’t reach Steam right now."_s});
            return;
        }
        // Steam sends an empty list instead of an object when a maker wrote nothing.
        const QJsonObject wants = game.value("pc_requirements"_L1).toObject();
        const QJsonObject r = QJsonDocument::fromJson(p->reports).object();
        QString tier = r.value("tier"_L1).toString();
        if (tier == "pending"_L1)
            tier = r.value("provisionalTier"_L1).toString();
        tell(id, judge(m_mine, readWants(wants.value("minimum"_L1).toString()), readWants(wants.value("recommended"_L1).toString()),
                       game.value("platforms"_L1).toObject().value("linux"_L1).toBool(), tier));
    };
    QNetworkReply *a = get(qEnvironmentVariable("BMC_STEAM", u"https://store.steampowered.com"_s) + u"/api/appdetails?l=english&cc=US&appids="_s + id);
    connect(a, &QNetworkReply::finished, this, [a, p, end] {
        a->deleteLater();
        p->gameThere = a->error() == QNetworkReply::NoError;
        p->game = a->readAll();
        end();
    });
    QNetworkReply *b = get(qEnvironmentVariable("BMC_PROTONDB", u"https://www.protondb.com"_s) + u"/api/v1/reports/summaries/"_s + id + u".json"_s);
    connect(b, &QNetworkReply::finished, this, [b, p, end] {
        b->deleteLater();
        if (b->error() == QNetworkReply::NoError)
            p->reports = b->readAll();
        end();
    });
}

double Games::strengthOf(const QString &graphics) { return qMax(0., weakest(tidy(graphics))); }

Games::Wants Games::readWants(const QString &html)
{
    static const auto ci = QRegularExpression::CaseInsensitiveOption;
    static const QRegularExpression item(u"<li>(.*?)(?=<li>|</ul>|$)"_s, ci | QRegularExpression::DotMatchesEverythingOption),
        gb(u"(\\d+(?:[.,]\\d+)?)\\s*(GB|MB|gigabytes?)"_s, ci), avx(u"\\bAVX2?\\b"_s, ci), dx(u"DirectX[^\\d]{0,12}(\\d+)|\\bDX\\s?(\\d+)|Direct3D[^\\d]{0,4}(\\d+)"_s, ci), old(u"OpenGL|Pixel Shader|Shader Model|integrated"_s, ci);
    Wants w;
    w.avx = avx.match(html).hasMatch();
    auto size = [](const QString &t) {
        const auto m = gb.match(t);
        return !m.hasMatch() ? -1. : m.captured(1).replace(u',', u'.').toDouble() / (m.captured(2).startsWith(u'M', Qt::CaseInsensitive) ? 1024 : 1);
    };
    QStringList lines;
    for (auto it = item.globalMatch(html); it.hasNext();)
        lines << tidy(it.next().captured(1));
    if (lines.isEmpty())   // old pages are one line of text
        lines = tidy(html).split(QRegularExpression(u",\\s|\\.\\s"_s));
    for (const QString &l : std::as_const(lines)) {
        const bool graphics = l.startsWith("Graphics"_L1, Qt::CaseInsensitive) || l.startsWith("Video"_L1, Qt::CaseInsensitive);
        if (w.memory < 0 && !graphics && (l.startsWith("Memory"_L1, Qt::CaseInsensitive) || l.contains(QRegularExpression(u"\\bRAM\\b"_s))))
            w.memory = size(l);
        if (!graphics && lines.size() > 1 && html.contains("<li>"_L1))
            continue;
        if (const double s = weakest(l); s >= 0 && w.strength < 0) {
            w.strength = s;
        } else if (graphics && w.strength < 0) {
            // No name, so go by how much memory the card must have, or how new it must be.
            if (const double v = size(l); v > 0)
                w.strength = v < .3 ? .6 : v < .6 ? 1 : v < 1.5 ? 2.3 : v < 2.5 ? 8 : v < 4.5 ? 15 : v < 7 ? 25 : 35;
            else if (const auto m = dx.match(l); m.hasMatch())
                w.strength = (m.captured(1) + m.captured(2) + m.captured(3)).toInt() >= 12 ? 5 : (m.captured(1) + m.captured(2) + m.captured(3)).toInt() == 11 ? 1.8 : .8;
            else if (old.match(l).hasMatch())
                w.strength = .8;
        }
    }
    return w;
}

Games::Answer Games::judge(const Laptop &mine, const Wants &least, const Wants &better, bool forLinux, const QString &tier)
{
    const auto gb = [](double g) { return g < 1 ? QString::number(qRound(g * 1024)) + u" MB"_s : QString::number(g, 'g', 2) + u" GB"_s; };
    if (mine.strength <= 0)
        return {u"unsure"_s, u"bmcOS doesn’t know this laptop’s graphics well enough to say."_s};
    if (least.avx && !mine.avx)
        return {u"no"_s, u"Needs a newer kind of processor."_s};
    if (!forLinux && tier == "borked"_L1)
        return {u"no"_s, u"It doesn’t work without Windows. Often its anti-cheat blocks it."_s};
    if (least.memory > 0 && mine.memory < least.memory * .75)
        return {u"no"_s, u"Needs %1 of memory. This laptop has %2."_s.arg(gb(least.memory), gb(mine.memory))};
    if (least.strength > 0 && mine.strength < least.strength * .85)
        return {u"no"_s, u"Needs stronger graphics than this laptop has."_s};
    if (least.strength < 0 && least.memory < 0)
        return {u"unsure"_s, u"Its maker doesn’t say what it needs."_s};
    if (least.strength < 0)
        return {u"unsure"_s, u"Memory is fine. Its maker doesn’t say which graphics it needs."_s};
    if (!forLinux && tier == "bronze"_L1)
        return {u"low"_s, u"Strong enough, but players report problems without Windows."_s};
    const bool easily = mine.strength >= least.strength * 1.6 || (better.strength > 0 && mine.strength >= better.strength);
    const bool room = mine.memory >= qMax(least.memory, better.memory) || mine.memory >= least.memory * 2;
    if (!forLinux && tier.isEmpty())
        return {u"unsure"_s, u"Strong enough, but nobody has reported if it works without Windows."_s};
    if (easily && room)
        return {u"well"_s, better.strength > 0 && mine.strength < better.strength ? u"More than its maker’s minimum."_s : u"Everything its maker asks for."_s};
    return {u"low"_s, mine.memory < least.memory ? u"Memory is a bit short, so close other apps first."_s : u"Close to the minimum. Use its lowest settings."_s};
}
