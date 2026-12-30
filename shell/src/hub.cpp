#include "hub.h"
#include "session.h"
#include <QBuffer>
#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QThread>
#include <QThreadPool>
#include <QCoreApplication>
#include <algorithm>
#include <QUrlQuery>
#include <QElapsedTimer>
#include <QUuid>

using namespace Qt::StringLiterals;

namespace {
constexpr qint64 kPiece = 10 * 1024 * 1024;               // the site takes pieces of exactly this size
constexpr qint64 kBiggestVideo = 8LL * 1024 * 1024 * 1024;
constexpr qint64 kBiggestPdf = 25 * 1024 * 1024;
constexpr int kMostMisses = 40;

QJsonObject object(const QByteArray &text) { return QJsonDocument::fromJson(text).object(); }
QByteArray json(const QJsonObject &o) { return QJsonDocument(o).toJson(QJsonDocument::Compact); }
QString newId() { return QUuid::createUuid().toString(QUuid::WithoutBraces); }
}

QUrl Hub::live()
{
    // Like Session: only this computer may stand in for the real site.
    const QUrl pretend(qEnvironmentVariable("BMC_SITE"));
    if (pretend.scheme() == u"http"_s && pretend.host() == u"127.0.0.1"_s)
        return pretend;
    return QUrl(u"https://watch.bmcplus.tv"_s);
}

Hub::Hub(Session *session, const QUrl &site, QObject *parent) : QObject(parent), m_session(session), m_site(site.toString(QUrl::StripTrailingSlash)), m_who(session->userId())
{
    m_net.setRedirectPolicy(QNetworkRequest::ManualRedirectPolicy);   // a sign-in never follows a redirect
    connect(session, &Session::changed, this, [this] {
        if (m_session->userId() == m_who)
            return;
        m_who = m_session->userId();
        ++m_round;
        m_uploads.clear();
        Q_EMIT uploadsChanged();
    });
}

QString Hub::api() const { return m_session->base().toString(QUrl::StripTrailingSlash); }

void Hub::call(const QJSValue &done, const QJSValueList &args)
{
    if (!done.isCallable())
        return;
    const QJSValue r = done.call(args);
    if (r.isError())
        qWarning("BMC Hub: %s at line %d", qPrintable(r.toString()), r.property(u"lineNumber"_s).toInt());
}

// ---- Asking ----

QString Hub::explain(int status, const QByteArray &answer)
{
    const QJsonObject o = object(answer);
    const QString code = o[u"code"_s].toVariant().toString();
    if (code == u"23505"_s)
        return tr("That name or number is already taken.");
    if (code == u"42501"_s || status == 403)
        return tr("Your BMC+ account isn’t allowed to do that.");
    if (status == 401)
        return tr("BMC+ didn’t accept this sign-in. Sign out and in again.");
    if (status == 429)
        return tr("Too many tries. Wait a minute, then try again.");
    for (const QString &k : {u"msg"_s, u"message"_s, u"error_description"_s, u"error"_s})
        if (o[k].isString())
            return o[k].toString().left(300);
    // The site answers in plain sentences. Anything else, such as an error page, is not for reading.
    const QString text = QString::fromUtf8(answer).trimmed();
    return status < 500 && !text.isEmpty() && text.size() < 200 && !text.contains(u'<') ? text : tr("bmcplus.tv had a problem (%1). Try again in a moment.").arg(status);
}

