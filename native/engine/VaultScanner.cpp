#include "VaultScanner.h"
#include "VaultBookStateMigrator.h"
#include "VaultLocation.h"
#include "VaultInterpretation.h"

#include <QDir>
#include <QCryptographicHash>
#include <atomic>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QSet>
#include <QSemaphore>
#include <QStorageInfo>
#include <filesystem>
#include <utility>
#include <QElapsedTimer>
#include <QThread>
#include <QRegularExpression>
#include <QVariantMap>
#include <QtConcurrent>
#include <algorithm>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace {
constexpr qsizetype scanBatchSize = 64;
namespace fs = std::filesystem;

fs::path filesystemPath(const QString& path)
{
#ifdef Q_OS_WIN
    return fs::path(QDir::toNativeSeparators(path).toStdWString());
#else
    return fs::path(QFile::encodeName(path).constData());
#endif
}

QString displayPath(const fs::path& path)
{
#ifdef Q_OS_WIN
    return QDir::fromNativeSeparators(QString::fromStdWString(path.native()));
#else
    return QFile::decodeName(path.native().c_str());
#endif
}

// QFile's directory listing alone cannot distinguish an empty folder from a
// failed enumeration. Keep the error and never treat a partial walk as absence.
bool visitDirectories(const QString& root, const QString& volume, const QStringList& needles,
                      const VaultLocation::PersonalPaths& personal,
                      const VaultKit::CancellationToken* cancel,
                      const std::function<bool(const QString&, const QStringList&)>& directoryReady,
                      const std::function<void(bool)>& onEntry = {},
                      bool deferComicArchives = false,
                      const std::function<bool(const QString&)>& admitArchive = {},
                      const std::function<void(const QString&)>& onDirectory = {},
                      const std::function<void(const QString&, const QStringList&)>& onChildFolders = {},
                      const std::function<bool(const QString&)>& onDirectoryFinished = {})
{
    struct Scope { QString path; int depth; int errorsAtEntry = -1; };
    static const QSet<QString> pageExtensions{
        QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("webp"),
        QStringLiteral("gif"), QStringLiteral("bmp"), QStringLiteral("avif")};
    QList<Scope> pending{{root, 0}};
    int errors = 0;
    while (!pending.isEmpty()) {
        if (cancel && cancel->isCancelled()) return false;
        const Scope scope = pending.takeLast();
        if (scope.errorsAtEntry >= 0) {
            if (errors == scope.errorsAtEntry && !onDirectoryFinished(scope.path)) return false;
            continue;
        }
        if (personal.excludes(scope.path, true) || VaultKit::pathHitsNeedle(scope.path, needles))
            continue;
        const QFileInfo info(scope.path);
        if (scope.depth > VaultKit::kMaxWalkDepth || !info.isDir() || !info.isReadable()
            || !VaultKit::isDirectDirectory(info)
            || (!volume.isEmpty() && VaultScanner::volumeIdentity(scope.path) != volume)) {
            ++errors;
            continue;
        }

        if (onDirectory) onDirectory(scope.path);
        QStringList media;
        QStringList children;
        bool hasPages = false;
        bool hasVideo = false;
        bool excludesPages = false;
        std::error_code error;
        bool directoryComplete = true;
        fs::directory_iterator it(filesystemPath(scope.path), error), end;
        for (; !error && it != end; it.increment(error)) {
            if (cancel && cancel->isCancelled()) return false;
            const QString path = displayPath(it->path());
            const QFileInfo entry(path);
            const bool dir = entry.isDir();
            const bool page = !dir && pageExtensions.contains(entry.suffix().toLower());
            const bool excluded = personal.excludes(path, dir) || VaultKit::pathHitsNeedle(path, needles);
            if (entry.isSymLink() || entry.isJunction() || entry.isHidden()
                || excluded) {
                excludesPages |= page && excluded;
                if (onEntry) onEntry(false);
                continue;
            }
            if (!entry.exists()) {
                directoryComplete = false;
                continue;
            }
            if (dir && !VaultKit::isIgnoredDir(entry.fileName()))
                children.append(path);
            hasPages |= page && entry.isFile() && entry.isReadable();
            const auto kind = entry.isFile() ? VaultKit::kindForFile(path) : VaultKit::MediaKind::Unknown;
            hasVideo |= kind == VaultKit::MediaKind::Video;
            const bool recognized = kind != VaultKit::MediaKind::Unknown
                && (!deferComicArchives || !VaultScanner::deferredComicArchive(path)
                    || (admitArchive && admitArchive(path)));
            if (recognized) media.append(path);
            if (onEntry) onEntry(recognized);
        }
        if (error || !directoryComplete
            || (!volume.isEmpty() && VaultScanner::volumeIdentity(scope.path) != volume)) {
            ++errors;
            continue;
        }
        // A numbered video folder can contain a poster or release artwork.
        if (hasPages && !hasVideo && !excludesPages
            && !VaultInterpretation::mangaChapterFolder(scope.path).chapter.isEmpty())
            media.append(scope.path);
        if (onChildFolders && !children.isEmpty()) onChildFolders(scope.path, children);
        if (!directoryReady(scope.path, media)) return false;
        if (onDirectoryFinished) pending.append({scope.path, scope.depth, errors});
        children.sort(Qt::CaseInsensitive);
        for (auto child = children.crbegin(); child != children.crend(); ++child)
            pending.append({*child, scope.depth + 1});
    }
    return errors == 0 && (!cancel || !cancel->isCancelled());
}

QString signature(qint64 size, qint64 mtimeMs)
{
    return QString::number(size) + QLatin1Char(':') + QString::number(mtimeMs);
}

bool confirmedAbsent(const QString& path)
{
    std::error_code error;
    const auto state = fs::symlink_status(filesystemPath(path), error);
    return (error == std::errc::no_such_file_or_directory)
        || (!error && state.type() == fs::file_type::not_found);
}

QMap<QString, QString> applicableKindOverrides(QMap<QString, QString> overrides, bool deferComicArchives)
{
    if (deferComicArchives) {
        for (auto it = overrides.begin(); it != overrides.end();) {
            if (it.value() == QLatin1String("comic")) it = overrides.erase(it);
            else ++it;
        }
    }
    return overrides;
}

std::atomic<bool> g_storageAccessDenied{false};

QString mangaGroupingKey(const QString& path, const QString& title, const QString& qualifier = {},
                         QLatin1StringView prefix = QLatin1StringView("manga::"))
{
    const auto evidence = QStringList{VaultLocation::normalize(path), title.simplified().toCaseFolded(), qualifier}
        .join(QChar(u'\n'));
    return QString(prefix) + QString::fromLatin1(
        QCryptographicHash::hash(evidence.toUtf8(), QCryptographicHash::Sha256).toHex());
}

QString mangaVolumeKey(const VaultInterpretation::VolumeArchive& volume)
{
    if (volume.number.isEmpty()) return {};
    return mangaGroupingKey(volume.seriesPath, volume.seriesTitle, {}, VaultInterpretation::mangaVolumePrefix);
}

bool isIndexedChapterFolder(const QString& path, const QString& groupKey)
{
    return groupKey.startsWith(QLatin1String("manga::")) && !VaultScanner::comicArchive(path)
        && !VaultInterpretation::mangaChapterFolder(path).chapter.isEmpty();
}

void reviewNumberedManga(QStringList& files, QMap<QString, QString>& overrides,
                         QVariantList* candidates, bool deferComicArchives)
{
    QMap<QString, QVariantMap> groups;
    QMap<QString, QStringList> numbers;
    files.removeIf([&](const QString& path) {
        const QFileInfo info(path);
        const bool folder = VaultKit::kindForFile(path) == VaultKit::MediaKind::Unknown && info.isDir();
        if (!folder && (!deferComicArchives || !VaultScanner::comicArchive(path)))
            return false;
        const auto units = folder ? VaultInterpretation::ReadingUnits{} : VaultInterpretation::readingUnits(path);
        const bool explicitChapter = !units.chapter.isEmpty() && units.issue.isEmpty();
        const auto chapter = folder ? VaultInterpretation::mangaChapterFolder(path)
                                    : VaultInterpretation::ChapterFolder{};
        const auto volume = VaultInterpretation::mangaVolumeArchive(path);
        const bool isVolume = !volume.number.isEmpty();
        const QString key = !folder ? (isVolume ? mangaVolumeKey(volume) : VaultScanner::numberedMangaKey(path))
            : chapter.chapter.isEmpty() ? QString() : mangaGroupingKey(chapter.seriesPath, chapter.seriesTitle);
        if (key.isEmpty())
            return folder || !explicitChapter;
        if (overrides.value(key) == QLatin1String("manga"))
            return false;
        if (candidates) {
            auto& group = groups[key];
            if (group.isEmpty()) {
                group = {{QStringLiteral("key"), key},
                         {QStringLiteral("title"), folder ? chapter.seriesTitle : isVolume ? volume.seriesTitle : units.title},
                         {QStringLiteral("folder"), folder ? chapter.seriesPath : isVolume ? volume.seriesPath : info.path()},
                         {QStringLiteral("example"), info.fileName()}};
            }
            const auto number = explicitChapter ? units.chapter : units.issue;
            numbers[key].append(folder ? chapter.chapter : isVolume ? volume.number : number);
            overrides.insert(key, QStringLiteral("manga-local"));
        }
        if (explicitChapter && !overrides.contains(key))
            overrides.insert(key, QStringLiteral("manga-local"));
        return !overrides.contains(key);
    });
    if (candidates) {
        for (auto it = groups.begin(); it != groups.end(); ++it) {
            it->insert(QStringLiteral("numbers"), numbers.value(it.key()));
            candidates->append(*it);
        }
    }
}

