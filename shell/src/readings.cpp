#include "readings.h"
#include <QDir>
#include <QFile>
#include <QRegularExpression>

using namespace Qt::StringLiterals;

QString Readings::read(const QString &path) const
{
    QFile f(m_root + path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).trimmed() : QString();
}

QStringList Readings::list(const QString &dir) const
{
    return QDir(m_root + dir).entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System, QDir::Name);
}

double Readings::processor()
{
    const QStringList f = read(u"/proc/stat"_s).section(u'\n', 0, 0).split(u' ', Qt::SkipEmptyParts);
    if (f.size() < 8)
        return 0;
    qint64 all = 0;
    for (int i = 1; i <= 7; ++i)
        all += f[i].toLongLong();
    const qint64 busy = all - f[4].toLongLong() - f[5].toLongLong();
    const double part = all > m_all && m_all ? double(busy - m_busy) / double(all - m_all) : 0;
    m_all = all;
    m_busy = busy;
    return qBound(0., part, 1.);
}

std::optional<double> Readings::graphics(qint64 now)
{
    for (const QString &card : list(u"/sys/class/drm"_s)) {
        static const QRegularExpression whole(u"^card[0-9]+$"_s);
        if (!whole.match(card).hasMatch())
            continue;
        const QString base = u"/sys/class/drm/"_s + card;
        if (const QString busy = read(base + u"/device/gpu_busy_percent"_s); !busy.isEmpty())
            return qBound(0., busy.toDouble() / 100, 1.);
        // Intel reports how long the graphics slept; the rest was work.
        const QString slept = read(base + u"/gt/gt0/rc6_residency_ms"_s);
        if (slept.isEmpty())
            continue;
        const qint64 idle = slept.toLongLong();
        std::optional<double> out;
        if (m_idleGpu >= 0 && now > m_gpuAt)
            out = qBound(0., 1 - double(idle - m_idleGpu) / double(now - m_gpuAt), 1.);
        m_idleGpu = idle;
        m_gpuAt = now;
        return out ? out : std::optional<double>(0);
    }
    return std::nullopt;
}

double Readings::memField(const char *name) const
{
    const QString all = read(u"/proc/meminfo"_s);
    const QRegularExpression re(u"^%1:\\s+(\\d+)"_s.arg(QLatin1StringView(name)), QRegularExpression::MultilineOption);
    return re.match(all).captured(1).toDouble() / 1024 / 1024;
}

double Readings::memoryTotalGb() const { return memField("MemTotal"); }
double Readings::memoryUsedGb() const { return qMax(0., memField("MemTotal") - memField("MemAvailable")); }

std::optional<Readings::Battery> Readings::battery() const
{
    const QString base = u"/sys/class/power_supply/"_s;
    for (const QString &s : list(base)) {
        if (read(base + s + u"/type"_s) != u"Battery" || read(base + s + u"/scope"_s) == u"Device")
            continue;
        bool ok = false;
        const int percent = read(base + s + u"/capacity"_s).toInt(&ok);
        if (!ok)
            continue;
        const QString status = read(base + s + u"/status"_s);
        return Battery{qBound(0, percent, 100), status == u"Charging" || status == u"Full" || status == u"Not charging"};
    }
    return std::nullopt;
}

double Readings::speedGhz() const
{
    double top = 0;
    for (const QString &p : list(u"/sys/devices/system/cpu/cpufreq"_s))
        top = qMax(top, read(u"/sys/devices/system/cpu/cpufreq/%1/scaling_cur_freq"_s.arg(p)).toDouble() / 1e6);
    return top;
}

double Readings::topSpeedGhz() const
{
    double top = 0;
    for (const QString &p : list(u"/sys/devices/system/cpu/cpufreq"_s))
        top = qMax(top, read(u"/sys/devices/system/cpu/cpufreq/%1/cpuinfo_max_freq"_s.arg(p)).toDouble() / 1e6);
    return top;
}

int Readings::heat() const
{
    for (const QString &h : list(u"/sys/class/hwmon"_s)) {
        const QString base = u"/sys/class/hwmon/"_s + h, name = read(base + u"/name"_s);
        if (name == "coretemp"_L1 || name == "k10temp"_L1)
            if (const int t = qRound(read(base + u"/temp1_input"_s).toDouble() / 1000); t > 0 && t < 130)
                return t;
    }
    return 0;
}

