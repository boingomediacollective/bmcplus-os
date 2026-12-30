#include "links.h"
#include "network.h"
#include "run.h"
#include <QFileInfo>
#include <QHostAddress>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSysInfo>

using namespace Qt::StringLiterals;

namespace {
const QString kHotspot = u"bmcOS hotspot"_s;
bool isId(const QString &id)
{
    static const QRegularExpression re(u"^[0-9a-f-]{36}$"_s);
    return re.match(id).hasMatch();
}
}

Links::Links(QObject *parent) : QObject(parent), m_host(QSysInfo::machineHostName()) {}

void Links::nm(const QStringList &args, std::function<void(int, QString)> done) { Run::start(this, u"nmcli"_s, args, std::move(done), {}, 45000); }

void Links::fail(const QString &why)
{
    m_problem = why;
    m_busy.clear();
    Q_EMIT changed();
}

void Links::refresh()
{
    nm({u"-t"_s, u"-f"_s, u"UUID,NAME,TYPE,ACTIVE,AUTOCONNECT,DEVICE"_s, u"connection"_s, u"show"_s}, [this](int code, const QString &out) {
        if (code != 0)
            return;
        m_saved.clear();
        m_vpns.clear();
        m_hotspot = false;
        for (const QString &line : out.split(u'\n', Qt::SkipEmptyParts)) {
            const QStringList f = Network::fields(line);
            if (f.size() < 6)
                continue;
            const QVariantMap row{{u"id"_s, f[0]}, {u"name"_s, f[1]}, {u"now"_s, f[3] == u"yes"}, {u"auto"_s, f[4] == u"yes"}, {u"device"_s, f[5]}};
            if (f[1] == kHotspot)
                m_hotspot = f[3] == u"yes";
            else if (f[2] == u"802-11-wireless")
                m_saved << row;
            else if (f[2] == u"wireguard" || f[2] == u"vpn")
                m_vpns << row;
        }
        std::stable_sort(m_saved.begin(), m_saved.end(), [](const QVariant &a, const QVariant &b) { return a.toMap()[u"now"_s].toBool() > b.toMap()[u"now"_s].toBool(); });
        Q_EMIT changed();
    });
    nm({u"-t"_s, u"-f"_s, u"DEVICE,TYPE,STATE,CON-UUID,CONNECTION"_s, u"device"_s, u"status"_s}, [this](int code, const QString &out) {
        if (code != 0)
            return;
        m_wires.clear();
        for (const QString &line : out.split(u'\n', Qt::SkipEmptyParts)) {
            const QStringList f = Network::fields(line);
            if (f.size() >= 5 && (f[1] == u"ethernet" || f[1] == u"wifi"))
                m_wires << QVariantMap{{u"name"_s, f[0]}, {u"kind"_s, f[1]}, {u"state"_s, f[2]}, {u"id"_s, f[3]}, {u"label"_s, f[4]}, {u"on"_s, f[2].startsWith(u"connected")}};
        }
        Q_EMIT changed();
    });
    nm({u"-t"_s, u"radio"_s, u"all"_s}, [this](int code, const QString &out) {
        if (code != 0)
            return;
        const QStringList f = Network::fields(out.trimmed());
        m_flight = f.size() >= 4 && f[1] == u"disabled" && f[3] == u"disabled";
        Q_EMIT changed();
    });
}

QVariantMap Links::readDetails(const QString &text)
{
    // nmcli's "NAME:value" lines. Some names come with a number, such as IP4.DNS[1].
    QVariantMap raw;
    QStringList dns;
    for (const QString &line : text.split(u'\n', Qt::SkipEmptyParts)) {
        const qsizetype at = line.indexOf(u':');
        QString key = line.left(at), value = line.mid(at + 1);
        value.replace(u"\\:"_s, u":"_s);
        if (value == u"--")
            value.clear();
        if (key.startsWith(u"IP4.DNS") || key.startsWith(u"IP6.DNS"))
            dns << value;
        else if (!raw.contains(key))
            raw[key] = value;
    }
    QVariantMap out{{u"id"_s, raw[u"connection.uuid"_s]}, {u"name"_s, raw[u"connection.id"_s]}, {u"device"_s, raw[u"GENERAL.DEVICES"_s]},
                    {u"now"_s, raw[u"GENERAL.STATE"_s] == QVariant(u"activated"_s)}, {u"auto"_s, raw[u"connection.autoconnect"_s] != QVariant(u"no"_s)},
                    {u"metered"_s, raw[u"connection.metered"_s] == QVariant(u"yes"_s)}, {u"address"_s, raw[u"IP4.ADDRESS[1]"_s]}, {u"gateway"_s, raw[u"IP4.GATEWAY"_s]},
                    {u"address6"_s, raw[u"IP6.ADDRESS[1]"_s]}, {u"dns"_s, dns.join(u", "_s)}, {u"ownDns"_s, raw[u"ipv4.dns"_s].toString().replace(u","_s, u", "_s)},
                    {u"ownAddress"_s, raw[u"ipv4.method"_s] == QVariant(u"manual"_s) ? raw[u"ipv4.addresses"_s] : QVariant(QString())},
                    {u"ownGateway"_s, raw[u"ipv4.gateway"_s]}, {u"mac"_s, raw[u"802-11-wireless.cloned-mac-address"_s]},
                    {u"wifi"_s, raw[u"connection.type"_s] == QVariant(u"802-11-wireless"_s)}, {u"safety"_s, raw[u"802-11-wireless-security.key-mgmt"_s]}};
    return out;
}

