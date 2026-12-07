#pragma once

#include <QRegularExpression>

namespace VaultEpisodeFilename {

inline QRegularExpressionMatch findSlot(const QString& name, qsizetype offset = 0)
{
    static const QRegularExpression slot(QStringLiteral(
        R"((?i)(?<![a-z0-9])(?:s(?:eason[ ._-]+)?(\d+)[ ,._-]*e(?:pisode[ ._-]+)?(\d+)|(\d{1,3})x(\d{1,4}))(?!\d))"),
        QRegularExpression::UseUnicodePropertiesOption);
    static const QRegularExpression dimensions(QStringLiteral(R"(^\d{3,5}x\d{3,5}$)"),
                                               QRegularExpression::CaseInsensitiveOption);
    for (auto matches = slot.globalMatch(name, offset); matches.hasNext();) {
        const auto match = matches.next();
        if (!match.capturedLength(3) || !dimensions.match(match.captured()).hasMatch())
            return match;
    }
    return {};
}

inline bool hasAdditionalSlot(const QString& name, const QRegularExpressionMatch& first)
{
    if (findSlot(name, first.capturedEnd()).hasMatch())
        return true;

    static const QRegularExpression continuation(QStringLiteral(R"((?i)^[ ._-]*[ex]\d+)"),
                                                 QRegularExpression::UseUnicodePropertiesOption);
    static const QRegularExpression codec(QStringLiteral(R"((?i)^[ ._-]+x26[45](?![a-z0-9]))"));
    const auto rest = name.mid(first.capturedEnd());
    return continuation.match(rest).hasMatch() && !codec.match(rest).hasMatch();
}

inline QRegularExpressionMatch findReleaseTag(const QString& tail)
{
    static const QRegularExpression quality(QStringLiteral(
        R"((?i)(?<![a-z0-9])(?:\d{3,5}x\d{3,5}|2160p|1080[pi]|720p|480p|blu[ .-]?ray|web[ ._-]?dl|webrip|remastered|x26[45])\b)"));
    return quality.match(tail);
}

} // namespace VaultEpisodeFilename
