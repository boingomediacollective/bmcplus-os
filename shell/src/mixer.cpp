#include "mixer.h"
#include "run.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cmath>

using namespace Qt::StringLiterals;

namespace {
// People hear loudness on a curve; PipeWire keeps the plain number.
double heard(double plain) { return std::cbrt(qMax(0., plain)); }
}

Mixer::Mixer(QObject *parent) : QObject(parent)
{
    m_soon.setSingleShot(true);
    m_soon.setInterval(150);
    connect(&m_soon, &QTimer::timeout, this, &Mixer::refresh);
    m_tick.setInterval(2000);
    connect(&m_tick, &QTimer::timeout, this, &Mixer::refresh);
    connect(&m_mic, &QProcess::readyReadStandardOutput, this, [this] {
        const QByteArray b = m_mic.readAllStandardOutput();
        const auto *s = reinterpret_cast<const qint16 *>(b.constData());
        int top = 0;
        for (qsizetype i = 0; i < b.size() / 2; ++i)
            top = qMax(top, qAbs(int(s[i])));
        m_level = qMax(m_level * .8, heard(top / 32768.));
        Q_EMIT levelChanged();
    });
    connect(&m_mic, &QProcess::stateChanged, this, [this] {
        if (!testing())
            m_level = 0;
        Q_EMIT levelChanged();
    });
}

Mixer::~Mixer()
{
    m_mic.disconnect(this);
    m_mic.kill();
    m_mic.waitForFinished(300);
}

void Mixer::setWatching(bool on)
{
    if (on == m_watching)
        return;
    m_watching = on;
    if (on) {
        refresh();
        m_tick.start();
    } else {
        m_tick.stop();
        testMic(false);
    }
    Q_EMIT changed();
}

Mixer::Found Mixer::read(const QByteArray &json)
{
    Found out;
    const QJsonArray all = QJsonDocument::fromJson(json).array();
    QString sink, source;
    for (const auto &v : all) {
        const QString type = v[u"type"].toString();
        if (type != u"PipeWire:Interface:Metadata")
            continue;
        const QString which = v[u"props"][u"metadata.name"].toString();
        for (const auto &m : v[u"metadata"].toArray()) {
            const QString key = m[u"key"].toString();
            if (which == u"default" && key == u"default.audio.sink")
                sink = m[u"value"][u"name"].toString();
            else if (which == u"default" && key == u"default.audio.source")
                source = m[u"value"][u"name"].toString();
            else if (which == u"settings" && key == u"clock.force-rate" && m[u"value"].toVariant().toInt() > 0)
                out.rate = m[u"value"].toVariant().toInt();
            else if (which == u"settings" && key == u"clock.rate" && !out.rate)
                out.rate = m[u"value"].toVariant().toInt();
            else if (which == u"settings" && key == u"clock.force-quantum" && m[u"value"].toVariant().toInt() > 0)
                out.buffer = m[u"value"].toVariant().toInt();
            else if (which == u"settings" && key == u"clock.quantum" && !out.buffer)
                out.buffer = m[u"value"].toVariant().toInt();
        }
    }
    for (const auto &v : all) {
        const QString type = v[u"type"].toString();
        const auto info = v[u"info"], props = info[u"props"];
        const QString media = props[u"media.class"].toString();
        const int id = v[u"id"].toInt();
        if (type == u"PipeWire:Interface:Device" && media == u"Audio/Device") {
            QVariantList profiles;
            for (const auto &p : info[u"params"][u"EnumProfile"].toArray())
                if (p[u"available"].toString() != u"no")
                    profiles << QVariantMap{{u"index"_s, p[u"index"].toInt()}, {u"name"_s, p[u"description"].toString()}};
            out.cards << QVariantMap{{u"id"_s, id}, {u"name"_s, props[u"device.description"].toString()}, {u"profiles"_s, profiles},
                                     {u"profile"_s, info[u"params"][u"Profile"][0][u"index"].toInt(-1)}};
            continue;
        }
        if (type != u"PipeWire:Interface:Node" || !media.contains(u"Audio"))
            continue;
        const auto now = info[u"params"][u"Props"][0];
        const QJsonArray parts = now[u"channelVolumes"].toArray();
        double loud = 0;
        for (const auto &c : parts)
            loud = qMax(loud, c.toDouble());
        const double left = parts.size() > 1 ? heard(parts[0].toDouble()) : 0, right = parts.size() > 1 ? heard(parts[1].toDouble()) : 0;
        const double most = qMax(left, right);
        QVariantMap n{{u"id"_s, id}, {u"volume"_s, parts.isEmpty() ? 1. : heard(loud)}, {u"muted"_s, now[u"mute"].toBool()},
                      {u"stereo"_s, parts.size() == 2}, {u"balance"_s, most > 0 ? (right - left) / most : 0.}, {u"parts"_s, int(parts.size())}};
        const QString node = props[u"node.name"].toString();
        if (media == u"Audio/Sink" || media == u"Audio/Source" || media == u"Audio/Source/Virtual" || media == u"Audio/Duplex") {
            const bool plays = media == u"Audio/Sink";
            n[u"node"_s] = node;
            n[u"name"_s] = props[u"node.description"].toString(props[u"node.nick"].toString(node));
            n[u"now"_s] = node == (plays ? sink : source);
            n[u"kind"_s] = node.contains(u"bluez") ? u"bluetooth"_s : node.contains(u"usb") ? u"usb"_s : node.contains(u"hdmi") ? u"desktop"_s : plays ? u"sound"_s : u"mic"_s;
            (plays ? out.outputs : out.inputs) << n;
        } else if (media == u"Stream/Output/Audio" || media == u"Stream/Input/Audio") {
            QString name = props[u"application.name"].toString(props[u"node.description"].toString(node));
            if (name == u"pw-play" || name == u"pw-record" || name == u"pw-cat")
                continue;
            n[u"name"_s] = name;
            n[u"app"_s] = props[u"application.process.binary"].toString().toLower();
            n[u"records"_s] = media.contains(u"Input");
            out.apps << n;
        }
    }
    return out;
}