void Links::open(const QString &id)
{
    if (!isId(id))
        return;
    nm({u"-t"_s, u"-e"_s, u"yes"_s, u"connection"_s, u"show"_s, id}, [this, id](int code, const QString &out) {
        if (code != 0)
            return;
        m_details = readDetails(out);
        Q_EMIT detailsChanged();
        const QString device = m_details[u"device"_s].toString();
        if (device.isEmpty())
            return;
        nm({u"-t"_s, u"-e"_s, u"no"_s, u"-f"_s, u"GENERAL.HWADDR,CAPABILITIES.SPEED"_s, u"device"_s, u"show"_s, device}, [this, id](int c, const QString &o) {
            if (c != 0 || m_details[u"id"_s] != id)
                return;
            for (const QString &l : o.split(u'\n')) {
                if (l.startsWith(u"GENERAL.HWADDR:"))
                    m_details[u"hardware"_s] = l.mid(15);
                else if (l.startsWith(u"CAPABILITIES.SPEED:") && !l.endsWith(u"unknown"))
                    m_details[u"speed"_s] = l.mid(19);
            }
            Q_EMIT detailsChanged();
        });
        if (m_details[u"wifi"_s].toBool())
            nm({u"-t"_s, u"-e"_s, u"no"_s, u"-f"_s, u"IN-USE,SIGNAL,FREQ,RATE,SECURITY"_s, u"device"_s, u"wifi"_s, u"list"_s, u"--rescan"_s, u"no"_s}, [this, id](int c, const QString &o) {
                if (c != 0 || m_details[u"id"_s] != id)
                    return;
                for (const QString &l : o.split(u'\n'))
                    if (l.startsWith(u'*')) {
                        const QStringList f = l.split(u':');
                        if (f.size() >= 5) {
                            m_details[u"signal"_s] = f[1].toInt();
                            m_details[u"band"_s] = f[2].toInt() > 5900 ? u"6 GHz"_s : f[2].toInt() > 4000 ? u"5 GHz"_s : u"2.4 GHz"_s;
                            m_details[u"rate"_s] = f[3];
                            m_details[u"lock"_s] = f[4].isEmpty() ? tr("None") : f[4];
                        }
                    }
                Q_EMIT detailsChanged();
            });
    });
}

void Links::close()
{
    m_details.clear();
    Q_EMIT detailsChanged();
}

void Links::change(const QString &id, const QStringList &words, bool again)
{
    if (!isId(id))
        return;
    m_problem.clear();
    nm(QStringList{u"connection"_s, u"modify"_s, id} + words, [this, id, again](int code, const QString &) {
        if (code != 0) {
            fail(tr("That couldn’t be saved for this network."));
            return;
        }
        const auto show = [this, id](int, const QString &) { open(id); refresh(); };
        if (again && m_details[u"now"_s].toBool())
            nm({u"connection"_s, u"up"_s, id}, show);   // it only counts after connecting again
        else
            show(0, {});
    });
}

void Links::forget(const QString &id)
{
    if (isId(id))
        nm({u"connection"_s, u"delete"_s, id}, [this](int, const QString &) { close(); refresh(); });
}

void Links::disconnect(const QString &id)
{
    if (isId(id))
        nm({u"connection"_s, u"down"_s, id}, [this, id](int, const QString &) { open(id); refresh(); });
}

void Links::setAuto(const QString &id, bool on) { change(id, {u"connection.autoconnect"_s, on ? u"yes"_s : u"no"_s}, false); }
void Links::setMetered(const QString &id, bool on) { change(id, {u"connection.metered"_s, on ? u"yes"_s : u"unknown"_s}, true); }

void Links::setPrivate(const QString &id, const QString &how)
{
    if (QStringList{u"stable-ssid"_s, u"random"_s, u"permanent"_s}.contains(how))
        change(id, {u"802-11-wireless.cloned-mac-address"_s, how}, true);
}

bool Links::isAddress(const QString &t)
{
    QHostAddress a;
    return a.setAddress(t) && !t.contains(u'%') && (a.protocol() == QHostAddress::IPv6Protocol || t.count(u'.') == 3);
}

