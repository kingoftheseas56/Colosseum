#pragma once

#include "FeriaBrowserAddress.h"
#include <QHostAddress>
#include <QRegularExpression>
#include <QSet>
#include <QStringList>
#include <QUrl>

namespace FeriaRequestRules {
// Return an empty URL for a navigation which must be refused. Only ordinary
// GETs are candidates for automatic upgrade, never form submissions, download
// requests, signed links or an insecure redirect from another destination.
inline QUrl securePage(const QUrl &page, const QByteArray &method, bool mayRedirect)
{
    if (page.scheme() != "http") return page;
    if (page.host().isEmpty() || !page.userInfo().isEmpty()) return {};
    auto host = page.host();
    if (host.endsWith('.')) host.chop(1);
    if (host == "localhost" || QHostAddress(host).isLoopback()) return page;
    if (!mayRedirect || method != "GET"
            || FeriaAddress::browserUrl(page.toString(QUrl::FullyEncoded), true).isEmpty()) return {};
    auto secure = page;
    secure.setScheme(QStringLiteral("https"));
    if (secure.port() == 80) secure.setPort(-1);
    return secure;
}

// Plain hostnames only. No arbitrary matcher, script injection or subscription URL.
inline bool valid(const QStringList &hosts)
{
    if (hosts.size() > 128) return false;
    static const QRegularExpression syntax(QStringLiteral(
        R"(^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$)"));
    for (const auto &host : hosts) {
        if (host != "localhost" && (host.size() > 253 || !syntax.match(host).hasMatch())) return false;
    }
    return true;
}

inline QSet<QString> rules(const QStringList &extra)
{
    // A short, inspectable set of analytics and advertising endpoints.
    // Keep provider hosts, CDNs and identity services out of the defaults.
    QSet<QString> result{"google-analytics.com", "googletagmanager.com", "doubleclick.net",
                         "googlesyndication.com", "googleadservices.com", "clarity.ms"};
    if (valid(extra)) result.unite(QSet<QString>(extra.cbegin(), extra.cend()));
    return result;
}

struct Match {
    QString origin;
    QString rule;
};

inline QString siteOrigin(const QUrl &top)
{
    if (!top.isValid() || (top.scheme() != "https" && top.scheme() != "http") || top.host().isEmpty()) return {};
    QUrl origin;
    origin.setScheme(top.scheme());
    origin.setHost(top.host());
    if (top.port() != (top.scheme() == "https" ? 443 : 80)) origin.setPort(top.port());
    return origin.toString(QUrl::FullyEncoded);
}

inline bool matches(const QSet<QString> &blocked, const QSet<QString> &exceptions,
                    const QUrl &top, const QUrl &request, Match *hit = nullptr)
{
    if ((top.scheme() != "https" && top.scheme() != "http") || top.host().isEmpty()
        || !QStringList{"https", "http", "wss", "ws"}.contains(request.scheme())) return false;
    auto domain = QString::fromLatin1(QUrl::toAce(request.host()));
    if (domain.endsWith('.')) domain.chop(1);
    // Match a whole domain label, never a substring of a longer hostname.
    while (!domain.isEmpty() && !blocked.contains(domain)) {
        const auto separator = domain.indexOf('.');
        if (separator < 0) return false;
        domain.remove(0, separator + 1);
    }
    if (domain.isEmpty()) return false;
    auto first = QString::fromLatin1(QUrl::toAce(top.host()));
    if (first.endsWith('.')) first.chop(1);
    if (first == domain || first.endsWith('.' + domain)) return false;
    const auto origin = siteOrigin(top);
    if (origin.isEmpty() || exceptions.contains(origin)) return false;
    if (hit) *hit = {origin, domain};
    return true;
}
} // namespace FeriaRequestRules
