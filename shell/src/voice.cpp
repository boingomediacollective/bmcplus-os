#include "voice.h"
#include "run.h"
#include <QAudioDevice>
#include <QDateTime>
#include <QDir>
#include <QMediaDevices>
#include <QStandardPaths>
#include <QtEndian>
#include <cmath>

using namespace Qt::StringLiterals;

namespace {
constexpr int kHead = 44;
constexpr qint64 kMost = 4000000000LL - kHead;   // a WAV file can't say it is bigger than this
}

Voice::Voice(QObject *parent, const QString &folder)
    : QObject(parent), m_folder(folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + u"/Voice recordings"_s : folder)
{
    QDir().mkpath(m_folder);
    rescue(m_folder);
    auto *all = new QMediaDevices(this);
    connect(all, &QMediaDevices::audioInputsChanged, this, &Voice::micsChanged);
}

Voice::~Voice()
{
    if (m_state == u"on" || m_state == u"held")
        close();    // the next start turns it into a finished recording
}

QByteArray Voice::head(qint64 bytes, int rate, int channels)
{
    QByteArray h(kHead, 0);
    const auto put32 = [&](int at, quint32 v) { qToLittleEndian(v, h.data() + at); };
    const auto put16 = [&](int at, quint16 v) { qToLittleEndian(v, h.data() + at); };
    memcpy(h.data(), "RIFF", 4); put32(4, quint32(bytes + kHead - 8)); memcpy(h.data() + 8, "WAVEfmt ", 8);
    put32(16, 16); put16(20, 1); put16(22, quint16(channels)); put32(24, quint32(rate)); put32(28, quint32(rate * channels * 2)); put16(32, quint16(channels * 2)); put16(34, 16);
    memcpy(h.data() + 36, "data", 4); put32(40, quint32(bytes));
    return h;
}

double Voice::loudness(const char *data, qint64 size)
{
    const qint64 n = size / 2;
    if (!n)
        return 0;
    double sum = 0;
    for (qint64 i = 0; i < n; ++i) {
        const double v = qFromLittleEndian<qint16>(data + i * 2) / 32768.;
        sum += v * v;
    }
    const double db = 20 * std::log10(std::sqrt(sum / double(n)) + 1e-9);
    return qBound(0., (db + 55) / 50, 1.);       // from a quiet room to close talking
}

int Voice::rescue(const QString &folder)
{
    int n = 0;
    QDir d(folder);
    for (const QFileInfo &f : d.entryInfoList({u"*.wav.part"_s}, QDir::Files)) {
        QFile w(f.filePath());
        if (f.size() <= kHead || !w.open(QIODevice::ReadWrite)) {
            QFile::remove(f.filePath());
            continue;
        }
        const QByteArray was = w.read(kHead);
        const int channels = qBound(1, int(qFromLittleEndian<quint16>(was.constData() + 22)), 8), rate = qBound(8000, int(qFromLittleEndian<quint32>(was.constData() + 24)), 192000);
        w.seek(0);
        w.write(head(f.size() - kHead, rate, channels));
        w.close();
        const QString to = f.filePath().chopped(5);
        n += !QFile::exists(to) && QFile::rename(f.filePath(), to);
    }
    return n;
}

double Voice::seconds() const { return m_format.isValid() ? double(m_format.durationForBytes(qint32(qMin(m_bytes, qint64(INT_MAX))))) / 1e6 + (m_bytes > INT_MAX ? double(m_bytes - INT_MAX) / m_format.bytesPerFrame() / m_format.sampleRate() : 0) : 0; }

QVariantList Voice::mics() const
{
    QVariantList out;
    for (const QAudioDevice &d : QMediaDevices::audioInputs())
        if (!d.description().startsWith(u"Monitor of"))
            out << QVariantMap{{u"id"_s, QString::fromUtf8(d.id())}, {u"name"_s, d.description()}};
    return out;
}

void Voice::to(const QString &state)
{
    m_state = state;
    Q_EMIT stateChanged();
}

