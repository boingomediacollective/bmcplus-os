#pragma once
#include <QObject>
#include <QSet>

// Windows programs. The work is done by /usr/lib/bmcplus/windows (see image/parts/windows); this asks before a new
// file runs, starts it, and tells the desktop what was installed or went wrong.
class Windows : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)   // this version of bmcOS has the Windows layer
    Q_PROPERTY(int running READ running NOTIFY runningChanged)
public:
    explicit Windows(QObject *parent = nullptr, const QString &helper = {});
    bool available() const { return m_available; }
    int running() const { return m_running; }

    Q_INVOKABLE void run(const QString &path);        // .exe, .msi or .bat; a file never opened before ends in ask()
    Q_INVOKABLE void trust(const QString &path);      // the person said yes: remember this file and run it
    Q_INVOKABLE void remove(const QString &id);       // id: the entry's .desktop name without the ending
    Q_INVOKABLE void stopAll();
    Q_INVOKABLE QString room() const;                 // how much a program may still take up, such as "2.1 GB"
    Q_INVOKABLE QString problemWith(const QString &path) const;   // why a file can't be a program for this laptop, or nothing

Q_SIGNALS:
    void ask(const QString &path, const QString &name);
    void started(const QString &name);
    void installed(const QStringList &ids, const QStringList &names);
    void removed(const QString &id);
    void failed(const QString &name, const QString &why);
    void runningChanged();

private:
    void go(const QStringList &words, const QString &name, const QString &id = {});
    static QString markOf(const QString &path);
    QString m_helper;
    bool m_available;
    int m_running = 0;
    QSet<QString> m_trusted;
};
