#include "clips.h"
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/fakeinput.h>
#include <KWayland/Client/registry.h>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

using namespace Qt::StringLiterals;
using namespace KWayland::Client;

namespace {
void privately(const QString &dir)
{
    QDir().mkpath(dir);
    QFile::setPermissions(dir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
}
}

Clips::Clips(QObject *parent, const QString &keep, const QString &temp)
    : QObject(parent),
      m_keep(keep.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/bmcplus/clips"_s : keep),
      m_temp(temp.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + u"/bmc-clips"_s : temp)
{
    load();
    m_soon.setSingleShot(true);
    m_soon.setInterval(80);
    connect(&m_soon, &QTimer::timeout, this, &Clips::take);
    connect(&m_watch, &QProcess::readyReadStandardOutput, this, [this] {
        const QByteArray last = m_watch.readAllStandardOutput().trimmed().split('\n').last();
        if (last == "sensitive" || last == "nil" || last == "clear")
            m_soon.stop();
        else
            m_soon.start();
    });
    connect(&m_watch, &QProcess::finished, this, [this] { if (m_on) QTimer::singleShot(5000, this, [this] { if (m_on) setOn(true); }); });
}

Clips::~Clips()
{
    m_on = false;
    m_watch.disconnect(this);
    if (m_watch.state() != QProcess::NotRunning) {
        m_watch.terminate();
        if (!m_watch.waitForFinished(500))
            m_watch.kill();
        m_watch.waitForFinished(200);
    }
    QDir(m_temp).removeRecursively();
}

void Clips::setOn(bool on)
{
    m_on = on;
    if (on && m_watch.state() == QProcess::NotRunning)
        m_watch.start(u"wl-paste"_s, {u"--watch"_s, u"sh"_s, u"-c"_s, u"echo \"${CLIPBOARD_STATE:-data}\""_s});
    else if (!on && m_watch.state() != QProcess::NotRunning)
        m_watch.terminate();
    if (!on)
        clear();
    Q_EMIT changed();
}

void Clips::read(const QStringList &args, qsizetype most, std::function<void(const QByteArray &)> then)
{
    auto *p = new QProcess(this);
    auto *all = new QByteArray;
    connect(p, &QProcess::readyReadStandardOutput, this, [p, all, most] {
        *all += p->readAllStandardOutput();
        if (all->size() > most)
            p->kill();
    });
    connect(p, &QProcess::finished, this, [p, all, most, then](int code, QProcess::ExitStatus how) {
        *all += p->readAllStandardOutput();
        if (code == 0 && how == QProcess::NormalExit && all->size() <= most)
            then(*all);
        delete all;
        p->deleteLater();
    });
    QTimer::singleShot(8000, p, &QProcess::kill);
    p->start(u"wl-paste"_s, args);
}

void Clips::take()
{
    read({u"--list-types"_s}, 100'000, [this](const QByteArray &out) {
        const QList<QByteArray> types = out.split('\n');
        if (out.contains("x-kde-passwordManagerHint"))
            return;
        const auto get = [this](const QString &kind, const QString &type, qsizetype most) {
            read({u"--no-newline"_s, u"--type"_s, type}, most, [this, kind](const QByteArray &d) { add(kind, d); });
        };
        if (types.contains("text/uri-list"))
            get(u"files"_s, u"text/uri-list"_s, kText);
        else if (types.contains("image/png") && !types.contains("text/plain"))
            get(u"picture"_s, u"image/png"_s, kPicture);
        else if (types.contains("text/plain;charset=utf-8"))
            get(u"text"_s, u"text/plain;charset=utf-8"_s, kText);
        else if (types.contains("UTF8_STRING"))
            get(u"text"_s, u"UTF8_STRING"_s, kText);
        else if (types.contains("text/plain"))
            get(u"text"_s, u"text/plain"_s, kText);
    });
}

void Clips::add(const QString &kind, const QByteArray &data)
{
    if (!m_on || data.isEmpty() || (kind == "text"_L1 && data.trimmed().isEmpty()))
        return;
    const QByteArray mark = kind.toLatin1() + QCryptographicHash::hash(data, QCryptographicHash::Sha256);
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    for (int i = 0; i < m_all.size(); ++i)
        if (m_all[i].mark == mark) {
            m_all[i].when = now;
            m_all.move(i, 0);
            Q_EMIT changed();
            return;
        }
    Clip c{m_next++, kind, data, mark, false, now};
    if (kind == "picture"_L1) {
        c.data = QByteArray::number(now) + '-' + QByteArray::number(c.id) + ".png";
        privately(m_temp);
        QFile f(file(c));
        if (!f.open(QIODevice::WriteOnly) || f.write(data) != data.size())
            return;
    }
    m_all.prepend(c);
    int pictures = 0, plain = 0;
    for (int i = 0; i < m_all.size(); ++i) {
        if (m_all[i].pinned)
            continue;
        const bool over = ++plain > kMost || (m_all[i].kind == "picture"_L1 && ++pictures > kPictures);
        if (over)
            drop(i--);
    }
    Q_EMIT changed();
}

void Clips::drop(int at)
{
    const Clip c = m_all.takeAt(at);
    if (c.kind == "picture"_L1)
        QFile::remove(file(c));
}

QVariantList Clips::list() const
{
    QVariantList out;
    for (const bool pinned : {true, false})
        for (const Clip &c : m_all) {
            if (c.pinned != pinned)
                continue;
            QString text;
            int count = 0;
            if (c.kind == "files"_L1) {
                QStringList names;
                for (const QByteArray &l : c.data.split('\n'))
                    if (const QByteArray t = l.trimmed(); !t.isEmpty() && !t.startsWith('#'))
                        names << QUrl::fromEncoded(t).fileName();
                count = names.size();
                text = names.mid(0, 4).join(u", "_s);
            } else if (c.kind == "text"_L1)
                text = QString::fromUtf8(c.data.left(1200)).simplified().left(300);
            out << QVariantMap{{u"id"_s, c.id}, {u"kind"_s, c.kind}, {u"text"_s, text}, {u"count"_s, count}, {u"path"_s, c.kind == "picture"_L1 ? file(c) : QString()}, {u"pinned"_s, c.pinned}, {u"when"_s, c.when}};
        }
    return out;
}

void Clips::use(int id, bool paste)
{
    for (const Clip &c : std::as_const(m_all)) {
        if (c.id != id)
            continue;
        QByteArray data = c.data;
        if (c.kind == "picture"_L1) {
            QFile f(file(c));
            if (!f.open(QIODevice::ReadOnly))
                return;
            data = f.readAll();
        }
        auto *p = new QProcess(this);
        connect(p, &QProcess::finished, this, [this, p, paste] {
            p->deleteLater();
            if (paste)
                QTimer::singleShot(180, this, &Clips::pasteKeys);      // once the panel is gone and the app has the keyboard again
        });
        p->setStandardOutputFile(QProcess::nullDevice());
        p->setStandardErrorFile(QProcess::nullDevice());
        p->start(u"wl-copy"_s, {u"--type"_s, c.kind == "picture"_L1 ? u"image/png"_s : c.kind == "files"_L1 ? u"text/uri-list"_s : u"text/plain;charset=utf-8"_s});
        p->write(data);
        p->closeWriteChannel();
        return;
    }
}

// Presses Shift and Insert, which pastes in apps and in the terminal.
void Clips::pasteKeys()
{
    if (!m_hand) {
        auto *link = ConnectionThread::fromApplication(this);
        if (!link)
            return;
        auto *names = new Registry(this);
        names->create(link);
        connect(names, &Registry::fakeInputAnnounced, this, [this, names](quint32 name, quint32 version) {
            m_hand = names->createFakeInput(name, qMin(version, 4u), this);
            m_hand->authenticate(u"bmcOS"_s, tr("Paste from the clipboard history"));
            pasteKeys();
        });
        names->setup();
        return;
    }
    constexpr quint32 shift = 42, insert = 110;
    m_hand->requestKeyboardKeyPress(shift);
    m_hand->requestKeyboardKeyPress(insert);
    m_hand->requestKeyboardKeyRelease(insert);
    m_hand->requestKeyboardKeyRelease(shift);
}

void Clips::pin(int id, bool on)
{
    for (Clip &c : m_all)
        if (c.id == id && c.pinned != on) {
            const QString from = file(c);
            c.pinned = on;
            if (c.kind == "picture"_L1) {
                privately(on ? m_keep : m_temp);
                if (!QFile::copy(from, file(c))) {
                    c.pinned = !on;
                    return;
                }
                QFile::remove(from);
            }
            store();
            Q_EMIT changed();
            return;
        }
}

void Clips::forget(int id)
{
    for (int i = 0; i < m_all.size(); ++i)
        if (m_all[i].id == id) {
            const bool pinned = m_all[i].pinned;
            drop(i);
            if (pinned)
                store();
            Q_EMIT changed();
            return;
        }
}

void Clips::clear()
{
    for (int i = m_all.size() - 1; i >= 0; --i)
        if (!m_all[i].pinned)
            drop(i);
    Q_EMIT changed();
}

void Clips::store() const
{
    QJsonArray l;
    for (const Clip &c : m_all)
        if (c.pinned)
            l << QJsonObject{{u"kind"_s, c.kind}, {u"data"_s, QString::fromLatin1(c.data.toBase64())}, {u"mark"_s, QString::fromLatin1(c.mark.toBase64())}, {u"when"_s, c.when}};
    privately(m_keep);
    QSaveFile f(m_keep + u"/pinned.json"_s);
    if (f.open(QIODevice::WriteOnly)) {
        f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
        f.write(QJsonDocument(l).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

void Clips::load()
{
    QFile f(m_keep + u"/pinned.json"_s);
    if (!f.open(QIODevice::ReadOnly))
        return;
    for (const QJsonValue &v : QJsonDocument::fromJson(f.readAll()).array()) {
        const QJsonObject o = v.toObject();
        Clip c{m_next++, o[u"kind"].toString(), QByteArray::fromBase64(o[u"data"].toString().toLatin1()), QByteArray::fromBase64(o[u"mark"].toString().toLatin1()), true, o[u"when"].toInteger()};
        if (c.kind == "picture"_L1 && (c.data.contains('/') || !QFile::exists(file(c))))
            continue;
        m_all << c;
    }
}
