#include "machine.h"
#include "prefs.h"
#include "run.h"
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QSysInfo>
#include <QTimeZone>

using namespace Qt::StringLiterals;

namespace {
QString slurp(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.read(65536)).trimmed() : QString();
}
QString picked(const QString &line)   // "none [mq-deadline] bfq" -> "mq-deadline"
{
    static const QRegularExpression re(u"\\[([^\\]]+)\\]"_s);
    return re.match(line).captured(1);
}
QString drive()
{
    for (const char *n : {"nvme0n1", "mmcblk0", "sda", "vda", "mmcblk1"})
        if (const QString p = u"/sys/block/%1/queue/scheduler"_s.arg(QLatin1StringView(n)); QFile::exists(p))
            return p;
    return {};
}
QString battery()
{
    for (const QString &b : QDir(u"/sys/class/power_supply"_s).entryList({u"BAT*"_s}))
        if (QFile::exists(u"/sys/class/power_supply/"_s + b + u"/charge_control_end_threshold"_s))
            return u"/sys/class/power_supply/"_s + b + u"/charge_control_end_threshold"_s;
    return {};
}
QString keyFile() { return QDir::homePath() + u"/.ssh/authorized_keys"_s; }
constexpr int kUndos = 20;
}

Machine::Machine(Prefs *prefs, const QString &file, QObject *parent)
    : QObject(parent), m_prefs(prefs), m_file(file.isEmpty() ? u"/var/lib/bmcplus/settings/tuning"_s : file)
{
    refresh();
}

bool Machine::fits(const QString &key, const QString &v)
{
    // The same list is in /usr/lib/bmcplus/tune, which has the last word.
    bool number = false;
    const int n = v.toInt(&number);
    if (key == u"swap")
        return number && n >= 0 && n <= 200;
    if (key == u"floor")
        return number && n >= 5 && n <= 80;
    if (key == u"charge")
        return number && n >= 50 && n <= 100;
    if (key == u"disk")
        return QStringList{u"none"_s, u"mq-deadline"_s, u"bfq"_s, u"kyber"_s}.contains(v);
    if (key == u"pages")
        return QStringList{u"always"_s, u"madvise"_s, u"never"_s}.contains(v);
    if (key == u"ssh" || key == u"ntp")
        return v == u"on" || v == u"off";
    if (key == u"zone") {
        static const QRegularExpression re(u"^[A-Za-z]+(/[A-Za-z0-9_+-]+){0,2}$"_s);
        return v.size() < 60 && re.match(v).hasMatch() && QTimeZone::isTimeZoneIdAvailable(v.toLatin1());
    }
    if (key == u"host") {
        static const QRegularExpression re(u"^[a-z0-9]([a-z0-9-]{0,30}[a-z0-9])?$"_s);
        return re.match(v).hasMatch();
    }
    return false;
}

QVariantMap Machine::read(const QString &text)
{
    QVariantMap out;
    for (const QString &line : text.split(u'\n', Qt::SkipEmptyParts))
        if (const QString k = line.section(u'=', 0, 0), v = line.section(u'=', 1); fits(k, v))
            out[k] = v;
    return out;
}

QString Machine::write(const QVariantMap &words)
{
    QString out;
    for (auto it = words.begin(); it != words.end(); ++it)
        if (fits(it.key(), it->toString()))
            out += it.key() + u'=' + it->toString() + u'\n';
    return out;
}

