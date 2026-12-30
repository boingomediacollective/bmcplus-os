#pragma once
#include <QObject>
#include <QTimer>
#include <QDateTime>
#include <QUrl>
#include <QVariant>

class Prefs;

// Where the space goes, clearing it safely, and the pictures and fonts a founder brings in.
class Store : public QObject {
    Q_OBJECT
    Q_PROPERTY(double total MEMBER m_total NOTIFY changed)
    Q_PROPERTY(double left MEMBER m_left NOTIFY changed)
    Q_PROPERTY(QVariantList parts MEMBER m_parts NOTIFY changed)       // [{id, name, bytes, path}] largest first
    Q_PROPERTY(QVariantList large MEMBER m_large NOTIFY changed)       // [{name, path, bytes}] the biggest files
    Q_PROPERTY(bool busy MEMBER m_busy NOTIFY changed)
    Q_PROPERTY(QStringList fonts MEMBER m_fonts NOTIFY fontsChanged)   // ones the founder installed
public:
    explicit Store(Prefs *prefs, QObject *parent = nullptr);
    Q_INVOKABLE void look();
    Q_INVOKABLE void room();                                           // ends in low() when little is left
    Q_INVOKABLE void clean(const QString &id);                         // "cache", "apps" or "trash"
    Q_INVOKABLE static QString size(double bytes);
    Q_INVOKABLE void sweepTrash();                                     // things older than Pref.trashDays

    // Backgrounds. A copy goes into the Backgrounds folder, turned the right way up and no larger than a screen needs.
    Q_INVOKABLE void addWalls(const QStringList &files);               // ends in wallsAdded
    Q_INVOKABLE void dropWall(const QString &path);
    Q_INVOKABLE QStringList choices(const QString &folder) const;      // pictures in a folder, newest first
    static QString wallFolder();
    static QString keepPicture(const QString &from, const QString &folder, int widest, QString *problem);

    Q_INVOKABLE QString addAppPicture(const QString &file);            // a square copy for the dock, or nothing
    Q_INVOKABLE void readFonts();                                      // ones the founder installed
    static int sweep(const QString &trash, int days, const QDateTime &now);

Q_SIGNALS:
    void changed();
    void fontsChanged();
    void wallsAdded(const QStringList &paths, const QString &problem);
    void low(const QString &left);
    void swept(int count);

private:
    Prefs *m_prefs;
    double m_total = 0, m_left = 0;
    QVariantList m_parts, m_large;
    bool m_busy = false;
    QStringList m_fonts;
    QTimer m_hourly;
};
