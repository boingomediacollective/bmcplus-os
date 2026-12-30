#include "posts.h"
#include <QDBusConnection>
#include <QRegularExpression>

using namespace Qt::StringLiterals;

Posts::Posts(QObject *parent) : QObject(parent) {}

bool Posts::start()
{
    auto bus = QDBusConnection::sessionBus();
    return bus.registerObject(u"/org/freedesktop/Notifications"_s, this, QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableSignals)
        && bus.registerService(u"org.freedesktop.Notifications"_s);
}

QString Posts::plain(const QString &body)
{
    static const QRegularExpression tag(u"</?(b|i|u|a|img|br)\\b[^>]*>"_s, QRegularExpression::CaseInsensitiveOption);
    QString t = body.left(2000);
    t.remove(tag);
    return t.replace(u"&lt;"_s, u"<"_s).replace(u"&gt;"_s, u">"_s).replace(u"&quot;"_s, u"\""_s).replace(u"&apos;"_s, u"'"_s).replace(u"&amp;"_s, u"&"_s).trimmed();
}

uint Posts::Notify(const QString &app, uint replaces, const QString &, const QString &title, const QString &body, const QStringList &actions, const QVariantMap &hints, int)
{
    const uint id = replaces && m_open.contains(replaces) ? replaces : ++m_last;
    m_open.insert(id);
    QVariantList acts;
    for (qsizetype i = 0; i + 1 < actions.size() && acts.size() < 3; i += 2)
        acts << QVariantMap{{u"id"_s, actions[i]}, {u"name"_s, actions[i] == u"default" && actions[i + 1].isEmpty() ? tr("Open") : actions[i + 1].left(40)}};
    Q_EMIT arrived(id, app.left(80), hints.value(u"desktop-entry"_s).toString().left(120), plain(title).left(200), plain(body).left(600), acts, hints.value(u"urgency"_s).toInt() == 2);
    return id;
}

void Posts::CloseNotification(uint id)
{
    if (m_open.remove(id))
        Q_EMIT NotificationClosed(id, 3);
}

void Posts::chosen(uint id, const QString &action)
{
    if (m_open.contains(id))
        Q_EMIT ActionInvoked(id, action);
    closed(id);
}

void Posts::closed(uint id)
{
    if (m_open.remove(id))
        Q_EMIT NotificationClosed(id, 2);
}

QString Posts::GetServerInformation(QString &vendor, QString &version, QString &spec) const
{
    vendor = u"BMC+"_s;
    version = QStringLiteral(BMC_VERSION);
    spec = u"1.2"_s;
    return u"bmcOS"_s;
}
