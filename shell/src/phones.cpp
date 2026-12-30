#include "phones.h"
#include "run.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QUuid>

using namespace Qt::StringLiterals;

namespace {
bool over(const QVariantMap &m) { return !QStringList{u"asking"_s, u"going"_s}.contains(m[u"state"_s].toString()); }
}

Phones::Phones(QObject *parent) : QObject(parent)
{
    m_rest.setSingleShot(true);
    m_rest.setInterval(4000);
    connect(&m_rest, &QTimer::timeout, this, [this] { m_work.closeWriteChannel(); });
    m_again.setSingleShot(true);
    connect(&m_again, &QTimer::timeout, this, &Phones::settle);
    m_work.setProcessChannelMode(QProcess::ForwardedErrorChannel);
    connect(&m_work, &QProcess::readyReadStandardOutput, this, [this] {
        while (m_work.canReadLine())
            hear(QJsonDocument::fromJson(m_work.readLine()).object().toVariantMap());
    });
    connect(&m_work, &QProcess::started, this, [this] {
        if (!m_me.isEmpty())
            tell(m_me);
        if (m_looking)
            tell({{u"do"_s, u"look"_s}, {u"on"_s, true}});
        if (m_wantCamera)
            tell({{u"do"_s, u"camera"_s}, {u"on"_s, true}});
    });
    connect(&m_work, &QProcess::finished, this, &Phones::ended);
    connect(&m_work, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) ended(); });
}

Phones::~Phones()
{
    m_leaving = true;
    m_work.disconnect(this);
    m_work.closeWriteChannel();      // it puts the camera away and ends
    if (m_work.state() != QProcess::NotRunning && !m_work.waitForFinished(1500))
        m_work.kill();
}

bool Phones::moving() const
{
    return std::any_of(m_moves.begin(), m_moves.end(), [](const QVariant &m) { return !over(m.toMap()); });
}

