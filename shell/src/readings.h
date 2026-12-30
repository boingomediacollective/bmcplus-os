#pragma once
#include <QList>
#include <QString>
#include <QVariantMap>
#include <optional>

// Reads the laptop from /proc and /sys. `root` lets tests use a made-up laptop.
class Readings {
public:
    explicit Readings(QString root = {}) : m_root(std::move(root)) {}

    struct Battery {
        int percent;
        bool charging;
    };

    double processor();                        // 0..1 since the last call
    std::optional<double> graphics(qint64 nowMs); // 0..1 since the last call
    double memoryTotalGb() const;
    double memoryUsedGb() const;
    std::optional<Battery> battery() const;
    double speedGhz() const;                   // the fastest core right now, or 0 when the laptop doesn't say
    double topSpeedGhz() const;
    int heat() const;                          // processor temperature in Celsius, or 0

    QString laptop() const;
    QString processorName() const;
    QString graphicsName() const;
    bool hasAvx() const;
    double storageGb() const;                  // built-in drives only

    QString screen() const;                    // "1920 by 1080", or empty

    static QString tidyProcessor(QString raw);
    static QString pciName(const QString &pciIds, const QString &vendor, const QString &device);
    static bool wantsLightLook(double memoryGb, const QString &processor, const QString &graphics);

private:
    QString read(const QString &path) const;
    double memField(const char *name) const;
    QStringList list(const QString &dir) const;

    QString m_root;
    qint64 m_busy = 0, m_all = 0;
    qint64 m_idleGpu = -1, m_gpuAt = 0;
};
