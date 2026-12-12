#include "TankoyomiSeriesMatcher.h"

#include <QRegularExpression>
#include <QSet>

namespace TankoyomiSeriesMatcher {

QString foldTitle(const QString &title)
{
    // Preserve the established Manga/Nyaa case, separator and apostrophe fold,
    // without importing torrent matching or its permissive substring rule.
    QString folded;
    folded.reserve(title.size());
    for (const QChar character : title) {
        if (character == QChar(0x0027) || character == QChar(0x2019)) continue;
        folded.append(character.isLetterOrNumber() ? character.toLower() : QLatin1Char(' '));
    }
    return folded.simplified();
}

int catalogueMalId(const QString &seriesId)
{
    // Edition overrides (mal:13:color, etc.) have their own explicit identities.
    static const QRegularExpression canonical(QStringLiteral("^mal:([1-9][0-9]*)$"));
    return canonical.match(seriesId).captured(1).toInt();
}

TankoyomiSeriesQuery withCatalogueTitles(TankoyomiSeriesQuery query, const QVariantMap &manga)
{
    if (manga.isEmpty() || !query.requiredTitleMarkers.isEmpty()) return query;
    auto add = [&query](const QString &title) {
        const QString clean = title.trimmed();
        if (!clean.isEmpty() && clean != query.title && !query.aliases.contains(clean))
            query.aliases.append(clean);
    };
    query.catalogueEnglishTitle = manga.value(QStringLiteral("title_english")).toString().trimmed();
    add(query.catalogueEnglishTitle);
    add(manga.value(QStringLiteral("title")).toString());
    add(manga.value(QStringLiteral("title_japanese")).toString());
    for (const auto &value : manga.value(QStringLiteral("title_synonyms")).toList())
        add(value.toString());
    for (const auto &value : manga.value(QStringLiteral("titles")).toList())
        add(value.toMap().value(QStringLiteral("title")).toString());
    return query;
}

QString weebSearchTitle(const TankoyomiSeriesQuery &query)
{
    if (!query.discoveryTitle.trimmed().isEmpty()) return query.discoveryTitle.trimmed();
    if (!query.catalogueEnglishTitle.isEmpty()) return query.catalogueEnglishTitle;
    return query.title.trimmed();
}

TankoyomiSeriesMatch match(const TankoyomiSeriesQuery &query,
                          const QVariantList &rows, const QStringList &titleDecorators)
{
    QSet<QString> identities;
    for (const QString &title : QStringList{query.discoveryTitle, query.title} + query.aliases) {
        const QString folded = foldTitle(title);
        if (!folded.isEmpty()) identities.insert(folded);
    }
    if (identities.isEmpty()) return {{}, QStringLiteral("empty-query"), false};

    QStringList markers;
    for (const QString &marker : query.requiredTitleMarkers) {
        const QString folded = foldTitle(marker);
        if (!folded.isEmpty()) markers.append(folded);
    }
    QSet<QString> decorators;
    for (const QString &decorator : titleDecorators) {
        const QString folded = foldTitle(decorator);
        if (!folded.isEmpty() && !folded.contains(QLatin1Char(' '))) decorators.insert(folded);
    }
    const auto findTier = [&](bool decorated) -> TankoyomiSeriesMatch {
        QVariantMap selected;
        QString selectedId;
        for (const QVariant &value : rows) {
            const QVariantMap candidate = value.toMap();
            const QString id = candidate.value(QStringLiteral("id")).toString().trimmed();
            const QString original = foldTitle(candidate.value(QStringLiteral("title")).toString());
            if (id.isEmpty() || original.isEmpty()) continue;
            bool markerPresent = query.requiredTitleMarkers.isEmpty();
            for (const QString &marker : markers) markerPresent = markerPresent || original.contains(marker);
            if (!markerPresent) continue;

            QString folded = original;
            if (decorated) {
                QStringList words = folded.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                while (!words.isEmpty() && decorators.contains(words.first())) words.removeFirst();
                while (!words.isEmpty() && decorators.contains(words.last())) words.removeLast();
                folded = words.join(QLatin1Char(' '));
                if (folded == original) continue;
            }
            if (!identities.contains(folded)) continue;
            if (!selectedId.isEmpty() && selectedId != id)
                return {{}, decorated ? QStringLiteral("ambiguous-decorated-exact")
                                      : QStringLiteral("ambiguous-exact"), false};
            if (selectedId.isEmpty()) {
                selected = candidate;
                selectedId = id;
            }
        }
        if (selectedId.isEmpty()) return {{}, QStringLiteral("no-match"), false};
        return {selected, decorated ? QStringLiteral("decorated-exact") : QStringLiteral("exact"), true};
    };
    const auto exact = findTier(false);
    if (exact.accepted || exact.reason.startsWith(QLatin1String("ambiguous"))) return exact;
    return findTier(true);
}

} // namespace TankoyomiSeriesMatcher
