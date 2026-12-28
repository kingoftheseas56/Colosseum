#pragma once

#include "FeriaBrowserAddress.h"
#include <QHash>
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
inline bool validHost(const QString &host)
{
    if (host == u"localhost") return true;
    if (host.isEmpty() || host.size() > 253) return false;
    int label = 0;
    bool dot = false, hyphen = false;
    for (const auto c : host) {
        if (c == u'.') {
            if (!label || hyphen) return false;
            label = 0;
            dot = true;
            continue;
        }
        hyphen = c == u'-';
        if (hyphen ? !label : !((c >= u'a' && c <= u'z') || (c >= u'0' && c <= u'9'))) return false;
        if (++label > 63) return false;
    }
    return dot && label && !hyphen;
}

inline bool valid(const QStringList &hosts)
{
    if (hosts.size() > 128) return false;
    for (const auto &host : hosts)
        if (!validHost(host)) return false;
    return true;
}

using AllowedHostRules = QHash<QString, QSet<QString>>;

inline bool validAllowedHostRules(const QString &text)
{
    if (text.isEmpty() || text.size() > 32 * 254 - 1) return false;
    const auto rules = text.split(' ');
    if (rules.size() > 32) return false;
    QSet<QString> seen;
    for (const auto &rule : rules) {
        if (!validHost(rule) || rule == u"localhost" || seen.contains(rule)
            || (rule.back().isDigit() && !QHostAddress(rule).isNull())) return false;
        seen.insert(rule);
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

const QSet<QString> &trackerBaseline();
qsizetype trackerBaselineExpectedCount();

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

// The parser can request the next page's first script before WebEngine
// advances firstPartyUrl on link clicks. On typed loads it can advance
// before the previous page has stopped. Use the requesting document when
// known, never the script host (which may be a third-party CDN).
inline QString scriptOrigin(const QUrl &top, const QUrl &initiator)
{
    const auto frame = siteOrigin(initiator);
    return frame.isEmpty() ? siteOrigin(top) : frame;
}

inline bool matches(const QSet<QString> &blocked, const QSet<QString> &exceptions,
                    const QUrl &top, const QUrl &request, Match *hit = nullptr,
                    const QSet<QString> &imported = {}, const AllowedHostRules &allowed = {})
{
    if ((top.scheme() != "https" && top.scheme() != "http") || top.host().isEmpty()
        || !QStringList{"https", "http", "wss", "ws"}.contains(request.scheme())) return false;
    auto domain = QString::fromLatin1(QUrl::toAce(request.host()));
    if (domain.endsWith('.')) domain.chop(1);
    // Skip only this imported rule. A manual, built-in or parent rule
    // can still block the request independently.
    QString origin;
    while (!domain.isEmpty() && !blocked.contains(domain)) {
        if (imported.contains(domain)) {
            if (allowed.isEmpty()) break;
            if (origin.isEmpty()) origin = siteOrigin(top);
            const auto it = allowed.constFind(origin);
            if (it == allowed.cend() || !it->contains(domain)) break;
        }
        const auto separator = domain.indexOf('.');
        if (separator < 0) return false;
        domain.remove(0, separator + 1);
    }
    if (domain.isEmpty()) return false;
    auto first = QString::fromLatin1(QUrl::toAce(top.host()));
    if (first.endsWith('.')) first.chop(1);
    if (first == domain || first.endsWith('.' + domain)) return false;
    if (origin.isEmpty()) origin = siteOrigin(top);
    if (origin.isEmpty() || exceptions.contains(origin)) return false;
    if (hit) *hit = {origin, domain};
    return true;
}
} // namespace FeriaRequestRules
