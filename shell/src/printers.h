#pragma once
#include <QObject>
#include <QVariant>

// Printers through CUPS. Modern ones need no driver: they are asked what they can do.
class Printers : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(QVariantList list MEMBER m_list NOTIFY changed)         // [{id, name, now, state, jobs}]
    Q_PROPERTY(QVariantList nearby MEMBER m_nearby NOTIFY changed)     // [{uri, name}]
    Q_PROPERTY(bool looking MEMBER m_looking NOTIFY changed)
    Q_PROPERTY(QString problem MEMBER m_problem NOTIFY changed)
public:
    explicit Printers(QObject *parent = nullptr) : QObject(parent) {}
    static bool available();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void look();
    Q_INVOKABLE void add(const QString &uri, const QString &name);
    Q_INVOKABLE void addAddress(const QString &address);               // by its address on the network
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void use(const QString &id);
    Q_INVOKABLE void testPage(const QString &id);
    Q_INVOKABLE void clear(const QString &id);                         // stop everything waiting

    static QVariantList readList(const QString &lpstat, const QString &jobs);
    static QVariantList readNearby(const QString &lpinfo);
    static QString idFrom(const QString &name);
    static bool isUri(const QString &uri);

Q_SIGNALS:
    void changed();

private:
    QVariantList m_list, m_nearby;
    bool m_looking = false;
    QString m_problem;
};