void coalesceMangaCandidates(QVariantList& candidates)
{
    QMap<QString, QVariantMap> groups;
    QMap<QString, QStringList> numbers;
    for (const auto& value : std::as_const(candidates)) {
        const auto entry = value.toMap();
        const auto key = entry.value(QStringLiteral("key")).toString();
        if (!groups.contains(key)) groups.insert(key, entry);
        numbers[key].append(entry.value(QStringLiteral("numbers")).toStringList());
    }
    candidates.clear();
    for (auto it = groups.begin(); it != groups.end(); ++it) {
        it->insert(QStringLiteral("numbers"), numbers.value(it.key()));
        candidates.append(it.value());
    }
}

bool genericFilmTitle(const QString& title)
{
    static const QRegularExpression generic(QStringLiteral(
        "(?i)^(?:movie|video|feature|main|sample|clip|part[._\\s-]*\\d+|cd[._\\s-]*\\d+|disc[._\\s-]*\\d+)$"));
    return generic.match(title).hasMatch();
}
}

void VaultScanner::setStorageAccessDenied(bool denied) { g_storageAccessDenied.store(denied); }
bool VaultScanner::storageAccessDenied() { return g_storageAccessDenied.load(); }
bool VaultScanner::comicArchive(const QString& path, const QString& indexedKind)
{
    return indexedKind == QLatin1String("comic") || VaultKit::kindForFile(path) == VaultKit::MediaKind::Comic;
}

QString VaultScanner::numberedMangaKey(const QString& path)
{
    if (!comicArchive(path)) return {};
    const auto units = VaultInterpretation::readingUnits(path);
    if (units.title.isEmpty()) return {};
    const QFileInfo file(path);
    if (units.inferredIssue)
        return mangaGroupingKey(file.path(), units.title, units.looseIssueQualifier);
    if (units.chapter.isEmpty() || !units.issue.isEmpty() || !units.part.isEmpty() || units.special)
        return {};
    const auto series = VaultKit::cleanMediaFolderTitle(file.dir().dirName());
    const auto normalized = VaultKit::normalizedTitle(series);
    if (normalized.isEmpty() || normalized != VaultKit::normalizedTitle(units.title)) return {};
    return mangaGroupingKey(file.path(), series);
}

QString VaultScanner::mangaImportArchiveKey(const QString& path)
{
    const auto volume = VaultInterpretation::mangaVolumeArchive(path);
    return volume.number.isEmpty() ? numberedMangaKey(path) : mangaVolumeKey(volume);
}

void VaultScanner::retainLocalMangaSeries(QMap<QString, QString>& overrides,
                                         const QList<VaultIndex::ScanLocation>& indexed)
{
    // Keep locally imported series readable on later scans, even if catalogue review
    // was skipped or interrupted. Only the saved "manga" override authorizes matching.
    for (const auto& row : indexed) {
        if (row.groupKey.startsWith(QLatin1String("manga::")) && !overrides.contains(row.groupKey))
            overrides.insert(row.groupKey, QStringLiteral("manga-local"));
    }
}

bool VaultScanner::mangaChapterArchive(const QString& path, const QString& groupKey)
{
    if (!comicArchive(path))
        return isIndexedChapterFolder(path, groupKey);
    if (groupKey.startsWith(QLatin1String("manga::")))
        return !numberedMangaKey(path).isEmpty();
    const auto units = VaultInterpretation::readingUnits(path);
    // Chapter releases are distinguishable from issue archives by an explicit chapter marker.
    return !units.chapter.isEmpty() && units.issue.isEmpty();
}

bool VaultScanner::deferredComicArchive(const QString& path, const QString& indexedKind,
                                       const QString& groupKey)
{
    return comicArchive(path, indexedKind) && !mangaArchive(path, groupKey);
}

bool VaultScanner::mangaArchive(const QString& path, const QString& groupKey)
{
    if (groupKey.startsWith(VaultInterpretation::mangaVolumePrefix))
        return !VaultInterpretation::mangaVolumeArchive(path).number.isEmpty();
    return mangaChapterArchive(path, groupKey);
}

QString VaultScanner::volumeIdentity(const QString& path)
{
#ifdef Q_OS_WIN
    const auto native = QDir::toNativeSeparators(path).toStdWString();
    wchar_t mount[32768];
    wchar_t volume[128];
    if (!GetVolumePathNameW(native.c_str(), mount, static_cast<DWORD>(std::size(mount)))
        || !GetVolumeNameForVolumeMountPointW(mount, volume, static_cast<DWORD>(std::size(volume))))
        return {};
    return QString::fromWCharArray(volume).toLower();
#else
    const QStorageInfo volume(path);
    if (!volume.isValid() || !volume.isReady() || volume.device().isEmpty())
        return {};
    return QString::fromUtf8(volume.device()) + QLatin1Char('|') + volume.rootPath();
#endif
}

VaultScanner::VaultScanner(VaultIndex* index, VaultIdentity* identity, QObject* parent)
    : QObject(parent), m_index(index), m_identity(identity)
{
    m_scanPool.setMaxThreadCount(1);
    m_scanPool.setThreadPriority(QThread::LowPriority);
    m_activityTimer.setInterval(110);
    connect(&m_activityTimer, &QTimer::timeout, this, [this] { reportActivity(); });
}

VaultScanner::~VaultScanner()
{
    cancel();
    m_scanPool.waitForDone();
}

std::shared_ptr<VaultScanner::Activity> VaultScanner::beginActivity(const QStringList& roots)
{
    m_activityRoots = roots;
    const auto activity = std::make_shared<Activity>();
    m_activity = activity;
    m_activityTimer.start();
    reportActivity();
    return activity;
}

void VaultScanner::Activity::updateTitle(const QString& key, const TitleCount& title)
{
    QVariantMap progress{{QStringLiteral("done"), title.done}};
    if ((titleDiscoveryComplete || title.discovered) && title.total > 0) {
        progress.insert(QStringLiteral("total"), title.total);
        const qint64 elapsed = title.timer.isValid() ? title.timer.elapsed() : 0;
        if (elapsed >= 2000 && title.done > title.firstDone && title.total > title.done)
            progress.insert(QStringLiteral("seconds"), qMax<qint64>(1, elapsed * (title.total - title.done)
                / (title.done - title.firstDone) / 1000));
    }
    changedTitles.insert(key, progress);
}

void VaultScanner::Activity::finishTitleDiscovery()
{
    const QMutexLocker lock(&titleLock);
    if (titleDiscoveryComplete) return;
    titleDiscoveryComplete = true;
    for (auto it = titles.cbegin(); it != titles.cend(); ++it)
        updateTitle(it.key(), it.value());
}

void VaultScanner::Activity::advanceTitles(const QHash<QString, int>& counts, bool completed)
{
    const QMutexLocker lock(&titleLock);
    for (auto it = counts.cbegin(); it != counts.cend(); ++it) {
        auto& title = titles[it.key()];
        if (completed) {
            title.done += it.value();
            if (!title.timer.isValid()) {
                title.timer.start();
                title.firstDone = title.done;
            }
        } else {
            title.total += it.value();
        }
        updateTitle(it.key(), title);
    }
}

void VaultScanner::Activity::sampleTitle(const VaultIndex::FileRow& row)
{
    if (presentedRoot.isEmpty() || row.rootPath != presentedRoot || row.groupKey.isEmpty()
        || (sampledKey == row.groupKey && !sampleAge.hasExpired(110)))
        return;
    if (sampledKey != row.groupKey) firstSamplePath = row.path;
    sampledKey = row.groupKey;
    sampleAge.start();
    const QMutexLocker lock(&titleLock);
    titleSample = {{QStringLiteral("root"), row.rootPath}, {QStringLiteral("key"), row.groupKey},
                   {QStringLiteral("title"), row.groupTitle.isEmpty() ? row.displayTitle : row.groupTitle},
                   {QStringLiteral("kind"), row.kind}, {QStringLiteral("file"), row.realName},
                   {QStringLiteral("samplePath"), firstSamplePath}};
}

void VaultScanner::reportActivity(bool publishing)
{
    if (!m_activity)
        return;
    QVariantMap changes;
    QVariantMap title;
    bool discoveryComplete;
    {
        const QMutexLocker lock(&m_activity->titleLock);
        discoveryComplete = m_activity->titleDiscoveryComplete;
        changes.swap(m_activity->changedTitles);
        title.swap(m_activity->titleSample);
    }
    if (!changes.isEmpty()) emit titleProgressChanged(changes);
    const int index = m_activity->rootIndex.load();
    const int chapterDone = m_activity->chapterFoldersDone.load();
    const int chapterTotal = m_activity->chapterFoldersTotal.load();
    // A numbered folder name alone is not a chapter; wait for a folder that held pages.
    const bool chapters = chapterDone > 0;
    const QString phase = chapters ? QStringLiteral("manga-folders")
        : publishing ? QStringLiteral("publishing")
        : m_activity->processing.load() ? QStringLiteral("processing") : QStringLiteral("discovering");
    const QString root = m_activityRoots.value(index);
    const int discovered = m_activity->discovered.load();
    const bool processing = phase != QLatin1String("discovering");
    const int processed = m_activity->processed.load();
    const int done = processing ? processed : discovered;
    emit fileCounts(processed, discovered, discoveryComplete);
    emit scanActivity(root, done, processing ? discovered : 0, phase);
    QString folder;
    {
        const QMutexLocker lock(&m_activity->folderLock);
        folder = m_activity->folder;
    }
    emit progress(root, chapters ? chapterDone : m_activity->folderDone.load(),
                  chapters ? chapterTotal : m_activity->folderTotal.load(), folder);
    if (!title.isEmpty()) emit activeTitleChanged(title);
}

