#pragma once
#include <QObject>
#include <QVariant>

class Programs;

// Which app opens what, and what installed apps are allowed to reach.
class AppCare : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList openers MEMBER m_openers NOTIFY changed)   // [{id, name, now, choices: [{id, name}]}]
    Q_PROPERTY(QVariantList rights MEMBER m_rights NOTIFY rightsChanged)   // of the app looked at: [{id, name, info, on, wants}]
    Q_PROPERTY(QString looking MEMBER m_looking NOTIFY rightsChanged)
public:
    explicit AppCare(Programs *programs, const QString &file = {}, QObject *parent = nullptr);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void setOpener(const QString &kind, const QString &app);   // "" is bmcOS's own app
    Q_INVOKABLE QString opener(const QString &kind, const QString &path = {}) const;   // the app to start, or nothing for our own
    Q_INVOKABLE void look(const QString &flatpak);
    Q_INVOKABLE void allow(const QString &flatpak, const QString &right, bool on);
    Q_INVOKABLE void resetRights(const QString &flatpak);

    static QVariantList readRights(const QString &permissions);
    static QStringList types(const QString &kind);

Q_SIGNALS:
    void changed();
    void rightsChanged();

private:
    QString file() const;
    QHash<QString, QString> read() const;             // type -> .desktop name
    Programs *m_programs;
    QString m_file, m_looking;
    QVariantList m_openers, m_rights;
};
