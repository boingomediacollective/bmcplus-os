#pragma once
#include <QObject>
#include <QVariant>

// Workspaces and saved window layouts. Only the window manager knows and changes where windows are, so a few
// lines of script run inside it: one tells what is open, one puts windows in their places.
class Spaces : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "tv.bmcplus.Spaces")
    Q_PROPERTY(int count MEMBER m_count NOTIFY seen)
    Q_PROPERTY(int now MEMBER m_now NOTIFY seen)                       // from 0
    // Front last: {id, app, title, own, space (-1: on all), x, y, w, h (parts of the room, 0 to 1), full, big, small, screen}
    Q_PROPERTY(QVariantList windows MEMBER m_windows NOTIFY seen)
public:
    explicit Spaces(QObject *parent = nullptr);
    Q_INVOKABLE void look();                                           // answers with `seen`
    Q_INVOKABLE void put(const QVariantList &moves);                   // {id, space, x, y, w, h, full, big, small, screen}
    Q_INVOKABLE void go(int space);
    // Which open window takes which saved place: [{place, id}]. The same app and title first, then the same app.
    Q_INVOKABLE static QVariantList match(const QVariantList &places, const QVariantList &open);
    static QVariantMap read(const QByteArray &json, qint64 ownPid);
    static QString putting(const QVariantList &moves);                 // the script, or nothing when there is nothing safe to do

public Q_SLOTS:
    Q_SCRIPTABLE void tell(const QString &ticket, const QString &json);

Q_SIGNALS:
    void seen();

private:
    void run(const QString &script);
    int m_count = 1, m_now = 0, m_made = 0;
    QVariantList m_windows;
    QString m_ticket;
};
