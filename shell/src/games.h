#pragma once
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariant>

// Says which games this laptop can play. What a game asks for comes from Steam, and whether it works without
// Windows comes from ProtonDB, where players report it. The answer is an estimate from graphics and memory.
class Games : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList found MEMBER m_found NOTIFY foundChanged)     // [{id, name, picture}]
    Q_PROPERTY(QVariantMap answers MEMBER m_answers NOTIFY answersChanged)  // Steam id -> {state: "checking" | "well" | "low" | "no" | "unsure" | "offline", why}
    Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY foundChanged)
    Q_PROPERTY(bool searching MEMBER m_searching NOTIFY foundChanged)
    Q_PROPERTY(bool offline MEMBER m_offline NOTIFY foundChanged)
    Q_PROPERTY(double strength MEMBER m_strength CONSTANT)                // graphics; the Gateway's chip is 1
public:
    struct Laptop {
        double strength = 0, memory = 0;   // memory in GB, as sold
        bool avx = true;
    };
    struct Wants {
        double strength = -1, memory = -1; // -1 when the maker doesn't say
        bool avx = false;
    };
    struct Answer {
        QString state, why;
    };

    Games(const QString &graphics, double memoryGb, bool avx, QObject *parent = nullptr);
    QString search() const { return m_search; }
    void setSearch(const QString &text);
    Q_INVOKABLE void check(const QString &id);

    static double strengthOf(const QString &graphics);                    // 0 when it can't be told
    static Wants readWants(const QString &html);
    static Answer judge(const Laptop &mine, const Wants &least, const Wants &better, bool forLinux, const QString &tier);
    static QVariantList readFound(const QByteArray &json);

Q_SIGNALS:
    void foundChanged();
    void answersChanged();

private:
    QNetworkReply *get(const QString &url);
    void tell(const QString &id, const Answer &a);

    Laptop m_mine;
    double m_strength;
    QNetworkAccessManager m_net;
    QPointer<QNetworkReply> m_reply;
    QTimer m_soon;
    QString m_search;
    QVariantList m_found;
    QVariantMap m_answers;
    bool m_searching = false, m_offline = false;
};