void VaultScanner::setApplySuspended(bool on)
{
    if (m_applySuspended == on)
        return;
    m_applySuspended = on;
    if (!on && m_progressiveApply) {
        auto apply = std::exchange(m_progressiveApply, {});
        apply();
    }
    if (on || m_deferredApplyKind == DeferredApplyKind::None)
        return;

    const DeferredApplyKind kind = m_deferredApplyKind;
    m_deferredApplyKind = DeferredApplyKind::None;
    if (kind == DeferredApplyKind::Result) {
        const RawResult result = m_deferredResult;
        m_deferredResult = RawResult();
        applyResult(result);
        return;
    }
    const QList<RawResult> results = m_deferredPublishResults;
    const quint64 generation = m_deferredPublishGeneration;
    const QList<VaultIndex::FileRow> extraRows = m_deferredPublishExtraRows;
    m_deferredPublishResults.clear();
    m_deferredPublishExtraRows.clear();
    m_deferredPublishGeneration = 0;
    applyPublish(results, generation, extraRows);
}

QString VaultScanner::subfolderOf(const QString& subtree, const QString& filePath)
{
    const QString parent = QFileInfo(filePath).absolutePath();
    const QString rel = QDir(subtree).relativeFilePath(parent);
    if (rel == QLatin1String("."))
        return QString();
    return rel;
}

bool VaultScanner::hasMixedVideoTitles(const QStringList& files)
{
    QSet<QString> titles;
    for (const QString& file : files) {
        if (VaultKit::kindForFile(file) != VaultKit::MediaKind::Video) continue;
        if (VaultKit::isSampleVideo(file)) continue;
        const auto context = VaultKit::videoEpisodeContext(file, files);
        QString title = context.title;
        if (!context.number.matched)
            title = VaultKit::standaloneVideoTitle(file);
        if (!title.isEmpty() && !genericFilmTitle(title)) {
            QString key = VaultKit::normalizedTitle(title);
            if (!context.number.matched) key += QStringLiteral("::year::")
                + QString::number(VaultKit::parsedTitleYear(QFileInfo(file).completeBaseName()));
            titles.insert(key);
        }
        if (titles.size() > 1) return true;
    }
    return false;
}

void VaultScanner::assignVideoGroup(VaultIndex::FileRow& row, bool loose, bool mixedTitles,
                                    const QStringList& siblings)
{
    if (row.kind != QLatin1String("video")) return;
    if (VaultKit::isSampleVideo(row.path)) {
        row.groupKey = row.subtreePath = row.path;
        row.groupTitle = VaultKit::standaloneVideoTitle(row.realName);
        row.parsedYear = VaultKit::parsedTitleYear(QFileInfo(row.realName).completeBaseName());
        return;
    }
    const auto seriesRoot = VaultKit::seasonSeriesRoot(row.path);
    if (!seriesRoot.isEmpty()) {
        row.groupKey = row.subtreePath = seriesRoot;
        row.groupTitle = VaultKit::seasonSeriesTitle(seriesRoot);
        row.subfolder = subfolderOf(seriesRoot, row.path);
        row.parsedYear = VaultKit::parsedTitleYear(QFileInfo(seriesRoot).fileName());
        return;
    }
    const auto context = VaultKit::videoEpisodeContext(row.path, siblings);
    Q_UNUSED(loose);
    if (context.number.matched) {
        row.groupTitle = context.title;
        const QString folder = VaultKit::normalizedTitle(QFileInfo(context.root).fileName());
        const QString title = VaultKit::normalizedTitle(context.title);
        row.groupKey = row.subtreePath = folder == title || folder.startsWith(title + QLatin1Char(' '))
            ? context.root : VaultKit::episodeShowKey(context.root, context.title);
        row.subfolder = subfolderOf(context.root, row.path);
        row.parsedYear = VaultKit::parsedTitleYear(QFileInfo(context.root).fileName());
        return;
    }
    const QString parent = QFileInfo(row.path).absolutePath();
    row.groupKey = mixedTitles ? row.path : parent;
    row.subtreePath = row.groupKey;
    QString filmTitle = VaultKit::standaloneVideoTitle(row.realName);
    // An opaque release-credit clip is not its parent feature. Only explicit
    // multipart/main labels are eligible to inherit a physical film folder.
    if (filmTitle.isEmpty() || genericFilmTitle(filmTitle))
        filmTitle = VaultKit::cleanMediaFolderTitle(QFileInfo(parent).fileName());
    row.groupTitle = filmTitle;
    const int fileYear = VaultKit::parsedTitleYear(QFileInfo(row.realName).completeBaseName());
    row.parsedYear = fileYear > 0 ? fileYear : VaultKit::parsedTitleYear(QFileInfo(parent).fileName());
    row.subfolder = subfolderOf(parent, row.path);
}

void VaultScanner::assignBookGroup(VaultIndex::FileRow& row)
{
    if (row.kind != QLatin1String("book")) return;
    row.groupKey = row.subtreePath = row.path;
    row.groupTitle = row.displayTitle;
    row.parsedYear = VaultKit::parsedTitleYear(QFileInfo(row.path).completeBaseName());
}

VaultScanner::RawResult VaultScanner::buildScan(
    QString root, QStringList scanIgnore, quint64 generation,
    std::shared_ptr<VaultKit::CancellationToken> cancel,
    const QMap<QString, QString>& kindOverrides,
    const std::function<void(int, int, const QString&)>& onProgress,
    const VaultLocation::PersonalPaths& personal,
    const std::function<void(bool, int)>& onWork, bool deferComicArchives, QVariantList* mangaCandidates)
{
    RawResult r;
    r.root = root;
    r.generation = generation;

    const VaultKit::CancellationToken* c = cancel.get();
    if (c && c->isCancelled()) {
        r.cancelled = true;
        return r;
    }
    if (personal.excludes(root, true))
        return r;
    const QFileInfo rootInfo(root);
    if ((VaultScanner::storageAccessDenied() && !VaultLocation::isContentUri(root))
        || (rootInfo.isDir() && !rootInfo.isReadable())) {
        r.unreadable = true;
        return r;
    }
    if (!rootInfo.isDir() || !rootInfo.isReadable()
        || (!personal.isEmpty() && !VaultKit::isDirectDirectory(rootInfo)))
        return r;
    r.scanned = true;

    const QStringList needles = VaultKit::sanitizeIgnoreNeedles(scanIgnore);
    int mediaFound = 0;
    qsizetype work = 0;
    auto pace = [&work, &onWork]() {
        // Pause at bounded intervals so a scan on a 1-core system or busy disk
        // leaves time for interactive work. Limit total concurrent scans too.
        if (onWork && ++work % 128 == 0)
            QThread::msleep(1);
    };
    auto onEntry = [&](bool media) {
        if (media) ++mediaFound;
        if (onWork && (media || work % 128 == 0))
            onWork(false, mediaFound);
        pace();
    };
    QMap<QString, QStringList> groups;
    auto scanOverrides = applicableKindOverrides(kindOverrides, deferComicArchives);
    r.volume = volumeIdentity(root);
    if (VaultLocation::isContentUri(root)) {
        groups = VaultKit::groupByFirstLevelSubdir({root}, VaultKit::allMediaFilters(), c, needles, onProgress, personal, onEntry);
        if (deferComicArchives) {
            for (auto& paths : groups)
                reviewNumberedManga(paths, scanOverrides, mangaCandidates, true);
        }
    } else {
        r.complete = visitDirectories(root, r.volume, needles, personal, c,
            [&](const QString& directory, QStringList files) {
                reviewNumberedManga(files, scanOverrides, mangaCandidates, deferComicArchives);
                if (files.isEmpty()) return true;
                const QString relative = QDir(root).relativeFilePath(directory);
                const QString key = relative == QLatin1String(".") ? root + QStringLiteral("::LOOSE")
                    : QDir(root).filePath(relative.section(QLatin1Char('/'), 0, 0));
                groups[key].append(files);
                return true;
            }, onEntry, deferComicArchives, [&](const QString& path) {
                const auto key = mangaImportArchiveKey(path);
                return !key.isEmpty() && (mangaCandidates || scanOverrides.contains(key));
            });
    }
    if (mangaCandidates) coalesceMangaCandidates(*mangaCandidates);
    if (onWork) onWork(true, 0);
    std::function<void(int, const VaultIndex::FileRow&)> onRow;
    if (onWork) onRow = [&onWork](int done, const auto&) { onWork(true, done); };
    return buildRows(std::move(r), std::move(groups), c, scanOverrides, onRow);
}

