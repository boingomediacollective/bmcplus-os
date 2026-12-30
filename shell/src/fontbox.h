#pragma once
#include <QDir>
#include <QHash>
#include <QObject>
#include <QVariant>

// The fonts on this laptop, and the ones the person adds. Added fonts go in their own folder, so nothing needs a password.
class FontBox : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList families READ families NOTIFY changed)    // {name, mine, styles}
public:
    explicit FontBox(QObject *parent = nullptr, const QString &folder = {});
    QVariantList families() const;
    Q_INVOKABLE QStringList styles(const QString &family) const;
    Q_INVOKABLE QStringList peek(const QString &path);                // the names inside a font file, or nothing if it isn't one
    Q_INVOKABLE bool has(const QString &path) const;                  // the very same file is already added
    Q_INVOKABLE QString add(const QStringList &paths);                // returns a problem, or nothing
    Q_INVOKABLE QString remove(const QString &family);
    static bool fits(const QString &path);

Q_SIGNALS:
    void changed();

private:
    void load(const QString &file);
    QDir m_dir;
    struct Mine { int id; QStringList names; };
    QHash<QString, Mine> m_mine;                                       // file -> what it added
    int m_peek = -1;
};
