#pragma once
#include "FeriaRequestRules.h"

namespace FeriaRequestRules {
// Public DNS-style domain suffixes only (ASCII letters or an ACE TLD).
// This intentionally excludes all numeric/short-form IPv4 spellings,
// including values Python's ipaddress parser doesn't recognize.
inline bool validTrackerDomain(const QString &host)
{
    if (!validHost(host) || host == u"localhost") return false;
    const auto suffix = host.mid(host.lastIndexOf(u'.') + 1);
    static const QRegularExpression tld(QStringLiteral("^(?:[a-z]{2,63}|xn--[a-z0-9-]+)$"));
    return tld.match(suffix).hasMatch() && QHostAddress(host).isNull();
}

inline QSet<QString> validateTrackerChunks(const QStringList &chunks, qsizetype expected)
{
    if (expected < 50000 || expected > 150000) return {};
    QSet<QString> hosts;
    hosts.reserve(expected);
    qsizetype bytes = 0;
    for (const auto &chunk : chunks) {
        bytes += chunk.size();
        if (bytes > 4 * 1024 * 1024 || !chunk.endsWith(u'\n')) return {};
        auto rows = chunk.split(u'\n');
        rows.removeLast();
        for (const auto &host : rows) {
            if (!validTrackerDomain(host) || hosts.contains(host)) return {};
            hosts.insert(host);
            if (hosts.size() > expected) return {};
        }
    }
    if (hosts.size() != expected) return {};
    return hosts;
}
} // namespace FeriaRequestRules