bool Links::isAddressAndSize(const QString &t)
{
    bool ok = false;
    const int size = t.section(u'/', 1).toInt(&ok);
    return ok && size >= 8 && size <= 30 && t.count(u'/') == 1 && t.count(u'.') == 3 && isAddress(t.section(u'/', 0, 0));
}

QStringList Links::addresses(const QString &text, bool *ok)
{
    static const QRegularExpression gap(u"[\\s,;]+"_s);
    const QStringList all = text.split(gap, Qt::SkipEmptyParts);
    *ok = std::all_of(all.begin(), all.end(), isAddress);
    return all;
}

void Links::setDns(const QString &id, const QString &servers)
{
    bool ok = false;
    const QStringList all = addresses(servers, &ok);
    if (!ok) {
        fail(tr("Type addresses such as 1.1.1.1, with commas between them."));
        return;
    }
    QStringList four, six;
    for (const QString &a : all)
        (a.contains(u':') ? six : four) << a;
    const QString own = all.isEmpty() ? u"no"_s : u"yes"_s;
    change(id, {u"ipv4.dns"_s, four.join(u','), u"ipv4.ignore-auto-dns"_s, own, u"ipv6.dns"_s, six.join(u','), u"ipv6.ignore-auto-dns"_s, own}, true);
}

void Links::setAddress(const QString &id, const QString &address, const QString &gateway)
{
    if (address.isEmpty()) {
        change(id, {u"ipv4.method"_s, u"auto"_s, u"ipv4.addresses"_s, QString(), u"ipv4.gateway"_s, QString()}, true);
        return;
    }
    if (!isAddressAndSize(address) || !isAddress(gateway)) {
        fail(tr("Type an address with its size, such as 192.168.1.20/24, and the router’s address."));
        return;
    }
    change(id, {u"ipv4.addresses"_s, address, u"ipv4.gateway"_s, gateway, u"ipv4.method"_s, u"manual"_s}, true);
}

void Links::joinHidden(const QString &name, const QString &password)
{
    m_busy = name;
    m_problem.clear();
    Q_EMIT changed();
    // The password goes in through the input, so it never shows in the list of running programs.
    QStringList args{u"--ask"_s, u"device"_s, u"wifi"_s, u"connect"_s, name, u"hidden"_s, u"yes"_s};
    if (password.isEmpty())
        args.removeFirst();
    Run::start(this, u"nmcli"_s, args, [this](int code, const QString &) {
        m_busy.clear();
        m_problem = code == 0 ? QString() : tr("That network didn’t answer. Check its name and password.");
        Q_EMIT changed();
        refresh();
    }, password.toUtf8() + '\n', 45000);
}

void Links::setFlight(bool on)
{
    nm({u"radio"_s, u"all"_s, on ? u"off"_s : u"on"_s}, [this](int, const QString &) { refresh(); });
}

void Links::setHotspot(bool on, const QString &name)
{
    if (!on) {
        nm({u"connection"_s, u"down"_s, kHotspot}, [this](int, const QString &) { nm({u"connection"_s, u"delete"_s, kHotspot}, [this](int, const QString &) { m_hotspotKey.clear(); refresh(); }); });
        return;
    }
    static const QString letters = u"abcdefghjkmnpqrstuvwxyz23456789"_s;
    m_hotspotKey.clear();
    for (int i = 0; i < 12; ++i)
        m_hotspotKey += letters[QRandomGenerator::system()->bounded(int(letters.size()))];
    m_busy = kHotspot;
    m_problem.clear();
    Q_EMIT changed();
    nm({u"device"_s, u"wifi"_s, u"hotspot"_s, u"con-name"_s, kHotspot, u"ssid"_s, name.trimmed().isEmpty() ? u"bmcOS"_s : name.trimmed().left(30), u"password"_s, m_hotspotKey}, [this](int code, const QString &) {
        m_busy.clear();
        if (code != 0)
            m_problem = tr("This Wi-Fi card can’t share its connection right now.");
        else
            nm({u"connection"_s, u"modify"_s, kHotspot, u"connection.autoconnect"_s, u"no"_s});
        Q_EMIT changed();
        refresh();
    });
}

void Links::addVpn(const QString &file)
{
    if (!file.endsWith(u".conf") || !QFileInfo(file).isFile()) {
        fail(tr("Choose the .conf file your VPN gave you for WireGuard."));
        return;
    }
    nm({u"connection"_s, u"import"_s, u"type"_s, u"wireguard"_s, u"file"_s, file}, [this](int code, const QString &) {
        if (code != 0)
            fail(tr("That file isn’t a WireGuard setup. Its name must be short and without spaces."));
        else
            refresh();
    });
}

void Links::useVpn(const QString &id, bool on)
{
    if (isId(id))
        nm({u"connection"_s, on ? u"up"_s : u"down"_s, id}, [this](int code, const QString &) { m_problem = code ? tr("The VPN didn’t connect.") : QString(); refresh(); });
}
