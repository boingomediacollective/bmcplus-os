#include "playing.h"
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <memory>

using namespace Qt::StringLiterals;

namespace {
const QString kPrefix = u"org.mpris.MediaPlayer2."_s, kPath = u"/org/mpris/MediaPlayer2"_s, kPlayer = u"org.mpris.MediaPlayer2.Player"_s;
const QString kProps = u"org.freedesktop.DBus.Properties"_s;
}

Playing::Playing(QObject *parent) : QObject(parent)
{
    m_soon.setSingleShot(true);
    m_soon.setInterval(120);
    connect(&m_soon, &QTimer::timeout, this, &Playing::look);
    auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    bus.connect({}, kPath, kProps, u"PropertiesChanged"_s, this, SLOT(soon()));
    connect(bus.interface(), &QDBusConnectionInterface::serviceOwnerChanged, this, [this](const QString &name) { if (name.startsWith(kPrefix)) soon(); });
    soon();
}

Playing::Song Playing::read(const QVariantMap &p, const QString &service)
{
    QVariantMap meta;
    const QVariant m = p[u"Metadata"_s];
    if (m.canConvert<QDBusArgument>())
        m.value<QDBusArgument>() >> meta;
    else
        meta = m.toMap();
    Song s;
    s.service = service;
    s.app = service.mid(kPrefix.size()).section(u'.', 0, 0);
    if (!s.app.isEmpty())
        s.app[0] = s.app[0].toUpper();
    const QString state = p[u"PlaybackStatus"_s].toString();
    if (state == u"Stopped")
        return s;
    s.title = meta[u"xesam:title"_s].toString().simplified().left(300);
    s.artist = meta[u"xesam:artist"_s].toStringList().join(u", "_s).simplified().left(300);
    const QUrl art(meta[u"mpris:artUrl"_s].toString());
    if (art.isLocalFile())      // never fetched from the internet because an app says so
        s.art = art;
    s.going = state == u"Playing";
    s.next = p[u"CanGoNext"_s].toBool();
    s.previous = p[u"CanGoPrevious"_s].toBool();
    return s;
}

Playing::Song Playing::choose(const QList<Song> &all, const QString &last)
{
    const Song *best = nullptr;
    for (const Song &s : all) {
        if (s.title.isEmpty())
            continue;
        const auto worth = [&](const Song &x) { return (x.going ? 2 : 0) + (x.service == last ? 1 : 0); };
        if (!best || worth(s) > worth(*best))
            best = &s;
    }
    return best ? *best : Song{};
}

void Playing::look()
{
    const int round = ++m_round;
    auto *names = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().interface()->asyncCall(u"ListNames"_s), this);
    connect(names, &QDBusPendingCallWatcher::finished, this, [this, names, round] {
        names->deleteLater();
        const QStringList all = QDBusPendingReply<QStringList>(*names).value().filter(kPrefix);
        auto found = std::make_shared<QList<Song>>();
        auto left = std::make_shared<int>(all.size());
        if (all.isEmpty() && round == m_round) {
            m_found.clear();
            settle();
        }
        for (const QString &service : all) {
            auto call = QDBusMessage::createMethodCall(service, kPath, kProps, u"GetAll"_s);
            call << kPlayer;
            auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 2000), this);
            connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, service, found, left, round] {
                w->deleteLater();
                const QDBusPendingReply<QVariantMap> r = *w;
                if (!r.isError())
                    found->append(read(r.value(), service));
                if (--*left == 0 && round == m_round) {
                    m_found = *found;
                    settle();
                }
            });
        }
    });
}

void Playing::settle()
{
    const Song now = choose(m_found + QList<Song>{m_ours}, m_last);
    if (now.going)
        m_last = now.service;
    if (now == m_now)
        return;
    m_now = now;
    Q_EMIT changed();
}

void Playing::ours(const QString &title, bool going, bool more)
{
    m_ours = {u"ours"_s, u"Player"_s, title, {}, {}, going, more, more};
    settle();
}

void Playing::tell(const QString &what)
{
    if (m_now.service == u"ours")
        Q_EMIT asked(what);
    else if (!m_now.service.isEmpty())
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(m_now.service, kPath, kPlayer, what));
}
