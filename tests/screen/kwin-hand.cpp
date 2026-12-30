// Clicks, types and takes pictures under the real window manager. Reads: move X Y | click X Y | key CODE | wait S | shot FILE
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/fakeinput.h>
#include <KWayland/Client/registry.h>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDBusUnixFileDescriptor>
#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QTextStream>
#include <QThread>
#include <fcntl.h>
#include <unistd.h>
using namespace KWayland::Client;

static void nap(double s) { const auto end = QDateTime::currentMSecsSinceEpoch() + qint64(s * 1000); while (QDateTime::currentMSecsSinceEpoch() < end) { QCoreApplication::processEvents(); QThread::msleep(5); } }
static void shot(const QString &file)
{
    int p[2]; if (pipe(p)) return;
    fcntl(p[0], F_SETPIPE_SZ, 1 << 20);
    QDBusInterface k("org.kde.KWin", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2");
    QDBusReply<QVariantMap> r = k.call("CaptureActiveScreen", QVariantMap{{"include-cursor", true}, {"native-resolution", true}}, QVariant::fromValue(QDBusUnixFileDescriptor(p[1])));
    close(p[1]);
    if (!r.isValid()) { qWarning() << r.error().message(); close(p[0]); return; }
    const QVariantMap v = r.value(); QByteArray d; char b[65536]; ssize_t n;
    while ((n = read(p[0], b, sizeof b)) > 0) d.append(b, n);
    close(p[0]);
    QImage(reinterpret_cast<const uchar *>(d.constData()), v["width"].toInt(), v["height"].toInt(), v["stride"].toInt(), QImage::Format(v["format"].toUInt())).save(file);
}
int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    Registry names; FakeInput *hand = nullptr;
    names.create(ConnectionThread::fromApplication(&app));
    QObject::connect(&names, &Registry::fakeInputAnnounced, [&](quint32 n, quint32 v) { hand = names.createFakeInput(n, qMin(v, 4u), &app); hand->authenticate("test", "test"); });
    names.setup(); nap(.5);
    if (!hand) { qWarning("no fake input"); return 1; }
    QTextStream in(stdin);
    for (QString line; in.readLineInto(&line);) {
        const QStringList w = line.split(' ', Qt::SkipEmptyParts);
        if (w.isEmpty()) continue;
        if (w[0] == "wait") nap(w[1].toDouble());
        else if (w[0] == "shot") { nap(.2); shot(w[1]); }
        else if (w[0] == "key") { hand->requestKeyboardKeyPress(w[1].toUInt()); nap(.03); hand->requestKeyboardKeyRelease(w[1].toUInt()); nap(.05); }
        else { hand->requestPointerMoveAbsolute(QPointF(w[1].toDouble(), w[2].toDouble())); nap(.12); if (w[0] == "click") { hand->requestPointerButtonClick(Qt::LeftButton); nap(.1); } }
    }
}
