#pragma once
#include <QDir>
#include <QFileSystemWatcher>
#include <QObject>
#include <QUrl>
#include <QVariant>

// The files and folders on the desktop, and the trash bin.
class Files : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList items READ items NOTIFY changed)
    Q_PROPERTY(QVariantList trashed READ trashed NOTIFY changed)
public:
    explicit Files(QObject *parent = nullptr, const QString &desktop = {}, const QString &trash = {});
    QVariantList items() const;
    QVariantList trashed() const;
    Q_INVOKABLE QString newFolder();                                  // returns the name it got
    Q_INVOKABLE QString rename(const QString &from, const QString &to); // returns a problem, or nothing
    Q_INVOKABLE bool moveToTrash(const QString &name);
    Q_INVOKABLE bool putBack(const QString &name);
    Q_INVOKABLE void emptyTrash();
    // Shortcuts to apps: a small file that holds the app's id and nothing that could run by itself.
    Q_INVOKABLE static QString appAt(const QString &path);                     // the app a shortcut is for, or nothing
    Q_INVOKABLE bool putApp(const QString &id, const QString &name);           // on the desktop, unless it has one already
    Q_INVOKABLE QStringList shortcuts() const;                                 // the apps that have one
    Q_INVOKABLE void takeApp(const QString &id);                               // every shortcut to it goes, also from folders there
    // For the small apps.
    Q_INVOKABLE QVariantMap readText(const QString &path) const;               // {text} or {problem}
    Q_INVOKABLE QString saveText(const QString &path, const QString &text);    // returns a problem, or nothing
    Q_INVOKABLE QString freshPath(const QString &folder, const QString &name) const;
    Q_INVOKABLE QString kindAt(const QString &path) const;                     // what is there now, or nothing
    Q_INVOKABLE QStringList locals(const QList<QUrl> &files) const;            // the ones on this laptop, as paths
    Q_INVOKABLE QStringList beside(const QString &path) const;                 // files of the same kind in that folder

Q_SIGNALS:
    void changed();

private:
    QStringList links() const;
    static bool plain(const QString &name);
    static QString freeName(const QDir &dir, const QString &name);
    QDir m_desktop, m_trash;
    QFileSystemWatcher m_watch;
};
