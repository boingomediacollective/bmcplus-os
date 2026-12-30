#pragma once
#include <QAudioSource>
#include <QElapsedTimer>
#include <QFile>
#include <QObject>
#include <QVariant>
#include <memory>

class QProcess;

// Records a microphone for the Voice Recorder. The sound goes to a plain WAV first, so a crash loses nothing,
// and becomes a small M4A when it is done.
class Voice : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)          // idle, on, held or finishing
    Q_PROPERTY(double seconds READ seconds NOTIFY moved)
    Q_PROPERTY(double level MEMBER m_level NOTIFY moved)              // 0..1
    Q_PROPERTY(QVariantList trail MEMBER m_trail NOTIFY moved)        // the last levels, for drawing
    Q_PROPERTY(QVariantList mics READ mics NOTIFY micsChanged)        // {id, name}
    Q_PROPERTY(QString folder READ folder CONSTANT)
public:
    explicit Voice(QObject *parent = nullptr, const QString &folder = {});
    ~Voice() override;
    QString state() const { return m_state; }
    double seconds() const;
    QVariantList mics() const;
    QString folder() const { return m_folder; }
    Q_INVOKABLE void start(const QString &mic);                       // empty for the usual one
    Q_INVOKABLE void hold();                                          // pause, or go on
    Q_INVOKABLE void stop();
    Q_INVOKABLE void drop();                                          // stop, and keep nothing

    static double loudness(const char *data, qint64 size);            // of 16-bit sound
    static QByteArray head(qint64 bytes, int rate, int channels);     // what a WAV file starts with
    static int rescue(const QString &folder);                         // makes recordings a crash cut off playable; how many

Q_SIGNALS:
    void stateChanged();
    void moved();
    void micsChanged();
    void saved(const QString &path);
    void failed(const QString &why);

private:
    void take();
    void to(const QString &state);
    void close();
    QString m_folder, m_state = QStringLiteral("idle");
    QFile m_file;
    QAudioFormat m_format;
    std::unique_ptr<QAudioSource> m_source;
    QIODevice *m_in = nullptr;
    qint64 m_bytes = 0;
    double m_level = 0;
    QVariantList m_trail;
};
