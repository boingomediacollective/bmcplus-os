#pragma once
#include <QString>
#include <QStringList>
#include <atomic>

// ZIP files and their relatives. Passwords stay in memory; nothing else on the laptop sees them.
namespace Zip {
struct Result {
    QString problem;          // empty when it worked
    bool password = false;    // it needs one, or the one given was wrong
    QString made;             // the file or folder that came out of it
};
bool opens(const QString &name);
// Makes a ZIP of these next to `to`. With a password the contents are encrypted (AES-256); file names stay readable.
Result pack(const QStringList &paths, const QString &to, const QString &password, std::atomic_bool &stop);
// Takes everything out into a new folder inside `into`. Nothing in the archive can land outside that folder.
Result unpack(const QString &file, const QString &into, const QString &password, std::atomic_bool &stop);
}
