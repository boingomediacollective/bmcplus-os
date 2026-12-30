#pragma once
#include <QDateTime>
#include <QElapsedTimer>
#include <QFile>
#include <QJSValue>
#include <QJsonArray>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariant>
#include <functional>

class Session;

// BMC Hub's line to bmcplus.tv: asking, saving and sending files, always as the founder who is
// signed in. What they may do is decided by the BMC+ database, never here. Nothing is written to
// disk except files they download and the OBS profile.
class Hub : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString api READ api CONSTANT)
    Q_PROPERTY(QString site READ site CONSTANT)
    Q_PROPERTY(QVariantList uploads READ uploads NOTIFY uploadsChanged)
    Q_PROPERTY(bool uploading READ uploading NOTIFY uploadsChanged)
public:
    using Done = std::function<void(const QString &problem, const QByteArray &answer, bool offline)>;

    explicit Hub(Session *session, const QUrl &site = live(), QObject *parent = nullptr);
    static QUrl live();   // the site's own address, or a pretend one on this computer for tests

    QString api() const;
    QString site() const { return m_site; }

    // path: "rest/v1/…", "storage/v1/…" or "site:video/library…". Text in and text out, both JSON.
    Q_INVOKABLE void ask(const QString &method, const QString &path, const QString &body, const QJSValue &done, const QString &prefer = {});
    // Shrinks a picture (or cuts it to exactly width x height) and stores it as a JPEG. done(problem, path in the bucket)
    // Logos keep their see-through background: a folder of "logo" stores a PNG in the bucket itself.
    Q_INVOKABLE void storePicture(const QString &bucket, const QString &folder, const QString &file, int width, int height, bool cut, const QJSValue &done);
    Q_INVOKABLE void storePdf(const QString &file, const QJSValue &done);
    Q_INVOKABLE void download(const QString &bucket, const QString &path, const QString &name, const QJSValue &done);

    // Videos go one after another, a piece at a time, and carry on after a dropped connection.
    QVariantList uploads() const;
    bool uploading() const;
    Q_INVOKABLE QString upload(const QString &file, const QString &folder);
    Q_INVOKABLE void cancelUpload(const QString &id);
    Q_INVOKABLE void retryUpload(const QString &id);
    Q_INVOKABLE void clearUploads();                                   // the finished and failed ones

    Q_INVOKABLE void videoLength(const QString &file, const QJSValue &done);              // done(seconds), 0 when unknown
    Q_INVOKABLE void videoFrame(const QString &file, double second, const QJSValue &done); // done(picture file), or done("")
    // Whether one of BMC's own services answers: "site", "video", "live" or "reelbook". No sign-in is sent. done(milliseconds), -1 when it doesn't.
    Q_INVOKABLE void reach(const QString &service, const QJSValue &done);
    Q_INVOKABLE QString newId() const;
    // Puts text in Downloads under a name that is still free, and says where; "" when it could not.
    Q_INVOKABLE QString saveText(const QString &name, const QString &text) const;
    Q_INVOKABLE qint64 fileSize(const QString &file) const;
    // Writes the "BMC+" OBS profile, so OBS already knows where to send. Returns a problem, or nothing.
    Q_INVOKABLE QString setUpObs(const QString &streamKey) const;

    void request(const QByteArray &method, const QString &path, const QByteArray &body, const Done &done,
                 const QByteArray &type = "application/json", const QByteArray &prefer = {}, const std::function<void(qint64)> &sent = {});
    static QString plainName(const QString &name, const QString &fallback);   // safe as a file name on this laptop
    static QString explain(int status, const QByteArray &answer);
    int retryMs = 1500;                                                // shorter in tests

Q_SIGNALS:
    void uploadsChanged();
    void uploaded(const QString &id, const QString &name);
    void uploadFailed(const QString &id);

private:
    struct Upload {
        QString id, file, name, folder, state, error, upload, key;   // state: waiting, sending, offline, done, failed
        qint64 size = 0, done = 0, inPiece = 0;
        QDateTime modified;
        QJsonArray parts;
        int misses = 0;
    };
    void call(const QJSValue &done, const QJSValueList &args);
    Upload *find(const QString &id);
    void next();
    void piece(const QString &id);
    void join(const QString &id);
    void finish(const QString &id);
    void stumble(const QString &id, const QString &problem, bool offline);

    QNetworkAccessManager m_net;
    QPointer<Session> m_session;
    QString m_site, m_who;
    QList<Upload> m_uploads;
    QElapsedTimer m_said;
    int m_round = 0;   // goes up when someone else signs in or out, so answers meant for the last person are dropped
};