void Machine::refresh()
{
    m_set = read(slurp(m_file));
    const QString disk = slurp(drive()), cap = battery(), pages = slurp(u"/sys/kernel/mm/transparent_hugepage/enabled"_s);
    m_now = {{u"swap"_s, slurp(u"/proc/sys/vm/swappiness"_s)}, {u"disk"_s, picked(disk)}, {u"pages"_s, picked(pages)}, {u"charge"_s, cap.isEmpty() ? QString() : slurp(cap)},
             {u"floor"_s, slurp(u"/sys/devices/system/cpu/intel_pstate/min_perf_pct"_s)}, {u"host"_s, QSysInfo::machineHostName()}, {u"zone"_s, zone()},
             {u"kernel"_s, QSysInfo::kernelVersion()}, {u"up"_s, slurp(u"/proc/uptime"_s).section(u'.', 0, 0)}, {u"start"_s, slurp(u"/proc/cmdline"_s)}};
    QString disks = disk;
    disks.remove(u'[').remove(u']');
    m_can = {{u"disk"_s, disks.split(u' ', Qt::SkipEmptyParts)}, {u"pages"_s, !pages.isEmpty()}, {u"charge"_s, !cap.isEmpty()},
             {u"floor"_s, QFile::exists(u"/sys/devices/system/cpu/intel_pstate/min_perf_pct"_s)}, {u"write"_s, QFileInfo(QFileInfo(m_file).path()).isWritable()},
             {u"ssh"_s, QFile::exists(u"/usr/sbin/sshd"_s)}};
    Q_EMIT changed();
}

QString Machine::put(const QVariantMap &words)
{
    QSaveFile f(m_file);
    if (!f.open(QIODevice::WriteOnly) || f.write(write(words).toUtf8()) < 0 || !f.commit())
        return tr("It couldn’t be saved. Restart and try again.");
    m_set = words;
    Q_EMIT changed();
    QTimer::singleShot(1200, this, &Machine::refresh);   // by then it has been applied
    return {};
}

QString Machine::choose(const QString &key, const QString &value, const QString &what)
{
    if (!value.isEmpty() && !fits(key, value))
        return key == u"host" ? tr("Use small letters, numbers and dashes.") : tr("That value can’t be used.");
    if (m_set.value(key).toString() == value)
        return {};
    if (!what.isEmpty())
        keep(what);
    QVariantMap words = m_set;
    value.isEmpty() ? (void)words.remove(key) : (void)words.insert(key, value);
    return put(words);
}

void Machine::keep(const QString &what)
{
    QStringList all = m_prefs->value(u"undo"_s).toStringList();
    all.prepend(QString::fromUtf8(QJsonDocument(QJsonObject{{u"at"_s, QDateTime::currentMSecsSinceEpoch()}, {u"what"_s, what}, {u"words"_s, write(m_set)}}).toJson(QJsonDocument::Compact)));
    all = all.mid(0, kUndos);
    m_prefs->put(u"undo"_s, all);
}

void Machine::mark(const QString &what) { keep(what); Q_EMIT changed(); }

QVariantList Machine::undos() const
{
    QVariantList out;
    for (const QString &s : m_prefs->value(u"undo"_s).toStringList()) {
        const QJsonObject o = QJsonDocument::fromJson(s.toUtf8()).object();
        out << QVariantMap{{u"at"_s, o[u"at"].toDouble()}, {u"what"_s, o[u"what"].toString()}};
    }
    return out;
}

void Machine::undo(int i)
{
    QStringList all = m_prefs->value(u"undo"_s).toStringList();
    if (i < 0 || i >= all.size())
        return;
    const QVariantMap words = read(QJsonDocument::fromJson(all[i].toUtf8()).object()[u"words"].toString());
    all = all.mid(i + 1);
    m_prefs->put(u"undo"_s, all);
    if (const QString p = put(words); !p.isEmpty())
        Q_EMIT failed(p);
}

bool Machine::skipped() const { return QFile::exists(u"/run/bmcplus/tuning-skipped"_s); }

QStringList Machine::zones() const
{
    QStringList out;
    for (const QByteArray &z : QTimeZone::availableTimeZoneIds())
        if (const QString s = QString::fromLatin1(z); s.contains(u'/') && !s.startsWith(u"Etc/") && !s.startsWith(u"SystemV/") && fits(u"zone"_s, s))
            out << s;
    out.sort();
    return out;
}

QString Machine::zone() const
{
    const QString real = QFileInfo(u"/etc/localtime"_s).symLinkTarget();
    return real.contains(u"zoneinfo/") ? real.section(u"zoneinfo/"_s, 1) : QString::fromLatin1(QTimeZone::systemTimeZoneId());
}

