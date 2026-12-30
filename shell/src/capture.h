#pragma once
#include <QImage>
#include <QObject>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTimer>
#include <QVariant>
#include <memory>

class Reel;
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
    Q_INVOKABLE void part(qreal x, qreal y, qreal w, qreal h);         // the same, of the screen as it is now
    Q_INVOKABLE void window(const QString &id);                        // an id from Programs.windows()
    // what: { screen, and x y w h in parts of 1 for a piece of it } or { window }. mic: empty for none, "default", or its name.
    Q_INVOKABLE void record(const QVariantMap &what, bool sound, const QString &mic);
    Q_INVOKABLE void stopRecording();

Q_SIGNALS:
    void changed();
    void choosing(const QString &picture);                             // picture to choose a part of
    void saved(const QString &path, bool video);
    void failed(const QString &why);

private:
    enum State { Off, Starting, On, Finishing };
    void ask(const QString &call, const QString &window, bool choose, const QRectF &part);
    void read(int fd, qint64 size, const QVariantMap &about, bool choose, const QRectF &part);
    void begin(bool sound, const QString &mic);
    void giveUp(const QString &why);
    static QRect pixels(const QSize &whole, const QRectF &part);
    void save(const QImage &img);
    void finish();
    static QString place(QStandardPaths::StandardLocation where, const QString &folder, const QString &stem, const QString &tail);

    State m_state = Off;
    int m_seconds = 0;
    QImage m_shot;
    QTimer m_clock;
    std::unique_ptr<QTemporaryDir> m_work;
    std::unique_ptr<Reel> m_reel;
    std::unique_ptr<CastManager> m_casts;
    std::unique_ptr<CastStream> m_cast;
    QList<QProcess *> m_sounds;
};
