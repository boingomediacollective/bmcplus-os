#pragma once
#include <QString>

// What a message says, made safe to show. Scripts, styles, pictures, forms and anything else that could load from
// the internet or tell the sender it was read never get through: only the words, their simple shape, and web links.
namespace MailText {
struct Shown {
    QString html;
    bool pictures = false;      // it had some, which were left out
};
Shown fromHtml(const QString &html);
QString fromPlain(const QString &text);        // links made clickable, quotes set apart
QString toPlain(const QString &safeHtml);
QString quoted(const QString &plain);          // each line behind a >
}
