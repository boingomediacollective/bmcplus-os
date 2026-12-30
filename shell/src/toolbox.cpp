#include "toolbox.h"
#include "installed.h"
#include "programs.h"
#include "readings.h"
#include <QCoreApplication>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStorageInfo>

using namespace Qt::StringLiterals;

namespace {
constexpr double kMb = 1024. * 1024;
const QString kUpdate = u"update"_s;
}

Toolbox::Toolbox(Programs *programs, QObject *parent) : QObject(parent), m_programs(programs)
{
    m_run.setProcessChannelMode(QProcess::SeparateChannels);
    m_run.setStandardErrorFile(QProcess::nullDevice());
    connect(&m_run, &QProcess::readyReadStandardOutput, this, [this] {
        while (m_run.canReadLine())
            heard(QJsonDocument::fromJson(m_run.readLine()).object().toVariantMap());
    });
    connect(&m_run, &QProcess::finished, this, [this] {
        if (!m_ended && m_stopping)
            put(m_now.id, {});
        finish(m_ended || m_stopping ? QString() : u"other"_s);
    });
    connect(&m_run, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finish(u"other"_s);
    });
    m_net.setRedirectPolicy(QNetworkRequest::SameOriginRedirectPolicy);
    m_net.setTransferTimeout(12000);
    m_soon.setSingleShot(true);
    m_soon.setInterval(350);
    connect(&m_soon, &QTimer::timeout, this, [this] {
        const QString base = qEnvironmentVariable("BMC_FLATHUB", u"https://flathub.org"_s);
        QNetworkRequest r(QUrl(base + u"/api/v2/search"_s));
        r.setHeader(QNetworkRequest::ContentTypeHeader, u"application/json"_s);
        r.setHeader(QNetworkRequest::UserAgentHeader, u"bmcOS"_s);
        m_reply = m_net.post(r, QJsonDocument(QJsonObject{{u"query"_s, m_search}, {u"filters"_s, QJsonArray()}}).toJson(QJsonDocument::Compact));
        connect(m_reply, &QNetworkReply::finished, this, [this, reply = m_reply] {
            reply->deleteLater();
            if (reply != m_reply)
                return;
            m_searching = false;
            m_offline = reply->error() != QNetworkReply::NoError;
            m_found = m_offline ? QVariantList() : readFound(reply->readAll());
            Q_EMIT foundChanged();
        });
    });
}

Toolbox::~Toolbox()
{
    m_run.disconnect(this);
    if (m_run.state() != QProcess::NotRunning) {
        m_run.terminate();
        if (!m_run.waitForFinished(2000))
            m_run.kill();
    }
}

QString Toolbox::program() { return qEnvironmentVariable("BMC_APPS", u"/usr/lib/bmcplus/bmc-apps"_s); }

bool Toolbox::ready() const { return QFile::exists(program()); }

double Toolbox::safeRoom(double space, double memory, bool inMemory)
{
    // Flatpak itself stops when less than 500 MB is left, so a bit more than that always stays free.
    const double room = space - 600 * kMb;
    // On the USB, 700 MB of memory stays for the desktop and the app that is about to run.
    return qMax(0., inMemory ? qMin(room, memory - 700 * kMb) : room);
}

QString Toolbox::place() const
{
    QFile f(u"/run/bmcplus/space"_s);
    const QString said = f.open(QIODevice::ReadOnly) ? QString::fromLatin1(f.readAll()).trimmed() : QString();
    if (said == "stick"_L1 || said == "memory"_L1 || said == "disk"_L1 || said == "kept"_L1)
        return said;
    return QFile::exists(u"/run/bmcplus/live"_s) ? u"memory"_s : u"disk"_s;
}

double Toolbox::room() const
{
    // The folder itself only appears with the first app.
    QString dir = Installed::flatpakFolder();
    while (!QFile::exists(dir) && dir.size() > 1)
        dir = QFileInfo(dir).path();
    Readings r;
    return safeRoom(double(QStorageInfo(dir).bytesAvailable()), (r.memoryTotalGb() - r.memoryUsedGb()) * 1024 * kMb, place() == "memory"_L1);
}

void Toolbox::check(const QString &id) { queue(u"check"_s, id); }
void Toolbox::install(const QString &id) { queue(u"install"_s, id); }
void Toolbox::remove(const QString &id)
{
    // An app that is still open would go on running without its files.
    if (m_programs)
        for (const QVariant &v : m_programs->installed())
            if (const QVariantMap a = v.toMap(); a.value(u"flatpak"_s) == id)
                m_programs->closeAll(a.value(u"id"_s).toString());
    queue(u"remove"_s, id);
}
void Toolbox::update() { queue(kUpdate, kUpdate); }

void Toolbox::refresh()
{
    Q_EMIT roomChanged();
    if (const Work w{u"list"_s, {}}; !m_queue.contains(w) && !(m_now == w))
        m_queue << w;
    next();
}

void Toolbox::queue(const QString &verb, const QString &id)
{
    const QString state = m_jobs.value(id).toMap().value(u"state"_s).toString();
    if (!state.isEmpty() && state != "failed"_L1)
        return;
    m_queue << Work{verb, id};
    put(id, {{u"state"_s, verb == "check"_L1 ? u"checking"_s : verb == "remove"_L1 ? u"removing"_s : u"waiting"_s}});
    next();
}

void Toolbox::put(const QString &id, const QVariantMap &job)
{
    if (id.isEmpty())
        return;
    if (job.isEmpty())
        m_jobs.remove(id);
    else
        m_jobs[id] = job;
    Q_EMIT jobsChanged();
}

