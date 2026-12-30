#include "printers.h"
#include "run.h"
#include <QRegularExpression>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace {
bool isId(const QString &id)
{
    static const QRegularExpression re(u"^[A-Za-z0-9_]{1,100}$"_s);
    return re.match(id).hasMatch();
}
}

bool Printers::available() { return !QStandardPaths::findExecutable(u"lpstat"_s).isEmpty(); }

bool Printers::isUri(const QString &u)
{
    static const QRegularExpression re(u"^(ipps?|dnssd|usb|socket)://[A-Za-z0-9%._~:/?=&@+\\[\\]()-]{1,400}$"_s);
    return re.match(u).hasMatch();
}

QString Printers::idFrom(const QString &name)
{
    static const QRegularExpression other(u"[^A-Za-z0-9]+"_s);
    QString id = name;
    id.replace(other, u"_"_s);
    while (id.startsWith(u'_'))
        id.remove(0, 1);
    while (id.endsWith(u'_'))
        id.chop(1);
    return id.isEmpty() ? u"Printer"_s : id.left(60);
}

QVariantList Printers::readList(const QString &text, const QString &jobs)
{
    // lpstat -p -d: "printer NAME is idle.  enabled since …", "system default destination: NAME"
    static const QRegularExpression one(u"^printer (\\S+) (.*)$"_s, QRegularExpression::MultilineOption), usual(u"^system default destination: (\\S+)"_s, QRegularExpression::MultilineOption);
    const QString now = usual.match(text).captured(1);
    QVariantList out;
    for (auto it = one.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        const QString id = m.captured(1), rest = m.captured(2);
        int waiting = 0;
        for (const QString &l : jobs.split(u'\n', Qt::SkipEmptyParts))
            waiting += l.section(u' ', 0, 0).section(u'-', 0, -2) == id;
        out << QVariantMap{{u"id"_s, id}, {u"name"_s, QString(id).replace(u'_', u' ')}, {u"now"_s, id == now},
                           {u"state"_s, rest.contains(u"disabled") ? tr("Paused") : rest.contains(u"now printing") ? tr("Printing") : tr("Ready")}, {u"jobs"_s, waiting}};
    }
    return out;
}

QVariantList Printers::readNearby(const QString &text)
{
    // lpinfo -l -v gives blocks: "Device: uri = …", "        class = …", "        info = …"
    QVariantList out;
    QString uri;
    for (const QString &raw : text.split(u'\n')) {
        const QString l = raw.trimmed();
        if (l.startsWith(u"Device: uri = "))
            uri = l.mid(14);
        else if (l.startsWith(u"info = ") && isUri(uri)) {
            const QString name = l.mid(7).trimmed();
            const bool twice = std::any_of(out.begin(), out.end(), [&](const QVariant &v) { return v.toMap()[u"name"_s] == name; });
            if (!twice && !name.isEmpty())
                out << QVariantMap{{u"uri"_s, uri}, {u"name"_s, name}};
            uri.clear();
        }
    }
    return out;
}

void Printers::refresh()
{
    if (!available())
        return;
    Run::start(this, u"lpstat"_s, {u"-p"_s, u"-d"_s}, [this](int, const QString &out) {
        Run::start(this, u"lpstat"_s, {u"-o"_s}, [this, out](int, const QString &jobs) { m_list = readList(out, jobs); Q_EMIT changed(); });
    });
}

void Printers::look()
{
    if (m_looking || !available())
        return;
    m_looking = true;
    m_problem.clear();
    Q_EMIT changed();
    Run::start(this, u"lpinfo"_s, {u"--timeout"_s, u"8"_s, u"-l"_s, u"-v"_s}, [this](int code, const QString &out) {
        m_looking = false;
        m_nearby = code ? QVariantList() : readNearby(out);
        if (code)
            m_problem = tr("Printing isn’t running. Turn on cups.service in Developer tools, or restart.");
        Q_EMIT changed();
    }, {}, 30000);
}

void Printers::add(const QString &uri, const QString &name)
{
    if (!isUri(uri))
        return;
    m_problem.clear();
    m_looking = true;
    Q_EMIT changed();
    const QString id = idFrom(name);
    Run::start(this, u"lpadmin"_s, {u"-p"_s, id, u"-E"_s, u"-v"_s, uri, u"-m"_s, u"everywhere"_s}, [this, id](int code, const QString &) {
        m_looking = false;
        if (code)
            m_problem = tr("That printer didn’t answer, or it’s an older kind that needs its maker’s driver.");
        else if (m_list.isEmpty())
            use(id);
        Q_EMIT changed();
        refresh();
    }, {}, 60000);
}

void Printers::addAddress(const QString &raw)
{
    static const QRegularExpression re(u"^[A-Za-z0-9.:_-]{1,100}$"_s);
    const QString a = raw.trimmed();
    if (!re.match(a).hasMatch()) {
        m_problem = tr("Type the printer’s address, such as 192.168.1.50.");
        Q_EMIT changed();
        return;
    }
    add(u"ipp://%1/ipp/print"_s.arg(a), tr("Printer") + u' ' + a);
}

void Printers::remove(const QString &id) { if (isId(id)) Run::start(this, u"lpadmin"_s, {u"-x"_s, id}, [this](int, const QString &) { refresh(); }); }
void Printers::use(const QString &id) { if (isId(id)) Run::start(this, u"lpadmin"_s, {u"-d"_s, id}, [this](int, const QString &) { refresh(); }); }
void Printers::clear(const QString &id) { if (isId(id)) Run::start(this, u"cancel"_s, {u"-a"_s, id}, [this](int, const QString &) { refresh(); }); }

void Printers::testPage(const QString &id)
{
    if (isId(id))
        Run::start(this, u"lp"_s, {u"-d"_s, id, u"/usr/share/bmcplus/test-page.pdf"_s}, [this](int code, const QString &) {
            m_problem = code ? tr("The test page couldn’t be sent.") : QString();
            Q_EMIT changed();
            refresh();
        });
}
