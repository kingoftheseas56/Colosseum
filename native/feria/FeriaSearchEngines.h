#pragma once

#include <QString>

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
}
