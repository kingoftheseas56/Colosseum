#include "VaultKit.h"

#include "VaultEpisodeFilename.h"
#include "MediaTitleNormalization.h"
#include "VaultLocation.h"

#include <QCollator>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>

namespace VaultKit {

// ── Ignore layer 1: hard-coded system/junk dirs (ScannerUtils port) ───
static const QStringList kIgnoreDirs = {
    "__macosx", "node_modules", ".git", ".svn", ".hg",
    "@eadir", "$recycle.bin", "system volume information"
};

bool isIgnoredDir(const QString& dirName)
{
    if (dirName.startsWith('.'))
        return true;
    return kIgnoreDirs.contains(dirName.toLower());
}

bool isDirectDirectory(const QFileInfo& info)
{
    return !info.isSymLink() && !info.isJunction()
        && VaultLocation::normalize(info.canonicalFilePath()) == VaultLocation::normalize(info.absoluteFilePath());
}

// ── Ignore layer 2: user scanIgnore needles (Groundworks contract) ────
QStringList sanitizeIgnoreNeedles(const QStringList& needles)
{
    QStringList out;
    QSet<QString> seen;
    for (const QString& raw : needles) {
        const QString s = raw.trimmed();
        if (s.isEmpty())
            continue;
        const QString key = s.toLower();
        if (seen.contains(key))
            continue;
        seen.insert(key);
        out.append(s);
        if (out.size() >= 200) // Groundworks cap
            break;
    }
    return out;
}

bool pathHitsNeedle(const QString& path, const QStringList& needles)
{
    if (needles.isEmpty())
        return false;
    const QString hay = path.toLower();
    for (const QString& n : needles) {
        if (hay.contains(n.toLower()))
            return true;
    }
    return false;
}

// ── Subdirectory listing ──────────────────────────────────────────────
QStringList listImmediateSubdirs(const QString& rootPath, const QStringList& needles,
                                 const VaultLocation::PersonalPaths& personal)
{
    QStringList result;
    if (personal.excludes(rootPath, true))
        return result;
    const auto entries = QDir(rootPath).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
    for (const auto& entry : entries) {
        if (entry.isJunction() || isIgnoredDir(entry.fileName()))
            continue;
        if (personal.excludes(entry.absoluteFilePath(), true) || pathHitsNeedle(entry.absoluteFilePath(), needles))
            continue;
        result.append(entry.absoluteFilePath());
    }
    return result;
}

static QList<QRegularExpression> compileNameFilters(const QStringList& filters)
{
    QList<QRegularExpression> compiled;
    for (const QString& filter : filters) {
        compiled.append(QRegularExpression(QRegularExpression::wildcardToRegularExpression(filter),
                                           QRegularExpression::CaseInsensitiveOption));
    }
    return compiled;
}

static void walkEntries(const QString& directory, const QList<QRegularExpression>& filters,
                        const CancellationToken* cancel, const QStringList& needles,
                        const VaultLocation::PersonalPaths& personal,
                        const std::function<void(bool)>& onEntry, int depth,
                        const QString& scope, QMap<QString, QStringList>& result,
                        bool groupAtRoot)
{
    if (depth > kMaxWalkDepth || (cancel && cancel->isCancelled())
        || personal.excludes(directory, true) || pathHitsNeedle(directory, needles))
        return;

    QDirIterator entries(directory, QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot | QDir::NoSymLinks);
    while ((!cancel || !cancel->isCancelled()) && entries.hasNext()) {
        const QString path = entries.next();
        const QFileInfo entry = entries.fileInfo();
        const bool dir = entry.isDir();
        if (entry.isJunction() || personal.excludes(path, dir) || pathHitsNeedle(path, needles)) {
            if (onEntry) onEntry(false);
            continue;
        }
        if (dir) {
            if (onEntry) onEntry(false);
            if (!isIgnoredDir(entry.fileName()))
                walkEntries(path, filters, cancel, needles, personal, onEntry, depth + 1,
                            groupAtRoot ? path : scope, result, false);
        } else {
            const QString name = entry.fileName();
            const bool matched = filters.isEmpty() || std::any_of(filters.cbegin(), filters.cend(),
                [&name](const QRegularExpression& filter) { return filter.match(name).hasMatch(); });
            if (onEntry) onEntry(matched);
            if (matched)
                result[scope].append(entry.absoluteFilePath());
        }
    }
}

QStringList walkFiles(const QString& dirPath, const QStringList& nameFilters,
                      const CancellationToken* cancel, const QStringList& needles,
                      const VaultLocation::PersonalPaths& personal)
{
    QMap<QString, QStringList> result;
    walkEntries(dirPath, compileNameFilters(nameFilters), cancel, needles, personal, {}, 0, dirPath, result, false);
    auto files = result.value(dirPath);
    files.sort(Qt::CaseInsensitive);
    return files;
}

QMap<QString, QStringList> groupByFirstLevelSubdir(
    const QStringList& rootFolders, const QStringList& nameFilters,
    const CancellationToken* cancel, const QStringList& needles,
    const std::function<void(int, int, const QString&)>& onProgress,
    const VaultLocation::PersonalPaths& personal, const std::function<void(bool)>& onEntry)
{
    QMap<QString, QStringList> result;
    const auto filters = compileNameFilters(nameFilters);
    for (const auto& root : rootFolders) {
        walkEntries(root, filters, cancel, needles, personal, onEntry, -1,
                    root + QStringLiteral("::LOOSE"), result, true);
    }
    int done = 0;
    for (auto it = result.begin(); it != result.end(); ++it) {
        if (cancel && cancel->isCancelled())
            break;
        it.value().sort(Qt::CaseInsensitive);
        if (onProgress)
            onProgress(++done, result.size(), QFileInfo(it.key()).fileName());
    }
    return result;
}

QString cleanMediaFolderTitle(const QString& rawName)
{
    return MediaTitleNormalization::cleanMediaFolderTitle(rawName);
}

int parsedTitleYear(const QString& rawName)
{
    const auto release = MediaTitleNormalization::qualifiedReleaseSuffix(rawName);
    if (release.year > 0) return release.year;
    // Bracketed release facts outrank numeric words in the title itself.
    static const QRegularExpression bracketYear(QStringLiteral(
        "\\(((?:19|20)\\d{2})(?:\\s*[-\u2013\u2014]\\s*(?:(?:19|20)\\d{2})?)?\\)|\\[((?:19|20)\\d{2})\\]|\\{((?:19|20)\\d{2})\\}"));
    int year = 0;
    auto brackets = bracketYear.globalMatch(rawName);
    while (brackets.hasNext()) {
        const auto match = brackets.next();
        for (int group = 1; group <= 3; ++group)
            if (!match.captured(group).isEmpty()) year = match.captured(group).toInt();
    }
    if (year) return year;

    static const QRegularExpression yearToken(QStringLiteral("\\b(?:19|20)\\d{2}\\b"));
    static const QRegularExpression titleText(QStringLiteral("[\\p{L}\\p{N}]"));
    static const QRegularExpression separators(QStringLiteral("^[\\s._-]+"));
    static const QRegularExpression episodeNoise(QStringLiteral("(?i)^s\\d{1,2}(?:e\\d{1,3})?\\b"));
    auto tokens = yearToken.globalMatch(rawName);
    while (tokens.hasNext()) {
        const auto match = tokens.next();
        if (!titleText.match(rawName.left(match.capturedStart())).hasMatch()) continue;
        QString suffix = rawName.mid(match.capturedEnd()).trimmed();
        suffix.remove(separators);
        const auto noise = MediaTitleNormalization::kShowTitleNoiseRe.match(suffix);
        if ((!suffix.isEmpty() && noise.hasMatch() && noise.capturedStart() == 0)
            || episodeNoise.match(suffix).hasMatch()) {
            const int candidate = match.captured().toInt();
            if (candidate <= QDate::currentDate().year() + 1) year = candidate;
        }
    }
    return year;
}

QString normalizedTitle(const QString& rawTitle)
{
    return MediaTitleNormalization::normalizedTitle(rawTitle);
}

// ── Media kinds + classifier ──────────────────────────────────────────
static const QSet<QString> kComicExts  = { "cbz", "cbr" };
// NB: .txt is deliberately NOT a book format. In a media library a loose .txt is release junk
// (YIFY status files, readmes, notes), not an ebook — and counting it as a book let a single junk
// .txt tie with the real media and, via the Comic>Book>Video tie-break, shelve whole movie folders
// under Books (e.g. a Spider-Man .mp4 + YIFYStatus.com.txt filed as a book). Nobody packages books
// as .txt; treat it as ignorable like .srt/.jpg. (2026-08-09)
static const QSet<QString> kBookExts   = { "epub", "pdf", "mobi", "fb2", "azw3", "djvu" };
static const QSet<QString> kVideoExts  = { "mp4", "mkv", "avi", "webm", "mov", "wmv",
                                           "flv", "m4v", "ts", "mpg", "mpeg", "ogv" };
static const QSet<QString> kAudioExts  = { "mp3", "m4a", "m4b", "aac", "flac", "wav",
                                           "ogg", "oga", "opus", "wma", "aiff", "aif", "alac" };

static QStringList filtersFor(const QSet<QString>& exts)
{
    QStringList out;
    for (const QString& e : exts)
        out.append(QStringLiteral("*.") + e);
    out.sort(); // stable order for callers/tests
    return out;
}

const QStringList& comicFilters() { static const QStringList f = filtersFor(kComicExts); return f; }
const QStringList& bookFilters()  { static const QStringList f = filtersFor(kBookExts);  return f; }
const QStringList& videoFilters() { static const QStringList f = filtersFor(kVideoExts); return f; }
const QStringList& audioFilters() { static const QStringList f = filtersFor(kAudioExts); return f; }


QString ownerRootForPath(const QStringList& roots, const QString& path)
{
    const QString target = VaultLocation::normalize(path);
    QString best;
    for (const QString& root : roots) {
        if (root.isEmpty()) continue;
        const QString candidate = VaultLocation::normalize(root);
        const QString prefix = candidate.endsWith(QLatin1Char('/')) ? candidate : candidate + QLatin1Char('/');
        if ((target == candidate || target.startsWith(prefix))
            && (best.isEmpty() || candidate.size() > VaultLocation::normalize(best).size()))
            best = root;
    }
    return best;
}

bool isSampleVideo(const QString& filePath)
{
    const QFileInfo file(filePath);
    static const QRegularExpression container(QStringLiteral("(?i)(?:^|/)(?:samples?|samples? & screenshots)(?:/|$)"));
    if (container.match(QDir::fromNativeSeparators(file.absolutePath())).hasMatch()) return true;
    const QString base = file.completeBaseName();
    if (base.compare(QLatin1String("sample"), Qt::CaseInsensitive) == 0) return true;
    static const QRegularExpression suffix(QStringLiteral("(?i)[._\\s-]+sample$"));
    static const QRegularExpression technical(QStringLiteral("(?i)\\b(?:2160p|1080p|720p|480p|bluray|b[dr]rip|dvdrip|hdrip|xvid|x26[45])\\b"));
    return suffix.match(base).hasMatch() && technical.match(base).hasMatch();
}

QString standaloneVideoTitle(const QString& fileName)
{
    QString title = cleanMediaFolderTitle(QFileInfo(fileName).completeBaseName());
    static const QRegularExpression sample(QStringLiteral("(?i)(?:[._\\s-]+sample)$"));
    title.remove(sample);
    return title.trimmed();
}

QStringList allMediaFilters()
{
    QStringList out = comicFilters();
    out += bookFilters();
    out += videoFilters();
    out += audioFilters();
    return out;
}

QString kindName(MediaKind kind)
{
    switch (kind) {
    case MediaKind::Comic: return QStringLiteral("comic");
    case MediaKind::Book:  return QStringLiteral("book");
    case MediaKind::Video: return QStringLiteral("video");
    case MediaKind::Audio: return QStringLiteral("audio");
    case MediaKind::Unknown: break;
    }
    return QStringLiteral("unknown");
}

MediaKind kindFromName(const QString& name)
{
    if (name == QStringLiteral("comic")) return MediaKind::Comic;
    if (name == QStringLiteral("book"))  return MediaKind::Book;
    if (name == QStringLiteral("video")) return MediaKind::Video;
    if (name == QStringLiteral("audio")) return MediaKind::Audio;
    return MediaKind::Unknown;
}

MediaKind kindForFile(const QString& path)
{
    const QString ext = QFileInfo(path).suffix().toLower();
    if (kComicExts.contains(ext)) return MediaKind::Comic;
    if (kBookExts.contains(ext))  return MediaKind::Book;
    if (kVideoExts.contains(ext)) return MediaKind::Video;
    if (kAudioExts.contains(ext)) return MediaKind::Audio;
    return MediaKind::Unknown;
}

LeafClassification classifyLeaf(const QStringList& files)
{
    LeafClassification r;
    static const MediaKind order[] = { MediaKind::Comic, MediaKind::Book, MediaKind::Video, MediaKind::Audio };

    for (const QString& f : files) {
        const MediaKind k = kindForFile(f);
        if (k == MediaKind::Unknown)
            continue;
        r.counts[k] += 1;
    }

    int best = 0;
    for (MediaKind k : order) {
        const int c = r.counts.value(k, 0);
        if (c > best) {
            best = c;
            r.dominant = k;
        }
    }

    int kindsPresent = 0;
    for (MediaKind k : order)
        if (r.counts.value(k, 0) > 0)
            ++kindsPresent;
    r.mixed = kindsPresent > 1;

    if (r.dominant != MediaKind::Unknown) {
        for (const QString& f : files) {
            const MediaKind k = kindForFile(f);
            if (k != MediaKind::Unknown && k != r.dominant)
                r.leftovers.append(f);
        }
    }
    return r;
}

static QStringList sampleTitlesFor(const QStringList& files, bool loose,
                                   const QString& subtreePath)
{
    // Non-loose: the group IS one series/show folder — its cleaned name is the
    // sample. Loose: up to 3 cleaned file basenames.
    if (!loose) {
        const QString raw = QFileInfo(subtreePath).fileName();
        const QString t = cleanMediaFolderTitle(raw);
        return { t.isEmpty() ? raw : t };
    }
    QStringList out;
    QSet<QString> seen;
    for (const QString& f : files) {
        const QString raw = QFileInfo(f).completeBaseName();
        QString t = cleanMediaFolderTitle(raw);
        if (t.isEmpty())
            t = raw;
        if (seen.contains(t.toLower()))
            continue;
        seen.insert(t.toLower());
        out.append(t);
        if (out.size() >= 3)
            break;
    }
    return out;
}

QList<CensusSlice> census(const QString& root, const QStringList& scanIgnore,
                          const CancellationToken* cancel)
{
    const QStringList needles = sanitizeIgnoreNeedles(scanIgnore);
    const QStringList filters = allMediaFilters();

    QList<CensusSlice> slices;
    const auto groups = groupByFirstLevelSubdir({root}, filters, cancel, needles);
    for (auto it = groups.constBegin(); it != groups.constEnd(); ++it) {
        if (cancel && cancel->isCancelled())
            return slices;

        const QString key = it.key();
        const bool loose = key.endsWith(QStringLiteral("::LOOSE"));
        const QString subtree = loose ? root : key;

        const LeafClassification c = classifyLeaf(it.value());
        if (c.dominant == MediaKind::Unknown)
            continue; // no readable media (shouldn't happen: filters are media-only)

        CensusSlice s;
        s.subtreePath = subtree;
        s.loose = loose;
        s.kind = c.dominant;
        s.count = c.counts.value(c.dominant, 0);
        s.mixed = c.mixed;
        s.leftovers = c.leftovers;
        s.sampleTitles = sampleTitlesFor(it.value(), loose, subtree);
        slices.append(s);
    }
    return slices;
}

// ── Season / episode grammar ──────────────────────────────────────────
SeasonEpisode parseSeasonEpisode(const QString& fileName)
{
    SeasonEpisode r;
    static const QRegularExpression re(
        QStringLiteral("(?:[Ss](\\d{1,2})[._\\s]?[Ee](\\d+)|"
                       "Season[._\\s]+(\\d{1,2})[._\\s]+Episode[._\\s]+(\\d+)|"
                       // Jellyfin's "1x01" grammar. A 1-2 digit season and 2-3 digit episode
                       // keep resolutions (1920x1080) and aspect ratios (16x9) out.
                       "(?:^|[._\\s\\[(-])(\\d{1,2})x(\\d{2,3})(?![\\dp]))"),
        QRegularExpression::CaseInsensitiveOption);
    const QString base = QFileInfo(fileName).completeBaseName();
    const auto m = re.match(base);
    if (!m.hasMatch())
        return r;
    r.matched = true;
    const int first = !m.captured(1).isEmpty() ? 1 : !m.captured(3).isEmpty() ? 3 : 5;
    r.season = m.captured(first).toInt();
    r.episode = m.captured(first + 1).toInt();
    return r;
}

SeasonEpisode parseAbsoluteEpisode(const QString& fileName)
{
    SeasonEpisode r;
    // A spaced "- NNN" token, up to four digits for long-running shows. Release years are
    // excluded below. The hyphen must carry surrounding whitespace so a bare release-tag
    // range like "1-5" or "S01-S05" (no spaces around '-') never matches either.
    static const QRegularExpression re(QStringLiteral("\\s-\\s(\\d{2,4})(?=\\s|$|\\[|\\()"));
    const QString base = QFileInfo(fileName).completeBaseName();
    auto m = re.match(base);
    if (!m.hasMatch()) {
        static const QRegularExpression episodeOnly(
            // E01, plus Jellyfin's "EP01" and "Episode 1" forms.
            QStringLiteral("(?:^|[._\\s-])(?:E|EP[._\\s-]?|Episode[._\\s-]?)(\\d{1,4})(?=[._\\s-]|$)"),
            QRegularExpression::CaseInsensitiveOption);
        m = episodeOnly.match(base);
    }
    if (!m.hasMatch())
        return r;
    const int number = m.captured(1).toInt();
    if (number >= 1900 && number <= 2099)
        return r; // a release year is not an absolute episode number
    r.matched = true;
    r.absolute = true;
    r.episode = number;
    return r;
}

SeasonEpisode parseEpisodeNumber(const QString& fileName)
{
    const SeasonEpisode explicitMatch = parseSeasonEpisode(fileName);
    if (explicitMatch.matched)
        return explicitMatch; // an explicit SxxExx marking always wins
    return parseAbsoluteEpisode(fileName);
}

QString episodeSeriesTitle(const QString& fileName)
{
    const auto episode = parseEpisodeNumber(fileName);
    if (!episode.matched) return {};
    const QString base = QFileInfo(fileName).completeBaseName();
    static const QRegularExpression explicitToken(
        QStringLiteral("(?:S\\d{1,2}[._\\s]?E\\d+|Season[._\\s]+\\d{1,2}[._\\s]+Episode[._\\s]+\\d+"
                       "|(?:^|[._\\s\\[(-])\\d{1,2}x\\d{2,3}(?![\\dp]))"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression absoluteToken(
        QStringLiteral("(?:\\s-\\s\\d{2,4}(?=\\s|$|\\[|\\()"
                       "|(?:^|[._\\s-])(?:E|EP[._\\s-]?|Episode[._\\s-]?)\\d{1,4}(?=[._\\s-]|$))"),
        QRegularExpression::CaseInsensitiveOption);
    const auto token = (episode.absolute ? absoluteToken : explicitToken).match(base);
    if (!token.hasMatch()) return {};
    QString title = base.left(token.capturedStart());
    static const QRegularExpression releaseGroup(QStringLiteral("^(?:\\[[^\\]]+\\]\\s*)+"));
    static const QRegularExpression trailing(QStringLiteral("[._\\s-]+$"));
    title.remove(releaseGroup);
    title.remove(trailing);
    return cleanMediaFolderTitle(title);
}

bool isEpisodeVideo(const QString& fileName, int absoluteRun)
{
    const auto episode = parseEpisodeNumber(fileName);
    return episode.matched && (!episode.absolute || absoluteRun > 1
                               || QFileInfo(fileName).fileName().startsWith(QLatin1Char('[')));
}

QString episodeShowKey(const QString& directory, const QString& title)
{
    QString path = QDir::cleanPath(directory);
#ifdef Q_OS_WIN
    path = path.toLower();
#endif
    return path + QStringLiteral("::show::") + normalizedTitle(title);
}

static BrowseNode videoLeaf(const QFileInfo& file, const QStringList& siblings)
{
    BrowseNode node;
    node.key = node.path = file.absoluteFilePath();
    node.displayTitle = cleanMediaFolderTitle(file.completeBaseName());
    const auto episode = videoEpisodeContext(file.absoluteFilePath(), siblings).number;
    node.nodeType = episode.matched ? BrowseNodeType::Episode : BrowseNodeType::Clip;
    node.episodeNumber = episode.episode;
    node.seasonNumber = episode.season;
    if (episode.matched) {
        const QString fact = episode.absolute ? QStringLiteral("Episode %1").arg(episode.episode)
            : QStringLiteral("S%1:E%2").arg(episode.season).arg(episode.episode);
        const QString quality = qualityLineFromFileName(file.fileName());
        node.physicalFact = quality.isEmpty() ? fact : fact + QStringLiteral(" · ") + quality;
    }
    return node;
}

QString qualityLineFromFileName(const QString& fileName)
{
    static const QRegularExpression resRe(QStringLiteral("(?i)\\b(2160p|1080p|720p|480p)\\b"));
    static const QRegularExpression srcRe(QStringLiteral(
        "(?i)\\b(WEBRip|WEB[-.]?DL|BluRay|BDRip|DVDRip|HDTV|Remux)\\b"));

    QStringList parts;
    const auto resMatch = resRe.match(fileName);
    if (resMatch.hasMatch())
        parts << resMatch.captured(1).toLower();

    const auto srcMatch = srcRe.match(fileName);
    if (srcMatch.hasMatch()) {
        QString token = srcMatch.captured(1);
        const QString lower = token.toLower();
        if (lower.startsWith(QLatin1String("webrip")))
            token = QStringLiteral("WEBRip");
        else if (lower.startsWith(QLatin1String("web")))
            token = QStringLiteral("WEB-DL");
        else if (lower == QLatin1String("bluray"))
            token = QStringLiteral("BluRay");
        else if (lower == QLatin1String("bdrip"))
            token = QStringLiteral("BDRip");
        else if (lower == QLatin1String("dvdrip"))
            token = QStringLiteral("DVDRip");
        else if (lower == QLatin1String("hdtv"))
            token = QStringLiteral("HDTV");
        else if (lower == QLatin1String("remux"))
            token = QStringLiteral("Remux");
        parts << token;
    }
    return parts.join(QLatin1Char(' '));
}

bool isSeasonLikeDirName(const QString& dirName)
{
    static const QRegularExpression re(
        QStringLiteral("^(season\\s*\\d+|s\\d{1,3}|disc\\s*\\d+|volume\\s*\\d+"
                       "|vol\\s*\\d+|part\\s*\\d+|cd\\s*\\d+)$"),
        QRegularExpression::CaseInsensitiveOption);
    return re.match(dirName.trimmed()).hasMatch();
}

QString seasonSeriesRoot(const QString& filePath)
{
    const QFileInfo file(filePath);
    QDir dir = file.absoluteDir();
    static const QRegularExpression season(QStringLiteral("(?i)^(?:season\\s*|s)\\d{1,3}$"));
    static const QRegularExpression arc(QStringLiteral("(?i)^(?:season\\s*|s)\\d{1,3}[ ._-]+.+\\barc$"));
    // A named Episodes directory identifies the format even when files only carry their number and title.
    static const QRegularExpression genericEpisode(QStringLiteral(
        "(?i)^(?:episode[ ._-]+\\d{1,4}|\\d{1,3})(?:\\.\\d+)?[ ._–-]+\\S"));
    const bool arcFolder = arc.match(dir.dirName()).hasMatch();
    const auto episodes = QStringLiteral("Episodes");
    const bool episodeFolder = dir.dirName().compare(episodes, Qt::CaseInsensitive) == 0;
    if (!season.match(dir.dirName()).hasMatch() && !arcFolder
        && !(episodeFolder && genericEpisode.match(file.completeBaseName()).hasMatch())) return {};
    if (!dir.cdUp()) return {};
    if (!episodeFolder && dir.dirName().compare(episodes, Qt::CaseInsensitive) == 0 && !dir.cdUp()) return {};
    static const QRegularExpression container(QStringLiteral("(?i)^(?:tv shows|shows|series|seasons|episodes|downloads|anime|cartoons|movies|videos)$"));
    if (dir.isRoot() || container.match(dir.dirName()).hasMatch() || isSeasonLikeDirName(dir.dirName())
        || isExtrasDirName(dir.dirName())) return {};
    if (arcFolder) {
        // An arc name describes the release layout. Require the filename to name the
        // same show and supply its own ordinal. The arc number isn't a Theatre season.
        static const QRegularExpression ordinal(QStringLiteral("^(.*\\S)[ ._-]+\\d{1,4}$"));
        const auto matched = ordinal.match(file.completeBaseName());
        const auto title = normalizedTitle(seasonSeriesTitle(dir.absolutePath()));
        if (!matched.hasMatch() || title.isEmpty() || normalizedTitle(matched.captured(1)) != title) return {};
    }
    return dir.absolutePath();
}

QString seasonSeriesTitle(const QString& root)
{
    static const QRegularExpression prefix(QStringLiteral("^\\s*\\((?:19|20)\\d{2}(?:\\s*[-–]\\s*(?:19|20)\\d{2})?\\)\\s*"));
    QString name = QFileInfo(root).fileName();
    static const QRegularExpression collectionSuffix(QStringLiteral(
        "(?i)\\s+-\\s+(?:the\\s+)?complete\\s+series(?:\\s|$).*"));
    static const QRegularExpression editionSuffix(QStringLiteral("(?i)\\s*\\((?:dual audio|subbed|dubbed)\\)\\s*$"));
    return cleanMediaFolderTitle(name.remove(prefix).remove(collectionSuffix).remove(editionSuffix));
}

static QString episodeTitleKey(QString name)
{
    static const QRegularExpression separators(QStringLiteral("[^\\p{L}\\p{N}]+"));
    return name.toCaseFolded().replace(separators, QStringLiteral(" ")).simplified();
}

EpisodeCatalogue EpisodeCatalogue::fromVideos(const QString& imdb, const QVariantList& videos)
{
    EpisodeCatalogue catalogue;
    QHash<QString, qsizetype> slotCounts;
    for (const auto& video : videos) {
        const auto row = video.toMap();
        bool validSeason = false, validEpisode = false;
        const int season = row.value(QStringLiteral("season")).toString().toInt(&validSeason);
        const int episode = row.value(QStringLiteral("episode")).toString().toInt(&validEpisode);
        if (!validSeason || !validEpisode || season < 0 || episode < 1) continue;
        const QString slot = QString::number(season) + QLatin1Char(':') + QString::number(episode);
        if (row.value(QStringLiteral("id")).toString() != imdb + QLatin1Char(':') + slot) continue;
        QString name = row.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) name = row.value(QStringLiteral("title")).toString();
        const auto key = episodeTitleKey(name);
        ++slotCounts[slot];
        if (!key.isEmpty()) {
            auto title = catalogue.byTitle.find(key);
            if (title == catalogue.byTitle.end()) catalogue.byTitle.insert(key, slot);
            else if (title.value() != slot) title.value().clear();
            catalogue.bySlot.insert(slot, key);
        }
        QVariantMap entry{{QStringLiteral("id"), row.value(QStringLiteral("id"))},
                          {QStringLiteral("name"), name}, {QStringLiteral("season"), season},
                          {QStringLiteral("episode"), episode}};
        for (const auto dateField : {QStringLiteral("released"), QStringLiteral("firstAired")}) {
            const auto date = row.value(dateField).toString();
            if (!date.isEmpty()) entry.insert(dateField, date);
        }
        catalogue.videos.append(entry);
    }
    for (auto slot = catalogue.bySlot.begin(); slot != catalogue.bySlot.end(); ++slot)
        if (slotCounts.value(slot.key()) > 1) slot.value().clear();
    return catalogue;
}

QVariantMap EpisodeCatalogue::matchFile(const QString& path, const QString& showTitle) const
{
    QString name = QFileInfo(path).completeBaseName();
    static const QRegularExpression ordinal(QStringLiteral("^\\s*\\d{1,4}\\s*[._-]+\\s*"));
    const auto marker = VaultEpisodeFilename::findSlot(name);
    QString slot;
    if (marker.hasMatch()) {
        if (VaultEpisodeFilename::hasAdditionalSlot(name, marker)) return {};
        const auto prefix = episodeTitleKey(name.left(marker.capturedStart()));
        if (!prefix.isEmpty() && prefix != episodeTitleKey(showTitle)) return {};
        const int first = marker.captured(1).isEmpty() ? 3 : 1;
        bool validSeason = false, validEpisode = false;
        const int season = marker.captured(first).toInt(&validSeason);
        const int episode = marker.captured(first + 1).toInt(&validEpisode);
        if (!validSeason || !validEpisode) return {};
        slot = QString::number(season) + QLatin1Char(':') + QString::number(episode);
        QString suffix = name.mid(marker.capturedEnd());
        const auto release = VaultEpisodeFilename::findReleaseTag(suffix);
        if (release.hasMatch()) suffix.truncate(release.capturedStart());
        const QString title = episodeTitleKey(suffix);
        if (!title.isEmpty() && bySlot.value(slot) != title) return {};
    } else {
        const auto title = episodeTitleKey(name.remove(ordinal));
        slot = byTitle.value(title);
    }
    if (slot.isEmpty() || bySlot.value(slot).isEmpty()) return {};
    return {{QStringLiteral("season"), slot.section(QLatin1Char(':'), 0, 0).toInt()},
            {QStringLiteral("episode"), slot.section(QLatin1Char(':'), 1, 1).toInt()}};
}

QString showRootForEpisodePath(const QString& filePath)
{
    const QString p = QDir::fromNativeSeparators(filePath);
    QDir parent = QFileInfo(p).absoluteDir();
    while (isSeasonLikeDirName(parent.dirName())) {
        if (!parent.cdUp())
            break;
    }
    return parent.absolutePath();
}

namespace {
// A folder can reserve one season or bound the explicit seasons in a multi-season release.
struct SeasonClaim {
    bool hasClaim = false;
    int from = 0;
    int to = 0;
    bool hasMarkers = false;
};

static SeasonClaim seasonClaimFromFolderName(const QString& rawName)
{
    SeasonClaim c;
    // A literal range token beats individual-number extraction, so "Season 1-5" is read as the
    // SPAN 1..5, not the pair {1,5} — the Wire folder's fact hinges on this.
    static const QRegularExpression rangeRe(QStringLiteral(
        "(?i)(?:season\\s*|s)(\\d{1,3})\\s*-\\s*(?:season\\s*|s)?(\\d{1,3})\\b"));
    const auto rm = rangeRe.match(rawName);
    if (rm.hasMatch()) {
        c.hasClaim = true;
        c.hasMarkers = true;
        c.from = rm.captured(1).toInt();
        c.to = rm.captured(2).toInt();
        if (c.from > c.to)
            std::swap(c.from, c.to);
        return c;
    }
    const auto singles = MediaTitleNormalization::extractSeasonNumbers(rawName);
    c.hasMarkers = !singles.isEmpty();
    if (singles.size() == 1) {
        c.hasClaim = true;
        c.from = c.to = singles.first();
    }
    return c;
}

QString contextShowTitle(QString raw)
{
    static const QRegularExpression releaseGroup(QStringLiteral("^(?:\\[[^\\]]+\\]\\s*)+"));
    raw.remove(releaseGroup);
    QString title = cleanMediaFolderTitle(raw);
    static const QRegularExpression season(QStringLiteral("(?i)(?:^|\\s)Season\\s+\\d{1,3}$"));
    title.remove(season);
    return title.trimmed();
}
struct ContextToken { SeasonEpisode number; QString prefix; int family = 0; };
ContextToken contextToken(const QString& name)
{
    ContextToken token;
    const QString base = QFileInfo(name).completeBaseName();
    static const QRegularExpression leading(QStringLiteral("^(\\d{1,3})\\s+-\\s+\\S"));
    static const QRegularExpression episode(QStringLiteral("(?i)^Episode[ ._-]+(\\d{1,3})(?:[ ._-]|$)"));
    static const QRegularExpression dotted(QStringLiteral("^(.+?)\\s+-\\s+(\\d{1,2})\\.(\\d{1,3})\\s+-\\s+\\S"));
    static const QRegularExpression chapter(QStringLiteral("(?i)^(.+?)\\s+-\\s+Chapter[ ._-]+(\\d{1,3})(?:[ ._-]|$)"));
    auto m = leading.match(base);
    if (m.hasMatch()) { token.family = 1; token.number.episode = m.captured(1).toInt(); }
    else if ((m = episode.match(base)).hasMatch()) { token.family = 2; token.number.episode = m.captured(1).toInt(); }
    else if ((m = dotted.match(base)).hasMatch()) { token.family = 3; token.prefix = m.captured(1); token.number.season = m.captured(2).toInt(); token.number.episode = m.captured(3).toInt(); }
    else if ((m = chapter.match(base)).hasMatch()) { token.family = 4; token.prefix = m.captured(1); token.number.episode = m.captured(2).toInt(); }
    return token;
}
bool coherentContextRun(const QString& filePath, const ContextToken& token, const QStringList& siblings)
{
    QSet<int> numbers;
    const QString parent = QFileInfo(filePath).absolutePath();
    for (const auto& sibling : siblings) {
        if (QFileInfo(sibling).absolutePath() != parent || kindForFile(sibling) != MediaKind::Video || isSampleVideo(sibling)) continue;
        const auto other = contextToken(sibling);
        if (other.family != token.family || normalizedTitle(other.prefix) != normalizedTitle(token.prefix)) return false;
        const int key = other.number.season * 1000 + other.number.episode;
        if (numbers.contains(key)) return false;
        numbers.insert(key);
    }
    if (numbers.size() < 2) return false;
    // Runs may contain more than one season; each season's numbers must be contiguous.
    QMap<int, QList<int>> seasons;
    for (int key : numbers) seasons[key / 1000].append(key % 1000);
    for (auto run : seasons) {
        std::sort(run.begin(), run.end());
        for (int i = 1; i < run.size(); ++i) if (run[i] != run[i-1] + 1) return false;
    }
    return true;
}
}

VideoEpisodeContext videoEpisodeContext(const QString& filePath, const QStringList& siblingFiles)
{
    VideoEpisodeContext out;
    if (isSampleVideo(filePath)) return out;
    QDir parent = QFileInfo(filePath).absoluteDir();
    QString folderTitle;
    SeasonClaim closestClaim;
    bool namedSeason = false;
    for (;;) {
        const QString folderName = parent.dirName();
        const auto claim = seasonClaimFromFolderName(folderName);
        if (!closestClaim.hasClaim && claim.hasClaim)
            closestClaim = claim;
        if (!isSeasonLikeDirName(folderName)) {
            folderTitle = contextShowTitle(folderName);
            namedSeason = !folderTitle.isEmpty() && claim.hasMarkers;
            break;
        }
        const QString above = QFileInfo(parent.absolutePath()).absolutePath();
        if (above == parent.absolutePath()) break;
        parent = QDir(above);
    }
    out.root = parent.absolutePath();
    const bool hasSingleSeason = closestClaim.hasClaim && closestClaim.from == closestClaim.to;
    const int closestSeason = hasSingleSeason ? closestClaim.from : 0;
    const auto token = contextToken(filePath);
    auto number = parseEpisodeNumber(filePath);
    QString title = episodeSeriesTitle(filePath);
    if (number.matched && (!number.absolute || token.family == 0)) {
        if (!number.absolute && closestClaim.hasClaim
            && (number.season < closestClaim.from || number.season > closestClaim.to)) {
            out.conflict = true;
            return out;
        }
        if (title.isEmpty() && !closestClaim.hasClaim && !namedSeason) return out;
        // Explicit context tokens win over numbers inside an episode title.
        out.number = number;
        if (out.number.absolute && hasSingleSeason) { out.number.season = closestSeason; out.number.absolute = false; }
        out.title = title.isEmpty() ? folderTitle : title;
        // Prefer the actual named show ancestor over a flat download container.
        if (!title.isEmpty()) {
            const QString normalized = normalizedTitle(title);
            QString candidate = QFileInfo(filePath).absolutePath();
            while (!candidate.isEmpty()) {
                const QString folder = normalizedTitle(contextShowTitle(QFileInfo(candidate).fileName()));
                if (folder == normalized || folder.startsWith(normalized + QLatin1Char(' '))) out.root = candidate;
                const QString above = QFileInfo(candidate).absolutePath();
                if (above == candidate) break;
                candidate = above;
            }
        }
        return out;
    }
    if (!token.family || token.number.episode <= 0) return {};
    static const QRegularExpression tvContext(QStringLiteral("(?i)(?:^|/)TV Shows(?:/|$)"));
    static const QRegularExpression container(QStringLiteral(
        "(?i)^(?:collections?|movies?|films?|videos?|clips?|downloads?|anime|cartoons|TV Shows)$"));
    const bool qualifiedFolder = !folderTitle.isEmpty() && !container.match(folderTitle).hasMatch()
        && (namedSeason || closestSeason > 0 || tvContext.match(QDir::fromNativeSeparators(filePath)).hasMatch());
    const bool coherent = coherentContextRun(filePath, token, siblingFiles);
    if (token.family == 1 && (!qualifiedFolder || !coherent)) return {};
    // "Episode N - Title" needs a season folder, or (as Jellyfin accepts) an unbroken
    // sibling run of the same form inside a qualified show folder.
    if (token.family == 2 && (!qualifiedFolder || (!namedSeason && closestSeason == 0 && !coherent))) return {};
    if ((token.family == 3 || token.family == 4) && (!coherent || !qualifiedFolder
        || !normalizedTitle(folderTitle).startsWith(normalizedTitle(token.prefix)))) return {};
    out.number = token.number;
    out.number.matched = true;
    if (out.number.season == 0) out.number.season = closestSeason;
    out.number.absolute = out.number.season == 0;
    out.title = token.prefix.isEmpty() ? folderTitle : cleanMediaFolderTitle(token.prefix);
    if (out.title.isEmpty()) return {};
    return out;
}

// ── Browse-collapse planner (Vault browse-face execution plan, Slice 1) ─────────────────────
QString browseNodeTypeName(BrowseNodeType type)
{
    switch (type) {
    case BrowseNodeType::Folder:  return QStringLiteral("folder");
    case BrowseNodeType::Show:    return QStringLiteral("show");
    case BrowseNodeType::Season:  return QStringLiteral("season");
    case BrowseNodeType::Film:    return QStringLiteral("film");
    case BrowseNodeType::Episode: return QStringLiteral("episode");
    case BrowseNodeType::Clip:    return QStringLiteral("clip");
    }
    return QStringLiteral("folder");
}

bool isExtrasDirName(const QString& name)
{
    const QString n = name.trimmed().toLower();
    return n == QLatin1String("extras") || n == QLatin1String("featurettes")
        || n == QLatin1String("sample") || n == QLatin1String("samples")
        || n == QLatin1String("sample & screenshots") || n == QLatin1String("samples & screenshots");
}

// The ordinal from a bare season-like dir name (isSeasonLikeDirName already true), e.g.
// "Season 4" -> 4, "S04" -> 4, "Disc 2" -> 2. 0 if no digits (shouldn't happen for a name that
// already passed the guard). Public (ux uplift S17) so seasonFactsForShow derives its season
// ordinals with the SAME rule planBrowseLevel uses — never a second derivation.
int seasonOrdinalFromDirName(const QString& dirName)
{
    static const QRegularExpression re(QStringLiteral("(\\d+)"));
    const auto m = re.match(dirName);
    return m.hasMatch() ? m.captured(1).toInt() : 0;
}

// Strip a trailing " Season N" label the way cleanMediaFolderTitle appends it for a
// single-season folder, so sibling folders differing only by season number ("Loki Season 1" /
// "Loki Season 2") fold to the same base title ("Loki") for the sibling-merge pass.
static QString stripTrailingSeasonLabel(const QString& cleanedTitle)
{
    static const QRegularExpression re(QStringLiteral("(?i)\\s+Season\\s+\\d{1,3}$"));
    QString out = cleanedTitle;
    out.remove(re);
    return out.trimmed();
}

static QStringList videoFilesDirectlyIn(const QString& dirPath, const QStringList& needles,
                                         const VaultLocation::PersonalPaths& personal)
{
    QStringList out;
    QDir dir(dirPath);
    if (personal.excludes(dirPath, true)) return out;
    const auto files = dir.entryInfoList(videoFilters(), QDir::Files | QDir::NoSymLinks);
    for (const auto& f : files) {
        if (personal.excludes(f.absoluteFilePath()) || pathHitsNeedle(f.absoluteFilePath(), needles))
            continue;
        out.append(f.absoluteFilePath());
    }
    return out;
}

// One classified child directory, before the sibling-merge pass decides whether it stands
// alone or folds into a show alongside its siblings.
struct ChildClassification {
    BrowseNode node;
    // True when this folder's OWN name claims exactly one season AND its content is a complete
    // run of episode-shaped video files — "one season of a (possibly multi-season) show", the
    // shape the sibling-fold pass looks for (the Loki shape). A lone one-season folder with no
    // matching sibling simply stays a show of its own (see planBrowseLevel).
    bool siblingCandidate = false;
    int siblingSeasonNumber = 0;
};

static ChildClassification classifyChildDirectory(const QString& childPath,
                                                   const QStringList& needles,
                                         const VaultLocation::PersonalPaths& personal)
{
    ChildClassification cc;
    const QString rawName = QFileInfo(childPath).fileName();
    cc.node.path = childPath;
    cc.node.key = childPath;

    // This folder's immediate bare-season subdirectories (extras/featurettes folded out here,
    // never counted, never a node — the plan's extras-folding requirement).
    QStringList seasonSubdirs;
    QDir dir(childPath);
    const auto subEntries = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
    for (const auto& e : subEntries) {
        if (isIgnoredDir(e.fileName()))
            continue;
        if (e.isJunction() || personal.excludes(e.absoluteFilePath(), e.isDir()) || pathHitsNeedle(e.absoluteFilePath(), needles))
            continue;
        if (isExtrasDirName(e.fileName()))
            continue; // folded: never counted, never a node
        if (isSeasonLikeDirName(e.fileName()))
            seasonSubdirs.append(e.absoluteFilePath());
        // Any other subdirectory (e.g. "Subs") is simply never visited — companion folding is
        // automatic because nothing ever recurses into it.
    }

    QDir mdir(childPath);
    const auto looseMedia = mdir.entryInfoList(allMediaFilters(), QDir::Files | QDir::NoSymLinks);
    QStringList looseMediaPaths;
    for (const auto& f : looseMedia) {
        if (personal.excludes(f.absoluteFilePath()) || pathHitsNeedle(f.absoluteFilePath(), needles) || isSampleVideo(f.absoluteFilePath()))
            continue;
        looseMediaPaths.append(f.absoluteFilePath());
    }

    if (!seasonSubdirs.isEmpty()) {
        // Nested-season show (the Wire shape): the folder's own name claims a season span, but
        // disk holds only some of the seasons it claims.
        QList<int> held;
        for (const QString& sp : seasonSubdirs)
            held.append(seasonOrdinalFromDirName(QFileInfo(sp).fileName()));
        std::sort(held.begin(), held.end());
        const SeasonClaim claim = seasonClaimFromFolderName(rawName);

        cc.node.nodeType = BrowseNodeType::Show;
        cc.node.displayTitle = cleanMediaFolderTitle(rawName);
        cc.node.heldSeasons = held;
        if (claim.hasClaim) {
            for (int s = claim.from; s <= claim.to; ++s)
                cc.node.claimedSeasons.append(s);
        } else {
            cc.node.claimedSeasons = held;
        }
        cc.node.seasonFolderPaths = seasonSubdirs;
        cc.node.mediaCount = held.size();
        const bool fullyHeld = cc.node.claimedSeasons.size() == held.size();
        if (fullyHeld) {
            cc.node.physicalFact = held.size() == 1
                ? QStringLiteral("1 season") : QStringLiteral("%1 seasons").arg(held.size());
        } else if (held.size() == 1) {
            cc.node.physicalFact = QStringLiteral("Season %1 only").arg(held.first());
        } else {
            QStringList parts;
            for (int s : held)
                parts << QString::number(s);
            cc.node.physicalFact =
                QStringLiteral("Seasons %1 only").arg(parts.join(QStringLiteral(", ")));
        }
        return cc;
    }

    if (looseMediaPaths.size() == 1) {
        const QString file = looseMediaPaths.first();
        const auto context = videoEpisodeContext(file, looseMediaPaths);
        if (kindForFile(file) == MediaKind::Video && context.number.matched) {
            const QString title = context.title;
            cc.node.nodeType = BrowseNodeType::Show;
            cc.node.displayTitle = title.isEmpty() ? cleanMediaFolderTitle(rawName) : title;
            cc.node.key = cc.node.path = episodeShowKey(childPath, cc.node.displayTitle);
            cc.node.mediaCount = 1;
            cc.node.physicalFact = QStringLiteral("1 episode");
            return cc;
        }
        // A folder that is one film IS that film (locked design #4) — companions and extras
        // already never contributed to this count.
        cc.node.nodeType = BrowseNodeType::Film;
        cc.node.displayTitle = cleanMediaFolderTitle(rawName);
        cc.node.mediaCount = 1;
        return cc; // quality/copy-count facts are Slice 3/enrichment's business, not this one
    }

    if (looseMediaPaths.size() > 1) {
        int episodeLike = 0;
        int videoTotal = 0;
        for (const QString& p : looseMediaPaths) {
            if (kindForFile(p) != MediaKind::Video)
                continue;
            ++videoTotal;
            if (videoEpisodeContext(p, looseMediaPaths).number.matched)
                ++episodeLike;
        }
        if (videoTotal > 1 && episodeLike == videoTotal) {
            // Every video file in this folder parses as an episode (SxxExx or absolute
            // numbering): a show — flat, no season subfolders (the Gintama shape), or one
            // season of a larger show (the Loki shape, resolved by the sibling-merge pass in
            // planBrowseLevel, one level up).
            cc.node.nodeType = BrowseNodeType::Show;
            cc.node.displayTitle = cleanMediaFolderTitle(rawName);
            cc.node.mediaCount = videoTotal;
            cc.node.physicalFact = QStringLiteral("%1 episodes").arg(videoTotal);
            const SeasonClaim claim = seasonClaimFromFolderName(rawName);
            if (claim.hasClaim && claim.from == claim.to) {
                cc.siblingCandidate = true;
                cc.siblingSeasonNumber = claim.from;
            }
            return cc;
        }
        // Multiple media files with no discernible show pattern: an honest plain folder (the
        // Cricket shape) — its clips become tiles only once you drill in, never here.
        cc.node.nodeType = BrowseNodeType::Folder;
        cc.node.displayTitle = cleanMediaFolderTitle(rawName);
        cc.node.mediaCount = looseMediaPaths.size();
        return cc;
    }

    // No loose media directly here and no season subdirectories: nothing collapses it, so it
    // presents honestly as a plain folder (companions-only, or deeper unrelated structure).
    cc.node.nodeType = BrowseNodeType::Folder;
    cc.node.displayTitle = cleanMediaFolderTitle(rawName);
    cc.node.mediaCount = 0;
    return cc;
}

QList<BrowseNode> planBrowseLevel(const QString& levelPath, const QStringList& scanIgnore,
                                  const CancellationToken* cancel,
                                 const VaultLocation::PersonalPaths& personal)
{
    QList<BrowseNode> out;
    if (personal.excludes(levelPath, true)) return out;
    const QStringList needles = sanitizeIgnoreNeedles(scanIgnore);

    // ── A virtual show key spanning separate sibling season folders (the Loki shape): recompute
    // the siblings from the parent and hand back one season row per matching folder. ──
    static const QString kShowSentinel = QStringLiteral("::show::");
    const int sentinelPos = levelPath.indexOf(kShowSentinel);
    if (sentinelPos >= 0) {
        const QString parentPath = levelPath.left(sentinelPos);
        const QString suffix = levelPath.mid(sentinelPos + kShowSentinel.size());
        const QString slug = suffix.section(QStringLiteral("::season::"), 0, 0);
        const bool seasonLevel = suffix.contains(QStringLiteral("::season::"));
        const int requestedSeason = suffix.section(QStringLiteral("::season::"), 1).toInt();
        QMap<int, QList<QFileInfo>> looseSeasons;
        const auto siblingFiles = videoFilesDirectlyIn(parentPath, needles, personal);
        for (const QString& path : siblingFiles) {
            const auto context = videoEpisodeContext(path, siblingFiles);
            if (!context.number.matched || normalizedTitle(context.title) != slug) continue;
            const auto episode = context.number;
            const int season = episode.absolute ? 1 : episode.season;
            looseSeasons[season].append(QFileInfo(path));
        }
        if (seasonLevel) {
            for (const QFileInfo& file : looseSeasons.value(requestedSeason))
                out.append(videoLeaf(file, siblingFiles));
            std::sort(out.begin(), out.end(), [](const BrowseNode& a, const BrowseNode& b) {
                return a.episodeNumber < b.episodeNumber;
            });
            return out;
        }
        for (auto it = looseSeasons.constBegin(); it != looseSeasons.constEnd(); ++it) {
            BrowseNode season;
            season.nodeType = BrowseNodeType::Season;
            season.key = season.path = levelPath + QStringLiteral("::season::") + QString::number(it.key());
            season.seasonNumber = it.key();
            season.displayTitle = it.key() == 0 ? QStringLiteral("Specials") : QStringLiteral("Season %1").arg(it.key());
            season.mediaCount = it.value().size();
            season.physicalFact = QStringLiteral("%1 episodes").arg(season.mediaCount);
            out.append(season);
        }
        const QStringList siblingDirs = listImmediateSubdirs(parentPath, needles, personal);
        for (const QString& sib : siblingDirs) {
            if (cancel && cancel->isCancelled())
                return out;
            const QString name = QFileInfo(sib).fileName();
            if (isExtrasDirName(name) || isSeasonLikeDirName(name))
                continue;
            const ChildClassification cc = classifyChildDirectory(sib, needles, personal);
            if (!cc.siblingCandidate)
                continue;
            if (normalizedTitle(stripTrailingSeasonLabel(cc.node.displayTitle)) != slug)
                continue;
            BrowseNode season;
            season.nodeType = BrowseNodeType::Season;
            season.key = sib;
            season.path = sib;
            season.seasonNumber = cc.siblingSeasonNumber;
            season.displayTitle = QStringLiteral("Season %1").arg(cc.siblingSeasonNumber);
            season.mediaCount = cc.node.mediaCount;
            season.physicalFact = cc.node.physicalFact;
            out.append(season);
        }
        std::sort(out.begin(), out.end(), [](const BrowseNode& a, const BrowseNode& b) {
            return a.seasonNumber < b.seasonNumber;
        });
        return out;
    }

    QDir dir(levelPath);
    if (!dir.exists())
        return out;

    // Immediate subdirectories, split into bare-season (a show's own seasons), extras (folded,
    // never a node), and everything else worth classifying.
    const QStringList allChildDirs = listImmediateSubdirs(levelPath, needles, personal);
    QStringList bareSeasonChildren;
    QStringList qualifyingChildDirs;
    for (const QString& c : allChildDirs) {
        const QString name = QFileInfo(c).fileName();
        if (isExtrasDirName(name))
            continue;
        if (isSeasonLikeDirName(name)) {
            bareSeasonChildren.append(c);
            continue;
        }
        qualifyingChildDirs.append(c);
    }

    // ── Drilled into a show whose seasons are nested bare-season subfolders (the Wire shape):
    // hand back the real season rows first, then preserve any media-bearing non-season sibling
    // as a plain supplemental folder. This closes the S17 season-0 gap: a Bonus/OVA/etc folder
    // that the index legitimately owns must not disappear merely because Season N folders exist.
    // Companion-only folders such as Subs remain folded because they contain no Vault media.
    if (!bareSeasonChildren.isEmpty()) {
        for (const QString& sp : bareSeasonChildren) {
            if (cancel && cancel->isCancelled())
                return out;
            BrowseNode season;
            season.nodeType = BrowseNodeType::Season;
            season.key = sp;
            season.path = sp;
            season.seasonNumber = seasonOrdinalFromDirName(QFileInfo(sp).fileName());
            season.displayTitle = QStringLiteral("Season %1").arg(season.seasonNumber);
            const QStringList vids = videoFilesDirectlyIn(sp, needles, personal);
            season.mediaCount = vids.size();
            season.physicalFact = QStringLiteral("%1 episodes").arg(vids.size());
            out.append(season);
        }
        std::sort(out.begin(), out.end(), [](const BrowseNode& a, const BrowseNode& b) {
            return a.seasonNumber < b.seasonNumber;
        });

        QList<BrowseNode> supplemental;
        for (const QString& child : qualifyingChildDirs) {
            if (cancel && cancel->isCancelled())
                return out;
            const QStringList media = walkFiles(child, allMediaFilters(), cancel, needles, personal);
            if (media.isEmpty())
                continue;
            BrowseNode folder;
            folder.nodeType = BrowseNodeType::Folder;
            folder.key = child;
            folder.path = child;
            folder.displayTitle = cleanMediaFolderTitle(QFileInfo(child).fileName());
            folder.mediaCount = media.size();
            folder.physicalFact = media.size() == 1
                ? QStringLiteral("1 item") : QStringLiteral("%1 items").arg(media.size());
            supplemental.append(folder);
        }
        QCollator supplementalCollator;
        supplementalCollator.setNumericMode(true);
        supplementalCollator.setCaseSensitivity(Qt::CaseInsensitive);
        std::sort(supplemental.begin(), supplemental.end(),
                  [&supplementalCollator](const BrowseNode& a, const BrowseNode& b) {
                      return supplementalCollator.compare(a.displayTitle, b.displayTitle) < 0;
                  });
        out += supplemental;
        return out;
    }

    // Flat download directories can hold unrelated shows, even just one episode of each.
    QList<BrowseNode> looseShows;
    QSet<QString> groupedFiles;
    QMap<QString, QStringList> looseGroups;
    const auto siblingFiles = videoFilesDirectlyIn(levelPath, needles, personal);
    for (const QString& file : siblingFiles) {
        const auto context = videoEpisodeContext(file, siblingFiles);
        if (context.number.matched && !context.title.isEmpty()) looseGroups[context.title].append(file);
    }
    for (auto it = looseGroups.constBegin(); it != looseGroups.constEnd(); ++it) {
        const QString folderTitle = QStringLiteral(" ")
            + normalizedTitle(cleanMediaFolderTitle(QFileInfo(levelPath).fileName())) + QLatin1Char(' ');
        const QString seriesTitle = QStringLiteral(" ") + normalizedTitle(it.key()) + QLatin1Char(' ');
        if (isSeasonLikeDirName(QFileInfo(levelPath).fileName()) || folderTitle.contains(seriesTitle))
            continue; // already inside the show's own folder: retain its episode wall
        if (!videoEpisodeContext(it.value().first(), siblingFiles).number.matched) continue;
        BrowseNode show;
        show.nodeType = BrowseNodeType::Show;
        show.key = show.path = episodeShowKey(levelPath, it.key());
        show.displayTitle = it.key();
        show.mediaCount = it.value().size();
        show.physicalFact = QStringLiteral("%1 episodes").arg(show.mediaCount);
        looseShows.append(show);
        for (const QString& file : it.value()) groupedFiles.insert(file);
    }

    // ── Plain-folder / root browse: classify each qualifying subdirectory, then fold sibling
    // season-shaped folders sharing a base title into one show (the Loki shape). ──
    if (!qualifyingChildDirs.isEmpty()) {
        QList<ChildClassification> classified;
        classified.reserve(qualifyingChildDirs.size());
        for (const QString& child : qualifyingChildDirs) {
            if (cancel && cancel->isCancelled())
                return out;
            classified.append(classifyChildDirectory(child, needles, personal));
        }

        QList<BrowseNode> folders, shows, films;
        QList<bool> merged;
        merged.reserve(classified.size());
        for (int i = 0; i < classified.size(); ++i)
            merged.append(false);

        for (int i = 0; i < classified.size(); ++i) {
            if (merged.at(i) || !classified.at(i).siblingCandidate)
                continue;
            const QString baseI =
                normalizedTitle(stripTrailingSeasonLabel(classified.at(i).node.displayTitle));
            QList<int> group = {i};
            for (int j = i + 1; j < classified.size(); ++j) {
                if (merged.at(j) || !classified.at(j).siblingCandidate)
                    continue;
                const QString baseJ = normalizedTitle(
                    stripTrailingSeasonLabel(classified.at(j).node.displayTitle));
                if (baseJ == baseI)
                    group.append(j);
            }
            if (group.size() < 2)
                continue; // a lone season-shaped folder stays a show of its own, below

            BrowseNode show;
            show.nodeType = BrowseNodeType::Show;
            show.displayTitle = stripTrailingSeasonLabel(classified.at(i).node.displayTitle);
            QList<int> held;
            QStringList seasonPaths;
            for (int idx : group) {
                merged[idx] = true;
                held.append(classified.at(idx).siblingSeasonNumber);
                seasonPaths.append(classified.at(idx).node.path);
            }
            std::sort(held.begin(), held.end());
            const QString slug = normalizedTitle(show.displayTitle);
            show.key = levelPath + kShowSentinel + slug;
            show.heldSeasons = held;
            show.claimedSeasons = held; // no single folder name claims a total across siblings
            show.seasonFolderPaths = seasonPaths;
            show.mediaCount = held.size();
            show.physicalFact = QStringLiteral("%1 seasons").arg(held.size());
            shows.append(show);
        }
        for (int i = 0; i < classified.size(); ++i) {
            if (merged.at(i))
                continue;
            const BrowseNode& n = classified.at(i).node;
            if (n.nodeType == BrowseNodeType::Show)
                shows.append(n);
            else if (n.nodeType == BrowseNodeType::Film)
                films.append(n);
            else
                folders.append(n);
        }

        QCollator collator;
        collator.setNumericMode(true);
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        auto byTitle = [&collator](const BrowseNode& a, const BrowseNode& b) {
            return collator.compare(a.displayTitle, b.displayTitle) < 0;
        };
        std::sort(folders.begin(), folders.end(), byTitle);
        std::sort(shows.begin(), shows.end(), byTitle);
        std::sort(films.begin(), films.end(), byTitle);

        // Locked design §4.2 ordering: subfolders, then series, then films.
        out += folders;
        out += shows;
        out += looseShows;
        out += films;
        return out;
    }

    // ── No subdirectories worth a tile: this level is a leaf holding loose video files
    // directly — episodes if they parse (Gintama's own folder, or any season folder reached a
    // different way), clips otherwise (Cricket's own folder — "loose clips render wide at
    // folder level", locked design). ──
    QDir mdir(levelPath);
    out += looseShows;
    const auto looseVideos = mdir.entryInfoList(videoFilters(), QDir::Files | QDir::NoSymLinks);
    for (const auto& f : looseVideos) {
        if (isSampleVideo(f.absoluteFilePath()) || groupedFiles.contains(f.absoluteFilePath())) continue;
        if (cancel && cancel->isCancelled())
            return out;
        if (personal.excludes(f.absoluteFilePath()) || pathHitsNeedle(f.absoluteFilePath(), needles))
            continue;
        BrowseNode n;
        n.key = f.absoluteFilePath();
        n.path = f.absoluteFilePath();
        n.displayTitle = cleanMediaFolderTitle(f.completeBaseName());
        const SeasonEpisode se = videoEpisodeContext(f.absoluteFilePath(), siblingFiles).number;
        if (se.matched) {
            n.nodeType = BrowseNodeType::Episode;
            n.episodeNumber = se.episode;
            n.seasonNumber = se.season;
            // Slice 8 (browse-face execution plan): the episode wall's fact line is
            // "S<season>:E<episode>" when a season is known (an explicit SxxExx marking) — else
            // the honest "Episode <n>" (absolute numbering carries no season, e.g. Gintama's
            // flat "- 003" files) — plus a " · <quality>" suffix parsed from the same filename
            // when a resolution/source tag is present (the same read the detail sheet's
            // per-copy quality line already does; never a provider lookup).
            const QString base = se.absolute
                ? QStringLiteral("Episode %1").arg(se.episode)
                : QStringLiteral("S%1:E%2").arg(se.season).arg(se.episode);
            const QString quality = qualityLineFromFileName(f.fileName());
            n.physicalFact = quality.isEmpty() ? base : base + QStringLiteral(" · ") + quality;
        } else {
            n.nodeType = BrowseNodeType::Clip;
        }
        out.append(n);
    }
    QCollator collator;
    collator.setNumericMode(true);
    std::sort(out.begin(), out.end(), [&collator](const BrowseNode& a, const BrowseNode& b) {
        return collator.compare(a.path, b.path) < 0;
    });
    return out;
}

// ── Film physical facts (browse-face execution plan, Slice 7) ────────────────────────────────
static bool isCompanionDirName(const QString& name)
{
    const QString n = name.trimmed().toLower();
    return n == QLatin1String("subs") || n == QLatin1String("subtitles");
}

static bool isSubtitleExt(const QString& ext)
{
    static const QSet<QString> exts = {
        QStringLiteral("srt"), QStringLiteral("sub"), QStringLiteral("ass"),
        QStringLiteral("vtt"), QStringLiteral("ssa"), QStringLiteral("idx")
    };
    return exts.contains(ext.toLower());
}

static bool isConventionalCoverBaseName(const QString& baseName)
{
    static const QSet<QString> names = {
        QStringLiteral("poster"), QStringLiteral("folder"), QStringLiteral("cover")
    };
    return names.contains(baseName.toLower());
}

static QString extraTitleFromFileName(const QString& completeBaseName)
{
    QString title = completeBaseName;
    title.replace('.', ' ');
    title.replace('_', ' ');
    static const QRegularExpression multiSpace(QStringLiteral("\\s+"));
    title.replace(multiSpace, QStringLiteral(" "));
    return title.trimmed();
}

FilmPhysicalFacts describeFilmFolder(const QString& folderPath, const QString& primaryFilePath,
                                     const QStringList& scanIgnore,
                                     const VaultLocation::PersonalPaths& personal)
{
    FilmPhysicalFacts facts;
    const QStringList needles = sanitizeIgnoreNeedles(scanIgnore);
    QDir dir(folderPath);
    if (personal.excludes(folderPath, true) || !dir.exists())
        return facts;

    const QString primaryAbs = QFileInfo(primaryFilePath).absoluteFilePath();
    const auto entries = dir.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
    for (const auto& e : entries) {
        if (e.isJunction() || personal.excludes(e.absoluteFilePath(), e.isDir()) || pathHitsNeedle(e.absoluteFilePath(), needles))
            continue;

        if (e.isDir()) {
            const QString name = e.fileName();
            if (isIgnoredDir(name))
                continue;
            if (isExtrasDirName(name)) {
                const auto videos = walkFiles(e.absoluteFilePath(), videoFilters(), nullptr, needles, personal);
                for (const auto& path : videos) {
                    const QFileInfo video(path);
                    facts.extras.append(FilmExtra{
                        extraTitleFromFileName(video.completeBaseName()), video.absoluteFilePath()});
                }
                continue;
            }
            if (isCompanionDirName(name)) {
                QDir companionDir(e.absoluteFilePath());
                const auto inner = companionDir.entryInfoList(QDir::Files | QDir::NoSymLinks);
                int count = 0;
                for (const auto& f : inner) {
                    if (personal.excludes(f.absoluteFilePath()) || pathHitsNeedle(f.absoluteFilePath(), needles))
                        continue;
                    ++count;
                }
                if (count > 0) {
                    facts.companions.append(QStringLiteral("%1 · %2 file%3")
                        .arg(name, QString::number(count), count == 1 ? QStringLiteral("")
                                                                       : QStringLiteral("s")));
                }
                continue;
            }
            // Any other subdirectory is structural leftover this slice doesn't own (never
            // folded into the grid either — planBrowseLevel already never visits it); not
            // counted here as junk, since it isn't a loose FILE beside the film.
            continue;
        }

        // A loose file directly in the folder.
        if (e.absoluteFilePath() == primaryAbs)
            continue; // the film itself
        const QString ext = e.suffix();
        const QString base = e.completeBaseName();
        if (kindForFile(e.absoluteFilePath()) == MediaKind::Video && isSampleVideo(e.absoluteFilePath())) {
            facts.extras.append(FilmExtra{extraTitleFromFileName(base), e.absoluteFilePath()});
        } else if (isSubtitleExt(ext)) {
            facts.companions.append(QStringLiteral("Subtitle (.%1)").arg(ext.toUpper()));
        } else if (ext.compare(QStringLiteral("nfo"), Qt::CaseInsensitive) == 0) {
            facts.companions.append(QStringLiteral("Info file (.nfo)"));
        } else if (isConventionalCoverBaseName(base)
                   && (ext.compare(QStringLiteral("jpg"), Qt::CaseInsensitive) == 0
                       || ext.compare(QStringLiteral("jpeg"), Qt::CaseInsensitive) == 0
                       || ext.compare(QStringLiteral("png"), Qt::CaseInsensitive) == 0
                       || ext.compare(QStringLiteral("webp"), Qt::CaseInsensitive) == 0)) {
            facts.companions.append(QStringLiteral("Cover art"));
        } else {
            // Release-scene junk this fixture is built to prove: a status text file, a
            // tracker-site image that is not a conventional cover name. Never a companion,
            // never an extra, never surfaced — counted only so a test can prove it was SEEN
            // and correctly excluded, not merely silently absent.
            ++facts.ignoredCount;
        }
    }
    return facts;
}

} // namespace VaultKit
