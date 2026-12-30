#include "mailtext.h"
#include <QHash>
#include <QRegularExpression>
#include <QSet>
#include <QTextDocumentFragment>
#include <QUrl>

using namespace Qt::StringLiterals;

namespace {
// Everything inside these is thrown away, up to the closing tag.
const QSet<QString> kDrop{u"script"_s, u"style"_s, u"title"_s, u"head"_s, u"noscript"_s, u"iframe"_s, u"object"_s, u"svg"_s, u"math"_s, u"template"_s,
                          u"textarea"_s, u"select"_s, u"xmp"_s, u"noembed"_s, u"noframes"_s, u"audio"_s, u"video"_s, u"canvas"_s, u"applet"_s, u"frameset"_s};
// Inside these a "<" is not a tag.
const QSet<QString> kRaw{u"script"_s, u"style"_s, u"title"_s, u"textarea"_s, u"xmp"_s, u"noembed"_s, u"noframes"_s, u"iframe"_s, u"noscript"_s};
const QSet<QString> kInline{u"b"_s, u"strong"_s, u"i"_s, u"em"_s, u"u"_s, u"s"_s, u"strike"_s, u"del"_s, u"code"_s, u"sub"_s, u"sup"_s};
const QSet<QString> kBlock{u"h1"_s, u"h2"_s, u"h3"_s, u"h4"_s, u"h5"_s, u"h6"_s, u"ul"_s, u"ol"_s, u"li"_s, u"blockquote"_s, u"pre"_s};
// Only their shape is kept: each starts a line of its own.
const QSet<QString> kLine{u"p"_s, u"div"_s, u"tr"_s, u"table"_s, u"center"_s, u"section"_s, u"article"_s, u"header"_s, u"footer"_s, u"main"_s, u"dl"_s, u"dt"_s, u"dd"_s,
                          u"address"_s, u"figure"_s, u"figcaption"_s, u"caption"_s, u"form"_s, u"fieldset"_s, u"details"_s, u"summary"_s, u"hr"_s, u"nav"_s, u"aside"_s};
constexpr qsizetype kLongest = 1500000;

QString decoded(const QString &s) { return s.contains(u'&') ? QTextDocumentFragment::fromHtml(s.toHtmlEscaped().replace(u"&amp;"_s, u"&"_s)).toPlainText() : s; }

QString safeLink(const QString &raw)
{
    QString s = decoded(raw);
    s.removeIf([](QChar c) { return c < u' ' || c == u'\x7f'; });
    const QUrl u(s.trimmed(), QUrl::StrictMode);
    const QUrl v = u.isValid() ? u : QUrl(s.trimmed());
    static const QStringList ok{u"http"_s, u"https"_s, u"mailto"_s};
    if (!v.isValid() || !ok.contains(v.scheme().toLower()) || (v.scheme() != "mailto"_L1 && v.host().isEmpty()))
        return {};
    return QString::fromUtf8(v.toEncoded());
}

struct Tag {
    QString name;
    bool closing = false, alone = false;
    QHash<QString, QString> has;
    qsizetype end = 0;          // just after it
};

// `at` is on a "<" that starts a tag.
Tag readTag(const QString &h, qsizetype at)
{
    Tag t;
    qsizetype i = at + 1;
    const qsizetype n = h.size();
    if (i < n && h[i] == u'/') {
        t.closing = true;
        ++i;
    }
    const qsizetype from = i;
    while (i < n && (h[i].isLetterOrNumber() || h[i] == u':' || h[i] == u'-'))
        ++i;
    t.name = h.mid(from, i - from).toLower();
    while (i < n && h[i] != u'>') {
        if (h[i].isSpace() || h[i] == u'/') {
            t.alone = h[i] == u'/';
            ++i;
            continue;
        }
        const qsizetype k = i;
        while (i < n && !h[i].isSpace() && h[i] != u'=' && h[i] != u'>' && h[i] != u'/')
            ++i;
        const QString key = h.mid(k, i - k).toLower();
        while (i < n && h[i].isSpace())
            ++i;
        QString value;
        if (i < n && h[i] == u'=') {
            ++i;
            while (i < n && h[i].isSpace())
                ++i;
            if (i < n && (h[i] == u'"' || h[i] == u'\'')) {
                const QChar q = h[i++];
                const qsizetype v = i;
                while (i < n && h[i] != q)
                    ++i;
                value = h.mid(v, i - v);
                ++i;
            } else {
                const qsizetype v = i;
                while (i < n && !h[i].isSpace() && h[i] != u'>')
                    ++i;
                value = h.mid(v, i - v);
            }
        }
        if (!key.isEmpty() && !t.has.contains(key))
            t.has[key] = value;
        else if (i == k)
            ++i;
        t.alone = false;
    }
    t.end = std::min(n, i + 1);
    return t;
}
}

