#include "system.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QtMath>
#include <QFile>
#include <QProcess>
#include <QSettings>

#include <utility>

using namespace Qt::StringLiterals;

namespace {
const QString kLogin = u"org.freedesktop.login1"_s;
const QString kPowerFile = u"/run/bmcplus/power-mode"_s;
constexpr int kTrail = 26;

void push(QVariantList &list, double v)
{
    list.append(v);
    while (list.size() > kTrail)
        list.removeFirst();
}
}

System::System(bool onlyReads, QObject *parent) : QObject(parent), m_onlyReads(onlyReads)
{
    m_time.start();
    m_memTotal = m_read.memoryTotalGb();
    const QString cpu = m_read.processorName(), gpu = m_read.graphicsName();
    m_light = Readings::wantsLightLook(m_memTotal, cpu, gpu);
    m_hardware = {{u"laptop"_s, m_read.laptop()}, {u"processor"_s, cpu}, {u"graphics"_s, gpu},
                  // Part of the memory is always held back by the hardware, so round up to what was sold.
                  {u"memory"_s, qCeil(m_memTotal)}, {u"storage"_s, qRound(m_read.storageGb())}, {u"screen"_s, m_read.screen()}};
    for (int i = 0; i < kTrail; ++i) {
        m_cpuTrail << 0.;
        m_gpuTrail << 0.;
        m_memTrail << 0.;
    }
    const QDir lights(u"/sys/class/backlight"_s);
    for (const QString &n : lights.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        QFile f(lights.filePath(n + u"/max_brightness"_s));
        if (f.open(QIODevice::ReadOnly)) {
            m_backlight = n;
            m_backlightMax = qMax(1, f.readAll().trimmed().toInt());
            break;
        }
    }
    QDBusConnection::systemBus().connect(kLogin, u"/org/freedesktop/login1"_s, u"org.freedesktop.login1.Manager"_s,
                                         u"PrepareForSleep"_s, this, SLOT(onPrepareForSleep(bool)));
    QSettings kept;
    m_limit = qBound(40, kept.value(u"power/limit"_s, 100).toInt(), 100);
    m_burst = kept.value(u"power/burst"_s, true).toBool();
    m_topSpeed = m_read.topSpeedGhz();
    connect(&m_timer, &QTimer::timeout, this, &System::poll);
    m_timer.start(2000);
    poll();
    tellPower();
}

void System::poll()
{
    m_cpu = m_read.processor();
    const auto gpu = m_read.graphics(m_time.elapsed());
    m_hasGpu = gpu.has_value();
    m_gpu = gpu.value_or(0);
    m_memUsed = m_read.memoryUsedGb();
    m_speed = m_read.speedGhz();
    m_heat = m_read.heat();
    push(m_cpuTrail, m_cpu);
    push(m_gpuTrail, m_gpu);
    push(m_memTrail, m_memTotal > 0 ? m_memUsed / m_memTotal : 0);
    Q_EMIT tick();
    const auto b = m_read.battery();
    const int percent = b ? b->percent : 0;
    const bool charging = b && b->charging;
    if (b.has_value() != m_hasBattery || percent != m_battery || charging != m_charging) {
        m_hasBattery = b.has_value();
        m_battery = percent;
        // Automatic is gentler on battery, so the power choice is worked out again.
        if (std::exchange(m_charging, charging) != charging)
            tellPower();
        Q_EMIT batteryChanged();
    }
}

void System::setMode(const QString &mode)
{
    static const QStringList known{u"auto"_s, u"edit"_s, u"render"_s, u"live"_s, u"quiet"_s};
    if (mode == m_mode || !known.contains(mode))
        return;
    m_mode = mode;
    tellPower();
    Q_EMIT modeChanged();
}

// Three words for /usr/lib/bmcplus/power, which runs with the rights to change the processor.
void System::tellPower()
{
    if (m_onlyReads)
        return;
    QFile f(kPowerFile);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(u"%1 %2 %3\n"_s.arg(m_boosting && m_mode == "auto"_L1 ? u"boost"_s : m_mode).arg(m_limit).arg(m_burst ? u"burst"_s : u"steady"_s).toLatin1());
}

void System::setBoosting(bool on)
{
    if (std::exchange(m_boosting, on) != on && m_mode == "auto"_L1)
        tellPower();
}

void System::setLimit(int percent)
{
    percent = qBound(40, percent, 100);
    if (percent == m_limit)
        return;
    m_limit = percent;
    QSettings().setValue(u"power/limit"_s, percent);
    tellPower();
    Q_EMIT modeChanged();
}

void System::setBurst(bool on)
{
    if (on == m_burst)
        return;
    m_burst = on;
    QSettings().setValue(u"power/burst"_s, on);
    tellPower();
    Q_EMIT modeChanged();
}

bool System::hasLimit()
{
    return !QDir(u"/sys/devices/system/cpu/cpufreq"_s).entryList({u"policy*"_s}, QDir::Dirs).isEmpty();
}

bool System::hasBurst()
{
    return QFile::exists(u"/sys/devices/system/cpu/intel_pstate/no_turbo"_s) || QFile::exists(u"/sys/devices/system/cpu/cpufreq/boost"_s);
}

double System::brightness() const
{
    QFile f(u"/sys/class/backlight/%1/brightness"_s.arg(m_backlight));
    return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed().toDouble() / m_backlightMax : 1;
}

void System::setBrightness(double v)
{
    if (m_backlight.isEmpty())
        return;
    // Never fully dark: 4% is still readable.
    const uint level = qRound(qBound(.04, v, 1.) * m_backlightMax);
    auto msg = QDBusMessage::createMethodCall(kLogin, u"/org/freedesktop/login1/session/auto"_s,
                                              u"org.freedesktop.login1.Session"_s, u"SetBrightness"_s);
    msg << u"backlight"_s << m_backlight << level;
    QDBusConnection::systemBus().call(msg, QDBus::Block, 500);
    Q_EMIT brightnessChanged();
}

bool System::keeps() const { return !fromUsb() || QFile::exists(u"/run/bmcplus/kept"_s); }

bool System::fromUsb() const
{
    return QFile::exists(u"/run/bmcplus/live"_s);
}

void System::login1(const char *method)
{
    auto msg = QDBusMessage::createMethodCall(kLogin, u"/org/freedesktop/login1"_s, u"org.freedesktop.login1.Manager"_s,
                                              QString::fromLatin1(method));
    msg << false;
    QDBusConnection::systemBus().asyncCall(msg);
}

void System::powerOff() { login1("PowerOff"); }
void System::restart() { login1("Reboot"); }
void System::sleep() { login1("Suspend"); }

void System::ready()
{
    QProcess::startDetached(u"systemd-notify"_s, {u"--ready"_s});
    QFile f(u"/run/bmcplus/desktop-ready"_s);
    if (f.open(QIODevice::WriteOnly))
        f.write("1");
}

void System::onPrepareForSleep(bool start)
{
    start ? Q_EMIT goingToSleep() : Q_EMIT wokeUp();
}