VaultScanner::RawResult VaultScanner::buildRows(
    RawResult r, QMap<QString, QStringList> groups, const VaultKit::CancellationToken* c,
    const QMap<QString, QString>& kindOverrides, const std::function<void(int, const VaultIndex::FileRow&)>& onRow)
{
    if (c && c->isCancelled()) {
        r.cancelled = true;
        return r;
    }
    const QString root = r.root;
    qsizetype work = 0;
    auto pace = [&] {
        if (onRow && ++work % 128 == 0) QThread::msleep(1);
    };

    // Match VaultConfig::norm so an override keyed by the normalized subtree resolves.
    auto normPath = [](const QString& p) {
        QString n = QDir::cleanPath(p);
#ifdef Q_OS_WIN
        n = n.toLower();
#endif
        return n;
    };

    QMap<QString, QString> physicalOverrides, comicOverrides, originalScopes;
    for (auto override = kindOverrides.constBegin(); override != kindOverrides.constEnd(); ++override) {
        if (override.key().startsWith(QLatin1String("comic::")))
            comicOverrides.insert(override.key().mid(7), override.value());
        else if (!override.key().startsWith(QLatin1String("manga::")))
            physicalOverrides.insert(override.key(), override.value());
    }
    for (auto group = groups.constBegin(); group != groups.constEnd(); ++group) {
        for (const QString& file : group.value()) {
            if (c && c->isCancelled()) {
                r.cancelled = true;
                return r;
            }
            pace();
            originalScopes.insert(file, group.key().endsWith(QLatin1String("::LOOSE")) ? root : group.key());
        }
    }

    // An explicit nested override keeps its scope when an ancestor root is added
    // or removed. Partition before classification so only that scope is relabelled.
    const QStringList physicalScopes = physicalOverrides.keys();
    const QStringList comicScopes = comicOverrides.keys();
    if (!physicalOverrides.isEmpty()) {
        QMap<QString, QStringList> scoped;
        for (auto group = groups.constBegin(); group != groups.constEnd(); ++group) {
            for (const QString& file : group.value()) {
                if (c && c->isCancelled()) {
                    r.cancelled = true;
                    return r;
                }
                pace();
                const QString scope = VaultKit::ownerRootForPath(physicalScopes, file);
                scoped[scope.isEmpty() ? group.key() : file.left(scope.size())].append(file);
            }
        }
        groups = scoped;
    }

    QSet<QString> preserveComicPaths;
    for (auto it = groups.constBegin(); it != groups.constEnd(); ++it) {
        if (c && c->isCancelled()) {
            r.cancelled = true;
            return r;
        }
        const QString key = it.key();
        const bool loose = key.endsWith(QStringLiteral("::LOOSE"));
        const QString subtree = loose ? root : key;
        QStringList files = it.value();
        files.removeIf([&](const QString& path) {
            if (VaultKit::kindForFile(path) != VaultKit::MediaKind::Unknown) return false;
            const auto chapter = VaultInterpretation::mangaChapterFolder(path);
            const auto groupKey = mangaGroupingKey(chapter.seriesPath, chapter.seriesTitle);
            if (chapter.chapter.isEmpty() || !kindOverrides.contains(groupKey))
                return true;
            const QFileInfo folder(path);
            VaultIndex::FileRow row;
            row.id = VaultIdentity::pageFolderId(path);
            row.rootPath = root;
            row.subtreePath = chapter.seriesPath;
            row.groupKey = groupKey;
            row.groupTitle = chapter.seriesTitle;
            row.kind = QStringLiteral("comic");
            row.path = path;
            row.displayTitle = folder.fileName();
            row.realName = folder.fileName();
            row.sortKey = VaultIndex::naturalSortKey(chapter.chapter) + QLatin1Char('/') + row.realName;
            row.mtimeMs = folder.lastModified().toMSecsSinceEpoch();
            row.format = VaultInterpretation::chapterFolderFormat;
            preserveComicPaths.insert(path);
            r.rows.append(row);
            if (onRow) onRow(r.rows.size(), row);
            return true;
        });
        QMap<QString, QStringList> videosByParent;
        for (const QString& file : files) {
            if (VaultKit::kindForFile(file) == VaultKit::MediaKind::Video)
                videosByParent[QFileInfo(file).absolutePath()].append(file);
        }
        QMap<QString, bool> mixedByParent;
        for (auto parent = videosByParent.constBegin(); parent != videosByParent.constEnd(); ++parent)
            mixedByParent.insert(parent.key(), hasMixedVideoTitles(parent.value()));

        const VaultKit::LeafClassification cls = VaultKit::classifyLeaf(files);
        if (cls.dominant == VaultKit::MediaKind::Unknown)
            continue;

        // The kind this slice shelves under is the user's chip override if one exists,
        // else the content-dominant kind (Thread A). Which FILES shelve:
        //  - the override kind IS present in the folder → shelve exactly those; the other
        //    kinds fall to the leftover line (mixed-leaf reassignment, spec §5);
        //  - the override names a kind NOT present ("these .cbz are art books") → the user
        //    has declared the whole folder that kind, so its dominant-content files shelve
        //    re-labelled and the rest stay leftover.
        VaultKit::MediaKind effectiveKind = cls.dominant;
        const QString ov = physicalOverrides.value(normPath(subtree));
        if (!ov.isEmpty()) {
            const VaultKit::MediaKind ovKind = VaultKit::kindFromName(ov);
            if (ovKind != VaultKit::MediaKind::Unknown)
                effectiveKind = ovKind;
        }
        const bool overridePresent = cls.counts.value(effectiveKind, 0) > 0;
        const VaultKit::MediaKind shelveKind = overridePresent ? effectiveKind : cls.dominant;
        const QString effectiveKindName = VaultKit::kindName(effectiveKind);

        // Vault ux uplift S16: capture the RAW name's year where the cleaner strips it, so
        // the identifier can re-match a remade title ("Dune (2021)") against the catalogue's
        // year filter instead of seeing a bare "Dune" ambiguity.
        const QString groupRaw = QFileInfo(subtree).fileName();
        QString groupTitle = VaultKit::cleanMediaFolderTitle(groupRaw);
        if (groupTitle.isEmpty())
            groupTitle = groupRaw;

        // Enrichment gathered over the shelved files (Thread B): distinct 2nd-level
        // subgroups (the card's "· N series"), a small sample line, and total size.
        QSet<QString> subgroupKeys;
        QStringList subgroupSample; // distinct cleaned 2nd-level names (preferred sample)
        QStringList looseSample;    // cleaned file basenames (fallback when leaf is flat)
        QSet<QString> looseSeen;
        int shelvedCount = 0, leftoverCount = 0;
        qint64 sizeBytes = 0;

        for (const QString& f : files) {
            if (c && c->isCancelled()) {
                r.cancelled = true;
                return r;
            }
            pace();
            const VaultKit::MediaKind fk = VaultKit::kindForFile(f);
            if (fk == VaultKit::MediaKind::Unknown)
                continue;
            // Other supported media retain their own medium and remain indexed.
            if (fk != shelveKind) ++leftoverCount;

            const QFileInfo fi(f);
            if (fk == shelveKind) ++shelvedCount;
            sizeBytes += fi.size();

            const QString rel = subfolderOf(subtree, f);
            const QString second =
                rel.isEmpty() ? QString() : rel.split(QLatin1Char('/')).first();
            if (!second.isEmpty()) {
                const QString sk = second.toLower();
                if (!subgroupKeys.contains(sk)) {
                    subgroupKeys.insert(sk);
                    if (subgroupSample.size() < 3) {
                        const QString t = VaultKit::cleanMediaFolderTitle(second);
                        subgroupSample.append(t.isEmpty() ? second : t);
                    }
                }
            } else if (looseSample.size() < 3) {
                const QString base = fi.completeBaseName();
                QString t = VaultKit::cleanMediaFolderTitle(base);
                if (t.isEmpty())
                    t = base;
                if (!looseSeen.contains(t.toLower())) {
                    looseSeen.insert(t.toLower());
                    looseSample.append(t);
                }
            }

            VaultIdentity::FileFacts ff;
            ff.path = f;
            ff.size = fi.size();
            ff.mtimeMs = fi.lastModified().toMSecsSinceEpoch();
            r.facts.append(ff);

            VaultIndex::FileRow row;
            row.rootPath = root;
            row.subtreePath = subtree;
            row.groupKey = subtree;
            row.groupTitle = groupTitle;
            row.parsedYear = VaultKit::parsedTitleYear(groupRaw); // S16
            row.kind = fk == shelveKind ? effectiveKindName : VaultKit::kindName(fk);
            const QString physicalScope = VaultKit::ownerRootForPath(physicalScopes, f);
            const QString comicScope = fk == VaultKit::MediaKind::Comic
                ? VaultKit::ownerRootForPath(comicScopes, f) : QString();
            const bool fileOverride = !physicalScope.isEmpty() && normPath(physicalScope) == normPath(f);
            if (!comicScope.isEmpty() && !fileOverride && comicScope.size() >= physicalScope.size()) {
                const auto declared = VaultKit::kindFromName(comicOverrides.value(comicScope));
                if (declared != VaultKit::MediaKind::Unknown) row.kind = VaultKit::kindName(declared);
            }
            if (row.kind == QLatin1String("comic")) {
                // A return from a per-file book group restores the original comic series
                // scope; the typed folder declaration still supplies that scope after a
                // broader root is added. Non-comic files never inherit this selector.
                if (fk == VaultKit::MediaKind::Comic && (!comicScope.isEmpty() || fileOverride))
                    row.subtreePath = !comicScope.isEmpty() ? f.left(comicScope.size()) : originalScopes.value(f);
                row.groupKey = QStringLiteral("comic::") + row.subtreePath;
                row.groupTitle = VaultKit::cleanMediaFolderTitle(QFileInfo(row.subtreePath).fileName());
            }
            row.path = f;
            row.realName = fi.fileName();
            QString disp = VaultKit::cleanMediaFolderTitle(fi.completeBaseName());
            row.displayTitle = disp.isEmpty() ? fi.completeBaseName() : disp;
            row.subfolder = row.kind == QLatin1String("comic")
                ? subfolderOf(row.subtreePath, f) : rel;
            row.size = ff.size;
            row.mtimeMs = ff.mtimeMs;
            row.format = fi.suffix().toLower();
            assignVideoGroup(row, loose, mixedByParent.value(fi.absolutePath()), videosByParent.value(fi.absolutePath()));
            assignBookGroup(row);
            if (row.kind == QLatin1String("comic")) {
                const auto mangaKey = mangaImportArchiveKey(row.path);
                if (!mangaKey.isEmpty() && kindOverrides.contains(mangaKey)) {
                    row.groupKey = mangaKey;
                    row.groupTitle = mangaKey.startsWith(VaultInterpretation::mangaVolumePrefix)
                        ? VaultInterpretation::mangaVolumeArchive(row.path).seriesTitle
                        : VaultInterpretation::readingUnits(row.path).title;
                    row.subtreePath = fi.path();
                    row.subfolder.clear();
                    preserveComicPaths.insert(row.path);
                } else if (fileOverride || !comicScope.isEmpty() || !ov.isEmpty()) {
                    preserveComicPaths.insert(row.path);
                }
            }
            r.rows.append(row);
            if (onRow) onRow(r.rows.size(), row);
        }

        if (shelvedCount == 0)
            continue; // nothing shelves under the chosen kind — no slice, no rows

        const QStringList& sample = !subgroupSample.isEmpty() ? subgroupSample : looseSample;

        QVariantMap sm;
        sm[QStringLiteral("subtreePath")] = subtree;
        sm[QStringLiteral("groupTitle")] = groupTitle;
        sm[QStringLiteral("kind")] = effectiveKindName;
        sm[QStringLiteral("count")] = shelvedCount;
        sm[QStringLiteral("mixed")] = cls.mixed;
        sm[QStringLiteral("loose")] = loose;
        sm[QStringLiteral("leftoverCount")] = leftoverCount;
        sm[QStringLiteral("seriesCount")] = subgroupKeys.size();
        sm[QStringLiteral("sample")] = sample.join(QStringLiteral("  ·  "));
        sm[QStringLiteral("sizeBytes")] = static_cast<double>(sizeBytes);
        r.sliceModel.append(sm);
    }
    VaultInterpretation::applyGroups(r.rows, c, preserveComicPaths);
    r.cancelled = c && c->isCancelled();
    return r;
}