MailText::Shown MailText::fromHtml(const QString &whole)
{
    const QString h = whole.left(kLongest);
    Shown r;
    QString &out = r.html;
    out.reserve(h.size() / 2);
    QStringList open;           // what has to be closed again
    int links = 0, pre = 0;
    bool fresh = true;          // at the start of a line
    int blank = 0;
    const auto newLine = [&](bool gap) {
        if (!fresh) {
            out += u"<br/>"_s;
            fresh = true;
            blank = 0;
        }
        if (gap && blank == 0 && !out.isEmpty()) {
            out += u"<br/>"_s;
            blank = 1;
        }
    };
    qsizetype i = 0;
    const qsizetype n = h.size();
    while (i < n) {
        const QChar c = h[i];
        if (c != u'<') {
            const qsizetype next = h.indexOf(u'<', i);
            QString t = h.mid(i, (next < 0 ? n : next) - i);
            i = next < 0 ? n : next;
            if (!pre) {
                static const QRegularExpression spaces(u"[ \\t\\r\\n\\f]+"_s);
                t.replace(spaces, u" "_s);
                if (fresh && t.startsWith(u' '))
                    t.remove(0, 1);
            }
            // Letters nobody sees, which newsletters use as filler.
            t.removeIf([](QChar x) { return x == QChar(0) || x == QChar(0x200b) || x == QChar(0x200c) || x == QChar(0x200d) || x == QChar(0x034f) || x == QChar(0xfeff) || x == QChar(0x00ad); });
            if (t.isEmpty())
                continue;
            t.replace(u'>', u"&gt;"_s).replace(u'"', u"&quot;"_s);
            out += t;
            if (!QStringView(t).trimmed().isEmpty() && t != "&nbsp;"_L1) {
                fresh = false;
                blank = 0;
            }
            continue;
        }
        if (h.mid(i, 4) == "<!--"_L1) {
            const qsizetype e = h.indexOf(u"-->"_s, i + 4);
            i = e < 0 ? n : e + 3;
            continue;
        }
        if (i + 1 < n && (h[i + 1] == u'!' || h[i + 1] == u'?')) {
            const qsizetype e = h.indexOf(u'>', i);
            i = e < 0 ? n : e + 1;
            continue;
        }
        if (i + 1 >= n || !(h[i + 1].isLetter() || (h[i + 1] == u'/' && i + 2 < n && h[i + 2].isLetter()))) {
            out += u"&lt;"_s;
            fresh = false;
            ++i;
            continue;
        }
        const Tag t = readTag(h, i);
        i = t.end;
        if (!t.closing) {
            QString style = t.has.value(u"style"_s).toLower();
            style.remove(u' ');
            static const QSet<QString> empty{u"br"_s, u"img"_s, u"hr"_s, u"input"_s, u"meta"_s, u"link"_s, u"area"_s, u"base"_s, u"col"_s, u"embed"_s, u"source"_s, u"track"_s, u"wbr"_s};
            const bool hidden = style.contains(u"display:none"_s) || style.contains(u"visibility:hidden"_s) || t.has.contains(u"hidden"_s);
            if (kDrop.contains(t.name) || (hidden && !empty.contains(t.name))) {
                if (t.alone && t.name == "svg"_L1)
                    continue;
                if (kRaw.contains(t.name)) {
                    const qsizetype e = h.indexOf(u"</"_s + t.name, i, Qt::CaseInsensitive);
                    i = e < 0 ? n : readTag(h, e).end;
                    continue;
                }
                for (int deep = 1; deep > 0 && i < n;) {
                    const qsizetype e = h.indexOf(u'<', i);
                    if (e < 0) {
                        i = n;
                        break;
                    }
                    if (e + 1 < n && !h[e + 1].isLetter() && h[e + 1] != u'/') {
                        const qsizetype skip = h.mid(e, 4) == "<!--"_L1 ? h.indexOf(u"-->"_s, e) : e;
                        i = skip < 0 ? n : skip + 1;
                        continue;
                    }
                    const Tag in = readTag(h, e);
                    i = in.end;
                    if (!in.closing && kRaw.contains(in.name)) {
                        const qsizetype x = h.indexOf(u"</"_s + in.name, i, Qt::CaseInsensitive);
                        i = x < 0 ? n : readTag(h, x).end;
                        if (in.name != t.name)
                            continue;
                        --deep;
                    } else if (in.name == t.name) {
                        deep += in.closing ? -1 : 1;
                    } else if (in.closing && t.name == "head"_L1 && in.name == "html"_L1) {
                        break;
                    }
                    if (t.name == "head"_L1 && !in.closing && in.name == "body"_L1)
                        break;
                }
                continue;
            }
        }
        if (t.name == "br"_L1) {
            out += u"<br/>"_s;
            if (fresh)
                blank = 1;
            fresh = true;
        } else if (t.name == "img"_L1) {
            const QString src = t.has.value(u"src"_s).trimmed();
            // One-point pictures are only there to tell the sender it was opened.
            const bool tiny = t.has.value(u"width"_s) == "1"_L1 || t.has.value(u"height"_s) == "1"_L1 || t.has.value(u"width"_s) == "0"_L1;
            r.pictures |= !src.isEmpty() && !tiny;
            const QString alt = decoded(t.has.value(u"alt"_s)).simplified().left(120);
            if (!alt.isEmpty() && !tiny) {
                out += alt.toHtmlEscaped() + u' ';
                fresh = false;
                blank = 0;
            }
        } else if (t.name == "a"_L1) {
            if (t.closing) {
                if (links > 0) {
                    out += u"</a>"_s;
                    --links;
                }
            } else {
                if (links > 0) {
                    out += u"</a>"_s;
                    --links;
                }
                const QString to = safeLink(t.has.value(u"href"_s));
                if (!to.isEmpty()) {
                    out += u"<a href=\""_s + to.toHtmlEscaped() + u"\">"_s;
                    ++links;
                }
            }
        } else if (t.name == "td"_L1 || t.name == "th"_L1) {
            if (t.closing && !fresh)
                out += u" &nbsp; "_s;
        } else if (kLine.contains(t.name)) {
            newLine(t.name == "p"_L1 || t.name == "hr"_L1 || (t.name == "table"_L1 && t.closing));
        } else if (kInline.contains(t.name) || kBlock.contains(t.name)) {
            if (t.closing) {
                // Close what was left open inside it, too, so nothing leaks out.
                const qsizetype at = open.lastIndexOf(t.name);
                if (at < 0)
                    continue;
                while (open.size() > at) {
                    out += u"</"_s + open.last() + u'>';
                    if (open.last() == "pre"_L1)
                        --pre;
                    open.removeLast();
                }
            } else if (!t.alone && open.size() < 40) {
                out += u'<' + t.name + u'>';
                open << t.name;
                if (t.name == "pre"_L1)
                    ++pre;
            }
            if (kBlock.contains(t.name)) {
                fresh = true;
                blank = 1;
            }
        }
        // Anything else: the tag goes, its words stay.
    }
    if (links > 0)
        out += u"</a>"_s;
    while (!open.isEmpty())
        out += u"</"_s + open.takeLast() + u'>';
    static const QRegularExpression ends(u"(<br/>|\\s|&nbsp;)+\\z"_s), many(u"(?:<br/>\\s*){4,}"_s);
    out.remove(ends);
    out.replace(many, u"<br/><br/>"_s);
    return r;
}

