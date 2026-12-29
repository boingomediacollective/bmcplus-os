#pragma once
#include <QImage>
#include <QObject>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTimer>
#include <memory>

class PipeWireRecord;
class CastManager;
class CastStream;

// Screenshots and screen recording.
class Capture : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool recording READ recording NOTIFY changed)
    Q_PROPERTY(bool finishing READ finishing NOTIFY changed)
    Q_PROPERTY(int seconds MEMBER m_seconds NOTIFY changed)
public:
    explicit Capture(QObject *parent = nullptr);
    ~Capture() override;
    bool recording() const { return m_state == On; }
    bool finishing() const { return m_state == Finishing; }

    Q_INVOKABLE void screen(bool choose);                              // choose: pick a part of it next
    Q_INVOKABLE void keep(qreal x, qreal y, qreal w, qreal h);         // parts of 1
    Q_INVOKABLE void forget();
    Q_INVOKABLE void record(int screen, bool sound, const QString &mic);   // mic: empty for none, "default", or its name
    Q_INVOKABLE void stopRecording();

Q_SIGNALS:
    void changed();
    void choosing(const QString &picture);                             // picture to choose a part of
    void saved(const QString &path, bool video);
    void failed(const QString &why);

private:
    enum State { Off, Starting, On, Finishing };
    void read(int fd, qint64 size, const QVariantMap &about, bool choose);
    void save(const QImage &img);
    void finish();
    static QString place(QStandardPaths::StandardLocation where, const QString &folder, const QString &stem, const QString &tail);

    State m_state = Off;
    int m_seconds = 0;
    QImage m_shot;
    QTimer m_clock;
    std::unique_ptr<QTemporaryDir> m_work;
    std::unique_ptr<PipeWireRecord> m_video;
    std::unique_ptr<CastManager> m_casts;
    std::unique_ptr<CastStream> m_cast;
    QList<QProcess *> m_sounds;
};