void Machine::setClock(const QString &iso)
{
    const QDateTime t = QDateTime::fromString(iso, u"yyyy-MM-dd HH:mm"_s);
    if (!t.isValid()) {
        Q_EMIT failed(tr("Type the date and time like 2026-12-31 18:30."));
        return;
    }
    Run::start(this, u"timedatectl"_s, {u"set-time"_s, t.toString(u"yyyy-MM-dd HH:mm:ss"_s)}, [this](int code, const QString &) { if (code) Q_EMIT failed(tr("The clock couldn’t be set.")); });
}

const QStringList &Machine::helpers()
{
    // Nothing here that the lock, the desktop or the drive's safety depends on. The list is in the polkit rule as well.
    static const QStringList all{u"bluetooth.service"_s, u"cups.service"_s, u"avahi-daemon.service"_s, u"systemd-timesyncd.service"_s, u"NetworkManager.service"_s, u"ssh.service"_s, u"udisks2.service"_s};
    return all;
}

void Machine::readServices(bool mine)
{
    QStringList args{u"list-units"_s, u"--type=service"_s, u"--all"_s, u"--output=json"_s, u"--no-pager"_s};
    if (mine)
        args.prepend(u"--user"_s);
    Run::start(this, u"systemctl"_s, args, [this, mine](int, const QString &out) {
        m_services.clear();
        for (const QJsonValue &v : QJsonDocument::fromJson(out.toUtf8()).array()) {
            const QJsonObject o = v.toObject();
            const QString unit = o[u"unit"].toString(), state = o[u"active"].toString();
            if (o[u"load"].toString() == u"not-found" || (state == u"inactive" && !helpers().contains(unit)))
                continue;
            m_services << QVariantMap{{u"unit"_s, unit}, {u"name"_s, o[u"description"].toString()}, {u"state"_s, state}, {u"sub"_s, o[u"sub"].toString()}, {u"mine"_s, mine},
                                      {u"can"_s, mine ? !unit.startsWith(u"dbus") : helpers().contains(unit)}};
        }
        std::stable_sort(m_services.begin(), m_services.end(), [](const QVariant &a, const QVariant &b) {
            const auto rank = [](const QVariantMap &m) { return m[u"state"_s] == u"failed"_s ? 0 : m[u"can"_s].toBool() ? 1 : 2; };
            return rank(a.toMap()) < rank(b.toMap());
        });
        Q_EMIT servicesChanged();
    });
}

void Machine::service(const QString &unit, const QString &verb, bool mine)
{
    static const QRegularExpression name(u"^[A-Za-z0-9@:_.\\\\-]+\\.service$"_s);
    if (!QStringList{u"start"_s, u"stop"_s, u"restart"_s}.contains(verb) || !name.match(unit).hasMatch() || (!mine && !helpers().contains(unit)))
        return;
    QStringList args{verb, u"--no-ask-password"_s, u"--"_s, unit};
    if (mine)
        args.prepend(u"--user"_s);
    Run::start(this, u"systemctl"_s, args, [this, mine, unit](int code, const QString &) {
        if (code)
            Q_EMIT failed(tr("%1 didn’t do that.").arg(unit));
        readServices(mine);
    });
}

QVariantList Machine::readJournal(const QByteArray &lines)
{
    QVariantList out;
    for (const QByteArray &line : lines.split('\n')) {
        const QJsonObject o = QJsonDocument::fromJson(line).object();
        if (o.isEmpty())
            continue;
        const QJsonValue m = o[u"MESSAGE"];
        QString text = m.toString();
        if (m.isArray()) {   // the journal sends anything unusual as numbers
            QByteArray raw;
            for (const QJsonValue &b : m.toArray())
                raw += char(b.toInt());
            text = QString::fromUtf8(raw);
        }
        out << QVariantMap{{u"at"_s, o[u"__REALTIME_TIMESTAMP"].toString().toDouble() / 1000}, {u"who"_s, o[u"SYSLOG_IDENTIFIER"].toString(o[u"_COMM"].toString())},
                           {u"text"_s, text.left(2000)}, {u"level"_s, o[u"PRIORITY"].toString(u"6"_s).toInt()}};
    }
    return out;
}

