#include "programs.h"
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/plasmawindowmanagement.h>
#include <KWayland/Client/registry.h>
#include <QHash>
#include <QProcess>
#include <QStandardPaths>

using namespace Qt::StringLiterals;
using namespace KWayland::Client;

namespace {
struct Program {
    QString file;
    QStringList words;
};
const QHash<QString, Program> &known()
{
    static const QHash<QString, Program> k{
        {u"brave"_s, {u"brave-browser"_s, {u"--ozone-platform=wayland"_s, u"--password-store=basic"_s, u"--no-first-run"_s, u"--no-default-browser-check"_s}}},
        {u"terminal"_s, {u"foot"_s, {}}},
    };
    return k;
}
bool ownWindow(const PlasmaWindow *w)
{
    return w->appId() == "tv.bmcplus.shell"_L1 || w->skipTaskbar();
}
}

Programs::Programs(QObject *parent) : QObject(parent) {}

void Programs::connectWindows()
{
    auto *link = ConnectionThread::fromApplication(this);
    if (!link)
        return;
    auto *names = new Registry(this);
    names->create(link);
    connect(names, &Registry::plasmaWindowManagementAnnounced, this, [this, names](quint32 name, quint32 version) {
        m_all = names->createPlasmaWindowManagement(name, qMin(version, 16u), this);
        connect(m_all, &PlasmaWindowManagement::windowCreated, this, &Programs::watch);
        connect(m_all, &PlasmaWindowManagement::activeWindowChanged, this, &Programs::changed);
    });
    names->setup();
}

void Programs::watch(PlasmaWindow *w)
{
    for (auto s : {&PlasmaWindow::unmapped, &PlasmaWindow::appIdChanged, &PlasmaWindow::maximizedChanged, &PlasmaWindow::fullscreenChanged,
                   &PlasmaWindow::minimizedChanged, &PlasmaWindow::titleChanged})
        connect(w, s, this, &Programs::changed, Qt::QueuedConnection);
    connect(w, &QObject::destroyed, this, &Programs::changed, Qt::QueuedConnection);
    Q_EMIT changed();
}

QString Programs::idOf(const QString &appId)
{
    const QString a = appId.toLower();
    if (a.startsWith(u"brave"))
        return u"brave"_s;
    if (a == u"foot")
        return u"terminal"_s;
    return a;
}

QVariantMap Programs::open() const
{
    QVariantMap out;
    if (m_all)
        for (const PlasmaWindow *w : m_all->windows())
            if (!ownWindow(w))
                out[idOf(w->appId())] = out.value(idOf(w->appId())).toInt() + 1;
    return out;
}

QString Programs::front() const
{
    const PlasmaWindow *w = m_all ? m_all->activeWindow() : nullptr;
    if (!w || ownWindow(w))
        return {};
    const QString id = idOf(w->appId());
    return known().contains(id) ? id : w->title();
}

bool Programs::filled() const
{
    const PlasmaWindow *w = m_all ? m_all->activeWindow() : nullptr;
    return w && !ownWindow(w) && !w->isMinimized() && (w->isMaximized() || w->isFullscreen());
}

bool Programs::has(const QString &id) const
{
    return known().contains(id) && !QStandardPaths::findExecutable(known()[id].file).isEmpty();
}

void Programs::show(const QString &id)
{
    PlasmaWindow *mine = nullptr;
    if (m_all)
        for (PlasmaWindow *w : m_all->windows())
            if (!ownWindow(w) && idOf(w->appId()) == id) {
                if (w->isActive()) {
                    w->requestToggleMinimized();
                    return;
                }
                mine = w;
            }
    mine ? mine->requestActivate() : start(id);
}

void Programs::start(const QString &id, const QStringList &extra)
{
    if (!has(id))
        return;
    // Each program runs in its own group, so one that misbehaves can't take the desktop with it.
    QProcess::startDetached(u"systemd-run"_s, QStringList{u"--user"_s, u"--scope"_s, u"--quiet"_s, u"--collect"_s, u"--"_s, known()[id].file} + known()[id].words + extra);
}

void Programs::closeAll(const QString &id)
{
    if (m_all)
        for (PlasmaWindow *w : m_all->windows())
            if (!ownWindow(w) && idOf(w->appId()) == id)
                w->requestClose();
}

QVariantList Programs::windows() const
{
    QVariantList out;
    if (!m_all)
        return out;
    const QList<QByteArray> order = m_all->stackingOrderUuids();
    QList<PlasmaWindow *> all;
    for (PlasmaWindow *w : m_all->windows())
        if (!w->skipTaskbar() && !w->isMinimized() && w->geometry().isValid())
            all << w;
    std::stable_sort(all.begin(), all.end(), [&](auto *a, auto *b) { return order.indexOf(a->uuid()) > order.indexOf(b->uuid()); });
    for (const PlasmaWindow *w : std::as_const(all)) {
        const QRect r = w->geometry();
        out << QVariantMap{{u"id"_s, QString::fromLatin1(w->uuid())}, {u"name"_s, w->title()}, {u"x"_s, r.x()}, {u"y"_s, r.y()}, {u"width"_s, r.width()}, {u"height"_s, r.height()}};
    }
    return out;
}

// KWin's own version leaves the shell's windows, such as Files, on screen.
void Programs::clearDesk()
{
    if (!m_all)
        return;
    QList<QPointer<PlasmaWindow>> up;
    for (PlasmaWindow *w : m_all->windows())
        if (!w->skipTaskbar() && !w->isMinimized())
            up << w;
    for (const auto &w : up.isEmpty() ? std::exchange(m_away, {}) : up)
        if (w && w->isMinimized() == up.isEmpty())
            w->requestToggleMinimized();
    if (!up.isEmpty()) {
        m_away = up;
        for (const auto &w : up)
            if (w->isActive())
                m_last = w;
    } else if (m_last) {
        m_last->requestActivate();
    }
}
