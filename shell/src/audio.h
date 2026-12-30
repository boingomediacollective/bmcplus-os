#pragma once
#include <QObject>
#include <QVariant>

// Volume, and the BMC+ sound set.
class Audio : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY changed)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY changed)
    Q_PROPERTY(bool effects MEMBER m_effects NOTIFY changed)
    Q_PROPERTY(double level MEMBER m_level)      // of our own small sounds
    Q_PROPERTY(bool clicks MEMBER m_clicks)
    Q_PROPERTY(double top MEMBER m_top)          // 1, or more when louder than full is allowed
public:
    explicit Audio(QObject *parent = nullptr);
    bool available() const { return m_available; }
    double volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    void setVolume(double v);
    void setMuted(bool m);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void play(const QString &name);
    // "Volume: 0.40 [MUTED]" -> {volume, muted}; empty when there is no output.
    static QVariantMap parse(const QString &text);

Q_SIGNALS:
    void changed();

private:
    double m_level = 1, m_top = 1;
    bool m_clicks = true;
    bool m_available = false, m_muted = false, m_effects = true;
    double m_volume = .5;
};
