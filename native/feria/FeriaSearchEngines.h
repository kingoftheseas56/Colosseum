#pragma once

#include "FeriaBrowserAddress.h"
#include <QVariantMap>

namespace FeriaSearch {
struct Engine {
    const char *id;
    const char *name;
    const char *endpoint;
    const char *queryKey;
};

inline constexpr Engine engines[] = {
    {"duckduckgo", "DuckDuckGo", "https://duckduckgo.com/", "q"},
    {"google", "Google", "https://www.google.com/search", "q"},
    {"bing", "Bing", "https://www.bing.com/search", "q"},
    {"brave", "Brave Search", "https://search.brave.com/search", "q"},
    {"ecosia", "Ecosia", "https://www.ecosia.org/search", "q"},
    {"startpage", "Startpage", "https://www.startpage.com/sp/search", "query"},
    {"wikipedia", "Wikipedia", "https://en.wikipedia.org/w/index.php", "search"}
};
inline const Engine *find(const QString &id) {
    for (const auto &engine : engines)
        if (id == QLatin1StringView(engine.id)) return &engine;
    return nullptr;
}

inline bool validShortcut(const QString &key, const QVariantMap &row)
{
    static const QRegularExpression keyword(QStringLiteral("^[a-z][a-z0-9_-]{0,23}$"));
    if (!keyword.match(key).hasMatch() || find(key)
        || QStringList{"tabs", "bookmarks", "history", "reading"}.contains(key)) return false;
    const auto name = row.value("label").toString();
    auto pattern = row.value("pattern").toString();
    if (row.size() != 2 || name.isEmpty() || name.size() > 60 || name.simplified() != name
        || pattern.size() > 2048 || pattern.count("%s") != 1 || pattern.contains('\\')) return false;
    for (const auto &text : {name, pattern}) {
        for (const QChar c : text)
            if (c.category() == QChar::Other_Control || c.category() == QChar::Other_Format) return false;
    }
    // The destination host must be fixed before any search terms are inserted.
    const auto at = pattern.indexOf("%s");
    static const QRegularExpression prefix(QStringLiteral("^https://[^/?#]+[/?]"));
    if (!prefix.match(pattern.left(at)).hasMatch()) return false;
    const QUrl sample(pattern.replace(at, 2, QStringLiteral("feria")), QUrl::StrictMode);
    return sample.isValid() && sample.userInfo().isEmpty() && !sample.host().isEmpty()
        && !FeriaAddress::browserUrl(sample.toString(QUrl::FullyEncoded), true).isEmpty();
}

inline QUrl search(const QString &key, const QString &text, const QVariantMap &shortcuts)
{
    if (text.isEmpty()) return {};
    const auto encoded = QString::fromLatin1(QUrl::toPercentEncoding(text));
    if (const auto *engine = find(key)) {
        QUrl url(QString::fromLatin1(engine->endpoint));
        // Encode literal '+' as well so form-query servers preserve it.
        url.setQuery(QString::fromLatin1(engine->queryKey) + '=' + encoded);
        return url;
    }
    const auto row = shortcuts.value(key).toMap();
    if (!validShortcut(key, row)) return {};
    const auto pattern = row.value("pattern").toString();
    const QUrl url(QString(pattern).replace("%s", encoded), QUrl::StrictMode);
    return url.isValid() && url.toEncoded().size() <= 8192 ? url : QUrl{};
}
}
