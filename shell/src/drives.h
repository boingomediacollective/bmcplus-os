#pragma once
#include <QObject>
#include <QVariant>

// USB sticks and drives plugged in while bmcOS runs. The laptop's built-in drive never shows here.
class Drives : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList list MEMBER m_list NOTIFY changed)   // {id, name, size, at}: `at` is empty until it is opened
public:
    explicit Drives(QObject *parent = nullptr);
    Q_INVOKABLE void open(const QString &id);
    Q_INVOKABLE void peek(const QString &id);                      // opens it quietly and answers with `peeked`
    Q_INVOKABLE void eject(const QString &id);

Q_SIGNALS:
    void changed();
    void pluggedIn(const QString &id, const QString &name);
    void unplugged(const QString &name);
    void peeked(const QString &id, const QString &path);           // no path: it couldn't be read
    void opened(const QString &path);
    void ejected(const QString &name);
    void failed(const QString &why);

public Q_SLOTS:
    void refresh();

private:
    QVariantList m_list;
    bool m_first = true;
};
