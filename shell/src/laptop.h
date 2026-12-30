#pragma once
#include <QLocalSocket>
#include <QObject>
#include <QVariantMap>

// Talks to /usr/lib/bmcplus/disk, the part of bmcOS that may write to the laptop's own drive. That part decides
// by itself what is allowed; this only carries questions and answers.
class Laptop : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString mode READ mode CONSTANT)   // install, recovery, desk (bmcOS is installed here), stick (it runs from the USB) or nothing
    Q_PROPERTY(bool kept READ kept CONSTANT)      // what you do survives a restart
    Q_PROPERTY(bool fresh READ fresh CONSTANT)    // "Start fresh, without saving" was picked on the start menu
public:
    explicit Laptop(QObject *parent = nullptr);
    Laptop(const QString &mode, const QString &socket, QObject *parent = nullptr);
    static QString modeFrom(const QByteArray &startLine);
    QString mode() const { return m_mode; }
    bool kept() const;
    bool fresh() const;

    // Ends in answered(name, reply). A reply with "problem" holds the words to show.
    Q_INVOKABLE void ask(const QString &name, const QVariantMap &with = {});

Q_SIGNALS:
    void answered(const QString &name, const QVariantMap &reply);

private:
    void flush();
    void read();
    void lost();

    QString m_mode, m_place;
    QLocalSocket m_socket;
    QList<QPair<int, QString>> m_open;   // asked, not answered yet
    QList<QByteArray> m_waiting;         // not sent yet
    int m_count = 0;
};
