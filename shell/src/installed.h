#pragma once
#include <QList>
#include <QString>
#include <QStringList>

// Apps that people add, read from the standard .desktop files that Flatpak, the Windows layer and others leave behind.
struct InstalledApp {
    QString id;          // the file's name without its ending, or the name the dock already uses, such as "obs"
    QString file;        // the file's name without its ending, always
    QString name;
    QString icon;        // a full path, or nothing
    QString window;      // what its windows call themselves, in lower case
    QStringList run;     // the program and its words
    QString flatpak;     // its Flatpak name, or nothing
    QString windows;     // the Windows space it lives in, or nothing
    bool main = true;    // false for the smaller launchers some apps bring along
};

namespace Installed {
QString flatpakFolder();
QStringList folders();                                    // where the .desktop files are, best first
QList<InstalledApp> read(const QStringList &folders);
QStringList words(const QString &exec);                   // an Exec line as a program and its words, without the %f parts
QString dockName(const QString &window);                  // "photoshop.exe" -> "photoshop", or nothing
}
