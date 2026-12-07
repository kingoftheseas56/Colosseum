#include "VaultEpisodeMatcher.h"

#include <QDate>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>
#include <limits>
#include <optional>
#include <utility>

namespace VaultEpisodeMatcher {
namespace {

using Slot = QPair<int, int>;
using FolderSeason = QPair<QString, int>;
constexpr auto unicode = QRegularExpression::UseUnicodePropertiesOption;

struct Label {
    QStringList titles;
    std::optional<int> season;
    std::optional<int> number;
    bool special = false;
};

struct Episode {
    Slot slot;
    QDate released;
};

struct Catalogue {
    QHash<Slot, qsizetype> slotCounts;
    QMultiHash<QString, Slot> titles;
    QMap<int, QList<Episode>> regularSeasons;
};

struct SeasonRange {
    qsizetype first;
    qsizetype last;
};

struct Numbering {
    QList<Episode> episodes;
    QHash<int, SeasonRange> ranges;
};

struct FileEvidence {
    QString folder;
    std::optional<Label> label;
    QList<Slot> titleMatches;
};

QString titleKey(const QString& title)
{
    auto points = title.normalized(QString::NormalizationForm_KD).toUcs4();
    points.removeIf([](uint point) { return QChar::combiningClass(point) != 0; });
    static const QRegularExpression separators(QStringLiteral(R"([^\p{L}\p{N}]+)"));
    auto folded = QString::fromUcs4(points.constData(), points.size()).toCaseFolded();
    // Qt's case folding keeps sharp S as one character. The old matcher used
    // Unicode full case folding, which spells both forms as "ss".
    folded.replace(QChar(u'ß'), QStringLiteral("ss")).replace(QChar(u'ẞ'), QStringLiteral("ss"));
    return folded.replace(QLatin1Char('&'), QStringLiteral(" and "))
        .replace(separators, QStringLiteral(" ")).simplified();
}

std::optional<int> filenameNumber(const QString& digits)
{
    int number = 0;
    for (const auto point : digits.toUcs4()) {
        const int digit = QChar::digitValue(point);
        if (digit < 0 || number > (std::numeric_limits<int>::max() - digit) / 10) return std::nullopt;
        number = number * 10 + digit;
    }
    return number;
}

QStringList slotTitles(QString tail, const QString& series)
{
    static const QRegularExpression ordinal(QStringLiteral(R"(^\s*[-._ ]*#\d+\b)"), unicode);
    static const QRegularExpression surroundingPunctuation(QStringLiteral(R"(^[ ._-]+|[ ._-]+$)"));
    static const QRegularExpression showSeparator(QStringLiteral(R"(\s+[-–—]\s+)"), unicode);
    static const QRegularExpression releaseTags(QStringLiteral(R"((?:\s*(?:\[[^\[\]]+\]|\{[^{}]+\}))+\s*$)"),
                                                unicode);
    static const QRegularExpression quality(QStringLiteral(
        R"((?i)(?<![a-z0-9])(?:2160p|1080[pi]|720p|480p|blu[ .-]?ray|web[ ._-]?dl|webrip)\b)"), unicode);
    static const QRegularExpression ripper(QStringLiteral(R"((?i)\s+-\s+by\s+\S+\s*$)"), unicode);
    static const QRegularExpression edition(QStringLiteral(
        R"((?i)\s*\((?:uncensored|dual audio|english|subbed|dubbed)\)\s*$)"), unicode);

    tail.remove(ordinal).remove(surroundingPunctuation);
    const auto separator = showSeparator.match(tail);
    const auto show = separator.hasMatch() ? tail.left(separator.capturedStart()) : tail;
    if (titleKey(show) == series) {
        tail = separator.hasMatch() ? tail.mid(separator.capturedEnd()) : QString();
    }

    QString shortened = tail;
    shortened.remove(releaseTags);
    const auto qualityTag = quality.match(shortened);
    if (qualityTag.hasMatch()) shortened.truncate(qualityTag.capturedStart());
    shortened.remove(ripper).remove(edition);

    QStringList titles;
    const auto original = titleKey(tail);
    const auto simplified = titleKey(shortened);
    if (!original.isEmpty()) titles.append(original);
    if (!simplified.isEmpty() && simplified != original) titles.append(simplified);
    return titles;
}

std::optional<Label> episodeLabel(QString stem, const QString& series, const QRegularExpression& namedNumber)
{
    static const QRegularExpression releaseHead(QStringLiteral(R"(^(?:\s*\[[^\[\]]+\])+\s*)"), unicode);
    static const QRegularExpression slot(QStringLiteral(
        R"((?i)(?<![a-z0-9])(?:s(?:eason[ ._-]+)?(\d+)[ ,._-]*e(?:pisode[ ._-]+)?(\d+)|(\d+)x(\d+))(?!\d))"),
        unicode);
    static const QRegularExpression moreEpisodes(QStringLiteral(R"(^[ ._-]*[eExX]\d+)"), unicode);
    static const QRegularExpression ova(QStringLiteral(R"((?i)\bOVA\b)"), unicode);
    static const QRegularExpression ovaTail(QStringLiteral(R"((?i)\s*\(OVA\)\s*$)"), unicode);
    static const QRegularExpression numberedTitle(QStringLiteral(
        R"((?i)\AEpisode\s+(\d+(?:\.\d+)?)\s*[-–]\s*(.+)\z)"), unicode);
    static const QRegularExpression ordinalTitle(QStringLiteral(R"(^\d+\s*[.-]\s+(.+))"), unicode);

    QString cleaned = stem;
    cleaned.remove(releaseHead);
    const auto mark = slot.match(cleaned);
    if (mark.hasMatch()) {
        const auto suffix = cleaned.mid(mark.capturedEnd());
        if (slot.match(cleaned, mark.capturedEnd()).hasMatch() || moreEpisodes.match(suffix).hasMatch())
            return std::nullopt;
        const auto prefix = titleKey(cleaned.left(mark.capturedStart()));
        if (!prefix.isEmpty() && prefix != series) return std::nullopt;

        const int first = mark.capturedLength(1) ? 1 : 3;
        const auto season = filenameNumber(mark.captured(first));
        const auto number = filenameNumber(mark.captured(first + 1));
        const bool special = ova.match(suffix).hasMatch();
        if (!season || !number || (special && *season != 0)) return std::nullopt;
        return Label{slotTitles(suffix, series), season, number, special};
    }

    const bool special = ova.match(stem).hasMatch();
    stem.remove(ovaTail);
    const auto ordinal = numberedTitle.match(stem);
    if (ordinal.hasMatch()) {
        const auto number = special ? std::nullopt : filenameNumber(ordinal.captured(1));
        if (!special && !number) return std::nullopt;
        return Label{{titleKey(ordinal.captured(2))}, std::nullopt, number, special};
    }
    const auto title = ordinalTitle.match(cleaned);
    if (title.hasMatch()) return Label{{titleKey(title.captured(1))}, std::nullopt, std::nullopt};

    const auto name = titleKey(stem);
    const auto numbered = namedNumber.match(name);
    if (numbered.hasMatch()) {
        const auto number = filenameNumber(numbered.captured(1));
        if (!number) return std::nullopt;
        return Label{{}, std::nullopt, number};
    }
    return Label{{name}, std::nullopt, std::nullopt, special};
}

std::optional<int> catalogueNumber(const QVariant& value)
{
    if (value.typeId() != QMetaType::Int && value.typeId() != QMetaType::LongLong) return std::nullopt;
    const auto number = value.toLongLong();
    if (number < 0 || number > std::numeric_limits<int>::max()) return std::nullopt;
    return static_cast<int>(number);
}

Catalogue indexCatalogue(const QString& imdb, const QVariantList& videos)
{
    Catalogue catalogue;
    for (const auto& video : videos) {
        const auto entry = video.toMap();
        const auto season = catalogueNumber(entry.value(QStringLiteral("season")));
        const auto number = catalogueNumber(entry.value(QStringLiteral("episode")));
        if (!season || !number || *number < 1) continue;
        const auto canonical = QStringLiteral("%1:%2:%3").arg(imdb).arg(*season).arg(*number);
        if (entry.value(QStringLiteral("id")).toString() != canonical) continue;

        const Slot slot{*season, *number};
        ++catalogue.slotCounts[slot];
        auto name = entry.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) name = entry.value(QStringLiteral("title")).toString();
        const auto key = titleKey(name);
        if (!key.isEmpty()) catalogue.titles.insert(key, slot);

        if (*season > 0) {
            auto date = entry.value(QStringLiteral("released")).toString();
            if (date.isEmpty()) date = entry.value(QStringLiteral("firstAired")).toString();
            date.truncate(10);
            const auto released = QDate::fromString(date, Qt::ISODate);
            catalogue.regularSeasons[*season].append({slot, released.toString(Qt::ISODate) == date ? released : QDate()});
        }
    }
    return catalogue;
}

QList<Slot> titleMatches(const Label& label, const QMultiHash<QString, Slot>& titles)
{
    for (const auto& title : label.titles) {
        auto hits = titles.values(title);
        hits.removeIf([&label](const Slot& slot) {
            return (label.season && slot.first != *label.season) || (label.special && slot.first != 0);
        });
        if (!hits.isEmpty()) return hits;
    }
    return {};
}

Numbering seasonOrder(QMap<int, QList<Episode>> seasons)
{
    Numbering order;
    int expectedSeason = 1;
    for (auto it = seasons.begin(); it != seasons.end(); ++it) {
        if (it.key() != expectedSeason++) return {};
        auto& entries = it.value();
        std::sort(entries.begin(), entries.end(), [](const Episode& left, const Episode& right) {
            return left.slot.second < right.slot.second;
        });
        int expectedEpisode = 1;
        for (const auto& episode : std::as_const(entries)) {
            if (episode.slot.second != expectedEpisode++) return {};
        }
        const auto first = order.episodes.size() + 1;
        order.episodes.append(entries);
        order.ranges.insert(it.key(), {first, order.episodes.size()});
    }
    return order;
}

bool hasCompleteNamedSequence(const QList<FileEvidence>& files, const QList<Episode>& order)
{
    if (order.isEmpty()) return false;
    QList<int> numbers;
    for (const auto& file : files) {
        if (file.label && !file.label->season && file.label->number && file.label->titles.isEmpty())
            numbers.append(*file.label->number);
    }
    if (numbers.size() != order.size()) return false;
    std::sort(numbers.begin(), numbers.end());

    // Adding season sizes is safe only when the local and catalogue sequences are
    // both complete and the catalogue order agrees with the original air dates.
    QDate previous;
    for (qsizetype i = 0; i < order.size(); ++i) {
        const auto released = order.at(i).released;
        if (numbers.at(i) != i + 1 || !released.isValid() || (previous.isValid() && released <= previous))
            return false;
        previous = released;
    }
    return true;
}

QSet<FolderSeason> continuedSeasons(const QList<FileEvidence>& files, const QHash<int, SeasonRange>& ranges)
{
    struct Evidence {
        bool numbersFit = true;
        QHash<int, Slot> titlesByNumber;
    };
    QHash<FolderSeason, Evidence> folders;
    for (const auto& file : files) {
        if (!file.label || !file.label->season || !file.label->number) continue;
        const int season = *file.label->season;
        const int number = *file.label->number;
        const auto range = ranges.constFind(season);
        if (range == ranges.cend()) continue;

        auto& evidence = folders[{file.folder, season}];
        if (number < range->first || number > range->last) evidence.numbersFit = false;
        if (number > range->last - range->first + 1 && file.titleMatches.size() == 1)
            evidence.titlesByNumber.insert(number, file.titleMatches.first());
    }

    QSet<FolderSeason> continued;
    for (auto it = folders.cbegin(); it != folders.cend(); ++it) {
        if (!it->numbersFit) continue;
        // Two distinct titles beyond the season length must corroborate a
        // release whose filenames number episodes continuously across seasons.
        QSet<Slot> titles;
        for (const auto& slot : it->titlesByNumber) titles.insert(slot);
        if (titles.size() >= 2) continued.insert(it.key());
    }
    return continued;
}

std::optional<Slot> candidate(const FileEvidence& file, const Catalogue& catalogue,
                              const QSet<FolderSeason>& continued, const QList<Episode>& absolute)
{
    if (!file.label) return std::nullopt;
    const auto& label = *file.label;
    if (label.season && !continued.contains({file.folder, *label.season})) {
        const Slot slot{*label.season, *label.number};
        if (label.titles.isEmpty() || file.titleMatches.contains(slot)) return slot;
        return std::nullopt;
    }
    if (!label.season && label.number && label.titles.isEmpty()) {
        if (catalogue.regularSeasons.size() == 1) return Slot{catalogue.regularSeasons.firstKey(), *label.number};
        if (*label.number > 0 && *label.number <= absolute.size()) return absolute.at(*label.number - 1).slot;
        return std::nullopt;
    }

    auto titles = file.titleMatches;
    if (!label.season && label.number)
        titles.removeIf([&label](const Slot& slot) { return slot.second != *label.number; });
    if (titles.size() == 1) return titles.first();
    return std::nullopt;
}

} // namespace