void Hub::request(const QByteArray &method, const QString &path, const QByteArray &body, const Done &done, const QByteArray &type,
                  const QByteArray &prefer, const std::function<void(qint64)> &sent)
{
    if (!m_session) {
        done(tr("Sign in to BMC+ first."), {}, false);
        return;
    }
    m_session->withToken(this, [=, this](const QString &token, const QString &problem) {
        if (token.isEmpty()) {
            done(problem, {}, m_session->signedIn());   // still signed in means it only couldn't be reached
            return;
        }
        // Only ever our own two addresses, whatever the path says.
        const bool site = path.startsWith(u"site:"_s);
        QNetworkRequest r(QUrl(site ? m_site + u'/' + path.sliced(5) : api() + u'/' + path));
        r.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        r.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
        r.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
        r.setTransferTimeout(body.size() > 100000 ? 120000 : 30000);   // counted from the last byte that moved
        if (!body.isEmpty())
            r.setHeader(QNetworkRequest::ContentTypeHeader, type);
        if (!site)
            r.setRawHeader("apikey", Session::appKey());
        if (!prefer.isEmpty())
            r.setRawHeader("Prefer", prefer);
        r.setRawHeader("Authorization", "Bearer " + token.toUtf8());
        if (site && method == "GET")   // the site reads the sign-in from its cookie here
            r.setRawHeader("Cookie", "bmc-token=" + token.toUtf8());
        QNetworkReply *reply = m_net.sendCustomRequest(r, method, body);
        if (sent)
            connect(reply, &QNetworkReply::uploadProgress, this, [sent](qint64 bytes, qint64) { sent(bytes); });
        connect(reply, &QNetworkReply::finished, this, [reply, done] {
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QByteArray answer = reply->readAll();
            // An answer that broke off halfway counts as no connection.
            if (status == 0 || (status < 300 && reply->error() != QNetworkReply::NoError))
                done(tr("Can’t reach bmcplus.tv. Check your Wi-Fi and try again."), {}, true);
            else if (status >= 200 && status < 300)
                done({}, answer, false);
            else
                done(explain(status, answer), answer, status >= 500);
        });
    });
}

void Hub::ask(const QString &method, const QString &path, const QString &body, const QJSValue &done, const QString &prefer)
{
    request(method.toLatin1(), path, body.toUtf8(), [this, done, round = m_round](const QString &problem, const QByteArray &answer, bool) {
        if (round == m_round)   // an answer for someone who has signed out is dropped
            call(done, {problem, QString::fromUtf8(answer)});
    }, "application/json", prefer.toLatin1());
}

// ---- Pictures, scripts and downloads ----

void Hub::storePicture(const QString &bucket, const QString &folder, const QString &file, int width, int height, bool cut, const QJSValue &done)
{
    QPointer<Hub> self(this);
    const int round = m_round;
    const bool logo = folder == u"logo"_s;
    QThreadPool::globalInstance()->start([=] {
        QImageReader reader(file);
        reader.setAutoTransform(true);
        QByteArray jpeg;
        QImage img = reader.read();
        if (!img.isNull()) {
            const QSize box(width, height);
            if (cut) {
                img = img.scaled(box, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
                img = img.copy((img.width() - width) / 2, (img.height() - height) / 2, width, height);
            } else if (img.width() > width || img.height() > height)
                img = img.scaled(box, Qt::KeepAspectRatio, Qt::SmoothTransformation);
            if (img.hasAlphaChannel() && !logo) {   // JPEGs have no see-through parts
                QImage flat(img.size(), QImage::Format_RGB32);
                flat.fill(Qt::black);
                for (int y = 0; y < img.height(); ++y)
                    for (int x = 0; x < img.width(); ++x) {
                        const QRgb p = img.pixel(x, y);
                        flat.setPixel(x, y, qRgb(qRed(p) * qAlpha(p) / 255, qGreen(p) * qAlpha(p) / 255, qBlue(p) * qAlpha(p) / 255));
                    }
                img = flat;
            }
            QBuffer out(&jpeg);
            out.open(QIODevice::WriteOnly);
            img.save(&out, logo ? "PNG" : "JPG", logo ? -1 : 85);
        }
        QMetaObject::invokeMethod(qApp, [=] {
            if (!self || round != self->m_round)
                return;
            if (jpeg.isEmpty()) {
                self->call(done, {tr("That picture couldn’t be opened. Use a JPG, PNG or WebP.")});
                return;
            }
            const QString path = (folder.isEmpty() || logo ? QString() : folder + u'/') + newId() + (logo ? u".png"_s : u".jpg"_s);
            self->request("POST", u"storage/v1/object/%1/%2"_s.arg(bucket, path), jpeg, [self, done, path, round](const QString &problem, const QByteArray &, bool) {
                if (self && round == self->m_round)
                    self->call(done, {problem, path});
            }, logo ? "image/png" : "image/jpeg");
        });
    });
}

void Hub::storePdf(const QString &file, const QJSValue &done)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly) || f.size() > kBiggestPdf) {
        call(done, {f.isOpen() ? tr("That PDF is over 25 MB.") : tr("That file couldn’t be opened.")});
        return;
    }
    const QByteArray pdf = f.readAll();
    if (!pdf.startsWith("%PDF-")) {
        call(done, {tr("Scripts have to be PDF files.")});
        return;
    }
    const QString path = m_who + u'/' + newId() + u".pdf"_s;
    request("POST", u"storage/v1/object/scripts/"_s + path, pdf, [this, done, path, round = m_round](const QString &problem, const QByteArray &, bool) {
        if (round == m_round)
            call(done, {problem, path});
    }, "application/pdf");
}

