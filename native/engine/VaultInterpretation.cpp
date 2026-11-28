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
        R"((?:^|[\s_.(–—-])(?:(volume|vol\.?|v|chapter|ch\.?|c|issue|#|part|pt\.?|specials?|sp)[\s._#-]*)([0-9]{1,8}(?:\.[0-9]{1,8})?)(?:\s*[-–]\s*([0-9]{1,8}(?:\.[0-9]{1,8})?))?(?![\w]|\.[0-9]))"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression trailingSeparators(QStringLiteral(R"([\s_.(–—-]+$)"));
    static const QRegularExpression leadingRelease(QStringLiteral(R"(^(?:\[[^\]]+\]\s*)+)"));
    static const QRegularExpression bareIssue(QStringLiteral(
        R"(^(.+?)[\s_.–—-]+([0-9]{1,4}(?:\.[0-9]{1,8})?)\s*((?:\([^()]*\)\s*|\[[^\[\]]*\]\s*)*)$)"));
    static const QRegularExpression namedSpecial(QStringLiteral(
        R"(\bspecials?\b(?:\s+(?:[\p{L}]+\s+)?issue)?\s*(?:\([^()]*\)\s*|\[[^\[\]]*\]\s*)*$)"),
        QRegularExpression::CaseInsensitiveOption);
    QString stem = QFileInfo(fileName).completeBaseName();
    stem.remove(leadingRelease);
    stem = stem.trimmed();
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

void applyGroups(QList<VaultIndex::FileRow>& rows, const VaultKit::CancellationToken* cancel,
                 const QSet<QString>& preserveComicPaths)
{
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
        if (row.kind == QLatin1String("audio")) {
            assignGroup(row, row.path, row.path, row.displayTitle);
            continue;
        }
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

void applyAudioTags(QList<VaultIndex::FileRow>& rows, const QHash<QString, AudioTags>& tags)
{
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
        const bool music = !book && !genre.isEmpty() && genre != QLatin1String("speech")
            && genre != QLatin1String("spoken word") && genre != QLatin1String("podcast")
            && genre != QLatin1String("lecture") && genre != QLatin1String("other");
        const QString title = (tag->album.isEmpty() && book ? tag->title : tag->album).trimmed();
        const QString credit = (book && tag->albumArtist.isEmpty() ? tag->artist : tag->albumArtist).trimmed();
        if (!tag->title.trimmed().isEmpty()) row.displayTitle = tag->title.trimmed();
        if (title.isEmpty() || credit.isEmpty() || (!music && !book)) {
            if (!row.displayTitle.isEmpty()) row.groupTitle = row.displayTitle;
            continue;
        }
        const QString role = book ? QStringLiteral("book") : QStringLiteral("album");
        const QString key = derivedKey(QStringLiteral("audio::"), scope,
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
