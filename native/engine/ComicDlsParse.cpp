#include "ComicDlsParse.h"
#include "torrent/TankorentSite.h"

QStringList parseDlsLinks(const QByteArray &html, const QUrl &page)
{
    const auto site = TankorentSiteCatalog::load(TankorentSiteCatalog::defaultDirectory())
                          .value(QStringLiteral("getcomics"));
    auto links = TankorentSiteParse::directLinks(site, html, page);
    // Only signed links on the publisher's own hosts. Bare tokens are ad gates.
    links.removeIf([](const QString &link) {
        const QUrl url(link);
        const QString path = url.path();
        const int colon = path.indexOf(':');
        return (url.host() != "getcomics.org" && url.host() != "getcomics.info")
            || !path.startsWith("/dls/") || colon <= 5 || colon == path.size() - 1;
    });
    return links;
}

QUrl directArchiveUrl(const QUrl &redirect)
{
    if (redirect.scheme() != "https" || redirect.host() != "pixeldrain.com"
        || !redirect.userInfo().isEmpty() || redirect.port(-1) != -1
        || !redirect.path().startsWith("/u/"))
        return {};
    const QString id = redirect.path().mid(3);
    if (id.isEmpty() || id.size() > 64) return {};
    for (QChar ch : id)
        if (ch.unicode() > 127 || !ch.isLetterOrNumber()) return {};
    return QUrl("https://pixeldrain.com/api/file/" + id);
}