void VaultScanner::applyResult(const RawResult& result)
{
    if (result.generation != m_generation)
        return; // stale — a newer scan superseded this one
    if (m_applySuspended) {
        m_deferredApplyKind = DeferredApplyKind::Result;
        m_deferredResult = result;
        m_deferredPublishResults.clear();
        m_deferredPublishExtraRows.clear();
        m_deferredPublishGeneration = 0;
        return;
    }

    m_activityTimer.stop();
    m_scanning = false;

    // applyResult only DELIVERS the candidate census for the confirmation card
    // (Slice 11). Publication is a separate, confirm-triggered step (publishConfirmed
    // → applyPublish) that aggregates ALL confirmed roots — so a single root's census
    // never reaches VaultIndex::publish() alone, where the whole-index replace would
    // wipe the other roots.
    const bool cancelled = result.cancelled
        || (m_asyncGeneration == result.generation && m_cancel && m_cancel->isCancelled());
    emit scanFinished(result.root, result.sliceModel, cancelled);

    if (!m_pending.isEmpty()) {
        const auto next = m_pending.takeFirst();
        scanRoot(next.first, next.second);
    }
}

void VaultScanner::applyPublish(const QList<RawResult>& results, quint64 generation,
                                const QList<VaultIndex::FileRow>& extraRows)
{
    if (generation != m_generation)
        return; // a newer scan/publish superseded this aggregate
    if (m_applySuspended) {
        m_deferredApplyKind = DeferredApplyKind::Publish;
        m_deferredPublishResults = results;
        m_deferredPublishGeneration = generation;
        m_deferredPublishExtraRows = extraRows;
        m_deferredResult = RawResult();
        return;
    }

    m_activityTimer.stop();
    m_scanning = false;

    if (m_asyncGeneration == generation && m_cancel && m_cancel->isCancelled()) {
        emit publicationFinished(false, true, false);
        return;
    }

    // A cancelled census in the set aborts the WHOLE publish — no partial truth; the
    // previous index generation stands (VaultIndex::publish is atomic regardless).
    for (const RawResult& r : results) {
        if (r.cancelled) {
            emit publicationFinished(false, true, false);
            return;
        }
    }

    // Aggregate every confirmed root's facts + rows, reconcile identity ONCE, assign
    // ids, then publish the UNION in a single transactional replace. A missing root is
    // represented by its last indexed rows before reconciliation: it is present-but-away,
    // not an empty census. That prevents an unrelated available file with the same
    // size/mtime from borrowing an absent drive's canonical identity.
    reportActivity(true);
    const auto& personal = m_index->personalPaths();
    QStringList roots;
    for (const RawResult& result : results) roots.append(result.root);
    QMap<QString, VaultIndex::FileRow> selected;
    QList<VaultIndex::FileRow> previous;
    bool loadedPrevious = false;
    bool scannedUserRoot = false;
    for (const RawResult& result : results) {
        QList<VaultIndex::FileRow> candidates = result.rows;
        const bool available = QDir(result.root).exists() && !result.unreadable;
        scannedUserRoot = scannedUserRoot || (result.scanned && available);
        if (!available) {
            // Upgrade old overlapping indexes too: an absent child may previously have
            // had its ownership overwritten by an ancestor. Recover its path membership.
            if (!loadedPrevious) {
                for (const QString& kind : m_index->kinds()) previous.append(m_index->rowsForKind(kind));
                loadedPrevious = true;
            }
            candidates = previous;
        }
        QMap<QString, QStringList> videosByParent;
        if (!available) {
            for (const auto& row : candidates)
                if (row.kind == QLatin1String("video") && !personal.excludes(row.path))
                    videosByParent[QFileInfo(row.path).absolutePath()].append(row.path);
        }
        for (VaultIndex::FileRow row : candidates) {
            if (personal.excludes(row.path) || VaultKit::ownerRootForPath(roots, row.path) != result.root) continue;
            if (!available) {
                assignVideoGroup(row, false,
                    hasMixedVideoTitles(videosByParent.value(QFileInfo(row.path).absolutePath())),
                    videosByParent.value(QFileInfo(row.path).absolutePath()));
                assignBookGroup(row);
            }
            if (row.kind == QLatin1String("comic") && !row.groupKey.startsWith(QLatin1String("comic::"))
                && !row.groupKey.startsWith(QLatin1String("manga::")))
                row.groupKey.prepend(QStringLiteral("comic::"));
            row.rootPath = result.root;
            row.away = !available;
            selected.insert(VaultLocation::normalize(row.path), row);
        }
    }
    // Synthetic rows deliberately win over physical imports. Include their unique
    // facts BEFORE reconcile too, so downloaded identities participate in continuity.
    for (VaultIndex::FileRow row : extraRows) {
        if (personal.excludes(row.path)) continue;
        if (row.kind == QLatin1String("comic") && !row.groupKey.startsWith(QLatin1String("comic::")))
            row.groupKey.prepend(QStringLiteral("comic::"));
        selected.insert(VaultLocation::normalize(row.path), row);
    }
    QList<VaultIdentity::FileFacts> allFacts;
    QList<VaultIndex::FileRow> allRows = selected.values();
    for (const VaultIndex::FileRow& row : allRows)
        if (row.format != VaultInterpretation::chapterFolderFormat)
            allFacts.append({row.path, row.size, row.mtimeMs});
    const VaultIdentity::ReconcileResult reconciliation = m_identity->reconcile(allFacts);
    for (VaultIndex::FileRow& row : allRows)
        row.id = row.format == VaultInterpretation::chapterFolderFormat
            ? VaultIdentity::pageFolderId(row.path) : m_identity->idForFile(row.path, row.size, row.mtimeMs);

    // The Vault identity owns the alias record; the book lane owns the state shape. Use the
    // existing public BookStores contract only for book rows, so a comic/video rename never
    // invents a Reader 2 record and no Reader2Bridge/BookStores source edit is needed.
    for (const QStringList& migration : reconciliation.migrated) {
        if (migration.size() != 4)
            continue;
        const QString& newPath = migration.at(3);
        for (const VaultIndex::FileRow& row : allRows) {
            if (row.kind == QLatin1String("book") && row.path == newPath) {
                VaultBookStateMigrator::migrate(migration.at(2), newPath);
                break;
            }
        }
    }

    // Emit indexPublished ONLY on a successful publish — a failed/rolled-back publish
    // must NOT tell the shelves "new truth landed"; the previous generation is intact.
    const bool published = m_index->publish(allRows);
    if (published)
        emit indexPublished(QString(), m_index->itemCount());
    emit publicationFinished(published, false, scannedUserRoot);
}

