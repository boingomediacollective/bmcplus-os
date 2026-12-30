#include "audio.h"
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace {
const QString kSink = u"@DEFAULT_AUDIO_SINK@"_s;
}

Audio::Audio(QObject *parent) : QObject(parent)
{
    refresh();
    // Sound wakes up a moment after the desktop does.
    for (int ms : {2500, 8000})
        QTimer::singleShot(ms, this, &Audio::refresh);
}

QVariantMap Audio::parse(const QString &text)
{
    static const QRegularExpression re(u"Volume:\\s*([0-9.]+)"_s);
    const auto m = re.match(text);
    if (!m.hasMatch())
        return {};
    return {{u"volume"_s, qBound(0., m.captured(1).toDouble(), 1.)}, {u"muted"_s, text.contains(u"MUTED"_s)}};
}

void Audio::refresh()
{
    auto *p = new QProcess(this);
    connect(p, &QProcess::finished, this, [this, p] {
        const QVariantMap m = parse(QString::fromUtf8(p->readAllStandardOutput()));
        m_available = !m.isEmpty();
        if (m_available) {
            m_volume = m[u"volume"_s].toDouble();
            m_muted = m[u"muted"_s].toBool();
        }
        Q_EMIT changed();
        p->deleteLater();
    });
    p->start(u"wpctl"_s, {u"get-volume"_s, kSink});
}

void Audio::setVolume(double v)
{
    m_volume = qBound(0., v, m_top);
    m_muted = false;
    QProcess::startDetached(u"wpctl"_s, {u"set-volume"_s, kSink, QString::number(m_volume, 'f', 2)});
    QProcess::startDetached(u"wpctl"_s, {u"set-mute"_s, kSink, u"0"_s});
    Q_EMIT changed();
}

void Audio::setMuted(bool m)
{
    m_muted = m;
    QProcess::startDetached(u"wpctl"_s, {u"set-mute"_s, kSink, m ? u"1"_s : u"0"_s});
    Q_EMIT changed();
}

void Audio::play(const QString &name)
{
    const QString file = qEnvironmentVariable("BMC_BRAND", u"/usr/share/bmcplus"_s) + u"/sounds/"_s + name + u".flac"_s;
    if (!m_effects || (name == u"click" && !m_clicks) || !QFile::exists(file))
        return;
    const double loud = name == u"startup" ? 1 : m_level;
    if (loud > 0)
        QProcess::startDetached(u"pw-play"_s, {u"--volume"_s, QString::number(loud, 'f', 2), file});
}
