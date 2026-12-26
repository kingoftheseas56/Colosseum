#include "FeriaBookmarkHtml.h"

#include <QIODevice>
#include <QRegularExpression>
#include <QTextStream>
#include <algorithm>

namespace {

QString plainText(QString text)
{
    // Decode one level. This is a data file, never a document to render.
    static const QRegularExpression entity(
        QStringLiteral(R"(&(amp|lt|gt|quot|apos|nbsp|#(?:[0-9]{1,7}|[xX][0-9a-fA-F]{1,6}));)"));
    QString result;
    qsizetype cursor = 0;
    auto matches = entity.globalMatch(text);
    while (matches.hasNext()) {
        const auto match = matches.next();
        result += QStringView(text).sliced(cursor, match.capturedStart() - cursor);
        const auto name = match.captured(1);
        if (name == "amp") result += '&';
        else if (name == "lt") result += '<';
        else if (name == "gt") result += '>';
        else if (name == "quot") result += '"';
        else if (name == "apos") result += '\'';
        else if (name == "nbsp") result += ' ';
        else {
            const bool hex = name.at(1).toLower() == 'x';
            const uint code = name.mid(hex ? 2 : 1).toUInt(nullptr, hex ? 16 : 10);
            if (code && code <= 0x10ffff && !QChar::isSurrogate(code)) result += QChar::fromUcs4(code);
        }
        cursor = match.capturedEnd();
    }
    result += QStringView(text).sliced(cursor);
    return result;
}

QString attr(const QString &attrs, const QRegularExpression &pattern)
{
    const auto match = pattern.match(attrs);
    if (!match.hasMatch()) return {};
    for (int i = 1; i <= 3; ++i)
        if (match.capturedStart(i) >= 0) return match.captured(i);
    return {};
}

}

namespace FeriaBookmarkHtml {

QString folderPath(const QString &value)
{
    QStringList components;
    for (const QString &component : value.left(512).split('/', Qt::SkipEmptyParts)) {
        auto name = component.simplified();
        if (!name.isEmpty()) components.append(name);
        if (components.size() >= 12) break;
    }
    return components.join('/').left(240);
}

QVariantList decode(const QByteArray &input, bool *valid)
{
    *valid = false;
    const auto html = QString::fromUtf8(input);
    // A, H3 and DL are the bookmark, folder and nested list records emitted
    // by Chromium and Firefox. Ignore icons, scripts and every other tag.
    static const QRegularExpression tags(
        QStringLiteral(R"(<(/?)(DL|H3|A)\b([^>]*)>)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression href(
        QStringLiteral(R"re(\sHREF\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+)))re"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression reading(
        QStringLiteral(R"re(\sFERIA_READING="(read|unread)")re"));
    QVariantList result;
    QString pending;
    QStringList stack;
    int depth = 0;
    auto matches = tags.globalMatch(html);
    while (matches.hasNext()) {
        const auto tag = matches.next();
        const auto name = tag.captured(2).toUpper();
        const bool closing = tag.capturedLength(1) > 0;
        if (name == "DL") {
            *valid = true;
            if (closing) {
                if (depth > 0 && --depth < stack.size()) stack.removeLast();
            } else if (++depth <= 13) {
                stack.append(pending);
            }
            pending.clear();
            continue;
        }
        if (closing) continue;
        const auto start = tag.capturedEnd();
        const auto end = html.indexOf('<', start);
        if (end < 0) break;
        const auto label = plainText(html.mid(start, qMin<qsizetype>(end - start, 2048))).simplified();
        if (name == "H3") {
            pending = label.left(240);
            continue;
        }
        if (result.size() >= 2 * maxBookmarks) {
            *valid = false;
            return {};
        }
        const auto attributes = tag.captured(3);
        const auto address = attr(attributes, href);
        QVariantMap row{{"title", label.left(300)}, {"folder", folderPath(stack.join('/'))}};
        if (address.size() <= 8192) row.insert("url", plainText(address));
        const auto state = attr(attributes, reading);
        if (!state.isEmpty()) row.insert("reading", state);
        result.append(row);
    }
    return result;
}

QByteArray encode(QVariantList rows)
{
    // Keep each folder contiguous so the importer only creates it once.
    std::stable_sort(rows.begin(), rows.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("folder").toString() < b.toMap().value("folder").toString();
    });
    QByteArray bytes;
    QTextStream out(&bytes, QIODevice::WriteOnly);
    out << "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n"
           "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n"
           "<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n";
    QStringList current;
    for (const auto &value : rows) {
        const auto row = value.toMap();
        const auto folders = folderPath(row.value("folder").toString()).split('/', Qt::SkipEmptyParts);
        int shared = 0;
        while (shared < current.size() && shared < folders.size() && current[shared] == folders[shared]) ++shared;
        for (auto i = current.size(); i > shared; --i) out << "</DL><p>\n";
        for (int i = shared; i < folders.size(); ++i)
            out << "<DT><H3>" << folders[i].toHtmlEscaped() << "</H3>\n<DL><p>\n";
        current = folders;
        const QString title = row.value("title").toString();
        const QString url = row.value("url").toString();
        const QString state = row.value("reading").toString();
        out << "<DT><A HREF=\"" << url.toHtmlEscaped() << "\"";
        if (row.value("at").toLongLong() > 0) out << " ADD_DATE=\"" << row.value("at").toLongLong() / 1000 << "\"";
        if (state == "read" || state == "unread") out << " FERIA_READING=\"" << state << "\"";
        out << ">" << (title.isEmpty() ? url : title).toHtmlEscaped() << "</A>\n";
    }
    for (int i = 0; i <= current.size(); ++i) out << "</DL><p>\n";
    out.flush();
    return bytes;
}

}