QString Hub::plainName(const QString &name, const QString &fallback)
{
    static const QRegularExpression odd(u"[/\\\\:*?\"<>|\\x{0000}-\\x{001f}\\x{007f}\\x{202a}-\\x{202e}\\x{2066}-\\x{2069}]"_s);
    static const QRegularExpression ends(u"^[.\\s]+|[.\\s]+$"_s);
    QString n = QString(name).remove(odd).remove(ends).left(120);
    return n.isEmpty() ? fallback : n;
}

void Hub::download(const QString &bucket, const QString &path, const QString &name, const QJSValue &done)
{
    request("GET", u"storage/v1/object/authenticated/%1/%2"_s.arg(bucket, path), {}, [=, this, round = m_round](const QString &problem, const QByteArray &file, bool) {
        if (round != m_round)
            return;
        if (!problem.isEmpty()) {
            call(done, {problem});
            return;
        }
        const QDir dir(QStandardPaths::writableLocation(QStandardPaths::DownloadLocation));
        dir.mkpath(u"."_s);
        // It always gets the ending of what is really inside, so nothing downloaded here can pass for a program.
        const QString end = path.section(u'.', -1), whole = plainName(name, u"Script"_s);
        const QString stem = whole.endsWith(u'.' + end, Qt::CaseInsensitive) ? whole.chopped(end.size() + 1) : whole;
        QString to = dir.filePath(stem + u'.' + end);
        for (int n = 2; QFileInfo::exists(to); ++n)
            to = dir.filePath(u"%1 (%2).%3"_s.arg(stem).arg(n).arg(end));
        QSaveFile f(to);
        if (!f.open(QIODevice::WriteOnly) || f.write(file) != file.size() || !f.commit())
            call(done, {tr("It couldn’t be saved. Is there enough room?")});
        else
            call(done, {QString(), to});
    });
}

QString Hub::newId() const { return ::newId(); }

QString Hub::saveText(const QString &name, const QString &text) const
{
    const QDir dir(QStandardPaths::writableLocation(QStandardPaths::DownloadLocation));
    dir.mkpath(u"."_s);
    const QString whole = plainName(name, u"BMC+"_s), stem = whole.section(u'.', 0, -2), end = whole.section(u'.', -1);
    QString to = dir.filePath(whole);
    for (int n = 2; QFileInfo::exists(to); ++n)
        to = dir.filePath(u"%1 (%2).%3"_s.arg(stem).arg(n).arg(end));
    QSaveFile f(to);
    // The mark in front tells spreadsheets that it is UTF-8.
    const QByteArray bytes = "\xEF\xBB\xBF" + text.toUtf8();
    return f.open(QIODevice::WriteOnly) && f.write(bytes) == bytes.size() && f.commit() ? to : QString();
}

void Hub::reach(const QString &service, const QJSValue &done)
{
    static const QHash<QString, QString> all{{u"site"_s, u"https://watch.bmcplus.tv"_s}, {u"video"_s, u"https://video.bmcplus.tv"_s}, {u"live"_s, u"https://live.129-80-75-153.sslip.io"_s}, {u"reelbook"_s, u"https://production.bmcplus.tv"_s}};
    if (!all.contains(service))
        return;
    const bool pretend = m_site.startsWith(u"http://127.0.0.1"_s);
    QNetworkRequest r(QUrl(pretend ? m_site + u"/up/"_s + service : all[service]));
    r.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    r.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    r.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    r.setTransferTimeout(10000);
    QElapsedTimer clock;
    clock.start();
    QNetworkReply *reply = m_net.head(r);
    connect(reply, &QNetworkReply::finished, this, [=, this] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        call(done, {status > 0 && status < 500 ? int(clock.elapsed()) : -1});   // even "not found" means it is there
    });
}

