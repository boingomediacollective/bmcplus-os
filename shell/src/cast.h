#pragma once
#include <QProcess>

// The window manager's moving picture of a screen or a window: for recording and for sharing in a call.
// It leaves out every window of the program that asks for it, and the whole desktop belongs to this one. So a
// second copy of this program does the asking (runCast), and lives as long as the picture is wanted.
class CastStream : public QObject {
    Q_OBJECT
public:
    static CastStream *screen(const QString &name) { return new CastStream(QStringLiteral("screen"), name); }
    static CastStream *window(const QString &id) { return new CastStream(QStringLiteral("window"), id); }
    ~CastStream() override;

Q_SIGNALS:
    void ready(uint node);
    void broke();     // never came, or ended by itself

private:
    CastStream(const QString &kind, const QString &what);
    QProcess m_work;
};

// bmc-shell --cast screen NAME, or --cast window ID: says the picture's number, then waits until its input closes.
int runCast(int argc, char **argv);
