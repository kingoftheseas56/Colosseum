#pragma once

#include <QRegularExpression>
#include <QStringList>
#include <QUrl>
#include <QUrlQuery>

// Automatic recovery is stricter than a bookmark a person explicitly saves.
// Apply the same rule to persisted history, startup offers and closed tabs.
namespace FeriaAddress {
// QML String(view.url) and String(request.linkUrl) display %20 as a
// space. Restore only those spaces outside the authority so a site rule
// or a share target survives that round trip. Keep strict URL validation.
inline QUrl fromDisplayedUrl(QString address) {
    if (address.contains(' ')) {
        static const QRegularExpression prefix(QStringLiteral("^https?://[^/?# ]+[/?#]"),
                                                QRegularExpression::CaseInsensitiveOption);
        if (!prefix.match(address).hasMatch()) return {};
        address.replace(' ', QStringLiteral("%20"));
    }
    return QUrl(address, QUrl::StrictMode);
}

inline bool sensitiveBrowserKey(const QString &key) {
    // A fragment can contain a route followed by its own query.
    const auto decoded = QUrl::fromPercentEncoding(key.toUtf8());
    const auto name = decoded.mid(decoded.lastIndexOf('?') + 1).toLower();
    return QStringList{"code", "state", "token", "access_token", "refresh_token", "id_token",
        "client_secret", "password", "passwd", "authorization", "auth", "credential",
        "session", "sessionid", "session_id", "ticket", "code_verifier", "code_challenge",
        "signature", "sig", "api_key", "apikey", "x-amz-signature",
        "x-goog-signature", "x-amz-credential", "x-goog-credential"}.contains(name) || name.endsWith("_token");
}

inline QString browserUrl(const QString &value, bool automatic) {
    QUrl url(value.trimmed());
    if (!url.isValid() || (url.scheme() != "https" && url.scheme() != "http") || url.host().isEmpty()) return {};
    static const QRegularExpression authRoute(
        "(^|/)(oauth[^/]*|authorize|authorization|callback|sign[-_]?in|sign[-_]?out|log[-_]?in|log[-_]?out|authenticate)(/|$)",
        QRegularExpression::CaseInsensitiveOption);
    if (automatic && authRoute.match(url.path()).hasMatch()) return {};
    url.setUserInfo({});
    const auto sanitize = [](const QString &query, bool *sensitive) {
        QUrlQuery kept;
        for (const auto &pair : QUrlQuery(query).queryItems()) {
            if (sensitiveBrowserKey(pair.first)) { *sensitive = true; continue; }
            kept.addQueryItem(pair.first, pair.second);
        }
        return kept.query(QUrl::FullyEncoded);
    };
    bool sensitive = false;
    const QString query = sanitize(url.query(QUrl::FullyEncoded), &sensitive);
    // OAuth may deliver credentials in a fragment rather than the query.
    const QString fragment = url.fragment(QUrl::FullyEncoded);
    bool fragmentSensitive = false;
    const QString cleanFragment = sanitize(fragment, &fragmentSensitive);
    if (automatic && (sensitive || fragmentSensitive)) return {};
    if (sensitive) url.setQuery(query, QUrl::StrictMode);
    if (fragmentSensitive) url.setFragment(cleanFragment, QUrl::StrictMode);
    return url.toString(QUrl::FullyEncoded);
}
} // namespace FeriaAddress