QString Readings::laptop() const
{
    const QString vendor = read(u"/sys/class/dmi/id/sys_vendor"_s), product = read(u"/sys/class/dmi/id/product_name"_s);
    if (product.isEmpty())
        return u"This computer"_s;
    return product.startsWith(vendor, Qt::CaseInsensitive) || vendor.isEmpty() ? product : vendor + u' ' + product;
}

QString Readings::tidyProcessor(QString raw)
{
    raw.remove(QRegularExpression(u"\\((R|TM|r|tm)\\)|\\bCPU\\b|\\bProcessor\\b|@.*$"_s));
    return raw.simplified();
}

QString Readings::processorName() const
{
    static const QRegularExpression re(u"^model name\\s*:\\s*(.+)$"_s, QRegularExpression::MultilineOption);
    const QString n = tidyProcessor(re.match(read(u"/proc/cpuinfo"_s)).captured(1));
    return n.isEmpty() ? u"Unknown"_s : n;
}

QString Readings::pciName(const QString &ids, const QString &vendor, const QString &device)
{
    bool inside = false;
    for (const QStringView line : QStringView(ids).split(u'\n')) {
        if (line.startsWith(u'#') || line.isEmpty())
            continue;
        if (!line.startsWith(u'\t')) {
            if (inside)
                break;
            inside = line.startsWith(vendor);
        } else if (inside && !line.startsWith(u"\t\t") && line.mid(1).startsWith(device)) {
            const QString name = line.mid(1 + device.size()).trimmed().toString();
            const qsizetype a = name.indexOf(u'['), b = name.lastIndexOf(u']');
            return a >= 0 && b > a ? name.mid(a + 1, b - a - 1) : name;
        }
    }
    return {};
}

QString Readings::graphicsName() const
{
    for (const QString &card : list(u"/sys/class/drm"_s)) {
        const QString dev = u"/sys/class/drm/"_s + card + u"/device/"_s;
        const QString v = read(dev + u"vendor"_s).mid(2), d = read(dev + u"device"_s).mid(2);
        if (v.isEmpty())
            continue;
        const QString name = pciName(read(u"/usr/share/misc/pci.ids"_s), v, d);
        const QString maker = v == u"8086" ? u"Intel "_s : v == u"1002" ? u"AMD "_s : v == u"10de" ? u"Nvidia "_s : QString();
        return name.isEmpty() ? maker + u"graphics"_s : maker + name;
    }
    return u"Basic graphics"_s;
}

bool Readings::hasAvx() const
{
    static const QRegularExpression re(u"^flags\\s*:.*\\bavx\\b"_s, QRegularExpression::MultilineOption);
    return re.match(read(u"/proc/cpuinfo"_s)).hasMatch();
}

QString Readings::screen() const
{
    for (const QString &c : list(u"/sys/class/drm"_s)) {
        // The first mode listed is the one the screen was made for.
        if (read(u"/sys/class/drm/"_s + c + u"/status"_s) != "connected"_L1)
            continue;
        const QString mode = read(u"/sys/class/drm/"_s + c + u"/modes"_s).section(u'\n', 0, 0);
        if (mode.contains(u'x'))
            return QString(mode).replace(u"x"_s, u" by "_s);
    }
    return {};
}

double Readings::storageGb() const
{
    double total = 0;
    static const QRegularExpression drive(u"^(sd[a-z]+|nvme\\d+n\\d+|mmcblk\\d+)$"_s);
    for (const QString &b : list(u"/sys/block"_s)) {
        if (!drive.match(b).hasMatch() || read(u"/sys/block/"_s + b + u"/removable"_s) == u"1")
            continue;
        const QString real = QFileInfo(m_root + u"/sys/block/"_s + b).canonicalFilePath();
        if (real.contains(u"/usb"_s))
            continue;
        total += read(u"/sys/block/"_s + b + u"/size"_s).toDouble() * 512 / 1e9;
    }
    return total;
}

bool Readings::wantsLightLook(double gb, const QString &cpu, const QString &gpu)
{
    static const QRegularExpression small(u"Celeron|Pentium|Atom|\\bN\\d{2,4}\\b"_s, QRegularExpression::CaseInsensitiveOption);
    return gb < 7 || small.match(cpu).hasMatch() || gpu.startsWith(u"Basic") || gpu.contains(u"Virtio", Qt::CaseInsensitive);
}