QList<VaultKit::SeasonEpisode> matchEpisodes(const QStringList& paths, const QString& imdb,
                                            const QString& showTitle, const QVariantList& videos)
{
    QList<VaultKit::SeasonEpisode> decisions(paths.size());
    if (paths.isEmpty() || imdb.isEmpty() || videos.isEmpty()) return decisions;
    const auto catalogue = indexCatalogue(imdb, videos);
    const auto series = titleKey(showTitle);
    const QRegularExpression namedNumber(QStringLiteral(R"(^%1 (?:episode )?(\d+)$)")
                                             .arg(QRegularExpression::escape(series)), unicode);

    QHash<QString, qsizetype> fileIndices;
    QList<FileEvidence> files;
    files.reserve(paths.size());
    for (const auto& path : paths) {
        if (fileIndices.contains(path)) continue;
        fileIndices.insert(path, files.size());
        const QFileInfo info(path);
        auto stem = info.fileName();
        const auto extension = stem.lastIndexOf(QLatin1Char('.'));
        if (extension > 0 && extension + 1 < stem.size()) stem.truncate(extension);
        auto label = episodeLabel(std::move(stem), series, namedNumber);
        auto hits = label ? titleMatches(*label, catalogue.titles) : QList<Slot>();
        files.append({info.path(), std::move(label), std::move(hits)});
    }

    const auto order = seasonOrder(catalogue.regularSeasons);
    const auto continued = continuedSeasons(files, order.ranges);
    const auto absolute = catalogue.regularSeasons.size() > 1 && hasCompleteNamedSequence(files, order.episodes)
        ? order.episodes : QList<Episode>();
    for (qsizetype i = 0; i < paths.size(); ++i) {
        const auto slot = candidate(files.at(fileIndices.value(paths.at(i))), catalogue, continued, absolute);
        if (slot && catalogue.slotCounts.value(*slot) == 1)
            decisions[i] = {true, slot->first, slot->second, false};
    }
    return decisions;
}

} // namespace VaultEpisodeMatcher