void Toolbox::next()
{
    if (!m_now.verb.isEmpty() || m_queue.isEmpty())
        return;
    m_now = m_queue.takeFirst();
    m_ended = m_changed = m_stopping = false;
    m_need = 0;
    m_newSizes.clear();
    QStringList words{m_now.verb == "check"_L1 ? u"size"_s : m_now.verb};
    if (!m_now.id.isEmpty() && m_now.id != kUpdate)
        words << m_now.id;
    if (m_now.verb == "install"_L1 || m_now.verb == kUpdate) {
        words << QString::number(room(), 'f', 0);
        put(m_now.id, {{u"state"_s, u"working"_s}, {u"part"_s, 0.}});
    }
    m_run.start(program(), words);
}

void Toolbox::heard(const QVariantMap &line)
{
    const QString what = line.value(u"event"_s).toString();
    if (what == "app"_L1) {
        m_newSizes[line.value(u"id"_s).toString()] = line.value(u"size"_s);
    } else if (what == "sizes"_L1) {
        m_need = line.value(u"need"_s).toDouble();
        if (m_now.verb == "check"_L1) {
            m_ended = true;
            const double space = room();
            put(m_now.id, m_need <= space ? QVariantMap() : QVariantMap{{u"state"_s, u"failed"_s}, {u"why"_s, u"room"_s}, {u"need"_s, m_need}});
            Q_EMIT checked(m_now.id, line.value(u"download"_s).toDouble(), m_need, m_need <= space);
        }
    } else if (what == "progress"_L1) {
        put(m_now.id, {{u"state"_s, u"working"_s}, {u"part"_s, line.value(u"part"_s)}});
    } else if (what == "done"_L1) {
        m_ended = true;
        m_changed = line.value(u"changed"_s).toBool();
    } else if (what == "failed"_L1 && !m_ended) {
        m_ended = true;
        const QString why = line.value(u"why"_s).toString();
        if (why == "stopped"_L1)
            put(m_now.id, {});
        else
            finish(why);
    }
}

void Toolbox::finish(const QString &why)
{
    if (m_now.verb.isEmpty())
        return;
    const Work w = m_now;
    if (!why.isEmpty()) {
        // The program may still be on its way out; `finished` calls this again for the next job.
        m_ended = true;
        if (!w.id.isEmpty()) {
            put(w.id, {{u"state"_s, u"failed"_s}, {u"why"_s, why}, {u"need"_s, m_need}});
            Q_EMIT failed(w.id, why, m_need);
        }
        if (m_run.state() != QProcess::NotRunning)
            return;
    }
    m_now = {};
    const bool alreadyFailed = m_jobs.value(w.id).toMap().value(u"state"_s) == "failed"_L1;
    if (w.verb == "list"_L1) {
        m_sizes = m_newSizes;
        Q_EMIT sizesChanged();
    } else if (w.verb != "check"_L1 && !alreadyFailed) {
        const bool stopped = !m_jobs.contains(w.id);
        put(w.id, {});
        if (m_programs)   // also after a stop, which can come too late
            m_programs->rescan();
        if (!stopped && w.verb == "install"_L1)
            Q_EMIT installed(w.id);
        else if (!stopped && w.verb == "remove"_L1)
            Q_EMIT removed(w.id);
        else if (!stopped)
            Q_EMIT updated(m_changed);
        refresh();
    } else if (!alreadyFailed) {
        put(w.id, {});
    }
    next();
}

void Toolbox::stop(const QString &id)
{
    if (m_now.id == id && m_run.state() != QProcess::NotRunning && m_jobs.value(id).toMap().value(u"state"_s) != "failed"_L1) {
        if (m_now.verb == "remove"_L1)
            return;
        m_stopping = true;
        m_run.terminate();
        return;
    }
    m_queue.removeIf([&](const Work &w) { return w.id == id; });
    put(id, {});
}

void Toolbox::setSearch(const QString &text)
{
    const QString q = text.simplified().left(80);
    if (q == m_search)
        return;
    m_search = q;
    m_offline = false;
    if (m_reply) {
        QNetworkReply *old = m_reply;
        m_reply = nullptr;
        old->abort();
    }
    // One letter matches everything.
    m_searching = q.size() > 1;
    if (!m_searching)
        m_found.clear();
    m_searching ? m_soon.start() : m_soon.stop();
    Q_EMIT foundChanged();
}

QVariantList Toolbox::readFound(const QByteArray &answer)
{
    static const QRegularExpression name(u"^[A-Za-z_][A-Za-z0-9_-]*(\\.[A-Za-z0-9_-]+){2,}\\z"_s);
    QVariantList out;
    const QJsonArray hits = QJsonDocument::fromJson(answer).object().value("hits"_L1).toArray();
    for (const QJsonValue &v : hits) {
        const QJsonObject h = v.toObject();
        const QString id = h.value("app_id"_L1).toString(), type = h.value("type"_L1).toString(u"desktop"_s), icon = h.value("icon"_L1).toString();
        const QString title = h.value("name"_L1).toString().simplified().left(80);
        const QJsonArray arches = h.value("arches"_L1).toArray();
        if (!name.match(id).hasMatch() || title.isEmpty() || !type.startsWith("desktop"_L1) || (!arches.isEmpty() && !arches.contains(u"x86_64"_s)))
            continue;
        out << QVariantMap{{u"id"_s, id}, {u"name"_s, title}, {u"about"_s, h.value("summary"_L1).toString().simplified().left(160)},
                           {u"icon"_s, icon.startsWith("https://dl.flathub.org/"_L1) ? icon : QString()},
                           {u"official"_s, h.value("verification_verified"_L1).toBool()}};
        if (out.size() == 24)
            break;
    }
    return out;
}
