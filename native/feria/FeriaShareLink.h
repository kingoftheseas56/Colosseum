#pragma once

#include "FeriaBrowserAddress.h"
#include <QByteArrayList>
#include <QSet>

// Share only on a browser gesture, with the exact destination displayed.
// Never change the visited address or the URL saved in the library.
namespace FeriaShare {
struct Links {
    QString original;
    QString clean;
    int removed = 0;
};

inline Links forPage(const QUrl &address, const QString &selection = {})
{
    if (!address.isValid() || !address.userInfo().isEmpty()
        || FeriaAddress::browserUrl(address.toString(QUrl::FullyEncoded), true).isEmpty())
        return {};
    QByteArray suffix;
    if (!selection.isEmpty()) {
        // A single quoted text fragment must stay within one block. Never
        // include an entire document or use unescaped directive delimiters.
        if (selection.size() > 512 || selection.contains('\n') || selection.contains('\r')
            || selection.contains(QChar::LineSeparator) || selection.contains(QChar::ParagraphSeparator))
            return {};
        const auto text = selection.simplified();
        if (text.isEmpty()) return {};
        suffix = "#:~:text=" + QUrl::toPercentEncoding(text, {}, "-");
    }
    QUrl target = address;
    if (!suffix.isEmpty()) target.setFragment({});
    Links links;
    links.original = QString::fromLatin1(target.toEncoded() + suffix);
    if (links.original.size() > 8192) return {};

    // Preserve parameter order, repeated keys, encoding and the fragment.
    static const QSet<QByteArray> tags = {
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
        "utm_id", "utm_source_platform", "utm_creative_format", "utm_marketing_tactic",
        "gclid", "dclid", "gbraid", "wbraid", "fbclid", "msclkid", "mc_eid", "mc_cid",
        "twclid", "igshid"
    };
    QList<QByteArray> kept;
    for (const auto &field : target.query(QUrl::FullyEncoded).toLatin1().split('&')) {
        const auto split = field.indexOf('=');
        const auto key = QByteArray::fromPercentEncoding(split < 0 ? field : field.first(split)).toLower();
        if (tags.contains(key)) ++links.removed;
        else kept.append(field);
    }
    if (links.removed > 0) {
        target.setQuery(kept.isEmpty() ? QString() : QString::fromLatin1(kept.join('&')), QUrl::StrictMode);
        links.clean = QString::fromLatin1(target.toEncoded() + suffix);
    } else links.clean = links.original;
    return links;
}
} // namespace FeriaShare
