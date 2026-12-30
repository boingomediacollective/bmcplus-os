#pragma once
#include <QObject>
#include <QProcess>
#include <QRectF>
#include <QSize>
#include <memory>

struct ReelWorks;

// Takes the window manager's moving picture in plain memory and has ffmpeg write it to a file.
// The ready-made recorder hands frames to the graphics chip's own video encoder, which on some
// laptops accepts them and then writes black, so this one never goes that way.
class Reel : public QObject {
    Q_OBJECT
public:
    explicit Reel(QObject *parent = nullptr);
    ~Reel() override;
    // `part` is the piece to keep, in parts of 1. The size is settled by the first picture.
    void start(uint node, const QRectF &part, const QString &file, int rate = 30);
    void stop();
    bool sawPicture() const;   // false when every frame was plain black

    // Where in a picture of this size the part sits. Both sides come out even, which H.264 needs.
    static QRect piece(const QSize &whole, const QRectF &part);

Q_SIGNALS:
    void rolling();            // the first frame is in
    void finished(bool good);
    void sized(QSize size);    // from the picture's own thread

private:
    void openFile(const QSize &size);
    void end(bool good);
    std::unique_ptr<ReelWorks> d;
    QProcess m_writer;
    QString m_file;
    int m_rate = 30;
    bool m_over = false;
};