void Voice::start(const QString &mic)
{
    if (m_state != u"idle")
        return;
    QAudioDevice from = QMediaDevices::defaultAudioInput();
    for (const QAudioDevice &d : QMediaDevices::audioInputs())
        if (QString::fromUtf8(d.id()) == mic)
            from = d;
    if (from.isNull()) {
        Q_EMIT failed(tr("No microphone was found."));
        return;
    }
    m_format = {};
    m_format.setSampleRate(48000);
    m_format.setChannelCount(1);
    m_format.setSampleFormat(QAudioFormat::Int16);
    if (!from.isFormatSupported(m_format))
        m_format.setChannelCount(2);
    QDir().mkpath(m_folder);
    const QString stem = tr("Recording %1").arg(QDateTime::currentDateTime().toString(u"yyyy-MM-dd HH.mm.ss"_s));
    m_file.setFileName(m_folder + u'/' + stem + u".wav.part"_s);
    if (!m_file.open(QIODevice::WriteOnly) || m_file.write(head(0, m_format.sampleRate(), m_format.channelCount())) != kHead) {
        m_file.close();
        Q_EMIT failed(tr("There is no room to record, or the folder can’t be written to."));
        return;
    }
    m_bytes = 0;
    m_level = 0;
    m_trail.clear();
    m_source = std::make_unique<QAudioSource>(from, m_format);
    m_source->setBufferSize(m_format.bytesForDuration(200000));
    m_in = m_source->start();
    if (!m_in || m_source->error() != QtAudio::NoError) {
        m_in = nullptr;
        m_source.reset();
        m_file.close();
        m_file.remove();
        Q_EMIT failed(tr("The microphone couldn’t be used. Another app may have it."));
        return;
    }
    connect(m_in, &QIODevice::readyRead, this, &Voice::take);
    to(u"on"_s);
}

void Voice::take()
{
    if (!m_in)
        return;
    const QByteArray b = m_in->readAll();
    if (b.isEmpty() || m_state != u"on")
        return;
    if (m_file.write(b) != b.size() || m_bytes + b.size() > kMost) {
        Q_EMIT failed(tr("The laptop is full, so the recording stopped. What was recorded is kept."));
        stop();
        return;
    }
    m_bytes += b.size();
    m_level = loudness(b.constData(), b.size());
    m_trail << m_level;
    while (m_trail.size() > 160)
        m_trail.removeFirst();
    Q_EMIT moved();
}

void Voice::hold()
{
    if (m_state == u"on") {
        m_source->suspend();
        to(u"held"_s);
    } else if (m_state == u"held") {
        m_in->readAll();
        m_source->resume();
        to(u"on"_s);
    }
}

void Voice::close()
{
    if (m_source)
        m_source->stop();
    m_in = nullptr;
    m_source.reset();
    if (m_file.isOpen()) {
        m_file.seek(0);
        m_file.write(head(m_bytes, m_format.sampleRate(), m_format.channelCount()));
        m_file.close();
    }
}

void Voice::drop()
{
    if (m_state != u"on" && m_state != u"held")
        return;
    close();
    m_file.remove();
    m_bytes = 0;
    to(u"idle"_s);
    Q_EMIT moved();
}

void Voice::stop()
{
    if (m_state != u"on" && m_state != u"held")
        return;
    if (m_state == u"on")
        take();
    if (m_state != u"on" && m_state != u"held")
        return;
    close();
    if (!m_bytes) {
        m_file.remove();
        to(u"idle"_s);
        Q_EMIT failed(tr("Nothing was heard. Check that the microphone is on."));
        return;
    }
    to(u"finishing"_s);
    const QString part = m_file.fileName(), wav = part.chopped(5), small = wav.chopped(4) + u".m4a"_s;
    QFile::rename(part, wav);
    Run::start(this, u"ffmpeg"_s, {u"-v"_s, u"error"_s, u"-nostdin"_s, u"-y"_s, u"-i"_s, u"file:"_s + wav, u"-c:a"_s, u"aac"_s, u"-b:a"_s, u"128k"_s, u"-movflags"_s, u"+faststart"_s, u"file:"_s + small},
        [this, wav, small](int code, const QString &) {
            // When it can't be made smaller, the big file is still a good recording.
            const bool fine = code == 0 && QFileInfo(small).size() > 0;
            QFile::remove(fine ? wav : small);
            m_bytes = 0;
            to(u"idle"_s);
            Q_EMIT moved();
            Q_EMIT saved(fine ? small : wav);
        }, {}, 600000);
}