void VaultScanner::publishConfirmed(const QStringList& confirmedRoots,
                                    const QStringList& scanIgnore,
                                    const QMap<QString, QString>& kindOverrides,
                                    const QList<VaultIndex::FileRow>& extraRows,
                                    const VaultLocation::PersonalPaths& personal,
                                    const QStringList& requestedRoots,
                                    const QString& syntheticRoot, const QString& mangaReviewRoot,
                                    const QString& presentedRoot)
{
    QStringList targets = requestedRoots.isEmpty() ? confirmedRoots : m_progressiveRoots + requestedRoots;
    targets.removeDuplicates();
    invalidate();
    m_progressiveRoots = targets;
    m_scanning = true;
    const quint64 generation = m_asyncGeneration = m_generation;
    const auto cancel = m_cancel = std::make_shared<VaultKit::CancellationToken>();
    const auto activity = beginActivity(targets);
    activity->presentedRoot = presentedRoot;
    const bool deferComicArchives = defersComicArchives();
    const auto previous = m_index->scanLocations();
    QHash<QString, VaultIndex::ScanLocation> priorPaths;
    QHash<QString, VaultIndex::ScanLocation> priorIds;
    QHash<QString, int> checking;
    for (const auto& location : previous) {
        if (!location.groupKey.isEmpty() && targets.contains(location.rootPath))
            checking.insert(location.groupKey, 0);
        priorPaths.insert(VaultLocation::normalize(location.path), location);
        if (!location.unverifiedAddition) priorIds.insert(location.id, location);
    }

    activity->advanceTitles(checking, false);
    reportActivity();

    struct Publication {
        QSemaphore consumed;
        std::atomic<bool> accepted{false};
        bool failed = false;
    };
    const auto job = std::make_shared<Publication>();
    // The pool has one producer and the owner accepts one work item at a time.
    // Cancellation can always free the producer, including while the UI is immersive.
    auto send = [this, generation, cancel, job](std::function<bool()> action) {
        if (cancel->isCancelled()) return false;
        job->accepted = false;
        QMetaObject::invokeMethod(this, [this, generation, cancel, job, action = std::move(action)] {
            auto apply = [this, generation, cancel, job, action] {
                if (generation == m_generation && !cancel->isCancelled()) {
                    job->accepted = action();
                    job->failed = job->failed || !job->accepted;
                }
                job->consumed.release();
            };
            if (generation == m_generation && !cancel->isCancelled() && m_applySuspended)
                m_progressiveApply = std::move(apply);
            else
                apply();
        }, Qt::QueuedConnection);
        while (!cancel->isCancelled()) {
            if (job->consumed.tryAcquire(1, 25))
                return job->accepted.load();
        }
        return false;
    };
    auto publishRows = [this, generation, cancel, priorPaths, priorIds, deferComicArchives](
                           QList<VaultIndex::FileRow> rows, const QHash<QString, QString>& verifiedMissing,
                           const QString& unverifiedRoot) {
        reportActivity(true);
        // User actions in a progress signal are allowed to invalidate this batch.
        if (generation != m_generation || cancel->isCancelled()) return true;
        QList<VaultIdentity::FileFacts> unseen;
        QList<qsizetype> unseenIndexes;
        for (qsizetype i = 0; i < rows.size(); ++i) {
            auto& row = rows[i];
            const auto prior = priorPaths.constFind(VaultLocation::normalize(row.path));
            if (deferComicArchives && prior != priorPaths.cend()
                && deferredComicArchive(prior->path, prior->kind, prior->groupKey)
                && deferredComicArchive(row.path, row.kind, row.groupKey)) {
                row.id.clear();
            } else if (!unverifiedRoot.isEmpty() && prior != priorPaths.cend() && !prior->unverifiedAddition) {
                row.id.clear(); // pre-existing legacy rows stay intact until a verified bind
            } else if (prior != priorPaths.cend() && prior->size == row.size && prior->mtimeMs == row.mtimeMs) {
                const QString sortKey = row.sortKey.isEmpty() ? VaultIndex::naturalSortKey(row.realName) : row.sortKey;
                const bool taggedAudio = row.kind == QLatin1String("audio")
                    && VaultInterpretation::hasAudioTagGroup(prior->groupKey);
                const bool sameGroup = taggedAudio || (prior->groupKey == row.groupKey
                    && prior->groupTitle == row.groupTitle && prior->subtreePath == row.subtreePath
                    && prior->subfolder == row.subfolder && prior->sortKey == sortKey
                    && prior->parsedYear == row.parsedYear);
                const bool unchanged = sameGroup && !prior->away && prior->path == row.path
                    && prior->rootPath == row.rootPath && prior->kind == row.kind;
                row.id = unchanged ? QString() : prior->id;
                if (unchanged && !m_fileTracePath.isEmpty() && prior.key() == m_fileTracePath)
                    emit tracedFileReused(prior->id, row.groupKey);
            } else if (row.id.isEmpty()) {
                unseen.append({row.path, row.size, row.mtimeMs});
                unseenIndexes.append(i);
            }
        }
        if (!verifiedMissing.isEmpty()) {
            QList<VaultIdentity::FileFacts> moved;
            QSet<QString> oldIds;
            for (const auto& fact : unseen) {
                const auto old = verifiedMissing.constFind(signature(fact.size, fact.mtimeMs));
                if (old != verifiedMissing.cend()) {
                    moved.append(fact);
                    oldIds.insert(old.value());
                }
            }
            const auto reconciled = m_identity->reconcileVerifiedMoves(moved, oldIds);
            for (const auto& migration : reconciled.migrated) {
                if (migration.size() != 4) continue;
                for (const auto& row : rows) {
                    if (row.kind == QLatin1String("book") && row.path == migration.at(3)) {
                        VaultBookStateMigrator::migrate(migration.at(2), row.path);
                        break;
                    }
                }
            }
        }
        const auto observed = m_identity->observeFiles(unseen);
        QHash<QString, QStringList> importCopies;
        QList<VaultIndex::ScanLocation> replaced;
        for (qsizetype i = 0; i < unseenIndexes.size(); ++i) {
            auto& row = rows[unseenIndexes.at(i)];
            row.id = observed.at(i).value(QStringLiteral("id")).toString();
            const QString path = VaultLocation::normalize(row.path);
            const auto linked = priorIds.constFind(row.id);
            if (!unverifiedRoot.isEmpty() && linked != priorIds.cend()
                && VaultLocation::normalize(linked->path) != path)
                row.id.clear();
            const auto prior = priorPaths.constFind(path);
            if (!row.id.isEmpty() && prior != priorPaths.cend() && row.id != prior->id)
                replaced.append(prior.value());
            const auto& observation = observed.at(i);
            if (!row.id.isEmpty() && observation.value(QStringLiteral("newImportCopy")).toBool())
                importCopies[row.rootPath].append(observation.value(QStringLiteral("relationship")).toString());
        }
        rows.removeIf([](const VaultIndex::FileRow& row) { return row.id.isEmpty(); });
        if (generation != m_generation || cancel->isCancelled()) return true;
        if (!m_index->commitScanRows(rows, replaced, unverifiedRoot))
            return false;
        if (!rows.isEmpty())
            emit scanBatchPublished(rows);
        if (generation == m_generation && !cancel->isCancelled()) {
            for (auto it = importCopies.cbegin(); it != importCopies.cend(); ++it)
                emit importCopiesFound(it.key(), it.value());
        }
        return true;
    };

    struct Outcome { bool scanned = false; bool incomplete = false; QVariantList mangaCandidates; };
    auto* watcher = new QFutureWatcher<Outcome>(this);
    connect(watcher, &QFutureWatcher<Outcome>::finished, this,
        [this, watcher, generation, cancel, job, mangaReviewRoot] {
            auto outcome = watcher->result();
            watcher->deleteLater();
            if (generation != m_generation) return;
            m_progressiveApply = {};
            m_progressiveRoots.clear();
            m_activityTimer.stop();
            m_scanning = false;
            const bool cancelled = cancel->isCancelled();
            const bool published = !cancelled && !job->failed && !outcome.incomplete;
            if (published) {
                reportActivity(true);
                if (generation != m_generation) return;
                emit indexPublished(QString(), m_index->itemCount());
                if (!outcome.mangaCandidates.isEmpty()) {
                    coalesceMangaCandidates(outcome.mangaCandidates);
                    emit mangaCandidatesFound(mangaReviewRoot, outcome.mangaCandidates);
                }
            }
            emit publicationFinished(published, cancelled, outcome.scanned);
        });

    watcher->setFuture(QtConcurrent::run(&m_scanPool,
        [this, confirmedRoots, targets, requestedRoots, scanIgnore, generation, cancel, kindOverrides,
         personal, activity, extraRows, previous, priorPaths, syntheticRoot, send, publishRows,
         deferComicArchives, mangaReviewRoot] {
            const auto needles = VaultKit::sanitizeIgnoreNeedles(scanIgnore);
            auto scanOverrides = applicableKindOverrides(kindOverrides, deferComicArchives);
            retainLocalMangaSeries(scanOverrides, previous);
            QSet<QString> syntheticPaths;
            for (const auto& row : extraRows)
                syntheticPaths.insert(VaultLocation::normalize(row.path));

            auto countTitles = [](const QList<VaultIndex::FileRow>& rows) {
                QHash<QString, int> counts;
                for (const auto& row : rows)
                    if (!row.groupKey.isEmpty()) ++counts[row.groupKey];
                return counts;
            };
            auto commit = [&](const QList<VaultIndex::FileRow>& rows,
                              const QHash<QString, QString>& verifiedMissing = {},
                              const QString& unverifiedRoot = {},
                              const QString& checkedRoot = {}, const QString& checkedVolume = {}) {
                for (qsizetype first = 0; first < rows.size(); first += scanBatchSize) {
                    const auto count = qMin(scanBatchSize, rows.size() - first);
                    activity->sampleTitle(rows.at(first + count - 1));
                    if (!send([publishRows, verifiedMissing, unverifiedRoot, checkedRoot, checkedVolume,
                               batch = rows.sliced(first, count)] {
                        // The batch may have waited through an immersive session.
                        if (!checkedVolume.isEmpty() && volumeIdentity(checkedRoot) != checkedVolume)
                            return false;
                        return publishRows(batch, verifiedMissing, unverifiedRoot);
                    })) return false;
                    activity->advanceTitles(countTitles(rows.sliced(first, count)), true);
                    activity->processed += count;
                }
                return true;
            };
            auto finishLocations = [&](const QList<VaultIndex::ScanLocation>& locations, bool detach,
                                       const QString& checkedRoot = {}, const QString& checkedVolume = {}) {
                for (qsizetype first = 0; first < locations.size(); first += scanBatchSize) {
                    if (!send([this, detach, checkedRoot, checkedVolume,
                               batch = locations.sliced(first, qMin(scanBatchSize, locations.size()-first))] {
                        if (!checkedRoot.isEmpty() && volumeIdentity(checkedRoot) != checkedVolume)
                            return false;
                        return m_index->updateScanLocations(batch, detach);
                    })) return false;
                }
                return true;
            };

            Outcome outcome;
            for (int i = 0; i < targets.size() && !cancel->isCancelled(); ++i) {
                const QString root = targets.at(i);
                if (!confirmedRoots.contains(root)) continue;
                activity->rootIndex = i;
                activity->processing = false;
                activity->chapterFoldersDone = 0;
                activity->chapterFoldersTotal = 0;
                auto scopePolicy = personal;
                const QString normalized = VaultLocation::normalize(root);
                auto* mangaCandidates = !mangaReviewRoot.isEmpty()
                    && normalized == VaultLocation::normalize(mangaReviewRoot) ? &outcome.mangaCandidates : nullptr;
                for (const QString& other : confirmedRoots) {
                    const QString nested = VaultLocation::normalize(other);
                    if (nested != normalized && VaultLocation::containsPath(normalized, nested))
                        scopePolicy.directories.insert(nested);
                }
                const bool contentUri = VaultLocation::isContentUri(root);
                const auto info = QFileInfo(root);
                if (scopePolicy.excludes(root, true) || VaultKit::pathHitsNeedle(root, needles)) {
                    QList<VaultIndex::ScanLocation> hidden;
                    for (const auto& old : previous)
                        if (old.rootPath == root) hidden.append(old);
                    if (!finishLocations(hidden, true)) return outcome;
                    continue;
                }
                if ((!contentUri && storageAccessDenied()) || !info.isDir() || !info.isReadable()) {
                    send([this, root] { m_index->markRootAway(root, true); return true; });
                    continue;
                }

                const QString volume = volumeIdentity(root);
                const bool legacy = std::any_of(previous.cbegin(), previous.cend(), [&](const auto& old) {
                    return old.rootPath == root && !old.unverifiedAddition;
                });
                const auto trusted = std::make_shared<bool>(false);
                auto checkVolume = [&](bool allowFirstBind) {
                    return send([this, normalized, volume, allowFirstBind, trusted] {
                        return m_index->bindScanVolume(normalized, volume, allowFirstBind, trusted.get());
                    });
                };
                if (!checkVolume(!legacy)) {
                    // A different disk at the same mount must not publish or
                    // reconcile the previous disk's imported locations.
                    send([this, root] { m_index->markRootAway(root, true); return true; });
                    continue;
                }

                QSet<QString> seen;
                QSet<QString> emptyChapterFolders;
                QSet<QString> videoChapterFolders;
                QHash<QString, QList<VaultIndex::ScanLocation>> possibleMoves;
                QList<VaultIndex::FileRow> deferredMoves;
                QList<VaultIndex::FileRow> chapterBatch;
                QSet<QString> chapterDirectories;
                QElapsedTimer chapterBatchAge;
                if (!volume.isEmpty()) {
                    for (const auto& old : previous) {
                        if (old.rootPath == root && !scopePolicy.excludes(old.path)
                            && !isIndexedChapterFolder(old.path, old.groupKey)
                            && (!deferComicArchives || !deferredComicArchive(old.path, old.kind, old.groupKey))
                            && !VaultKit::pathHitsNeedle(old.path, needles))
                            possibleMoves[signature(old.size, old.mtimeMs)].append(old);
                    }
                }
                auto flushChapterBatch = [&] {
                    if (chapterBatch.isEmpty()) return true;
                    const auto rows = std::exchange(chapterBatch, {});
                    return commit(rows, {}, *trusted ? QString() : root, root, volume);
                };
                QHash<QString, QSet<QString>> folderTitles;
                QHash<QString, QVariantList> candidatesByTitle;
                QSet<QString> heldTitles;
                QHash<QString, int> priorRemaining;
                for (const auto& old : previous)
                    if (old.rootPath == root) ++priorRemaining[old.groupKey];
                QSet<QString> parents;
                auto finishTitles = [&](const QStringList& ready, const QVariantList& candidates) {
                    return send([this, activity, root, ready, candidates, generation] {
                        reportActivity(true);
                        if (generation != m_generation) return true;
                        {
                            const QMutexLocker lock(&activity->titleLock);
                            for (const auto& key : ready) activity->titles.remove(key);
                            for (const auto& candidate : candidates)
                                activity->titles.remove(candidate.toMap().value(QStringLiteral("key")).toString());
                        }
                        if (!ready.isEmpty()) emit titlesIndexed(ready, root);
                        if (generation == m_generation && !candidates.isEmpty()) emit mangaCandidatesFound(root, candidates);
                        return true;
                    });
                };
                auto finishDirectory = [&](const QString& path) {
                    auto keys = folderTitles.take(VaultLocation::normalize(path));
                    keys.removeIf([&](const QString& key) {
                        return heldTitles.contains(key) || priorRemaining.value(key) > 0;
                    });
                    if (keys.isEmpty()) return true;
                    {
                        const QMutexLocker lock(&activity->titleLock);
                        for (const auto& key : keys) activity->titles[key].discovered = true;
                    }
                    if (!flushChapterBatch()) return false;
                    QVariantList candidates;
                    QStringList ready;
                    for (const auto& key : keys) {
                        auto group = candidatesByTitle.take(key);
                        if (group.isEmpty()) ready.append(key);
                        else candidates.append(group);
                    }
                    coalesceMangaCandidates(candidates);
                    return finishTitles(ready, candidates);
                };
                auto publishDirectory = [&](const QString& path, QStringList files) {
                    QVariantList directoryCandidates;
                    reviewNumberedManga(files, scanOverrides, mangaCandidates ? &directoryCandidates : nullptr, deferComicArchives);
                    QHash<QString, QString> candidateFolders;
                    for (const auto& value : directoryCandidates) {
                        const auto group = value.toMap();
                        const auto key = group.value(QStringLiteral("key")).toString();
                        candidatesByTitle[key].append(value);
                        candidateFolders.insert(key, group.value(QStringLiteral("folder")).toString());
                    }
                    const auto normalizedPath = VaultLocation::normalize(path);
                    const auto oldFolder = priorPaths.constFind(normalizedPath);
                    if (oldFolder != priorPaths.cend() && isIndexedChapterFolder(oldFolder->path, oldFolder->groupKey)
                        && !files.contains(path)) {
                        const bool hasVideo = std::any_of(files.cbegin(), files.cend(), [](const QString& file) {
                            return VaultKit::kindForFile(file) == VaultKit::MediaKind::Video;
                        });
                        if (hasVideo)
                            videoChapterFolders.insert(normalizedPath);
                        else
                            emptyChapterFolders.insert(normalizedPath);
                    }
                    activity->folderTotal = files.size();
                    activity->processing = true;
                    if (files.isEmpty()) return true;
                    RawResult result;
                    result.root = root;
                    result.generation = generation;
                    const QString scope = path == root ? root + QStringLiteral("::LOOSE") : path;
                    auto classified = buildRows(std::move(result), {{scope, files}}, cancel.get(), scanOverrides,
                        [activity](int done, const VaultIndex::FileRow& row) {
                            activity->folderDone = done;
                            activity->sampleTitle(row);
                        });
                    if (classified.cancelled) return false;
                    for (const auto& file : files) seen.insert(VaultLocation::normalize(file));
                    for (const auto& row : classified.rows) {
                        const auto prior = priorPaths.constFind(VaultLocation::normalize(row.path));
                        if (prior != priorPaths.cend() && prior->rootPath == root) --priorRemaining[prior->groupKey];
                        auto folder = candidateFolders.value(row.groupKey, row.subtreePath);
                        if (row.groupKey.startsWith(VaultInterpretation::mangaVolumePrefix))
                            folder = VaultInterpretation::mangaVolumeArchive(row.path).seriesPath;
                        else if (folder == row.path) folder = path;
                        else if (row.kind == QLatin1String("video")) folder = folder.section(QStringLiteral("::show::"), 0, 0);
                        folderTitles[VaultLocation::normalize(folder)].insert(row.groupKey);
                    }
                    QHash<QString, int> deferredCounts;
                    classified.rows.removeIf([&](const VaultIndex::FileRow& row) {
                        const QString filePath = VaultLocation::normalize(row.path);
                        if (syntheticPaths.contains(filePath)) return true;
                        if (deferComicArchives && deferredComicArchive(row.path, row.kind, row.groupKey)) return true;
                        if (row.format == VaultInterpretation::chapterFolderFormat) return false;
                        if (priorPaths.contains(filePath)) return false;
                        const auto possible = possibleMoves.constFind(signature(row.size, row.mtimeMs));
                        if (possible == possibleMoves.cend()) return false;
                        for (const auto& old : possible.value()) {
                            if (confirmedAbsent(old.path)) {
                                deferredMoves.append(row);
                                if (!row.groupKey.isEmpty()) ++deferredCounts[row.groupKey];
                                return true;
                            }
                        }
                        return false;
                    });
                    if (!parents.remove(path)) {
                        const QMutexLocker lock(&activity->titleLock);
                        for (const auto& key : folderTitles.value(normalizedPath))
                            activity->titles[key].discovered = true;
                    }
                    activity->advanceTitles(countTitles(classified.rows), false);
                    activity->advanceTitles(deferredCounts, false);
                    for (auto it = deferredCounts.cbegin(); it != deferredCounts.cend(); ++it)
                        heldTitles.insert(it.key());
                    if (!volume.isEmpty() && volumeIdentity(root) != volume) return false;
                    if (!*trusted && !volume.isEmpty()) {
                        const bool knownFile = std::any_of(classified.rows.cbegin(), classified.rows.cend(), [&](const auto& row) {
                            const auto old = priorPaths.constFind(VaultLocation::normalize(row.path));
                            return old != priorPaths.cend() && old->rootPath == root && !old->unverifiedAddition
                                && old->size == row.size && old->mtimeMs == row.mtimeMs;
                        });
                        if (knownFile && !checkVolume(true)) return false;
                    }
                    const bool chapterOnly = !classified.rows.isEmpty()
                        && std::all_of(classified.rows.cbegin(), classified.rows.cend(), [](const auto& row) {
                            return row.format == VaultInterpretation::chapterFolderFormat;
                        });
                    if (chapterOnly) {
                        // Count chapter progress only once a folder's contents prove it is a chapter.
                        ++activity->chapterFoldersDone;
                        // Make the series visible at the first chapter. Coalesce later rows
                        // to keep the index and shelf from rebuilding for every chapter folder.
                        chapterBatch.append(classified.rows);
                        if (!chapterBatchAge.isValid() || chapterBatchAge.hasExpired(750)
                            || chapterBatch.size() >= scanBatchSize) {
                            chapterBatchAge.start();
                            return flushChapterBatch();
                        }
                        return true;
                    }
                    return flushChapterBatch()
                        && commit(classified.rows, {}, *trusted ? QString() : root, root, volume);
                };
                if (contentUri) {
                    const auto result = buildScan(root, scanIgnore, generation, cancel, scanOverrides,
                                                  {}, scopePolicy, {}, deferComicArchives, mangaCandidates);
                    if (!result.cancelled && result.scanned) {
                        activity->discovered += result.rows.size();
                        activity->folderTotal = result.rows.size();
                        activity->folderDone = result.rows.size();
                        activity->processing = true;
                        activity->advanceTitles(countTitles(result.rows), false);
                        if (i == targets.size() - 1 && result.complete && !outcome.incomplete && extraRows.isEmpty())
                            activity->finishTitleDiscovery();
                        // The provider delivers a complete listing. Commit one title at a time
                        // so catalogue lookups can overlap publication of the remaining titles.
                        QMap<QString, QList<VaultIndex::FileRow>> byTitle;
                        for (const auto& row : result.rows) byTitle[row.groupKey].append(row);
                        QHash<QString, QVariantList> byKey;
                        if (mangaCandidates) {
                            coalesceMangaCandidates(*mangaCandidates);
                            for (const auto& item : std::exchange(*mangaCandidates, {}))
                                byKey[item.toMap().value(QStringLiteral("key")).toString()].append(item);
                        }
                        for (auto it = byTitle.cbegin(); it != byTitle.cend(); ++it) {
                            if (!commit(it.value(), {}, root)) return outcome;
                            const auto candidates = byKey.value(it.key());
                            if (!finishTitles(candidates.isEmpty() ? QStringList{it.key()} : QStringList{}, candidates))
                                return outcome;
                        }
                        outcome.scanned = true;
                    }
                    continue; // a document provider cannot prove a same-volume absence
                }
                const bool complete = visitDirectories(root, volume, needles, scopePolicy,
                    cancel.get(), publishDirectory, [activity](bool) { ++activity->discovered; },
                    deferComicArchives, [&](const QString& path) {
                        const auto key = mangaImportArchiveKey(path);
                        return !key.isEmpty() && (mangaCandidates || scanOverrides.contains(key));
                    }, [activity](const QString& folder) {
                        const QMutexLocker lock(&activity->folderLock);
                        activity->folder = folder;
                        activity->folderDone = 0;
                        activity->folderTotal = 0;
                        activity->processing = false;
                    }, [&](const QString& parent, const QStringList& folders) {
                        parents.insert(parent);
                        if (parent != root) return;
                        for (const auto& folder : folders) {
                            if (VaultInterpretation::mangaChapterFolder(folder).chapter.isEmpty()) {
                                chapterDirectories.clear();
                                return;
                            }
                            chapterDirectories.insert(VaultLocation::normalize(folder));
                        }
                        activity->chapterFoldersTotal = chapterDirectories.size();
                    }, finishDirectory);
                if (mangaCandidates) {
                    for (const auto& pending : std::as_const(candidatesByTitle))
                        mangaCandidates->append(pending);
                }
                if (cancel->isCancelled()) break;
                if (i == targets.size() - 1 && complete && !outcome.incomplete && extraRows.isEmpty())
                    activity->finishTitleDiscovery();
                if ((volume.isEmpty() || volumeIdentity(root) == volume) && !flushChapterBatch())
                    return outcome;
                if (!complete || (!volume.isEmpty() && volumeIdentity(root) != volume)) {
                    outcome.incomplete = true;
                    continue;
                }
                outcome.scanned = true;
                if (!*trusted) {
                    if (!commit(deferredMoves, {}, root, root, volume)) return outcome;
                    continue;
                }

                QList<VaultIndex::ScanLocation> missing, excluded, reclassified;
                for (const auto& old : previous) {
                    if (syntheticPaths.contains(VaultLocation::normalize(old.path))
                        || VaultKit::ownerRootForPath(confirmedRoots, old.path) != root) continue;
                    if (scopePolicy.excludes(old.path) || VaultKit::pathHitsNeedle(old.path, needles)) {
                        excluded.append(old);
                    } else if (videoChapterFolders.contains(VaultLocation::normalize(old.path))) {
                        reclassified.append(old);
                    } else if ((!deferComicArchives || !deferredComicArchive(old.path, old.kind, old.groupKey))
                               && !seen.contains(VaultLocation::normalize(old.path))
                               && (emptyChapterFolders.contains(VaultLocation::normalize(old.path))
                                   || confirmedAbsent(old.path))) {
                        missing.append(old);
                    }
                }
                if (volumeIdentity(root) != volume) {
                    outcome.incomplete = true;
                    continue;
                }
                if (!deferredMoves.isEmpty()) {
                    QHash<QString, QStringList> missingIds;
                    QHash<QString, qsizetype> newCounts;
                    for (const auto& old : missing)
                        if (old.rootPath == root)
                            missingIds[signature(old.size, old.mtimeMs)].append(old.id);
                    for (const auto& row : deferredMoves)
                        ++newCounts[signature(row.size, row.mtimeMs)];
                    for (qsizetype first = 0; first < deferredMoves.size(); first += scanBatchSize) {
                        const auto batch = deferredMoves.sliced(first, qMin(scanBatchSize, deferredMoves.size()-first));
                        QHash<QString, QString> verified;
                        for (const auto& row : batch) {
                            const auto key = signature(row.size, row.mtimeMs);
                            const auto ids = missingIds.value(key);
                            if (ids.size() == 1 && newCounts.value(key) == 1
                                && possibleMoves.value(key).size() == 1)
                                verified.insert(key, ids.first());
                        }
                        if (!commit(batch, verified, {}, root, volume)) return outcome;
                    }
                }
                if (!finishLocations(missing, false, root, volume)
                    || !finishLocations(reclassified, true, root, volume)
                    || !finishLocations(excluded, true)) return outcome;
            }

            if (requestedRoots.isEmpty() || requestedRoots.contains(syntheticRoot)) {
                QList<VaultIndex::FileRow> synthetic;
                for (const auto& row : extraRows)
                    if (!personal.excludesPhysical(row.path)
                        && (!deferComicArchives || !deferredComicArchive(row.path, row.kind))) synthetic.append(row);
                activity->discovered += synthetic.size();
                activity->processing = true;
                activity->advanceTitles(countTitles(synthetic), false);
                if (!outcome.incomplete) activity->finishTitleDiscovery();
                if (!commit(synthetic)) return outcome;
            }
            if (requestedRoots.isEmpty()) {
                QList<VaultIndex::ScanLocation> detached;
                for (const auto& old : previous) {
                    const bool owned = !VaultKit::ownerRootForPath(confirmedRoots, old.path).isEmpty();
                    const bool currentDownload = syntheticPaths.contains(VaultLocation::normalize(old.path));
                    if ((!owned && !currentDownload)
                        || (!currentDownload && old.rootPath == syntheticRoot))
                        detached.append(old);
                }
                finishLocations(detached, true);
            }
            return outcome;
        }));
}

