#pragma once
#include <QObject>
#include <QVariant>

class Prefs;
class System;

// When the screen goes dark and the laptop sleeps by itself, and what the power button does. The lid is in the Toolbox part.
class Rest : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool busy MEMBER m_busy NOTIFY busyChanged)     // recording, a video, an export: nothing may put it to sleep
public:
    Rest(Prefs *prefs, System *system, QObject *parent = nullptr);
    Q_INVOKABLE void start();
    Q_INVOKABLE void press();                                  // the power button

Q_SIGNALS:
    void busyChanged();
    void darken();
    void act(const QString &what);                             // menu, lock or nothing for the desktop to do

private:
    void timers();
    void run(const QString &what);
    bool plugged() const;
    Prefs *m_prefs;
    System *m_system;
    int m_dark = -1, m_sleep = -1;
    bool m_busy = false;
};
