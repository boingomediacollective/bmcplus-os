#pragma once
#include "readings.h"
#include <QElapsedTimer>
#include <QObject>
#include <QTimer>
#include <QVariant>

// Live numbers, brightness, power mode and turning the laptop off.
class System : public QObject {
    Q_OBJECT
    Q_PROPERTY(double cpu MEMBER m_cpu NOTIFY tick)
    Q_PROPERTY(double gpu MEMBER m_gpu NOTIFY tick)
    Q_PROPERTY(bool hasGpu MEMBER m_hasGpu NOTIFY tick)
    Q_PROPERTY(double memUsed MEMBER m_memUsed NOTIFY tick)
    Q_PROPERTY(double memTotal MEMBER m_memTotal NOTIFY tick)
    Q_PROPERTY(QVariantList cpuTrail MEMBER m_cpuTrail NOTIFY tick)
    Q_PROPERTY(QVariantList gpuTrail MEMBER m_gpuTrail NOTIFY tick)
    Q_PROPERTY(QVariantList memTrail MEMBER m_memTrail NOTIFY tick)
    Q_PROPERTY(bool hasBattery MEMBER m_hasBattery NOTIFY batteryChanged)
    Q_PROPERTY(int battery MEMBER m_battery NOTIFY batteryChanged)
    Q_PROPERTY(bool charging MEMBER m_charging NOTIFY batteryChanged)
    Q_PROPERTY(QVariantMap hardware MEMBER m_hardware CONSTANT)
    Q_PROPERTY(bool lightPicked MEMBER m_light CONSTANT)
    Q_PROPERTY(QString mode READ mode WRITE setMode NOTIFY modeChanged)
    Q_PROPERTY(bool hasBrightness READ hasBrightness CONSTANT)
    Q_PROPERTY(double brightness READ brightness WRITE setBrightness NOTIFY brightnessChanged)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(bool fromUsb READ fromUsb CONSTANT)
public:
    explicit System(QObject *parent = nullptr);
    QString mode() const { return m_mode; }
    void setMode(const QString &mode);
    bool hasBrightness() const { return !m_backlight.isEmpty(); }
    double brightness() const;
    void setBrightness(double v);
    QString version() const { return QStringLiteral(BMC_VERSION); }
    bool fromUsb() const;

    Q_INVOKABLE void powerOff();
    Q_INVOKABLE void restart();
    Q_INVOKABLE void sleep();
    Q_INVOKABLE void ready();   // tells the startup animation to finish

Q_SIGNALS:
    void tick();
    void batteryChanged();
    void modeChanged();
    void brightnessChanged();
    void goingToSleep();
    void wokeUp();

private Q_SLOTS:
    void onPrepareForSleep(bool start);

private:
    void poll();
    void login1(const char *method);

    Readings m_read;
    QTimer m_timer;
    QElapsedTimer m_time;
    double m_cpu = 0, m_gpu = 0, m_memUsed = 0, m_memTotal = 0;
    bool m_hasGpu = false, m_hasBattery = false, m_charging = false, m_light = false;
    int m_battery = 0;
    QVariantList m_cpuTrail, m_gpuTrail, m_memTrail;
    QVariantMap m_hardware;
    QString m_mode = QStringLiteral("auto"), m_backlight;
    int m_backlightMax = 1;
};
