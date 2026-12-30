#pragma once
#include <QJsonObject>
#include <QObject>
#include <functional>

// Small secrets, such as a mailbox password. bmc-lockd keeps them in its own folder, as a system user of its own,
// so they are never in a file the desktop or an app can read or copy.
class Drawer {
public:
    explicit Drawer(const QString &folder) : m_file(folder + u"/drawer.json") {}
    bool put(const QString &name, const QString &value) const;        // an empty value takes it out
    QString get(const QString &name) const;
    static bool named(const QString &name);

private:
    QJsonObject all() const;
    QString m_file;
};

// The desktop's side of it. Answers come later; nothing runs if `owner` is gone by then.
namespace Keeper {
void put(QObject *owner, const QString &name, const QString &value, std::function<void(bool ok)> then);
void get(QObject *owner, const QString &name, std::function<void(const QString &value)> then);
}
