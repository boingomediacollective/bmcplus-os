#include "programs.h"
#include "guard.h"
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/plasmawindowmanagement.h>
#include <KWayland/Client/registry.h>
#include <QDir>
#include <QHash>
#include <QProcess>
#include <QStandardPaths>
#include <QUrl>
#include <algorithm>
#include <utility>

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
        {u"obs"_s, {u"obs"_s, {}}},
    };
    return k;
}
bool ownWindow(const PlasmaWindow *w)
{
    return w->appId() == "tv.bmcplus.shell"_L1 || w->skipTaskbar();
}
}

Programs::Programs(QObject *parent) : QObject(parent)
{
    // Installers write several files in a row, so wait for them to finish.
    m_soon.setSingleShot(true);
    m_soon.setInterval(400);
    m_settle.setSingleShot(true);
    m_settle.setInterval(80);
    connect(&m_settle, &QTimer::timeout, this, [this] { ++m_moves; Q_EMIT moved(); });
    connect(&m_soon, &QTimer::timeout, this, &Programs::rescan);
    connect(&m_folders, &QFileSystemWatcher::directoryChanged, &m_soon, qOverload<>(&QTimer::start));
    QDir().mkpath(Installed::folders().constFirst());
    m_added = Installed::read(Installed::folders());
    m_folders.addPaths(Installed::folders());
}

void Programs::rescan()
{
    m_soon.stop();
    // The Flatpak folder only appears with the first app.
    for (const QString &f : Installed::folders())
        if (QDir(f).exists() && !m_folders.directories().contains(f))
            m_folders.addPath(f);
    const QList<InstalledApp> before = std::exchange(m_added, Installed::read(Installed::folders()));
    Q_EMIT installedChanged();
    Q_EMIT changed();
    for (const InstalledApp &a : std::as_const(m_added))
        if (a.main && !std::any_of(before.cbegin(), before.cend(), [&](const InstalledApp &b) { return b.file == a.file; }))
            Q_EMIT arrived(a.id, a.name);
}

const InstalledApp *Programs::added(const QString &id) const
{
    const auto it = std::find_if(m_added.cbegin(), m_added.cend(), [&](const InstalledApp &a) { return a.id == id; });
    return it == m_added.cend() ? nullptr : &*it;
}

QVariantList Programs::installed() const
{
    QVariantList out;
    for (const InstalledApp &a : m_added)
        out << QVariantMap{{u"id"_s, a.id}, {u"file"_s, a.file}, {u"name"_s, a.name}, {u"flatpak"_s, a.flatpak}, {u"windows"_s, a.windows},
                           {u"main"_s, a.main}, {u"icon"_s, a.icon.isEmpty() ? QString() : QUrl::fromLocalFile(a.icon).toString()}};
    return out;
}

QHash<QString, QList<int>> Programs::pids() const
{
    QHash<QString, QList<int>> out;
    if (m_all)
        for (const PlasmaWindow *w : m_all->windows())
            if (!ownWindow(w))
                out[idOf(w->appId())] << int(w->pid());
    return out;
}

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
    for (auto s : {&PlasmaWindow::unmapped, &PlasmaWindow::geometryChanged, &PlasmaWindow::minimizedChanged})
        connect(w, s, this, &Programs::stir, Qt::QueuedConnection);
    connect(w, &QObject::destroyed, this, &Programs::stir, Qt::QueuedConnection);
    stir();
    Q_EMIT changed();
}

QString Programs::idOf(const QString &appId) const
{
    const QString a = appId.toLower();
    for (const InstalledApp &i : m_added)
        if (i.window == a || i.file.toLower() == a)
            return i.id;
    if (a.startsWith(u"brave"))
        return u"brave"_s;
    if (a == u"obs" || a == u"com.obsproject.studio")
        return u"obs"_s;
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
    return known().contains(id) || added(id) ? id : w->title();
}

bool Programs::filled() const
{
    const PlasmaWindow *w = m_all ? m_all->activeWindow() : nullptr;
    return w && !ownWindow(w) && !w->isMinimized() && (w->isMaximized() || w->isFullscreen());
}

bool Programs::has(const QString &id) const
{
    if (added(id))
        return true;
    return known().contains(id) && !QStandardPaths::findExecutable(known()[id].file).isEmpty();
}

void Programs::show(const QString &id)
{
    Q_EMIT wanted(id);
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
    Q_EMIT wanted(id);
    const InstalledApp *mine = added(id);
    QStringList run = mine ? mine->run : QStringList{known()[id].file} + known()[id].words;
    // Cut off from the internet in Settings. A Windows program is cut off by its own starter.
    if (Guard::offline().contains(id)) {
        if (mine && !mine->flatpak.isEmpty())
            run.insert(run.indexOf(u"run"_s) + 1, u"--unshare=network"_s);
        else if (!mine || mine->windows.isEmpty())
            run = QStringList{u"bwrap"_s, u"--dev-bind"_s, u"/"_s, u"/"_s, u"--unshare-net"_s, u"--"_s} + run;
    }
    // Each program runs in its own group, so one that misbehaves can't take the desktop with it.
    QProcess::startDetached(u"systemd-run"_s, QStringList{u"--user"_s, u"--scope"_s, u"--quiet"_s, u"--collect"_s, u"--"_s} + run + extra);
}

void Programs::closeAll(const QString &id)
{
    Q_EMIT wanted(id);
    if (m_all)
        for (PlasmaWindow *w : m_all->windows())
            if (!ownWindow(w) && idOf(w->appId()) == id)
                w->requestClose();
}

// While a window is dragged this comes in floods, so it is passed on a few times a second.
void Programs::stir()
{
    if (!m_settle.isActive())
        m_settle.start();
}

bool Programs::covers(const QRectF &place) const
{
    const QRect p = place.toAlignedRect();
    const auto all = m_all ? m_all->windows() : QList<PlasmaWindow *>();
    return std::any_of(all.begin(), all.end(), [&](const PlasmaWindow *w) { return !w->skipTaskbar() && !w->isMinimized() && w->geometry().intersects(p); });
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
