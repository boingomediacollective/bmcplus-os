#include "network.h"
#include <QMap>
#include <QProcess>
#include <algorithm>

using namespace Qt::StringLiterals;

Network::Network(QObject *parent) : QObject(parent)
{
    connect(&m_timer, &QTimer::timeout, this, [this] { refresh(); });
    m_timer.start(15000);
    refresh();
}

void Network::run(const QStringList &args, std::function<void(int, QString)> done, const QByteArray &input)
{
    auto *p = new QProcess(this);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(u"LC_ALL"_s, u"C.UTF-8"_s);
    p->setProcessEnvironment(env);
    p->setProcessChannelMode(QProcess::MergedChannels);
    connect(p, &QProcess::finished, this, [p, done](int code) {
        done(code, QString::fromUtf8(p->readAll()));
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [p, done](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            done(-1, {});
            p->deleteLater();
        }
    });
    p->start(u"nmcli"_s, args);
    if (!input.isEmpty())
        p->write(input);
    p->closeWriteChannel();
}

QStringList Network::fields(const QString &line)
{
    QStringList out{QString()};
    for (qsizetype i = 0; i < line.size(); ++i) {
        if (line[i] == u'\\' && i + 1 < line.size())
            out.last() += line[++i];
        else if (line[i] == u':')
            out << QString();
        else
            out.last() += line[i];
    }
    return out;
}

QVariantList Network::parseNetworks(const QString &text)
{
    QMap<QString, QVariantMap> best;
    for (const QString &line : text.split(u'\n', Qt::SkipEmptyParts)) {
        const QStringList f = fields(line);
        if (f.size() < 4 || f[1].isEmpty())
            continue;
        const bool joined = f[0] == u"*" || f[0] == u"yes";
        const int signal = f[2].toInt();
        const QVariantMap old = best.value(f[1]);
        if (!old.isEmpty() && (old[u"joined"_s].toBool() || (!joined && old[u"signal"_s].toInt() >= signal)))
            continue;
        best[f[1]] = {{u"name"_s, f[1]}, {u"signal"_s, signal}, {u"joined"_s, joined},
                      {u"locked"_s, !f[3].isEmpty() && f[3] != u"--"}};
    }
    QVariantList out;
    for (const auto &n : std::as_const(best))
        out << n;
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const auto x = a.toMap(), y = b.toMap();
        if (x[u"joined"_s] != y[u"joined"_s])
            return x[u"joined"_s].toBool();
        return x[u"signal"_s].toInt() > y[u"signal"_s].toInt();
    });
    return out;
}

void Network::refresh(bool rescan)
{
    run({u"-t"_s, u"-f"_s, u"TYPE,STATE"_s, u"device"_s}, [this](int code, const QString &text) {
        m_available = m_wired = false;
        if (code == 0)
            for (const QString &line : text.split(u'\n', Qt::SkipEmptyParts)) {
                const QStringList f = fields(line);
                m_available |= f.value(0) == u"wifi";
                m_wired |= f.value(0) == u"ethernet" && f.value(1) == u"connected";
            }
        Q_EMIT changed();
    });
    run({u"radio"_s, u"wifi"_s}, [this](int, const QString &text) {
        m_on = text.trimmed() == u"enabled";
        Q_EMIT changed();
    });
    run({u"-t"_s, u"-f"_s, u"IN-USE,SSID,SIGNAL,SECURITY"_s, u"device"_s, u"wifi"_s, u"list"_s, u"--rescan"_s,
         rescan ? u"yes"_s : u"no"_s},
        [this](int code, const QString &text) {
            m_networks = code == 0 ? parseNetworks(text) : QVariantList();
            const QVariantMap first = m_networks.value(0).toMap();
            const bool joined = first.value(u"joined"_s).toBool();
            m_current = joined ? first[u"name"_s].toString() : QString();
            m_signal = joined ? first[u"signal"_s].toInt() : 0;
            Q_EMIT changed();
        });
}

void Network::setOn(bool on)
{
    run({u"radio"_s, u"wifi"_s, on ? u"on"_s : u"off"_s}, [this](int, const QString &) { refresh(); });
}

void Network::clearProblem()
{
    m_problem.clear();
    Q_EMIT changed();
}

void Network::join(const QString &name, const QString &password)
{
    if (m_busy)
        return;
    m_busy = true;
    m_problem.clear();
    Q_EMIT changed();
    // The password goes in through standard input, so it never shows in the process list.
    run({u"--ask"_s, u"--wait"_s, u"25"_s, u"device"_s, u"wifi"_s, u"connect"_s, name},
        [this, name](int code, const QString &text) {
            m_busy = false;
            if (code != 0)
                m_problem = text.contains(u"ecrets"_s) || text.contains(u"password"_s)
                    ? tr("That password didn’t work for %1.").arg(name)
                    : tr("Couldn’t connect to %1. Move closer and try again.").arg(name);
            refresh();
        },
        password.toUtf8() + '\n');
}
