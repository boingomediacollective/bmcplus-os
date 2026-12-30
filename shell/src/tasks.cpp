#include "tasks.h"
#include "programs.h"
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QSet>
#include <algorithm>
#include <csignal>
#include <sys/stat.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

Tasks::Tasks(Programs *programs, const QString &root, QObject *parent) : QObject(parent), m_programs(programs), m_root(root)
{
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, [this] { look(QDateTime::currentMSecsSinceEpoch()); });
}

void Tasks::setWatching(bool on)
{
    if (on == watching())
        return;
    if (on) {
        look(QDateTime::currentMSecsSinceEpoch());
        m_timer.start();
        // The first real numbers need two looks.
        QTimer::singleShot(500, this, [this] { if (watching()) look(QDateTime::currentMSecsSinceEpoch()); });
    } else {
        m_timer.stop();
        m_found.clear(); m_groups.clear(); m_apps.clear(); m_list.clear();
        m_diskTrail.clear(); m_netTrail.clear(); m_diskRaw.clear(); m_netRaw.clear();
        m_diskWas = m_netWas = -1;
        m_at = 0;
    }
    Q_EMIT watchingChanged();
}

QByteArray Tasks::read(const QString &path) const
{
    QFile f(m_root + path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

bool Tasks::keepsRunning(const QString &name)
{
    static const QSet<QString> k{u"bmc-shell"_s, u"shell-loop"_s, u"session"_s, u"kwin_wayland"_s, u"kwin_wayland_wr"_s, u"kwin_wayland_wrapper"_s, u"Xwayland"_s, u"systemd"_s, u"(sd-pam)"_s,
                                 u"dbus-daemon"_s, u"dbus-broker"_s, u"dbus-broker-lau"_s, u"pipewire"_s, u"pipewire-pulse"_s, u"wireplumber"_s, u"kscreenlocker_g"_s, u"kglobalacceld"_s, u"kglobalaccel"_s};
    return k.contains(name);
}

// Everything an app's window belongs to, and everything those programs started, unless that is another app.
QHash<QString, QList<int>> Tasks::gather(const QHash<int, One> &all, const QHash<QString, QList<int>> &windows)
{
    QHash<int, QString> owner;
    for (auto it = windows.begin(); it != windows.end(); ++it)
        for (int pid : it.value())
            if (all.contains(pid) && !keepsRunning(all[pid].name))
                owner[pid] = it.key();
    QHash<QString, QList<int>> out;
    for (const One &o : all) {
        int at = o.pid;
        for (int n = 0; n < 64 && at > 1; ++n) {
            if (const auto own = owner.constFind(at); own != owner.cend()) {
                out[*own] << o.pid;
                break;
            }
            const auto up = all.constFind(at);
            at = up == all.cend() ? 0 : up->parent;
        }
    }
    return out;
}

void Tasks::step(QVariantList &trail, QList<double> &raw, double now)
{
    raw << now;
    while (raw.size() > 60)
        raw.removeFirst();
    const double top = qMax(1024. * 256, *std::max_element(raw.cbegin(), raw.cend()));
    trail.clear();
    for (double v : std::as_const(raw))
        trail << v / top;
}

void Tasks::look(qint64 now)
{
    static const double hz = double(sysconf(_SC_CLK_TCK)), page = double(sysconf(_SC_PAGESIZE));
    static const int cores = qMax(1, int(sysconf(_SC_NPROCESSORS_ONLN)));
    const double passed = m_at ? qMax(.05, double(now - m_at) / 1000) : 0;
    const QHash<int, One> before = std::exchange(m_found, {});
    static const QRegularExpression number(u"^\\d+$"_s);
    const QStringList dirs = QDir(m_root + u"/proc"_s).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &d : dirs) {
        if (!number.match(d).hasMatch())
            continue;
        const QByteArray stat = read(u"/proc/"_s + d + u"/stat"_s);
        // The name sits in brackets and may hold anything, brackets and spaces included.
        const qsizetype a = stat.indexOf('('), b = stat.lastIndexOf(')');
        const QList<QByteArray> f = b > a ? stat.mid(b + 2).trimmed().split(' ') : QList<QByteArray>();
        if (a < 0 || f.size() < 22)
            continue;
        One o;
        o.pid = d.toInt();
        o.parent = f[1].toInt();
        if (o.pid == 2 || o.parent == 2 || f[0] == "Z")
            continue;   // the kernel's own threads, and ones that already ended
        o.name = QString::fromUtf8(stat.mid(a + 1, b - a - 1));
        o.ticks = f[11].toLongLong() + f[12].toLongLong();
        o.since = f[19].toLongLong();
        const QList<QByteArray> mem = read(u"/proc/"_s + d + u"/statm"_s).trimmed().split(' ');
        if (mem.size() > 2)
            o.mem = qint64(qMax(0., mem[1].toDouble() - mem[2].toDouble()) * page);
        const QList<QByteArray> words = read(u"/proc/"_s + d + u"/cmdline"_s).split('\0');
        o.about = QString::fromUtf8(words.first());
        // The short name is cut at 15 letters; the program's own file has all of it.
        if (const QString file = o.about.section(u'/', -1); o.name.size() == 15 && file.startsWith(o.name))
            o.name = file;
        struct stat s;
        if (::stat(QFile::encodeName(m_root + u"/proc/"_s + d).constData(), &s) == 0)
            o.user = s.st_uid;
        if (const auto was = before.constFind(o.pid); passed > 0 && was != before.cend() && was->since == o.since)
            o.cpu = qBound(0., double(o.ticks - was->ticks) / hz / passed / cores, 1.);
        m_found.insert(o.pid, o);
    }

    m_groups = gather(m_found, m_programs ? m_programs->pids() : QHash<QString, QList<int>>());
    m_apps.clear();
    for (auto it = m_groups.cbegin(); it != m_groups.cend(); ++it) {
        double cpu = 0, mem = 0;
        for (int pid : it.value()) {
            cpu += m_found[pid].cpu;
            mem += double(m_found[pid].mem);
        }
        m_apps << QVariantMap{{u"id"_s, it.key()}, {u"cpu"_s, qMin(1., cpu)}, {u"mem"_s, mem}, {u"count"_s, it.value().size()}};
    }
    m_list.clear();
    const uint me = getuid();
    for (const One &o : std::as_const(m_found))
        m_list << QVariantMap{{u"pid"_s, o.pid}, {u"name"_s, o.name}, {u"about"_s, o.about}, {u"cpu"_s, o.cpu}, {u"mem"_s, double(o.mem)}, {u"mine"_s, o.user == me},
                              {u"safe"_s, o.user == me && !keepsRunning(o.name)}, {u"since"_s, o.since}};

    qint64 disk = 0, net = 0;
    static const QRegularExpression whole(u"^(sd[a-z]+|nvme\\d+n\\d+|mmcblk\\d+|vd[a-z]+)$"_s);
    for (const QByteArray &line : read(u"/proc/diskstats"_s).split('\n'))
        if (const QList<QByteArray> w = line.simplified().split(' '); w.size() > 9 && whole.match(QString::fromLatin1(w[2])).hasMatch())
            disk += (w[5].toLongLong() + w[9].toLongLong()) * 512;
    for (const QByteArray &line : read(u"/proc/net/dev"_s).split('\n'))
        if (const qsizetype c = line.indexOf(':'); c > 0 && line.left(c).trimmed() != "lo")
            if (const QList<QByteArray> w = line.mid(c + 1).simplified().split(' '); w.size() > 8)
                net += w[0].toLongLong() + w[8].toLongLong();
    if (passed > 0) {
        m_disk = m_diskWas < 0 ? 0 : qMax(0., double(disk - m_diskWas) / passed);
        m_net = m_netWas < 0 ? 0 : qMax(0., double(net - m_netWas) / passed);
        step(m_diskTrail, m_diskRaw, m_disk);
        step(m_netTrail, m_netRaw, m_net);
    }
    m_diskWas = disk;
    m_netWas = net;
    m_up = int(read(u"/proc/uptime"_s).split(' ').first().toDouble());
    m_at = now;
    Q_EMIT tick();
}

QString Tasks::end(int pid, qint64 since, bool atOnce)
{
    const auto it = m_found.constFind(pid);
    if (it == m_found.cend())
        return {};
    if (it->user != getuid() || pid <= 1)
        return tr("That belongs to the system.");
    if (keepsRunning(it->name))
        return tr("bmcOS needs that one to keep going.");
    // Numbers get used again, so make sure it is the one that was shown.
    const QByteArray stat = read(u"/proc/%1/stat"_s.arg(pid));
    const QList<QByteArray> f = stat.mid(stat.lastIndexOf(')') + 2).split(' ');
    if (f.size() < 20 || f[19].toLongLong() != since)
        return {};
    return ::kill(pid, atOnce ? SIGKILL : SIGTERM) == 0 || errno == ESRCH ? QString() : tr("It couldn’t be closed.");
}

QString Tasks::endApp(const QString &id, bool atOnce)
{
    QString problem;
    const QList<int> pids = m_groups.value(id);
    for (int pid : pids)
        if (const QString p = end(pid, m_found.value(pid).since, atOnce); !p.isEmpty())
            problem = p;
    return problem;
}