void Mixer::refresh()
{
    if (m_busy)
        return;
    m_busy = true;
    Run::start(this, u"pw-dump"_s, {u"-N"_s}, [this](int code, const QString &text) {
        m_busy = false;
        if (code != 0)
            return;
        const Found f = read(text.toUtf8());
        if (f.outputs == m_outputs && f.inputs == m_inputs && f.apps == m_apps && f.cards == m_cards && f.rate == m_rate && f.buffer == m_buffer)
            return;
        m_outputs = f.outputs;
        m_inputs = f.inputs;
        m_apps = f.apps;
        m_cards = f.cards;
        m_rate = f.rate;
        m_buffer = f.buffer;
        Q_EMIT changed();
    }, {}, 5000);
}

void Mixer::use(int id) { Run::start(this, u"wpctl"_s, {u"set-default"_s, QString::number(id)}, [this](int, const QString &) { m_soon.start(); }); }

void Mixer::setVolume(int id, double v)
{
    Run::start(this, u"wpctl"_s, {u"set-volume"_s, QString::number(id), QString::number(qBound(0., v, 1.5), 'f', 2)}, [this](int, const QString &) { m_soon.start(); });
}

void Mixer::setMuted(int id, bool on)
{
    Run::start(this, u"wpctl"_s, {u"set-mute"_s, QString::number(id), on ? u"1"_s : u"0"_s}, [this](int, const QString &) { m_soon.start(); });
}

void Mixer::balance(int id, double b)
{
    for (const QVariant &v : m_outputs) {
        const QVariantMap o = v.toMap();
        if (o[u"id"_s] != id || !o[u"stereo"_s].toBool())
            continue;
        b = qBound(-1., b, 1.);
        const double top = o[u"volume"_s].toDouble();
        // Through the sound server's own tool, so that the choice is kept with the speakers.
        Run::start(this, u"pactl"_s, {u"set-sink-volume"_s, o[u"node"_s].toString(), QString::number(qRound(65536 * top * (b > 0 ? 1 - b : 1))), QString::number(qRound(65536 * top * (b < 0 ? 1 + b : 1)))},
                   [this](int, const QString &) { m_soon.start(); });
    }
}

void Mixer::setProfile(int card, int index)
{
    Run::start(this, u"wpctl"_s, {u"set-profile"_s, QString::number(card), QString::number(index)}, [this](int, const QString &) { m_soon.start(); });
}

void Mixer::setMono(bool on) { Run::start(this, u"wpctl"_s, {u"settings"_s, u"--save"_s, u"node.features.audio.mono"_s, on ? u"true"_s : u"false"_s}); }

void Mixer::setRate(int rate)
{
    if (rate == 0 || (rate >= 44100 && rate <= 192000))
        Run::start(this, u"pw-metadata"_s, {u"-n"_s, u"settings"_s, u"0"_s, u"clock.force-rate"_s, QString::number(rate)}, [this](int, const QString &) { m_soon.start(); });
}

void Mixer::setBuffer(int samples)
{
    if (samples == 0 || (samples >= 32 && samples <= 4096))
        Run::start(this, u"pw-metadata"_s, {u"-n"_s, u"settings"_s, u"0"_s, u"clock.force-quantum"_s, QString::number(samples)}, [this](int, const QString &) { m_soon.start(); });
}

void Mixer::testSound() { QProcess::startDetached(u"pw-play"_s, {qEnvironmentVariable("BMC_BRAND", u"/usr/share/bmcplus"_s) + u"/sounds/finished.flac"_s}); }

void Mixer::testMic(bool on)
{
    if (on == testing())
        return;
    if (on)
        m_mic.start(u"pw-record"_s, {u"--raw"_s, u"--rate"_s, u"16000"_s, u"--channels"_s, u"1"_s, u"--format"_s, u"s16"_s, u"-"_s});
    else
        m_mic.kill();
}

void Mixer::start(bool mono, int rate, int buffer)
{
    // The sound system may still be coming up.
    QTimer::singleShot(4000, this, [this, mono, rate, buffer] {
        if (mono)
            setMono(true);
        if (rate)
            setRate(rate);
        if (buffer)
            setBuffer(buffer);
    });
}
