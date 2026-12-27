#pragma once

#include "FeriaRequestRules.h"
#include <QStringConverter>
#include <QStringTokenizer>

namespace FeriaHostList {
// Local domain lists only. Never treat URLs, exceptions, cosmetic selectors,
// arbitrary IP mappings or unsupported filter syntax as host blocking rules.
constexpr int maxBytes = 4 * 1024 * 1024;
constexpr int maxRules = 100000;

struct Parsed {
    QSet<QString> hosts;
    QStringList examples;
    int skipped = 0;
    int duplicates = 0;
    bool tooLarge = false;
};

inline Parsed parse(const QByteArray &bytes)
{
    Parsed result;
    if (bytes.size() > maxBytes) { result.tooLarge = true; return result; }
    if (bytes.contains('\0')) return result;
    QStringDecoder decode(QStringDecoder::Utf8, QStringDecoder::Flag::Stateless);
    const QString decoded = decode(bytes);
    if (decode.hasError()) return result;
    const auto source = decoded.toLower();
    result.hosts.reserve(qMin<qsizetype>(maxRules, bytes.count('\n') + 1));
    for (const auto line : qTokenize(source, u'\n', Qt::SkipEmptyParts)) {
        auto row = line.trimmed();
        if (row.isEmpty() || row.startsWith(u'#') || row.startsWith(u'!')) continue;
        const auto comment = row.indexOf(u'#');
        if (comment > 0 && row.at(comment - 1).isSpace()) row = row.left(comment).trimmed();
        if (row.size() > 4096) { ++result.skipped; continue; }
        // A bare line has exactly one name. A HOSTS entry can also
        // supply aliases, and only loopback or null mappings are useful.
        const auto takeField = [&row] {
            qsizetype end = 0;
            while (end < row.size() && !row.at(end).isSpace()) ++end;
            const auto value = row.left(end);
            row = row.sliced(end).trimmed();
            return value;
        };
        const auto first = takeField();
        const bool mapping = first == u"0.0.0.0" || first == u"127.0.0.1" || first == u"::" || first == u"::1";
        if (mapping ? row.isEmpty() : !row.isEmpty()) { ++result.skipped; continue; }
        do {
            const auto host = (mapping ? takeField() : first).toString();
            if (host == u"localhost" || !FeriaRequestRules::validHost(host)
                || (host.back().isDigit() && !QHostAddress(host).isNull())) {
                ++result.skipped;
                continue;
            }
            const auto size = result.hosts.size();
            result.hosts.insert(host);
            if (result.hosts.size() == size) { ++result.duplicates; continue; }
            if (result.hosts.size() > maxRules) {
                result.tooLarge = true;
                result.hosts.clear();
                return result;
            }
            if (result.examples.size() < 3) result.examples.append(host);
        } while (!row.isEmpty());
    }
    return result;
}
} // namespace FeriaHostList
