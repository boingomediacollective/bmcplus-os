#pragma once
#include <QObject>
#include <QThread>
#include <QVariant>
#include <atomic>
#include <functional>

// Copies photos and videos off a camera card into folders by day, and reads every copy again to be sure.
class Cards : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(double part MEMBER m_part NOTIFY changed)         // 0 to 1
    Q_PROPERTY(QString doing MEMBER m_doing NOTIFY changed)      // the file being copied
public:
    explicit Cards(QObject *parent = nullptr) : QObject(parent) {}
    ~Cards() override;
    bool busy() const { return m_work != nullptr; }
    Q_INVOKABLE void look(const QString &id, const QString &root);              // answers with `found`; count 0 is no camera card
    Q_INVOKABLE void copy(const QString &id, const QString &root, const QString &into);
    Q_INVOKABLE void stop() { m_stop = true; }

    static QStringList media(const QString &root);
    enum Result { Copied, There, Failed };
    static Result bring(const QString &from, const QString &into, std::atomic<bool> &stop, const std::function<void(qint64)> &moved);

Q_SIGNALS:
    void changed();
    void found(const QString &id, const QString &root, int count, double bytes);
    void finished(const QString &id, int copied, int there, int failed, const QString &into, bool stopped);

private:
    QThread *m_work = nullptr;
    std::atomic<bool> m_stop{false};
    double m_part = 0;
    QString m_doing;
};
