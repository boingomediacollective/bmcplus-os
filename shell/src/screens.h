#pragma once
#include <QObject>
#include <QTimer>
#include <QVariant>

// The screens this laptop shows on: size, refresh rate, scale, turning, order and mirroring. The window manager
// remembers them for each set of screens by itself.
class Screens : public QObject {
    Q_OBJECT
    // [{name, title, on, main, built, scale, turn, x, y, w, h, width, height, hz, sizes: [{w, h, best, rates: [{id, hz}]}],
    //   mirrors, hdr, hasHdr, vrr, hasVrr, profile, hasProfile, own, bright}]
    Q_PROPERTY(QVariantList list MEMBER m_list NOTIFY changed)
    Q_PROPERTY(bool ready MEMBER m_ready NOTIFY changed)
    Q_PROPERTY(bool trying MEMBER m_trying NOTIFY tryingChanged)      // a new size waits for a yes, or goes back by itself
    Q_PROPERTY(int left MEMBER m_left NOTIFY tryingChanged)
public:
    explicit Screens(QObject *parent = nullptr);

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void setMode(const QString &name, const QString &mode);
    Q_INVOKABLE void addSize(const QString &name, int w, int h, int hz);   // a size the screen didn't offer by itself
    Q_INVOKABLE void setScale(const QString &name, double scale);
    Q_INVOKABLE void turn(const QString &name, int degrees);
    Q_INVOKABLE void place(const QString &name, const QString &side);      // left, right, above or below the main screen
    Q_INVOKABLE void setMain(const QString &name);
    Q_INVOKABLE void setOn(const QString &name, bool on);
    Q_INVOKABLE void mirror(const QString &name, const QString &source);   // empty source stops it
    Q_INVOKABLE void setHdr(const QString &name, bool on);
    Q_INVOKABLE void setVrr(const QString &name, const QString &when);     // never, always, automatic
    Q_INVOKABLE void setProfile(const QString &name, const QString &file); // empty: the screen's own colors
    Q_INVOKABLE void bright(const QString &name, int percent);
    Q_INVOKABLE void off();                                                // dark until something is touched
    Q_INVOKABLE void keep();
    Q_INVOKABLE void undo();

    static QString keepProfile(const QString &file, const QString &folder);
    static QVariantList read(const QByteArray &json);
    static QString placing(const QVariantList &list, const QString &name, const QString &side);   // "x,y", or nothing
    // Sensible steps for a screen this wide: never so large that the desktop stops fitting.
    Q_INVOKABLE static QVariantList scales(int width, int height);

Q_SIGNALS:
    void changed();
    void tryingChanged();
    void arrived(const QString &name, const QString &title);
    void failed(const QString &why);

private:
    void set(const QStringList &words, const QStringList &back = {});      // `back` undoes it when nobody says yes
    const QVariantMap find(const QString &name) const;
    QVariantList m_list;
    bool m_ready = false, m_trying = false;
    int m_left = 0;
    QStringList m_back, m_seen;
    QTimer m_soon, m_count;
};