void VaultScanner::scanRoot(const QString& root, const QStringList& scanIgnore)
{
    if (m_scanning) {
        m_pending.append(qMakePair(root, scanIgnore)); // buffered, never dropped
        return;
    }
    m_scanning = true;
    const quint64 gen = m_asyncGeneration = nextGeneration();
    m_cancel = std::make_shared<VaultKit::CancellationToken>();
    auto cancel = m_cancel;

    const auto activity = beginActivity({root});
    const auto personal = m_index ? m_index->personalPaths() : VaultLocation::PersonalPaths{};
    auto onWork = [activity](bool processing, int files) {
        activity->processing.store(processing);
        if (processing)
            activity->processed.store(files);
        else
            activity->discovered.store(files);
    };

    auto* watcher = new QFutureWatcher<RawResult>(this);
    connect(watcher, &QFutureWatcher<RawResult>::finished, this, [this, watcher]() {
        const RawResult res = watcher->result();
        watcher->deleteLater();
        applyResult(res);
    });
    const bool deferComicArchives = defersComicArchives();
    watcher->setFuture(QtConcurrent::run(&m_scanPool, [root, scanIgnore, gen, cancel, personal, onWork,
                                                       deferComicArchives]() {
        return VaultScanner::buildScan(root, scanIgnore, gen, cancel, {}, {}, personal, onWork, deferComicArchives);
    }));
}

void VaultScanner::cancel()
{
    if (m_cancel)
        m_cancel->cancel();
    m_progressiveApply = {};
}

void VaultScanner::invalidate()
{
    cancel();
    nextGeneration();
    m_scanning = false;
    m_activityTimer.stop();
    m_activity.reset();
    m_progressiveRoots.clear();
    m_deferredApplyKind = DeferredApplyKind::None;
    m_deferredResult = RawResult();
    m_deferredPublishResults.clear();
    m_deferredPublishExtraRows.clear();
    m_pending.clear();
}