// ---- Videos ----

QVariantList Hub::uploads() const
{
    QVariantList out;
    for (const Upload &u : m_uploads)
        out << QVariantMap{{u"id"_s, u.id}, {u"file"_s, u.file}, {u"name"_s, u.name}, {u"size"_s, u.size}, {u"done"_s, qMin(u.size, u.done + u.inPiece)}, {u"state"_s, u.state}, {u"error"_s, u.error}};
    return out;
}

bool Hub::uploading() const
{
    return std::ranges::any_of(m_uploads, [](const Upload &u) { return u.state != u"done"_s && u.state != u"failed"_s; });
}

Hub::Upload *Hub::find(const QString &id)
{
    for (Upload &u : m_uploads)
        if (u.id == id)
            return &u;
    return nullptr;
}

QString Hub::upload(const QString &file, const QString &folder)
{
    const QFileInfo info(file);
    Upload u;
    u.id = newId();
    u.file = info.absoluteFilePath();
    u.name = info.fileName();
    u.folder = plainName(folder, u"Uploads"_s);
    u.size = info.size();
    u.modified = info.lastModified();
    u.state = u"waiting"_s;
    static const QRegularExpression video(u"\\.(mp4|m4v|mov)$"_s, QRegularExpression::CaseInsensitiveOption);
    if (!info.isFile() || !info.isReadable())
        u.error = tr("That file couldn’t be opened.");
    else if (!video.match(u.name).hasMatch())
        u.error = tr("Only MP4, MOV or M4V videos can be uploaded.");
    else if (u.size <= 0)
        u.error = tr("That video is empty.");
    else if (u.size > kBiggestVideo)
        u.error = tr("That video is too big. 8 GB is the most.");
    if (!u.error.isEmpty())
        u.state = u"failed"_s;
    m_uploads.append(u);
    Q_EMIT uploadsChanged();
    QTimer::singleShot(0, this, &Hub::next);
    return u.id;
}

void Hub::next()
{
    if (std::ranges::any_of(m_uploads, [](const Upload &u) { return u.state == u"sending"_s || u.state == u"offline"_s; }))
        return;
    for (Upload &u : m_uploads)
        if (u.state == u"waiting"_s) {
            u.state = u"sending"_s;
            Q_EMIT uploadsChanged();
            piece(u.id);
            return;
        }
}

void Hub::piece(const QString &id)
{
    Upload *u = find(id);
    if (!u || (u->state != u"sending"_s && u->state != u"offline"_s))
        return;
    if (u->done >= u->size) {
        join(id);
        return;
    }
    QFile f(u->file);
    const QFileInfo info(u->file);
    QByteArray bytes;
    if (info.size() == u->size && info.lastModified() == u->modified && f.open(QIODevice::ReadOnly) && f.seek(u->done))
        bytes = f.read(kPiece);
    if (bytes.size() != qMin(kPiece, u->size - u->done)) {
        stumble(id, tr("The file moved or changed while it was uploading. Upload it again."), false);
        return;
    }
    QUrlQuery q{{u"id"_s, u->id}, {u"size"_s, QString::number(u->size)}, {u"offset"_s, QString::number(u->done)}};
    // Encoded by hand, because QUrlQuery leaves a plus sign alone and the site would read it as a space.
    const auto text = [&q](const QString &k, const QString &v) { q.addQueryItem(k, QString::fromLatin1(QUrl::toPercentEncoding(v))); };
    text(u"name"_s, u->name);
    text(u"folder"_s, u->folder);
    if (!u->upload.isEmpty()) {
        text(u"upload"_s, u->upload);
        text(u"key"_s, u->key);
    }
    request("PUT", u"site:video/library?"_s + q.toString(QUrl::FullyEncoded), bytes, [this, id, size = bytes.size()](const QString &problem, const QByteArray &answer, bool offline) {
        Upload *u = find(id);
        if (!u)
            return;
        u->inPiece = 0;
        if (!problem.isEmpty()) {
            stumble(id, problem, offline);
            return;
        }
        const QJsonObject o = object(answer);
        if (o[u"offset"_s].toInteger() != u->done + size || o[u"upload"_s].toString().isEmpty() || o[u"key"_s].toString().isEmpty()) {
            stumble(id, tr("bmcplus.tv answered in a way this version doesn’t know."), false);
            return;
        }
        u->upload = o[u"upload"_s].toString();
        u->key = o[u"key"_s].toString();
        u->parts.append(o[u"part"_s]);
        u->done += size;
        u->misses = 0;
        u->state = u"sending"_s;
        Q_EMIT uploadsChanged();
        piece(id);
    }, "application/octet-stream", {}, [this, id](qint64 sent) {
        Upload *u = find(id);
        if (!u || u->inPiece == sent)
            return;
        u->inPiece = sent;
        if (m_said.isValid() && m_said.elapsed() < 250)   // a few times a second is plenty for a progress bar
            return;
        m_said.start();
        Q_EMIT uploadsChanged();
    });
}

