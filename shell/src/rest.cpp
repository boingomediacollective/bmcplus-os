#include "rest.h"
#include "prefs.h"
#include "system.h"
#include <KIdleTime>

using namespace Qt::StringLiterals;

Rest::Rest(Prefs *prefs, System *system, QObject *parent) : QObject(parent), m_prefs(prefs), m_system(system) {}

bool Rest::plugged() const { return !m_system->property("hasBattery").toBool() || m_system->property("charging").toBool(); }

void Rest::start()
{
    connect(m_prefs, &Prefs::turned, this, [this](const QString &k) {
        if (k.startsWith(u"offAfter") || k.startsWith(u"sleepAfter"))
            timers();
    });
    bool was = plugged();
    connect(m_system, &System::batteryChanged, this, [this, was]() mutable {
        if (was != plugged()) {
            was = plugged();
            timers();
        }
    });
    connect(KIdleTime::instance(), &KIdleTime::timeoutReached, this, [this](int id) {
        if (m_busy)
            return;
        if (id == m_dark)
            Q_EMIT darken();
        else if (id == m_sleep)
            m_system->sleep();
    });
    timers();
}

void Rest::timers()
{
    auto *idle = KIdleTime::instance();
    for (int *id : {&m_dark, &m_sleep}) {
        if (*id >= 0)
            idle->removeIdleTimeout(*id);
        *id = -1;
    }
    const bool p = plugged();
    if (const int n = m_prefs->value(p ? u"offAfterPlug"_s : u"offAfter"_s).toInt(); n > 0)
        m_dark = idle->addIdleTimeout(n * 60000);
    if (const int n = m_prefs->value(p ? u"sleepAfterPlug"_s : u"sleepAfter"_s).toInt(); n > 0)
        m_sleep = idle->addIdleTimeout(n * 60000 + 500);
}

void Rest::press() { run(m_prefs->value(u"powerKey"_s).toString()); }

void Rest::run(const QString &what)
{
    if (what == u"sleep")
        m_system->sleep();
    else if (what == u"off")
        m_system->powerOff();
    else if (what != u"nothing")
        Q_EMIT act(what);
}
