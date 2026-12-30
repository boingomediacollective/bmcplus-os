#pragma once
#include <QDir>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QVariant>

// The Notes app's notes. Each one is a plain text file in Documents, Notes, so they stay readable without the app.
class NoteBook : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList notes READ notes NOTIFY changed)          // newest first: {id, title, line, when, text (for searching)}
    Q_PROPERTY(QString folder READ folder CONSTANT)
public:
    explicit NoteBook(QObject *parent = nullptr, const QString &folder = {});
    QVariantList notes() const { return m_notes; }
    QString folder() const { return m_dir.path(); }
    Q_INVOKABLE QString create();                                     // returns its id, or nothing when it couldn't
    Q_INVOKABLE QString read(const QString &id) const;
    Q_INVOKABLE QString keep(const QString &id, const QString &text); // returns a problem, or nothing
    Q_INVOKABLE QString settle(const QString &id);                    // names the file after its first line; returns the id it has now
    Q_INVOKABLE QString path(const QString &id) const;
    static QString nameFor(const QString &text);                      // a file name from the first line, or nothing

Q_SIGNALS:
    void changed();

private:
    void look();
    bool ours(const QString &id) const;
    QDir m_dir;
    QVariantList m_notes;
    QFileSystemWatcher m_watch;
    QTimer m_soon;
};