// Runs the program when something needs it, and lets it go a moment after nothing does.
void Phones::settle()
{
    if (m_leaving)
        return;
    const bool need = m_me[u"on"_s].toBool() || m_looking || m_wantCamera || moving();
    if (!need) {
        if (m_work.state() == QProcess::Running && !m_rest.isActive())
            m_rest.start();
        return;
    }
    m_rest.stop();
    if (m_work.state() == QProcess::NotRunning && !m_again.isActive())
        m_work.start(qEnvironmentVariable("BMC_PHONE", u"/usr/bin/bmc-phone"_s), {QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmc/phone"_s});
}

void Phones::ended()
{
    // Nothing it was busy with goes on without it.
    for (QVariant &v : m_moves) {
        QVariantMap m = v.toMap();
        if (!over(m)) {
            m[u"state"_s] = u"failed"_s;
            m[u"why"_s] = u"lost"_s;
            v = m;
        }
    }
    m_near.clear();
    m_question.clear();
    m_knocking = false;
    if (m_wantCamera && ++m_falls > 3)
        m_wantCamera = false;
    m_camera = m_falls > 3 ? QVariantMap{{u"on"_s, false}, {u"problem"_s, u"broken"_s}} : QVariantMap();
    Q_EMIT nearChanged();
    Q_EMIT questionChanged();
    Q_EMIT movesChanged();
    Q_EMIT cameraChanged();
    m_again.start(qMin(60000, 1000 << qMin(m_falls, 6)));
}

void Phones::tell(const QVariantMap &what)
{
    if (m_work.state() == QProcess::Running)
        m_work.write(QJsonDocument(QJsonObject::fromVariantMap(what)).toJson(QJsonDocument::Compact) + '\n');
}

void Phones::set(const QString &name, const QString &folder, bool receive, bool locked)
{
    const QVariantMap me{{u"do"_s, u"me"_s}, {u"name"_s, name}, {u"folder"_s, folder}, {u"on"_s, receive}, {u"locked"_s, locked}};
    if (me == m_me)
        return;
    m_me = me;
    tell(me);
    settle();
}

void Phones::look(bool on)
{
    if (on == m_looking)
        return;
    m_looking = on;
    m_falls = 0;
    tell({{u"do"_s, u"look"_s}, {u"on"_s, on}});
    settle();
}

void Phones::knock()
{
    if (m_knocking || m_work.state() != QProcess::Running)
        return;
    m_knocking = true;
    tell({{u"do"_s, u"knock"_s}});
    Q_EMIT nearChanged();
}

void Phones::answer(const QString &id, bool yes)
{
    tell({{u"do"_s, u"answer"_s}, {u"id"_s, id}, {u"yes"_s, yes}});
    if (m_question[u"id"_s].toString() == id) {
        m_question.clear();
        Q_EMIT questionChanged();
    }
}

void Phones::send(const QString &to, const QStringList &paths, const QString &text)
{
    if (paths.isEmpty() && text.trimmed().isEmpty())
        return;
    tell({{u"do"_s, u"send"_s}, {u"id"_s, QUuid::createUuid().toString(QUuid::Id128)}, {u"to"_s, to}, {u"paths"_s, paths}, {u"text"_s, paths.isEmpty() ? text.trimmed() : QString()}});
}

void Phones::stop(const QString &id) { tell({{u"do"_s, u"stop"_s}, {u"id"_s, id}}); }

void Phones::forget(const QString &id)
{
    if (m_moves.removeIf([&](const QVariant &m) { return m.toMap()[u"id"_s] == id && over(m.toMap()); }))
        Q_EMIT movesChanged();
}

void Phones::useCamera(bool on)
{
    m_wantCamera = on;
    m_falls = 0;
    m_again.stop();
    tell({{u"do"_s, u"camera"_s}, {u"on"_s, on}});
    settle();
}

void Phones::copy(const QString &text) { Run::start(this, u"wl-copy"_s, {u"--type"_s, u"text/plain;charset=utf-8"_s}, {}, text.toUtf8()); }

void Phones::hear(const QVariantMap &news)
{
    if (news.contains(u"near"_s)) {
        m_near = news[u"near"_s].toList();
        Q_EMIT nearChanged();
    } else if (news.contains(u"knocked"_s)) {
        m_knocking = false;
        Q_EMIT nearChanged();
    } else if (news.contains(u"ask"_s)) {
        m_question = news[u"ask"_s].toMap();
        Q_EMIT questionChanged();
    } else if (news.contains(u"gone"_s)) {
        if (m_question[u"id"_s] == news[u"gone"_s]) {
            m_question.clear();
            Q_EMIT questionChanged();
        }
    } else if (news.contains(u"text"_s)) {
        const QVariantMap t = news[u"text"_s].toMap();
        Q_EMIT message(t[u"who"_s].toString(), t[u"text"_s].toString());
    } else if (news.contains(u"full"_s)) {
        const QVariantMap t = news[u"full"_s].toMap();
        Q_EMIT full(t[u"who"_s].toString(), t[u"size"_s].toDouble());
    } else if (news.contains(u"share"_s)) {
        m_problem = news[u"share"_s].toMap()[u"problem"_s].toString();
        Q_EMIT problemChanged();
    } else if (news.contains(u"camera"_s)) {
        m_camera = news[u"camera"_s].toMap();
        m_wantCamera = m_camera[u"on"_s].toBool();
        if (m_wantCamera)
            m_falls = 0;
        Q_EMIT cameraChanged();
        settle();
    } else if (news.contains(u"moving"_s)) {
        const QVariantMap m = news[u"moving"_s].toMap();
        const auto at = std::find_if(m_moves.begin(), m_moves.end(), [&](const QVariant &o) { return o.toMap()[u"id"_s] == m[u"id"_s]; });
        if (at != m_moves.end())
            *at = m;
        else
            m_moves.prepend(m);
        while (m_moves.size() > 30)
            m_moves.removeLast();
        Q_EMIT movesChanged();
        if (!over(m))
            return;
        if (m[u"out"_s].toBool())
            Q_EMIT sent(m);
        else
            Q_EMIT arrived(m);
        settle();
    }
}