void Machine::readLogs(const QString &level, const QString &who, bool kernel)
{
    static const QRegularExpression plain(u"^[A-Za-z0-9_.@-]{1,80}$"_s);
    QStringList args{u"-b"_s, u"-r"_s, u"-n"_s, u"400"_s, u"-o"_s, u"json"_s, u"--no-pager"_s, u"-q"_s};
    if (QStringList{u"err"_s, u"warning"_s}.contains(level))
        args << u"-p"_s << level;
    if (kernel)
        args << u"-k"_s;
    else if (plain.match(who).hasMatch())
        args << u"-t"_s << who;
    Run::start(this, u"journalctl"_s, args, [this](int, const QString &out) { m_logs = readJournal(out.toUtf8()); Q_EMIT logsChanged(); });
}

QString Machine::saveLogs()
{
    const QString path = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + u"/bmcOS log %1.txt"_s.arg(QDateTime::currentDateTime().toString(u"yyyy-MM-dd HH.mm"_s));
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return {};
    for (qsizetype i = m_logs.size() - 1; i >= 0; --i) {
        const QVariantMap m = m_logs[i].toMap();
        f.write(u"%1  %2  %3\n"_s.arg(QDateTime::fromMSecsSinceEpoch(qint64(m[u"at"_s].toDouble())).toString(Qt::ISODate), m[u"who"_s].toString(), m[u"text"_s].toString()).toUtf8());
    }
    return f.commit() ? path : QString();
}

void Machine::readStart()
{
    Run::start(this, u"systemd-analyze"_s, {u"time"_s, u"--no-pager"_s}, [this](int code, const QString &out) {
        m_startTime = code ? QString() : out.section(u'\n', 0, 0).section(u" = "_s, 1).trimmed();
        Q_EMIT slowChanged();
    });
    Run::start(this, u"systemd-analyze"_s, {u"blame"_s, u"--no-pager"_s}, [this](int code, const QString &out) {
        m_slow.clear();
        static const QRegularExpression re(u"^\\s*((?:\\d+min )?[\\d.]+m?s)\\s+(\\S+)"_s, QRegularExpression::MultilineOption);
        for (auto it = re.globalMatch(out); !code && it.hasNext() && m_slow.size() < 12;) {
            const auto m = it.next();
            m_slow << QVariantMap{{u"time"_s, m.captured(1)}, {u"name"_s, m.captured(2)}};
        }
        Q_EMIT slowChanged();
    });
}

bool Machine::isKey(const QString &line)
{
    // Only a plain public key: no options in front, which could run a program.
    static const QRegularExpression re(u"^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\\.com) [A-Za-z0-9+/]{60,2000}={0,3}( [^\\r\\n]{0,200})?$"_s);
    return re.match(line).hasMatch();
}

QStringList Machine::keys() const
{
    QStringList out;
    for (const QString &l : slurp(keyFile()).split(u'\n', Qt::SkipEmptyParts))
        out << (l.section(u' ', 2).isEmpty() ? l.left(28) + u'…' : l.section(u' ', 2));
    return out;
}

QString Machine::addKey(const QString &raw)
{
    const QString line = raw.trimmed();
    if (!isKey(line))
        return tr("Paste one public key. It starts with ssh-ed25519 or ssh-rsa.");
    QDir home(QDir::homePath());
    home.mkpath(u".ssh"_s);
    QFile::setPermissions(home.filePath(u".ssh"_s), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    const QString before = slurp(keyFile());
    if (before.split(u'\n').contains(line))
        return {};
    QSaveFile f(keyFile());
    if (!f.open(QIODevice::WriteOnly))
        return tr("The key couldn’t be saved.");
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write((before.isEmpty() ? line : before + u'\n' + line).toUtf8() + '\n');
    f.commit();
    Q_EMIT changed();
    return {};
}

void Machine::dropKey(int i)
{
    QStringList all = slurp(keyFile()).split(u'\n', Qt::SkipEmptyParts);
    if (i < 0 || i >= all.size())
        return;
    all.removeAt(i);
    QSaveFile f(keyFile());
    if (f.open(QIODevice::WriteOnly)) {
        f.write(all.join(u'\n').toUtf8() + '\n');
        f.commit();
    }
    Q_EMIT changed();
}