void Hub::join(const QString &id)
{
    Upload *u = find(id);
    if (!u)
        return;
    request("POST", u"site:video/library"_s, json({{u"upload"_s, u->upload}, {u"key"_s, u->key}, {u"parts"_s, u->parts}}), [this, id](const QString &problem, const QByteArray &, bool offline) {
        if (!find(id))
            return;
        if (problem.isEmpty()) {
            finish(id);
            return;
        }
        // The answer may have been lost after the video was joined, so look before trying again.
        request("GET", u"site:video/library"_s, {}, [this, id, problem, offline](const QString &, const QByteArray &answer, bool alsoOffline) {
            Upload *u = find(id);
            if (!u)
                return;
            const QJsonArray files = object(answer)[u"files"_s].toArray();
            if (std::ranges::any_of(files, [u](const QJsonValue &f) { return f[u"name"_s] == u->key && f[u"size"_s].toInteger() == u->size; }))
                finish(id);
            else
                stumble(id, problem, offline || alsoOffline);
        });
    });
}

void Hub::finish(const QString &id)
{
    Upload *u = find(id);
    u->state = u"done"_s;
    const QString key = u->key;
    Q_EMIT uploadsChanged();
    Q_EMIT uploaded(id, key);
    next();
}

void Hub::stumble(const QString &id, const QString &problem, bool offline)
{
    Upload *u = find(id);
    if (offline && ++u->misses <= kMostMisses) {
        u->state = u"offline"_s;
        QTimer::singleShot(qMin(u->misses, 20) * retryMs, this, [this, id] { piece(id); });
        Q_EMIT uploadsChanged();
        return;
    }
    u->state = u"failed"_s;
    u->error = problem;
    Q_EMIT uploadsChanged();
    Q_EMIT uploadFailed(id);
    next();
}

void Hub::cancelUpload(const QString &id)
{
    Upload *u = find(id);
    if (!u)
        return;
    if (!u->upload.isEmpty() && u->state != u"done"_s)   // the site throws away the pieces it has
        request("DELETE", u"site:video/library?upload=%1&key=%2"_s.arg(QString::fromLatin1(QUrl::toPercentEncoding(u->upload)), QString::fromLatin1(QUrl::toPercentEncoding(u->key))), {},
                [](const QString &, const QByteArray &, bool) {});
    m_uploads.removeIf([&id](const Upload &x) { return x.id == id; });
    Q_EMIT uploadsChanged();
    next();
}

void Hub::retryUpload(const QString &id)
{
    Upload *u = find(id);
    if (!u || u->state != u"failed"_s)
        return;
    const QFileInfo info(u->file);
    if (info.size() != u->size || info.lastModified() != u->modified) {   // a different file now: from the start
        u->size = info.size();
        u->modified = info.lastModified();
        u->done = 0;
        u->upload.clear();
        u->key.clear();
        u->parts = {};
    }
    u->misses = 0;
    u->error.clear();
    u->state = u"waiting"_s;
    Q_EMIT uploadsChanged();
    next();
}

