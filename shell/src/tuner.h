#pragma once
#include <QObject>
#include <QProcess>
#include <QSet>
#include <QTimer>
#include <QVariant>

class Prefs;

// Turns the choices in Prefs into what the window manager, the keyboard, the pointer and the screen reader do.
class Tuner : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList mice MEMBER m_mice NOTIFY changed)           // [{path, name, touchpad}] pointers plugged in now
    Q_PROPERTY(QVariantList shortcuts MEMBER m_shortcuts NOTIFY shortcutsChanged)   // [{id, name, group, keys, normal}]
    Q_PROPERTY(int spaces MEMBER m_spaces NOTIFY changed)
    Q_PROPERTY(bool nightNow MEMBER m_night NOTIFY changed)
    Q_PROPERTY(bool hasReader READ hasReader CONSTANT)
    Q_PROPERTY(bool hasScreenKeys READ hasScreenKeys CONSTANT)
public:
    explicit Tuner(Prefs *prefs, QObject *parent = nullptr);
    ~Tuner() override;
    static bool hasReader();
    static bool hasScreenKeys();

    Q_INVOKABLE void start();                                            // everything once, after the desktop shows
    Q_INVOKABLE void apply(const QString &key);

    Q_INVOKABLE void refreshMice();
    Q_INVOKABLE QVariant mouse(bool touchpad, const QString &property) const;
    Q_INVOKABLE void setMouse(bool touchpad, const QString &property, const QVariant &value);

    Q_INVOKABLE void readShortcuts();
    Q_INVOKABLE QString setShortcut(const QString &id, const QString &keys);   // "" or who has these keys already
    Q_INVOKABLE void resetShortcuts();
    Q_INVOKABLE static QString keysFrom(int key, int modifiers);         // what was pressed, or nothing for a lone modifier

    Q_INVOKABLE static QVariantList keyboardLayouts();                   // [{id, name}]
    static QVariantList readLayouts(const QString &lst);
    static bool between(int from, int to, int hour);                     // 21 to 7 goes over midnight
    static int warmth(int percent);                                      // in kelvin

Q_SIGNALS:
    void changed();
    void shortcutsChanged();
    void daylight(bool day);                                             // for an appearance that follows the hour

private:
    void write(const QString &file, const QString &group, const QString &key, const QVariant &value);
    void kwinSoon() { m_kwin.start(); }
    void effect(const QString &name, bool on);
    void invoke(const QString &shortcut);
    void night();
    void terminal();
    void setSpaces(int n);
    void readSpaces();
    void reader(bool on);
    bool yes(const char *key) const;
    int num(const char *key) const;
    QString word(const char *key) const;

    Prefs *m_prefs;
    QVariantList m_mice, m_shortcuts;
    QSet<QString> m_effects;
    QTimer m_kwin, m_minute, m_wire;
    QProcess m_reader;
    int m_spaces = 1;
    bool m_night = false, m_started = false;
};
