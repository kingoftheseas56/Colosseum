#pragma once

#include <QPointer>
#include <QRegularExpression>
#include <QUrl>

// UI-thread handoff. Only the current streamReady delivery can authorize a
// preview. A loopback-looking URL supplied by a provider is insufficient.
namespace StreamPreview {
inline QPointer<QObject> owner;
inline QUrl active;
inline quint64 generation = 0;
inline constexpr int maxBytes = 16 << 20;

inline QUrl endpoint(const QUrl &source, qint64 offset = 0, int limit = maxBytes)
{
    if (!owner || source != active || offset < 0 || offset > 999999999999999LL
        || limit <= 0 || limit > maxBytes)
        return {};
    static const QRegularExpression route(QStringLiteral(
        "\\Ahttp://127\\.0\\.0\\.1:([1-9][0-9]{0,4})/([0-9a-f]{40}/[0-9]{1,6})\\z"));
    const auto match = route.match(source.toString(QUrl::FullyEncoded));
    if (!match.hasMatch() || source.port() <= 0)
        return {};
    return QUrl(QStringLiteral("http://127.0.0.1:%1/preview/%2/%3/%4")
        .arg(source.port()).arg(match.captured(2)).arg(offset).arg(limit));
}
}