void Hub::clearUploads()
{
    m_uploads.removeIf([](const Upload &u) { return u.state == u"done"_s || u.state == u"failed"_s; });
    Q_EMIT uploadsChanged();
}

void Hub::videoLength(const QString &file, const QJSValue &done)
{
    auto *p = new QProcess(this);
    auto end = [=, this] { p->deleteLater(); call(done, {qMax(0, qRound(p->readAllStandardOutput().trimmed().toDouble()))}); };
    connect(p, &QProcess::finished, this, end);
    connect(p, &QProcess::errorOccurred, this, [=](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) end(); });
    QTimer::singleShot(20000, p, &QProcess::kill);
    p->start(u"ffprobe"_s, {u"-v"_s, u"error"_s, u"-protocol_whitelist"_s, u"file"_s, u"-show_entries"_s, u"format=duration"_s, u"-of"_s, u"csv=p=0"_s, u"file:"_s + file});
}

void Hub::videoFrame(const QString &file, double second, const QJSValue &done)
{
    static QTemporaryDir room;
    const QString to = room.filePath(newId() + u".jpg"_s);
    auto *p = new QProcess(this);
    auto end = [=, this] { p->deleteLater(); call(done, {QFileInfo(to).size() > 0 ? to : QString()}); };
    connect(p, &QProcess::finished, this, end);
    connect(p, &QProcess::errorOccurred, this, [=](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) end(); });
    QTimer::singleShot(30000, p, &QProcess::kill);
    p->start(u"ffmpeg"_s, {u"-v"_s, u"error"_s, u"-protocol_whitelist"_s, u"file"_s, u"-ss"_s, QString::number(second, 'f', 2), u"-i"_s, u"file:"_s + file,
                           u"-frames:v"_s, u"1"_s, u"-vf"_s, u"scale=1920:-2:force_original_aspect_ratio=decrease"_s, u"-q:v"_s, u"3"_s, to});
}

qint64 Hub::fileSize(const QString &file) const { return QFileInfo(file).size(); }

QString Hub::setUpObs(const QString &streamKey) const
{
    const QString key = streamKey.trimmed();
    if (key.isEmpty())
        return tr("Type the stream key first.");
    const QDir dir(QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + u"/obs-studio/basic/profiles/BMC"_s);
    if (!dir.mkpath(u"."_s))
        return tr("The OBS profile couldn’t be saved.");
    // Live needs H.264 without B-frames, or viewers see no picture. A laptop with few cores sends 720p.
    const bool light = QThread::idealThreadCount() <= 4;
    if (!dir.exists(u"basic.ini"_s)) {
        QSaveFile ini(dir.filePath(u"basic.ini"_s));
        if (!ini.open(QIODevice::WriteOnly))
            return tr("The OBS profile couldn’t be saved.");
        ini.write(QStringLiteral("[General]\nName=BMC+\n\n[Output]\nMode=Simple\n\n[SimpleOutput]\nVBitrate=%1\nABitrate=160\nStreamEncoder=x264\nPreset=veryfast\nUseAdvanced=true\nx264Settings=bframes=0\n\n"
                                 "[Video]\nBaseCX=1920\nBaseCY=1080\nOutputCX=%2\nOutputCY=%3\nFPSType=0\nFPSCommon=30\n")
                      .arg(light ? 3500 : 5000).arg(light ? 1280 : 1920).arg(light ? 720 : 1080).toUtf8());
        if (!ini.commit())
            return tr("The OBS profile couldn’t be saved.");
    }
    QSaveFile service(dir.filePath(u"service.json"_s));
    if (!service.open(QIODevice::WriteOnly))
        return tr("The OBS profile couldn’t be saved.");
    service.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    service.write(json({{u"type"_s, u"rtmp_custom"_s},
                        {u"settings"_s, QJsonObject{{u"server"_s, u"rtmp://129.80.75.153:1935"_s}, {u"use_auth"_s, false},
                                                    {u"key"_s, u"studio?user=bmc&pass="_s + QString::fromLatin1(QUrl::toPercentEncoding(key))}}}}));
    return service.commit() ? QString() : tr("The OBS profile couldn’t be saved.");
}
