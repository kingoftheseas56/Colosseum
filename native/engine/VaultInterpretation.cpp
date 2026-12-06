#include "VaultInterpretation.h"

#include "VaultKit.h"
#include "VaultLocation.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>

namespace VaultInterpretation {
namespace {

QString folded(const QString& value)
{
    return value.normalized(QString::NormalizationForm_C).simplified().toCaseFolded();
}

QString relativeFolder(const QString& scope, const QString& parent)
{
    const QString relative = QDir(scope).relativeFilePath(parent);
    return relative == QLatin1String(".") ? QString() : relative;
}

QString derivedKey(const QString& prefix, const QString& scope, const QStringList& fields)
{
    const QByteArray input = QJsonDocument(QJsonArray::fromStringList(fields)).toJson(QJsonDocument::Compact);
    return prefix + scope + QStringLiteral("::") + QString::fromLatin1(
        QCryptographicHash::hash(input, QCryptographicHash::Sha256).toHex());
}

void assignGroup(VaultIndex::FileRow& row, const QString& key, const QString& scope, const QString& title)
{
    row.groupKey = key;
    row.subtreePath = scope;
    row.groupTitle = title;
    row.subfolder = scope == row.path ? QString() : relativeFolder(scope, QFileInfo(row.path).path());
}

bool titlePrefix(const QString& title, const QString& prefix)
{
    return title == prefix || (title.startsWith(prefix) && !title.at(prefix.size()).isLetterOrNumber());
}

bool readingSection(const QString& label)
{
    static const QRegularExpression expression(QStringLiteral(
        R"(^(?:issues|chapters|specials?|extras|(?:volume|vol)[ ._-]*[0-9]{1,8})$)"),
        QRegularExpression::CaseInsensitiveOption);
    return expression.match(label).hasMatch();
}

bool specialSection(const QString& label)
{
    return label.compare(QLatin1String("Special"), Qt::CaseInsensitive) == 0
        || label.compare(QLatin1String("Specials"), Qt::CaseInsensitive) == 0
        || label.compare(QLatin1String("Extras"), Qt::CaseInsensitive) == 0;
}

QString comicFolderTitle(QString folderName)
{
    static const QRegularExpression rangePack(QStringLiteral(
        R"(\s+(?:comics?\s+)?[0-9]{1,8}\s*[-–]\s*[0-9]{1,8}(?:\s*\+?\s+specials?)?$)"),
        QRegularExpression::CaseInsensitiveOption);
    return folderName.remove(rangePack).trimmed();
}

QString orderNumber(const QString& raw)
{
    if (raw.isEmpty()) return QStringLiteral("999999999.999999999");
    return QStringLiteral("%1.%2")
        .arg(raw.section(QLatin1Char('.'), 0, 0).rightJustified(9, QLatin1Char('0')),
             raw.section(QLatin1Char('.'), 1, 1).leftJustified(9, QLatin1Char('0')));
}

QString fileOrder(const VaultIndex::FileRow& row)
{
    return VaultIndex::naturalSortKey(row.realName) + QLatin1Char('/') + row.path;
}

struct Position {
    int number = 0;
    int total = 0;
};

Position position(const QString& raw)
{
    static const QRegularExpression expression(QStringLiteral(R"(^([0-9]{1,4})(?:/([0-9]{1,4}))?$)"));
    const auto match = expression.match(raw.trimmed());
    if (!match.hasMatch()) return {};
    const int number = match.captured(1).toInt();
    const bool hasTotal = match.hasCaptured(2);
    const int total = match.captured(2).toInt();
    return !number || (hasTotal && total < number) ? Position{} : Position{number, total};
}

int discNumber(const QString& name)
{
    static const QRegularExpression expression(QStringLiteral(R"(^(?:cd|disc|disk)[ ._-]*([0-9]{1,4})$)"),
                                               QRegularExpression::CaseInsensitiveOption);
    return expression.match(name).captured(1).toInt();
}

int fileTrackNumber(const QString& name)
{
    static const QRegularExpression expression(QStringLiteral(R"(^([0-9]{1,4})(?:[ ._-]|$))"));
    return expression.match(QFileInfo(name).completeBaseName()).captured(1).toInt();
}

constexpr QLatin1StringView audiobookPrefix("audiobook::");

bool audiobookMarker(const QString& value)
{
    static const QRegularExpression marker(QStringLiteral(
        R"(\b(?:audio[ ._-]*books?|(?:un)?abridged|gra(?:ph|hp)ic[ ._-]*audio)\b)"),
        QRegularExpression::CaseInsensitiveOption);
    return marker.match(value).hasMatch();
}

struct ChapterName {
    int track = 0;
    int chapter = 0;
    QString edge;
    bool interlude = false;
};

ChapterName chapterName(const QString& fileName)
{
    static const QRegularExpression chapter(QStringLiteral(R"(\b(?:chapter|chatper)[ ._-]+([0-9]{1,4})\b)"),
                                            QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression edge(QStringLiteral(
        R"((?:^(?:[0-9]{1,4}[ ._-]+)?| - )(introduction|intro|prelude|prologue|epilogue|afterword|appendix|endnote|outro)\b)"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression interlude(QStringLiteral(R"(\binterlude[ ._-]+[0-9]{1,4}\b)"),
                                              QRegularExpression::CaseInsensitiveOption);
    const QString stem = QFileInfo(fileName).completeBaseName();
    return {fileTrackNumber(fileName), chapter.match(stem).captured(1).toInt(),
            edge.match(stem).captured(1).toLower(), interlude.match(stem).hasMatch()};
}

int chapterPosition(const ChapterName& name)
{
    if (name.chapter) return name.chapter;
    static const QHash<QString, int> sections{
        {QStringLiteral("introduction"), -3}, {QStringLiteral("intro"), -3}, {QStringLiteral("prelude"), -2},
        {QStringLiteral("prologue"), -1}, {QStringLiteral("epilogue"), 10000}, {QStringLiteral("afterword"), 10001},
        {QStringLiteral("appendix"), 10002}, {QStringLiteral("endnote"), 10003}, {QStringLiteral("outro"), 10004}};
    return sections.value(name.edge);
}

void applyAudioGroups(QList<VaultIndex::FileRow>& rows, const VaultKit::CancellationToken* cancel = nullptr)
{
    QHash<QPair<QString, QString>, QList<qsizetype>> folders;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        if (cancel && cancel->isCancelled()) return;
        auto& row = rows[i];
        if (row.kind != QLatin1String("audio")) continue;
        // An album or an edition identified by tags already has its own recording boundary.
        if (hasAudioTagGroup(row.groupKey))
            continue;
        const QFileInfo file(row.path);
        const bool singleBook = file.suffix().compare(QLatin1String("m4b"), Qt::CaseInsensitive) == 0
            || audiobookMarker(file.completeBaseName())
            || (!row.identitySuppressed && row.identityWorld == QLatin1String("Biblio")
                && !row.identityId.isEmpty());
        const auto key = singleBook ? QString(audiobookPrefix) + row.path : row.path;
        assignGroup(row, key, row.path, row.displayTitle);
        row.sortKey = VaultIndex::naturalSortKey(row.realName);
        // A self-contained M4B is a recording of its own, even beside numbered MP3s.
        if (file.suffix().compare(QLatin1String("m4b"), Qt::CaseInsensitive) != 0)
            folders[{row.rootPath, file.path()}].append(i);
    }

    static const QRegularExpression numberedBook(QStringLiteral(R"(^(?:book[ ._-]+)?[0-9]{1,4}[ ._-]+(.+)$)"),
                                                 QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression genericFolder(QStringLiteral(R"(^(?:audio[ ._-]*books?|books?|audio|media|downloads)$)"),
                                                  QRegularExpression::CaseInsensitiveOption);
    for (auto folder = folders.cbegin(); folder != folders.cend(); ++folder) {
        if (cancel && cancel->isCancelled()) return;
        const auto& members = folder.value();
        if (members.size() < 2) continue;
        const auto& [rootPath, scope] = folder.key();
        const QString folderName = QFileInfo(scope).fileName();
        if (folderName.isEmpty() || genericFolder.match(folderName).hasMatch()) continue;
        const auto numbered = numberedBook.match(folderName);
        const bool explicitBook = numbered.hasMatch() && folderName.startsWith(QLatin1String("book"), Qt::CaseInsensitive);
        QList<ChapterName> names;
        QSet<int> tracks;
        QSet<int> chapters;
        QSet<QString> identities;
        int chapterFiles = 0;
        bool bookEdge = false;
        bool namedRecording = audiobookMarker(scope);
        for (qsizetype index : members) {
            const auto& row = rows.at(index);
            const auto name = chapterName(row.realName);
            if (name.chapter || name.interlude || !name.edge.isEmpty()) names.append(name);
            if (name.track) tracks.insert(name.track);
            if (name.chapter) {
                chapters.insert(name.chapter);
                ++chapterFiles;
            }
            if (!row.identitySuppressed && !row.identityId.isEmpty()) identities.insert(row.identityId);
            namedRecording = namedRecording || audiobookMarker(row.realName);
            bookEdge = bookEdge || name.edge == QLatin1String("prelude") || name.edge == QLatin1String("prologue")
                || name.edge == QLatin1String("epilogue") || name.edge == QLatin1String("afterword");
        }
        // A sequence of numbers by itself also describes a music album. Require
        // independent book evidence and at least two explicitly named chapters.
        if (names.size() != members.size() || identities.size() > 1
            || chapters.size() < 2 || chapters.size() != chapterFiles
            || (!namedRecording && !bookEdge && !explicitBook))
            continue;
        const bool orderedTracks = tracks.size() == members.size();
        QList<int> positions;
        QSet<int> used;
        for (const auto& name : std::as_const(names)) {
            const int position = orderedTracks ? name.track : chapterPosition(name);
            if (!position || used.contains(position)) break;
            used.insert(position);
            positions.append(position);
        }
        if (positions.size() != members.size()) continue;
        const QString title = numbered.hasMatch() ? numbered.captured(1).trimmed() : folderName;
        const auto key = derivedKey(QString(audiobookPrefix), scope, {rootPath});
        for (qsizetype i = 0; i < members.size(); ++i) {
            auto& row = rows[members.at(i)];
            assignGroup(row, key, scope, title);
            row.sortKey = orderNumber(QString::number(positions.at(i) + 4)) + QLatin1Char('/') + fileOrder(row);
        }
    }
}

QString comicScope(const VaultIndex::FileRow& row, const ReadingUnits& units)
{
    const QFileInfo file(row.path);
    const QFileInfo parent(file.path());
    const QString parentLabel = parent.fileName();
    const QString title = folded(units.title);
    const bool inSection = readingSection(parentLabel) && parent.filePath() != row.rootPath;
    const QString candidate = inSection ? parent.path() : parent.filePath();
    const QString candidateFolder = QFileInfo(candidate).fileName();
    const QString folderTitle = comicFolderTitle(candidateFolder);
    const QString candidateTitle = folded(folderTitle);
    if (!candidateTitle.isEmpty() && !readingSection(candidateFolder)) {
        if ((units.inferredIssue || !units.issue.isEmpty()) && title == candidateTitle)
            return candidate;
        if (units.special && titlePrefix(title, candidateTitle)
            && (inSection || candidateFolder != folderTitle
                || title.startsWith(candidateTitle + QStringLiteral(" - "))))
            return candidate;
    }
    // Inferred issue numbers need exact folder-title agreement. In a loose
    // directory, distinct issue numbers with the same stem supply the evidence.
    if (units.inferredIssue) return {};
    if (inSection && parent.path() != row.rootPath) {
        const QString above = folded(QFileInfo(parent.path()).fileName());
        if (title.isEmpty() || titlePrefix(above, title) || titlePrefix(title, above))
            return parent.path();
    }
    if (parent.filePath() == row.rootPath || readingSection(parentLabel))
        return {};
    const QString label = folded(parentLabel);
    const bool numbered = !units.volume.isEmpty() || !units.chapter.isEmpty() || !units.issue.isEmpty()
        || !units.part.isEmpty() || units.special;
    if (!title.isEmpty() && (label == title || (numbered && titlePrefix(label, title))))
        return parent.filePath();
    // A bare unit can inherit a specifically named story subfolder, but an
    // unqualified number in a broad folder provides no work identity.
    if (!units.part.isEmpty() && parent.path() != row.rootPath
        && (title.isEmpty() || title.endsWith(QStringLiteral(" - ") + label)))
        return parent.filePath();
    return {};
}

} // namespace

ReadingUnits readingUnits(const QString& fileName)
{
    static const QRegularExpression expression(QStringLiteral(
        R"((?:^|[\s_.(–—-])(?:(volume|vol\.?|v|chapter|ch\.?|c|issue|#|part|pt\.?|specials?|sp)[\s._#-]*)([0-9]{1,8}(?:\.[0-9]{1,8})?)(?:\s*[-–]\s*([0-9]{1,8}(?:\.[0-9]{1,8})?))?(?![^\W_]|\.[0-9]))"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression trailingSeparators(QStringLiteral(R"([\s_.(–—-]+$)"));
    static const QRegularExpression leadingRelease(QStringLiteral(R"(^(?:\[[^\]]+\]\s*)+)"));
    static const QRegularExpression chapterRevision(QStringLiteral(
        R"(((?:^|[\s_.(–—-])(?:chapter|ch\.?|c)[\s._#-]*[0-9]{1,8}(?:\.[0-9]{1,8})?)v[0-9]{1,3}(?=$|[\s_.(\[]))"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression bareIssue(QStringLiteral(
        R"(^(.+?)[\s_.–—-]+([0-9]{1,4}(?:\.[0-9]{1,8})?)\s*((?:\([^()]*\)\s*|\[[^\[\]]*\]\s*)*)$)"));
    static const QRegularExpression namedSpecial(QStringLiteral(
        R"(\bspecials?\b(?:\s+(?:[\p{L}]+\s+)?issue)?\s*(?:\([^()]*\)\s*|\[[^\[\]]*\]\s*)*$)"),
        QRegularExpression::CaseInsensitiveOption);
    QString stem = QFileInfo(fileName).completeBaseName();
    stem.remove(leadingRelease);
    stem = stem.trimmed();
    stem.replace(chapterRevision, QStringLiteral("\\1"));
    ReadingUnits units;
    auto matches = expression.globalMatch(stem);
    qsizetype firstUnit = stem.size();
    while (matches.hasNext()) {
        const auto match = matches.next();
        firstUnit = qMin(firstUnit, match.capturedStart());
        const QString marker = match.captured(1).toLower();
        if (marker.startsWith(QLatin1Char('v'))) {
            if (units.volume.isEmpty()) units.volume = match.captured(2);
        } else if (marker.startsWith(QLatin1Char('c'))) {
            if (units.chapter.isEmpty()) {
                units.chapter = match.captured(2);
                units.chapterEnd = match.captured(3);
            }
        } else if (marker == QLatin1String("#") || marker == QLatin1String("issue")) {
            if (units.issue.isEmpty()) {
                units.issue = match.captured(2);
                units.issueEnd = match.captured(3);
            }
        } else if (marker.startsWith(QLatin1Char('p'))) {
            if (units.part.isEmpty()) units.part = match.captured(2);
        } else {
            units.special = true;
        }
    }
    units.title = stem.left(firstUnit).remove(trailingSeparators).trimmed();
    if (firstUnit == stem.size()) {
        const auto match = bareIssue.match(stem);
        const QString number = match.captured(2);
        const int integer = number.toInt();
        if (match.hasMatch() && (number.size() != 4 || integer < 1900 || integer > 2099)) {
            units.title = match.captured(1).trimmed();
            units.issue = number;
            units.inferredIssue = true;
            units.looseIssueQualifier = folded(match.captured(3));
        }
    }
    const QString parent = QFileInfo(QFileInfo(fileName).path()).fileName();
    const auto parentUnit = expression.match(parent);
    if (units.volume.isEmpty() && parentUnit.hasMatch() && parentUnit.capturedStart() == 0
        && parentUnit.capturedEnd() == parent.size() && parentUnit.captured(1).startsWith(QLatin1Char('v'), Qt::CaseInsensitive))
        units.volume = parentUnit.captured(2);
    units.special = units.special || specialSection(parent) || namedSpecial.match(stem).hasMatch();
    return units;
}

ChapterFolder mangaChapterFolder(const QString& path)
{
    static const QRegularExpression numbered(QStringLiteral(
        R"(^(?:(.*?\p{L}.*?)[ ._-]+)?([0-9]{1,4}(?:\.[0-9]{1,8})?)(?:\s*[-–]\s*([0-9]{1,4}(?:\.[0-9]{1,8})?))?(?:\s+.+)?$)"));
    static const QRegularExpression collectionLabel(QStringLiteral(
        R"(^(?:chapters?|manga|[0-9]+(?:\s*[-–]\s*[0-9]+)?)$)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression mangaSuffix(QStringLiteral(R"([ ._-]+manga$)"),
                                                 QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression nonLetters(QStringLiteral(R"([^\p{L}\p{N}]+)"));
    const auto seriesTitle = [](const QString& name) {
        return VaultKit::cleanMediaFolderTitle(name).remove(mangaSuffix).trimmed();
    };
    const auto titleKey = [](QString title) { return title.toCaseFolded().remove(nonLetters); };

    // Some releases put an unknown-volume label ahead of the chapter title.
    // The stripped name must independently match the containing series.
    static const QRegularExpression unknownVolumeLabel(QStringLiteral(R"(^(?:volume|vol\.?)\s+tbd\s*[-–—]\s*)"),
                                                      QRegularExpression::CaseInsensitiveOption);
    const QFileInfo folder(path);
    const auto volumeLabel = unknownVolumeLabel.match(folder.fileName());
    if (volumeLabel.hasMatch()) {
        const auto name = folder.fileName().mid(volumeLabel.capturedEnd());
        if (!unknownVolumeLabel.match(name).hasMatch()) {
            const auto chapter = mangaChapterFolder(folder.dir().filePath(name));
            const auto parentName = folder.dir().dirName();
            static const QRegularExpression releaseNotes(QStringLiteral(R"(\[[^\]]+\])"));
            const auto bareName = QString(parentName).remove(releaseNotes);
            const auto key = titleKey(chapter.seriesTitle);
            if (!chapter.chapter.isEmpty() && (key == titleKey(seriesTitle(parentName))
                || key == titleKey(seriesTitle(bareName))))
                return chapter;
        }
    }

    const auto units = readingUnits(path + QStringLiteral(".cbz")); // preserve folder names ending in a decimal
    if (!units.volume.isEmpty() || !units.part.isEmpty() || units.special
        || (!units.issue.isEmpty() && !units.inferredIssue))
        return {};
    ChapterFolder result;
    QString title = units.title;
    if (!units.chapter.isEmpty()) {
        result.chapter = units.chapter;
        result.chapterEnd = units.chapterEnd;
    } else {
        const auto match = numbered.match(QFileInfo(path).fileName());
        if (!match.hasMatch()) return {};
        title = match.captured(1);
        result.chapter = match.captured(2);
        result.chapterEnd = match.captured(3);
        const int possibleYear = result.chapter.toInt();
        if (result.chapter.size() == 4 && possibleYear >= 1900 && possibleYear <= 2099)
            return {};
    }
    if (!result.chapterEnd.isEmpty() && result.chapterEnd.toDouble() <= result.chapter.toDouble())
        return {};

    QDir parent = QFileInfo(path).dir();
    while (!parent.isRoot() && collectionLabel.match(parent.dirName()).hasMatch()) {
        if (!parent.cdUp()) return {};
    }
    if (parent.isRoot()) return {};
    const QString parentTitle = seriesTitle(parent.dirName());
    result.seriesTitle = title.isEmpty() ? parentTitle : seriesTitle(title);
    if (result.seriesTitle.isEmpty() || collectionLabel.match(result.seriesTitle).hasMatch())
        return {};
    const QString key = titleKey(result.seriesTitle);
    if (key == titleKey(parentTitle)) {
        result.seriesTitle = parentTitle;
        for (QDir ancestor = parent; !ancestor.isRoot() && ancestor.cdUp() && !ancestor.isRoot();) {
            if (titleKey(seriesTitle(ancestor.dirName())) != key) break;
            parent = ancestor;
        }
    }
    result.seriesPath = parent.absolutePath();
    return result;
}

VolumeArchive mangaVolumeArchive(const QString& path)
{
    static const QRegularExpression numberedVolume(QStringLiteral(
        R"((?:^|[\s_.(–—-])(?:volume|vol\.?|v)[\s._#-]*[0-9]+)"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression editionOrRange(QStringLiteral(
        R"((?:\bomnibus\b|\bbox[ ._-]+set\b|\b[0-9]+[ ._-]+in[ ._-]+[0-9]+\b)|\d+\s*[-–—]\s*(?:(?:volume|vol\.?|v)[ ._-]*)?\d+)"),
        QRegularExpression::CaseInsensitiveOption);
    const QFileInfo file(path);
    if (VaultKit::kindForFile(path) != VaultKit::MediaKind::Comic) return {};
    const auto units = readingUnits(path);
    if (units.volume.toInt() <= 0 || !units.chapter.isEmpty() || !units.issue.isEmpty()
        || !units.part.isEmpty() || units.special)
        return {};
    const auto label = file.completeBaseName();
    auto markers = numberedVolume.globalMatch(label);
    if (!markers.hasNext()) return {}; // a numbered parent folder is insufficient evidence
    const auto marker = markers.next();
    if (markers.hasNext() || editionOrRange.match(label.mid(marker.capturedStart())).hasMatch()
        || editionOrRange.match(units.title).hasMatch())
        return {};
    const QString title = units.title.isEmpty()
        ? VaultKit::cleanMediaFolderTitle(file.dir().dirName()) : units.title;
    if (title.isEmpty() || VaultKit::normalizedTitle(title).isEmpty()) return {};
    return {file.absolutePath(), title, units.volume};
}

void applyGroups(QList<VaultIndex::FileRow>& rows, const VaultKit::CancellationToken* cancel,
                 const QSet<QString>& preserveComicPaths)
{
    applyAudioGroups(rows, cancel);
    // Counts are keyed by literal parent and conservatively folded stem. Never
    // use catalogue normalization to decide membership or update file IDs.
    QHash<QString, QHash<QString, int>> numberedSiblings;
    QHash<QString, QHash<QPair<QString, QString>, QSet<QString>>> issueSiblings;
    QList<ReadingUnits> parsed;
    parsed.reserve(rows.size());
    for (const auto& row : std::as_const(rows)) {
        if (cancel && cancel->isCancelled()) return;
        auto units = row.kind == QLatin1String("comic") ? readingUnits(row.path) : ReadingUnits{};
        if (!units.title.isEmpty()) {
            const QString parent = QFileInfo(row.path).path();
            const QString title = folded(units.title);
            if (!units.special && !units.issue.isEmpty())
                issueSiblings[parent][{title, units.looseIssueQualifier}].insert(orderNumber(units.issue));
            if ((!units.part.isEmpty() || !units.issue.isEmpty() || !units.chapter.isEmpty()
                || !units.volume.isEmpty()) && !units.inferredIssue)
                ++numberedSiblings[parent][title];
        }
        parsed.append(std::move(units));
    }

    for (qsizetype i = 0; i < rows.size(); ++i) {
        if (cancel && cancel->isCancelled()) return;
        auto& row = rows[i];
        if (row.kind == QLatin1String("video")
            && VaultKit::videoEpisodeContext(row.path).conflict) {
            assignGroup(row, row.path, row.path, row.displayTitle);
            continue;
        }
        if (row.kind != QLatin1String("comic")) continue;
        const auto& units = parsed[i];
        const QString parent = QFileInfo(row.path).path();
        const QString scope = comicScope(row, units);
        const QString prefix = QStringLiteral("comic::");
        if (!preserveComicPaths.contains(row.path)) {
            if (!scope.isEmpty()) {
                assignGroup(row, prefix + scope, scope, comicFolderTitle(QFileInfo(scope).fileName()));
            } else {
                const QString title = folded(units.title);
                const auto issueKey = qMakePair(title, units.looseIssueQualifier);
                const bool looseIssues = !units.issue.isEmpty()
                    && issueSiblings.value(parent).value(issueKey).size() > 1;
                if (!title.isEmpty() && (looseIssues
                    || (!units.inferredIssue && numberedSiblings.value(parent).value(title) > 1))) {
                    QStringList fields{title};
                    if (!units.looseIssueQualifier.isEmpty()) fields.append(units.looseIssueQualifier);
                    assignGroup(row, derivedKey(prefix, parent, fields), parent, units.title);
                } else {
                    assignGroup(row, prefix + row.path, row.path, row.displayTitle);
                }
            }
        }
        // Exact decimal tokens and ranges are kept separate in ReadingUnits.
        // Volumes, chapters, issues and parts occupy distinct sort dimensions.
        const bool special = units.special || specialSection(QFileInfo(parent).fileName());
        row.sortKey = (special ? QStringLiteral("1/") : QStringLiteral("0/"))
            + orderNumber(units.volume) + QLatin1Char('/')
            + orderNumber(units.chapter) + QLatin1Char('/')
            + orderNumber(units.issue) + QLatin1Char('/')
            + orderNumber(units.part) + QLatin1Char('/') + fileOrder(row);
    }
}

bool refreshIndexedComicGroups(VaultIndex& index, const QVariantMap& kindOverrides,
                               const QSet<QString>& syntheticRoots)
{
    constexpr QLatin1StringView comicPrefix("comic::");
    QStringList declaredScopes;
    for (const QString& key : kindOverrides.keys()) {
        const QString scope = key.startsWith(comicPrefix) ? key.mid(comicPrefix.size()) : key;
        if (!scope.contains(QStringLiteral("::"))) declaredScopes.append(scope);
    }

    auto rows = index.rowsForKind(QStringLiteral("comic"));
    rows.removeIf([&](const VaultIndex::FileRow& row) {
        return VaultKit::kindForFile(row.path) != VaultKit::MediaKind::Comic
            || syntheticRoots.contains(VaultLocation::normalize(row.rootPath))
            || kindOverrides.contains(VaultLocation::normalize(row.groupKey))
            || !VaultKit::ownerRootForPath(declaredScopes, row.path).isEmpty();
    });
    const auto priorRows = rows;
    applyGroups(rows);
    QList<VaultIndex::FileRow> changed;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        const auto& row = rows.at(i);
        const auto& prior = priorRows.at(i);
        if (row.groupKey != prior.groupKey || row.groupTitle != prior.groupTitle
            || row.subtreePath != prior.subtreePath || row.subfolder != prior.subfolder
            || row.sortKey != prior.sortKey)
            changed.append(row);
    }
    return changed.isEmpty() || index.upsertMany(changed);
}

bool isAudiobook(const VaultIndex::FileRow& row)
{
    if (row.kind != QLatin1String("audio")) return false;
    if (row.groupKey.startsWith(audiobookPrefix)) return true;
    if (!row.identitySuppressed && row.identityWorld == QLatin1String("Biblio") && !row.identityId.isEmpty())
        return true;
    // Legacy tag groups predate the recording prefix. Keep established copies
    // browseable when the path or container independently identifies the medium.
    const QFileInfo file(row.path);
    return file.suffix().compare(QLatin1String("m4b"), Qt::CaseInsensitive) == 0
        || audiobookMarker(file.completeBaseName())
        || (row.groupKey.startsWith(QLatin1String("audio::")) && audiobookMarker(file.path()));
}

QVariantMap audiobookWorkEvidence(const VaultIndex::FileRow& row)
{
    static const auto option = QRegularExpression::CaseInsensitiveOption;
    static const QRegularExpression bookNumber(QStringLiteral(R"(^(?:book[ ._-]+)?([0-9]{1,4})[ ._-]+(.+)$)"), option);
    static const QRegularExpression pack(QStringLiteral(R"(^(.+?)\s+audio[ ._-]*books?\b)"), option);
    static const QRegularExpression reader(QStringLiteral(R"(\bread by\s+([^;\[]+))"), option);
    static const QRegularExpression seriesAuthor(QStringLiteral(R"(^(.+?)\s+-\s+(.+)$)"), option);
    static const QRegularExpression dramatized(QStringLiteral(R"(\bgra(?:ph|hp)ic[ ._-]*audio\b)"), option);
    static const QRegularExpression multipart(QStringLiteral(
        R"(^(.+?)\s+([0-9]{1,4})\s+-\s+(.+?)\s+\(([0-9]{1,3}) of ([0-9]{1,3})\)$)"), option);
    const auto folder = QFileInfo(row.subtreePath == row.path ? QFileInfo(row.path).path() : row.subtreePath);
    const auto parent = QFileInfo(folder.path()).fileName();
    QString title = row.groupTitle;
    QString author = row.author;
    QString series;
    QString narrator;
    QString edition;
    int number = 0;
    int part = 0;
    int partCount = 0;
    const auto numbered = bookNumber.match(folder.fileName());
    if (numbered.hasMatch() && row.subtreePath != row.path) {
        number = numbered.captured(1).toInt();
        if (const auto release = pack.match(parent); release.hasMatch()) {
            series = release.captured(1).trimmed();
            narrator = reader.match(parent).captured(1).trimmed();
        } else if (const auto credit = seriesAuthor.match(parent); credit.hasMatch()) {
            series = credit.captured(1).trimmed();
            if (author.isEmpty()) author = credit.captured(2).trimmed();
        }
    }
    if (dramatized.match(row.realName).hasMatch() || dramatized.match(folder.fileName()).hasMatch()) {
        edition = QStringLiteral("GraphicAudio");
        if (const auto release = multipart.match(folder.fileName()); release.hasMatch()) {
            series = release.captured(1).trimmed();
            number = release.captured(2).toInt();
            title = release.captured(3).trimmed();
            part = release.captured(4).toInt();
            partCount = release.captured(5).toInt();
        }
    }
    return {
        {QStringLiteral("title"), title}, {QStringLiteral("author"), author},
        {QStringLiteral("series"), series}, {QStringLiteral("number"), number},
        {QStringLiteral("narrator"), narrator}, {QStringLiteral("edition"), edition},
        {QStringLiteral("part"), part}, {QStringLiteral("partCount"), partCount},
        {QStringLiteral("suppressed"), row.identitySuppressed}
    };
}

bool refreshIndexedAudiobookGroups(VaultIndex& index, const QSet<QString>& syntheticRoots)
{
    auto rows = index.rowsForKind(QStringLiteral("audio"));
    rows.removeIf([&](const VaultIndex::FileRow& row) {
        return syntheticRoots.contains(VaultLocation::normalize(row.rootPath));
    });
    const auto priorRows = rows;
    applyAudioGroups(rows);
    QList<VaultIndex::FileRow> changed;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        auto& row = rows[i];
        const auto& prior = priorRows.at(i);
#ifndef Q_OS_ANDROID
        // The old desktop tag pass required a genre and album artist. Give
        // tracks it left loose one pass under the updated album rules.
        if (row.metadataSource == QLatin1String("Audio tags")
            && row.groupKey == row.path && !isAudiobook(row))
            row.metadataSource.clear();
#endif
        if (row.groupKey != prior.groupKey || row.groupTitle != prior.groupTitle
            || row.subtreePath != prior.subtreePath || row.subfolder != prior.subfolder
            || row.sortKey != prior.sortKey || row.metadataSource != prior.metadataSource)
            changed.append(row);
    }
    return changed.isEmpty() || index.upsertMany(changed);
}

void applyAudioTags(QList<VaultIndex::FileRow>& rows, const QHash<QString, AudioTags>& tags)
{
    static const QRegularExpression spokenGenre(QStringLiteral(
        R"((?:^|[;,/])\s*(?:speech|spoken[ ._-]+word|podcasts?|lectures?|narration|radio[ ._-]+drama)\s*(?:$|[;,/]))"));
    for (auto& row : rows) {
        if (row.kind != QLatin1String("audio")) continue;
        const auto tag = tags.constFind(row.path);
        if (tag == tags.constEnd()) continue;

        const QFileInfo file(row.path);
        const QFileInfo parent(file.path());
        const int folderDisc = discNumber(parent.fileName());
        const QString scope = folderDisc && parent.path() != row.rootPath
            ? parent.path() : parent.filePath();
        const Position disc = position(tag->disc);
        const Position track = position(tag->track);
        const int namedTrack = fileTrackNumber(row.realName);
        const QString genre = folded(tag->genre);
        const bool book = genre.contains(QLatin1String("audiobook"))
            || genre.contains(QLatin1String("audio book"));
        const bool taggedPosition = track.number > 0 && (!namedTrack || namedTrack == track.number);
        const bool hasGenre = !genre.isEmpty() && genre != QLatin1String("other") && genre != QLatin1String("unknown");
        const bool music = !book && !spokenGenre.match(genre).hasMatch()
            && (hasGenre || (taggedPosition && !audiobookMarker(scope)));
        const QString title = (tag->album.isEmpty() && book ? tag->title : tag->album).trimmed();
        const QString albumArtist = tag->albumArtist.trimmed();
        const QString credit = albumArtist.isEmpty() && (book || taggedPosition)
            ? tag->artist.trimmed() : albumArtist;
        if (!tag->title.trimmed().isEmpty()) row.displayTitle = tag->title.trimmed();
        if (row.groupKey.startsWith(audiobookPrefix) && row.subtreePath != row.path) {
            // Tags arrive incrementally. Keep the chapter sequence intact when
            // only part of a folder has useful album or genre data.
            if (book && !credit.isEmpty()) row.author = credit;
            continue;
        }
        if (!book && isAudiobook(row))
            continue;
        if (title.isEmpty() || credit.isEmpty() || (!music && !book)) {
            if (row.groupKey == row.path && !row.displayTitle.isEmpty())
                row.groupTitle = row.displayTitle;
            continue;
        }
        const QString role = book ? QStringLiteral("book") : QStringLiteral("album");
        const QString key = derivedKey(book ? QString(taggedAudiobookPrefix) : QStringLiteral("audio::"), scope,
            {role, folded(title), folded(credit), book ? folded(tag->narrator) : QString(),
             folded(tag->date), folded(tag->language), folded(tag->edition), QString::number(disc.total)});
        assignGroup(row, key, scope, title);
        row.author = credit;
        const bool conflict = (folderDisc && disc.number && folderDisc != disc.number)
            || (namedTrack && track.number && namedTrack != track.number)
            || (!tag->disc.trimmed().isEmpty() && !disc.number)
            || (!tag->track.trimmed().isEmpty() && !track.number);
        if (conflict) {
            row.sortKey = QStringLiteral("1/") + fileOrder(row);
        } else {
            const int effectiveDisc = disc.number ? disc.number : qMax(folderDisc, 1);
            const int effectiveTrack = track.number ? track.number : namedTrack;
            row.sortKey = QStringLiteral("0/") + orderNumber(QString::number(effectiveDisc)) + QLatin1Char('/')
                + orderNumber(effectiveTrack ? QString::number(effectiveTrack) : QString()) + QLatin1Char('/') + fileOrder(row);
        }
    }
}

} // namespace VaultInterpretation