QString MailText::fromPlain(const QString &text)
{
    static const QRegularExpression link(u"\\b(https?://[^\\s<>\"]+[^\\s<>\"'.,;:!?)\\]])|\\b([\\w.+-]+@[\\w-]+(?:\\.[\\w-]+)+)"_s);
    QString out;
    int depth = 0;
    const QStringList lines = QString(text.left(kLongest)).remove(u'\r').split(u'\n');
    for (qsizetype i = 0; i < lines.size(); ++i) {
        QStringView l = lines[i];
        int d = 0;
        while (l.startsWith(u'>') && d < 8) {
            l = l.mid(1);
            if (l.startsWith(u' '))
                l = l.mid(1);
            ++d;
        }
        while (depth < d) { out += u"<blockquote>"_s; ++depth; }
        while (depth > d) { out += u"</blockquote>"_s; --depth; }
        const QString s = l.toString();
        qsizetype at = 0;
        for (auto m = link.globalMatch(s); m.hasNext();) {
            const auto x = m.next();
            const QString to = safeLink(x.captured(1).isEmpty() ? u"mailto:"_s + x.captured(2) : x.captured(1).toHtmlEscaped());
            out += s.mid(at, x.capturedStart() - at).toHtmlEscaped();
            out += to.isEmpty() ? x.captured().toHtmlEscaped() : u"<a href=\"%1\">%2</a>"_s.arg(to.toHtmlEscaped(), x.captured().toHtmlEscaped());
            at = x.capturedEnd();
        }
        out += s.mid(at).toHtmlEscaped();
        if (i + 1 < lines.size())
            out += u"<br/>"_s;
    }
    while (depth-- > 0)
        out += u"</blockquote>"_s;
    static const QRegularExpression ends(u"(<br/>|\\s)+\\z"_s), around(u"(?:<br/>)*(</?blockquote>)(?:<br/>)*"_s);     // a quote has room around it already
    out.replace(around, u"\\1"_s);
    out.remove(ends);
    return out;
}

QString MailText::toPlain(const QString &safe)
{
    return QTextDocumentFragment::fromHtml(safe).toPlainText().replace(QChar(0xa0), u' ').trimmed();
}

QString MailText::quoted(const QString &plain)
{
    QStringList l = plain.split(u'\n');
    for (QString &x : l)
        x.prepend(x.startsWith(u'>') ? u">"_s : x.isEmpty() ? u">"_s : u"> "_s);
    return l.join(u'\n');
}
