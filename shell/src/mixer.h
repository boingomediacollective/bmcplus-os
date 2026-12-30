#pragma once
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariant>

// Speakers, headphones, microphones, and every app that is making sound, through PipeWire.
class Mixer : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList outputs MEMBER m_outputs NOTIFY changed)   // [{id, node, name, now, volume, muted, card, kind}]
    Q_PROPERTY(QVariantList inputs MEMBER m_inputs NOTIFY changed)
    Q_PROPERTY(QVariantList apps MEMBER m_apps NOTIFY changed)         // [{id, name, icon, volume, muted, records}]
    Q_PROPERTY(QVariantList cards MEMBER m_cards NOTIFY changed)       // [{id, name, profiles: [{index, name}], profile}]
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY changed)
    Q_PROPERTY(double level MEMBER m_level NOTIFY levelChanged)        // how loud the microphone is right now, while testing
    Q_PROPERTY(bool testing READ testing NOTIFY levelChanged)
    Q_PROPERTY(int rate MEMBER m_rate NOTIFY changed)                  // samples each second in use now
    Q_PROPERTY(int buffer MEMBER m_buffer NOTIFY changed)
public:
    explicit Mixer(QObject *parent = nullptr);
    ~Mixer() override;
    bool watching() const { return m_watching; }
    void setWatching(bool on);
    bool testing() const { return m_mic.state() != QProcess::NotRunning; }

    Q_INVOKABLE void start(bool mono, int rate, int buffer);    // these don't stay by themselves, so they are set again at the start
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void use(int id);                               // plays or records through this one from now on
    Q_INVOKABLE void setVolume(int id, double v);               // 1 is full; up to 1.5 when that is allowed
    Q_INVOKABLE void setMuted(int id, bool on);
    Q_INVOKABLE void balance(int id, double b);                 // -1 left, 0 middle, 1 right
    Q_INVOKABLE void setProfile(int card, int index);
    Q_INVOKABLE void setMono(bool on);
    Q_INVOKABLE void setRate(int rate);                         // 0 lets PipeWire choose
    Q_INVOKABLE void setBuffer(int samples);
    Q_INVOKABLE void testSound();
    Q_INVOKABLE void testMic(bool on);

    struct Found { QVariantList outputs, inputs, apps, cards; int rate = 0, buffer = 0; };
    static Found read(const QByteArray &json);

Q_SIGNALS:
    void changed();
    void levelChanged();

private:
    QVariantList m_outputs, m_inputs, m_apps, m_cards;
    QTimer m_soon, m_tick;
    QProcess m_mic;
    double m_level = 0;
    int m_rate = 0, m_buffer = 0;
    bool m_watching = false, m_busy = false;
};
