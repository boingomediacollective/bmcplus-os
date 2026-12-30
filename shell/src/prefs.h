#pragma once
#include <QQmlPropertyMap>
#include <QDateTime>
#include <QVariant>

// Every choice in Settings that isn't one of Shell's own. QML reads and writes them by name (Pref.barShape), they save
// themselves, and only the kinds of value in the table are ever taken, also from a setup file made on another laptop.
class Prefs : public QQmlPropertyMap {
    Q_OBJECT
    Q_PROPERTY(QVariantList looks READ looks NOTIFY looksChanged)       // whole looks the person saved: [{name}]
public:
    struct Rule {
        const char *key;
        QVariant normal;
        QStringList only;            // for words: the ones allowed. Empty means free text.
        double least = 0, most = 0;  // for numbers
        bool here = false;           // about this laptop's hardware, so it never travels in a setup file
    };
    static const QList<Rule> &rules();
    static const QList<Rule> &shellRules();                             // the older choices that live in Shell
    static bool fits(const Rule &rule, QVariant &value);                // also turns the value into the right type

    static QString day(const QDateTime &when, bool full = false);       // a date and time the way Settings says

    explicit Prefs(bool readOnly = false, QObject *parent = nullptr);

    Q_INVOKABLE QVariant normal(const QString &key) const;
    void put(const QString &key, const QVariant &value);                // from C++; QML just assigns
    Q_INVOKABLE void reset(const QStringList &keys);                    // these back to how bmcOS came
    Q_INVOKABLE void resetAll();

    // A setup file holds every choice, but no names, passwords or networks.
    Q_INVOKABLE QString exportTo(const QString &path);                  // "" or the reason it failed
    Q_INVOKABLE QString importFrom(const QString &path);

    QVariantList looks() const;
    Q_INVOKABLE void saveLook(const QString &name);
    Q_INVOKABLE void useLook(const QString &name);
    Q_INVOKABLE void dropLook(const QString &name);

    // Finds settings by their name, their description or the words listed with them.
    Q_INVOKABLE QVariantList find(const QString &text) const;           // [{title, info, page, pageName, icon}]
    static QVariantList readPage(const QString &source, const QString &page, const QString &name, const QString &icon);
    Q_INVOKABLE void index(const QVariantList &pages);                  // [{id, name, icon, file, find}]

Q_SIGNALS:
    void shellReset();      // Shell reads its own choices again
    void looksChanged();
    void turned(const QString &key, const QVariant &value);             // any change, from anywhere

protected:
    QVariant updateValue(const QString &key, const QVariant &input) override;

private:
    QVariantMap all() const;
    void take(const QVariantMap &values);
    bool m_readOnly;
    QVariantList m_index;
};
