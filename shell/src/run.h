#pragma once
#include <QObject>
#include <QProcess>
#include <QString>
#include <QTimer>
#include <functional>

// Runs one of the system's own small programs, never through a shell, and hands back what it said.
namespace Run {
using Done = std::function<void(int code, const QString &out)>;
inline QProcess *start(QObject *owner, const QString &program, const QStringList &args, Done done = {}, const QByteArray &input = {}, int timeout = 20000)
{
    auto *p = new QProcess(owner);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("LC_ALL"), QStringLiteral("C.UTF-8"));
    env.remove(QStringLiteral("QT_LOGGING_RULES"));
    p->setProcessEnvironment(env);
    auto finish = [p, done](int code) {
        if (p->property("over").toBool())
            return;
        p->setProperty("over", true);
        QString out = QString::fromUtf8(p->readAllStandardOutput());
        if (code != 0)
            out += QString::fromUtf8(p->readAllStandardError());
        p->deleteLater();
        if (done)
            done(code, out);
    };
    QObject::connect(p, &QProcess::finished, owner, [finish](int code, QProcess::ExitStatus how) { finish(how == QProcess::NormalExit ? code : -1); });
    QObject::connect(p, &QProcess::errorOccurred, owner, [finish](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) finish(-1); });
    if (timeout > 0)
        QTimer::singleShot(timeout, p, [p] { p->kill(); });
    p->start(program, args);
    if (!input.isNull())
        p->write(input);
    p->closeWriteChannel();
    return p;
}
}
