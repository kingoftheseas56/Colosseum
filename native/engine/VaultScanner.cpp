#include "VaultScanner.h"
#include "VaultBookStateMigrator.h"
#include "VaultLocation.h"
#include "VaultInterpretation.h"
#include "VaultTrace.h"

#include <QDir>
#include <atomic>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QSet>
#include <QSemaphore>
#include <QStorageInfo>
#include <filesystem>
#include <utility>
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
                      bool deferComicArchives = false, quint64 generation = 0,
                      bool leadWithMovie = false)
{
    struct Scope { QString path; int depth; };
    QList<Scope> pending{{root, 0}};
    QList<Scope> movieScopes;
    // Give a labelled movie branch a short head start, then resume the normal walk.
    int movieBudget = leadWithMovie ? 32 : 0;
    int ordinarySinceMovie = 0;
    bool complete = true;
    const bool tracing = VaultTrace::enabled();
    while (!pending.isEmpty() || !movieScopes.isEmpty()) {
        if (cancel && cancel->isCancelled()) return false;
        const bool movieBranch = !movieScopes.isEmpty()
            && (movieBudget > 0 || pending.isEmpty() || ordinarySinceMovie >= 4);
        const Scope scope = movieBranch ? movieScopes.takeLast() : pending.takeLast();
        if (movieBranch && movieBudget > 0) --movieBudget;
        ordinarySinceMovie = movieBranch ? 0 : qMin(4, ordinarySinceMovie + 1);
        if (personal.excludes(scope.path, true) || VaultKit::pathHitsNeedle(scope.path, needles))
            continue;
        const QFileInfo info(scope.path);
        if (scope.depth > VaultKit::kMaxWalkDepth || !info.isDir() || !info.isReadable()
            || !VaultKit::isDirectDirectory(info)
            || (!volume.isEmpty() && VaultScanner::volumeIdentity(scope.path) != volume)) {
            if (tracing)
                VaultTrace::event(QStringLiteral("scan.directory_inaccessible"),
                    {{"scanId", generation}, {"rootPath", root}, {"path", scope.path}, {"depth", scope.depth}});
            complete = false;
            continue;
        }

        QStringList media;
        QStringList children;
        qsizetype movie = -1;
        bool seekMovie = leadWithMovie && !VaultKit::isExtrasDirName(info.fileName())
            && !VaultKit::isSeasonLikeDirName(info.fileName());
        std::error_code error;
        bool directoryComplete = true;
        qsizetype otherFiles = 0;
        qsizetype deferredComics = 0;
        fs::directory_iterator it(filesystemPath(scope.path), error), end;
        for (; !error && it != end; it.increment(error)) {
            if (cancel && cancel->isCancelled()) return false;
            const QString path = displayPath(it->path());
            const QFileInfo entry(path);
            const bool dir = entry.isDir();
            if (entry.isSymLink() || entry.isJunction() || entry.isHidden()
                || personal.excludes(path, dir) || VaultKit::pathHitsNeedle(path, needles)) {
                if (onEntry) onEntry(false);
                continue;
            }
            if (!entry.exists()) {
                directoryComplete = false;
                continue;
            }
            if (dir && !VaultKit::isIgnoredDir(entry.fileName()))
                children.append(path);
            const auto kind = entry.isFile() ? VaultKit::kindForFile(path) : VaultKit::MediaKind::Unknown;
            const bool recognized = kind != VaultKit::MediaKind::Unknown
                && (!deferComicArchives || (kind != VaultKit::MediaKind::Comic
                    && !VaultScanner::isCompressedFile(path)));
            if (recognized) {
                // Prefer a standalone title with a release year in a mixed, loose folder.
                if (seekMovie && kind == VaultKit::MediaKind::Video && !VaultKit::isSampleVideo(path)
                    && !VaultKit::parseEpisodeNumber(entry.fileName()).matched) {
                    if (movie < 0) movie = media.size();
                    if (VaultKit::parsedTitleYear(entry.completeBaseName())) {
                        movie = media.size();
                        seekMovie = false;
                    }
                }
                media.append(path);
            }
            if (tracing && !dir && !recognized) {
                if (kind == VaultKit::MediaKind::Comic)
                    ++deferredComics;
                else
                    ++otherFiles;
            }
            if (onEntry) onEntry(recognized);
        }
        if (error || !directoryComplete
            || (!volume.isEmpty() && VaultScanner::volumeIdentity(scope.path) != volume)) {
            if (tracing)
                VaultTrace::event(QStringLiteral("scan.directory_incomplete"),
                    {{"scanId", generation}, {"rootPath", root}, {"path", scope.path},
                     {"errorCode", error.value()}, {"entryMissing", !directoryComplete}});
            complete = false;
            continue;
        }
        if (tracing)
            VaultTrace::event(QStringLiteral("scan.directory_discovered"),
                {{"scanId", generation}, {"rootPath", root}, {"path", scope.path},
                 {"recognizedFiles", media.size()}, {"unrecognizedFiles", otherFiles},
                 {"deferredComics", deferredComics}, {"childDirectories", children.size()}});
        if (movie >= 0) {
            media.move(movie, 0);
            leadWithMovie = false;
            movieBudget = 0;
        }
        if (!directoryReady(scope.path, media)) return false;
        children.sort(Qt::CaseInsensitive);
        for (auto child = children.crbegin(); child != children.crend(); ++child) {
            const auto name = QFileInfo(*child).fileName().toCaseFolded();
            const bool movieFolder = name == QLatin1String("movies") || name == QLatin1String("films")
                || name == QLatin1String("movie") || name == QLatin1String("film");
            auto& queue = movieBranch || (movieBudget > 0 && movieFolder) ? movieScopes : pending;
            queue.append({*child, scope.depth + 1});
        }
    }
    return complete && (!cancel || !cancel->isCancelled());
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

bool VaultScanner::excludedMediaPath(const QString& path, const QString& indexedKind)
{
    // The library accepts supported media files only. This also catches old
    // rows whose downloaded or manually overridden kind disagrees with the path.
    const auto actual = VaultKit::kindForFile(path);
    return indexedKind == QLatin1String("comic") || actual == VaultKit::MediaKind::Comic
        || actual == VaultKit::MediaKind::Unknown;
}

bool VaultScanner::isCompressedFile(const QString& path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return false;
    const auto header = file.read(512);
    const bool zip = header.startsWith("PK\x03\x04") || header.startsWith("PK\x05\x06")
        || header.startsWith("PK\x07\x08");
    // A conforming EPUB's first ZIP member is the stored mimetype entry.
    if (zip && QFileInfo(path).suffix().compare(QLatin1String("epub"), Qt::CaseInsensitive) == 0)
        return header.mid(30, 28) != QByteArrayLiteral("mimetypeapplication/epub+zip");
    return zip || header.startsWith("Rar!\x1A\x07")
        || header.startsWith(QByteArray::fromHex("377abcaf271c"))
        || header.startsWith("\x1f\x8b") || header.startsWith("BZh")
        || header.startsWith(QByteArray::fromHex("fd377a585a00"))
        || header.startsWith(QByteArray::fromHex("28b52ffd"))
        || header.startsWith("MSCF") || header.mid(257, 5) == QByteArrayLiteral("ustar");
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

void VaultScanner::reportActivity(bool publishing)
{
    if (!m_activity)
        return;
    const int index = m_activity->rootIndex.load();
    const QString phase = publishing ? QStringLiteral("publishing")
        : m_activity->processing.load() ? QStringLiteral("processing") : QStringLiteral("discovering");
    const QString root = m_activityRoots.value(index);
    const int discovered = m_activity->discovered.load();
    const bool processing = phase != QLatin1String("discovering");
    const int done = processing ? m_activity->processed.load() : discovered;
    emit scanActivity(root, done, processing ? discovered : 0, phase);
    emit progress(root, done, processing ? discovered : 0, QString());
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
    const std::function<void(bool, int)>& onWork, bool deferComicArchives)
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
    r.volume = volumeIdentity(root);
    if (VaultLocation::isContentUri(root)) {
        const auto filters = deferComicArchives
            ? VaultKit::bookFilters() + VaultKit::videoFilters() + VaultKit::audioFilters()
            : VaultKit::allMediaFilters();
        groups = VaultKit::groupByFirstLevelSubdir({root}, filters, c, needles, onProgress, personal, onEntry);
    } else {
        r.complete = visitDirectories(root, r.volume, needles, personal, c,
            [&](const QString& directory, const QStringList& files) {
                if (files.isEmpty()) return true;
                const QString relative = QDir(root).relativeFilePath(directory);
                const QString key = relative == QLatin1String(".") ? root + QStringLiteral("::LOOSE")
                    : QDir(root).filePath(relative.section(QLatin1Char('/'), 0, 0));
                groups[key].append(files);
                return true;
             }, onEntry, deferComicArchives, generation);
    }
    if (deferComicArchives && VaultLocation::isContentUri(root)) {
        for (auto& files : groups)
            files.removeIf([](const QString& file) { return VaultScanner::isCompressedFile(file); });
    }
    if (onWork) onWork(true, 0);
    return buildRows(std::move(r), std::move(groups), c,
                     applicableKindOverrides(kindOverrides, deferComicArchives), onWork);
}

VaultScanner::RawResult VaultScanner::buildRows(
    RawResult r, QMap<QString, QStringList> groups, const VaultKit::CancellationToken* c,
    const QMap<QString, QString>& kindOverrides, const std::function<void(bool, int)>& onWork)
{
    if (c && c->isCancelled()) {
        r.cancelled = true;
        return r;
    }
    const QString root = r.root;
    const bool tracing = VaultTrace::enabled();
    qsizetype work = 0;
    auto pace = [&] {
        if (onWork && ++work % 128 == 0) QThread::msleep(1);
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
        else physicalOverrides.insert(override.key(), override.value());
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
        const QStringList files = it.value();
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
        if (tracing)
            VaultTrace::event(QStringLiteral("scan.folder_classified"),
                {{"scanId", r.generation}, {"rootPath", root}, {"path", subtree}, {"files", files.size()},
                 {"dominantKind", VaultKit::kindName(cls.dominant)}, {"effectiveKind", effectiveKindName},
                 {"overrideKind", ov}, {"mixed", cls.mixed}, {"loose", loose},
                 {"comic", cls.counts.value(VaultKit::MediaKind::Comic)},
                 {"book", cls.counts.value(VaultKit::MediaKind::Book)},
                 {"video", cls.counts.value(VaultKit::MediaKind::Video)},
                 {"audio", cls.counts.value(VaultKit::MediaKind::Audio)}});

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
            if (row.kind == QLatin1String("comic") && (fileOverride || !comicScope.isEmpty() || !ov.isEmpty()))
                preserveComicPaths.insert(row.path);
            r.rows.append(row);
            if (onWork) onWork(true, r.rows.size());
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
    if (tracing && !r.cancelled) {
        for (const auto& row : std::as_const(r.rows)) {
            VaultTrace::event(QStringLiteral("scan.file_classified"),
                {{"scanId", r.generation}, {"rootPath", root}, {"path", row.path},
                 {"groupKey", row.groupKey}, {"groupTitle", row.groupTitle}, {"subtreePath", row.subtreePath},
                 {"kind", row.kind}, {"format", row.format}, {"sizeBytes", row.size},
                 {"parsedYear", row.parsedYear}, {"audiobook", VaultInterpretation::isAudiobook(row)}});
        }
    }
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
    if (VaultTrace::enabled())
        VaultTrace::event(QStringLiteral("scan.census_finished"),
            {{"scanId", result.generation}, {"rootPath", result.root}, {"files", result.rows.size()},
             {"slices", result.sliceModel.size()}, {"cancelled", cancelled}, {"scanned", result.scanned},
             {"unreadable", result.unreadable}, {"complete", result.complete}});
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
            if (row.kind == QLatin1String("comic") && !row.groupKey.startsWith(QLatin1String("comic::")))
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
        allFacts.append({row.path, row.size, row.mtimeMs});
    const VaultIdentity::ReconcileResult reconciliation = m_identity->reconcile(allFacts);
    for (VaultIndex::FileRow& row : allRows)
        row.id = m_identity->idForFile(row.path, row.size, row.mtimeMs);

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
                                    const QString& syntheticRoot)
{
    QStringList targets = requestedRoots.isEmpty() ? confirmedRoots : m_progressiveRoots + requestedRoots;
    targets.removeDuplicates();
    invalidate();
    m_progressiveRoots = targets;
    m_scanning = true;
    const quint64 generation = m_asyncGeneration = m_generation;
    const auto cancel = m_cancel = std::make_shared<VaultKit::CancellationToken>();
    const auto activity = beginActivity(targets);
    const bool deferComicArchives = defersComicArchives();
    const auto previous = m_index->scanLocations();
    const bool tracing = VaultTrace::enabled();
    if (tracing)
        VaultTrace::event(QStringLiteral("scan.publish_started"),
            {{"scanId", generation}, {"targetCount", targets.size()}, {"priorRows", previous.size()},
             {"syntheticRows", extraRows.size()}, {"deferComicArchives", deferComicArchives}});
    QHash<QString, VaultIndex::ScanLocation> priorPaths;
    QHash<QString, VaultIndex::ScanLocation> priorIds;
    for (const auto& location : previous) {
        priorPaths.insert(VaultLocation::normalize(location.path), location);
        if (!location.unverifiedAddition) priorIds.insert(location.id, location);
    }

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
    auto publishRows = [this, generation, cancel, priorPaths, priorIds, deferComicArchives, tracing](
                           QList<VaultIndex::FileRow> rows, const QHash<QString, QString>& verifiedMissing,
                            const QString& unverifiedRoot, quint64 batchId, const QString& root,
                            qint64 queuedAtMs) {
        reportActivity(true);
        // User actions in a progress signal are allowed to invalidate this batch.
        if (generation != m_generation || cancel->isCancelled()) return true;
        QElapsedTimer publishClock;
        const auto inputRows = rows.size();
        if (tracing) publishClock.start();
        QList<VaultIdentity::FileFacts> unseen;
        QList<qsizetype> unseenIndexes;
        for (qsizetype i = 0; i < rows.size(); ++i) {
            auto& row = rows[i];
            const auto prior = priorPaths.constFind(VaultLocation::normalize(row.path));
            if (deferComicArchives && prior != priorPaths.cend() && comicArchive(prior->path, prior->kind)) {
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
        }
        rows.removeIf([](const VaultIndex::FileRow& row) { return row.id.isEmpty(); });
        if (generation != m_generation || cancel->isCancelled()) return true;
        const bool committed = m_index->commitScanRows(rows, replaced, unverifiedRoot);
        if (tracing) {
            VaultTrace::event(QStringLiteral("scan.batch_committed"),
                {{"scanId", generation}, {"batchId", batchId}, {"rootPath", root}, {"success", committed},
                 {"inputRows", inputRows}, {"writtenRows", committed ? rows.size() : 0},
                 {"replacedRows", replaced.size()}, {"verifiedMoves", verifiedMissing.size()},
                 {"unverifiedRoot", !unverifiedRoot.isEmpty()},
                 {"waitMs", publishClock.msecsSinceReference() - queuedAtMs}, {"durationMs", publishClock.elapsed()}});
            if (committed) {
                for (const auto& row : std::as_const(rows))
                    VaultTrace::event(QStringLiteral("scan.file_committed"),
                        {{"scanId", generation}, {"batchId", batchId}, {"rootPath", row.rootPath},
                         {"path", row.path}, {"fileId", row.id}, {"groupKey", row.groupKey}, {"kind", row.kind}});
            }
        }
        if (!committed) return false;
        if (!rows.isEmpty())
            emit scanBatchPublished(rows);
        return true;
    };

    struct Outcome { bool scanned = false; bool incomplete = false; };
    auto* watcher = new QFutureWatcher<Outcome>(this);
    connect(watcher, &QFutureWatcher<Outcome>::finished, this,
        [this, watcher, generation, cancel, job] {
            const auto outcome = watcher->result();
            watcher->deleteLater();
            if (generation != m_generation) return;
            m_progressiveApply = {};
            m_progressiveRoots.clear();
            m_activityTimer.stop();
            m_scanning = false;
            const bool cancelled = cancel->isCancelled();
            const bool published = !cancelled && !job->failed && !outcome.incomplete;
            if (VaultTrace::enabled())
                VaultTrace::event(QStringLiteral("scan.publish_finished"),
                    {{"scanId", generation}, {"published", published}, {"cancelled", cancelled},
                     {"failed", job->failed}, {"incomplete", outcome.incomplete}, {"scannedUserRoot", outcome.scanned}});
            if (published) emit indexPublished(QString(), m_index->itemCount());
            emit publicationFinished(published, cancelled, outcome.scanned);
        });

    watcher->setFuture(QtConcurrent::run(&m_scanPool,
        [this, confirmedRoots, targets, requestedRoots, scanIgnore, generation, cancel, kindOverrides,
         personal, activity, extraRows, previous, priorPaths, syntheticRoot, send, publishRows,
         deferComicArchives, tracing] {
            const auto needles = VaultKit::sanitizeIgnoreNeedles(scanIgnore);
            const auto scanOverrides = applicableKindOverrides(kindOverrides, deferComicArchives);
            QSet<QString> syntheticPaths;
            for (const auto& row : extraRows)
                syntheticPaths.insert(VaultLocation::normalize(row.path));

            quint64 nextBatch = 0;
            auto commit = [&](const QList<VaultIndex::FileRow>& rows,
                              const QHash<QString, QString>& verifiedMissing = {},
                              const QString& unverifiedRoot = {},
                              const QString& checkedRoot = {}, const QString& checkedVolume = {}) {
                for (qsizetype first = 0; first < rows.size(); first += scanBatchSize) {
                    activity->processed += qMin(scanBatchSize, rows.size() - first);
                    const auto batchId = tracing ? ++nextBatch : 0;
                    QElapsedTimer queueClock;
                    if (tracing) queueClock.start();
                    if (!send([publishRows, verifiedMissing, unverifiedRoot, checkedRoot, checkedVolume,
                               batchId, queuedAtMs = tracing ? queueClock.msecsSinceReference() : 0,
                               batch = rows.sliced(first, qMin(scanBatchSize, rows.size() - first))] {
                        // The batch may have waited through an immersive session.
                        if (!checkedVolume.isEmpty() && volumeIdentity(checkedRoot) != checkedVolume)
                            return false;
                        return publishRows(batch, verifiedMissing, unverifiedRoot, batchId, checkedRoot, queuedAtMs);
                    })) return false;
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
                if (tracing)
                    VaultTrace::event(QStringLiteral("scan.root_started"), {{"scanId", generation}, {"rootPath", root}});
                activity->rootIndex = i;
                activity->processing = false;
                auto scopePolicy = personal;
                const QString normalized = VaultLocation::normalize(root);
                for (const QString& other : confirmedRoots) {
                    const QString nested = VaultLocation::normalize(other);
                    if (nested != normalized && VaultLocation::containsPath(normalized, nested))
                        scopePolicy.directories.insert(nested);
                }
                const bool contentUri = VaultLocation::isContentUri(root);
                const auto info = QFileInfo(root);
                if (scopePolicy.excludes(root, true) || VaultKit::pathHitsNeedle(root, needles)) {
                    if (tracing)
                        VaultTrace::event(QStringLiteral("scan.root_skipped"),
                            {{"scanId", generation}, {"rootPath", root}, {"reason", "excluded"}});
                    QList<VaultIndex::ScanLocation> hidden;
                    for (const auto& old : previous)
                        if (old.rootPath == root) hidden.append(old);
                    if (!finishLocations(hidden, true)) return outcome;
                    continue;
                }
                if ((!contentUri && storageAccessDenied()) || !info.isDir() || !info.isReadable()) {
                    if (tracing)
                        VaultTrace::event(QStringLiteral("scan.root_skipped"),
                            {{"scanId", generation}, {"rootPath", root}, {"reason", "unavailable"}});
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
                    if (tracing)
                        VaultTrace::event(QStringLiteral("scan.root_skipped"),
                            {{"scanId", generation}, {"rootPath", root}, {"reason", "volume-bind-failed"}});
                    // A different disk at the same mount must not publish or
                    // reconcile the previous disk's imported locations.
                    send([this, root] { m_index->markRootAway(root, true); return true; });
                    continue;
                }

                QSet<QString> seen;
                QHash<QString, QList<VaultIndex::ScanLocation>> possibleMoves;
                QList<VaultIndex::FileRow> deferredMoves;
                if (!volume.isEmpty()) {
                    for (const auto& old : previous) {
                        if (old.rootPath == root && !scopePolicy.excludes(old.path)
                            && (!deferComicArchives || !excludedMediaPath(old.path, old.kind))
                            && !VaultKit::pathHitsNeedle(old.path, needles))
                            possibleMoves[signature(old.size, old.mtimeMs)].append(old);
                    }
                }
                auto publishDirectory = [&](const QString& path, const QStringList& files) {
                    activity->discovered += files.size();
                    activity->processing = true;
                    if (files.isEmpty()) return true;
                    RawResult result;
                    result.root = root;
                    result.generation = generation;
                    const QString scope = path == root ? root + QStringLiteral("::LOOSE") : path;
                    auto classified = buildRows(std::move(result), {{scope, files}}, cancel.get(), scanOverrides, {});
                    if (classified.cancelled) return false;
                    for (const auto& file : files) seen.insert(VaultLocation::normalize(file));
                    classified.rows.removeIf([&](const VaultIndex::FileRow& row) {
                        const QString filePath = VaultLocation::normalize(row.path);
                        if (syntheticPaths.contains(filePath)) return true;
                        if (deferComicArchives && excludedMediaPath(row.path, row.kind)) return true;
                        if (priorPaths.contains(filePath)) return false;
                        const auto possible = possibleMoves.constFind(signature(row.size, row.mtimeMs));
                        if (possible == possibleMoves.cend()) return false;
                        for (const auto& old : possible.value()) {
                            if (confirmedAbsent(old.path)) {
                                deferredMoves.append(row);
                                return true;
                            }
                        }
                        return false;
                    });
                    if (!volume.isEmpty() && volumeIdentity(root) != volume) return false;
                    if (!*trusted && !volume.isEmpty()) {
                        const bool knownFile = std::any_of(classified.rows.cbegin(), classified.rows.cend(), [&](const auto& row) {
                            const auto old = priorPaths.constFind(VaultLocation::normalize(row.path));
                            return old != priorPaths.cend() && old->rootPath == root && !old->unverifiedAddition
                                && old->size == row.size && old->mtimeMs == row.mtimeMs;
                        });
                        if (knownFile && !checkVolume(true)) return false;
                    }
                    return commit(classified.rows, {}, *trusted ? QString() : root, root, volume);
                };
                if (contentUri) {
                    const auto result = buildScan(root, scanIgnore, generation, cancel, kindOverrides,
                                                  {}, scopePolicy, {}, deferComicArchives);
                    if (!result.cancelled && result.scanned) {
                        activity->discovered += result.rows.size();
                        activity->processing = true;
                        if (!commit(result.rows, {}, root)) return outcome;
                        outcome.scanned = true;
                    }
                    continue; // a document provider cannot prove a same-volume absence
                }
                const bool complete = visitDirectories(root, volume, needles, scopePolicy,
                                                        cancel.get(), publishDirectory, {}, deferComicArchives, generation, true);
                if (cancel->isCancelled()) break;
                if (!complete || (!volume.isEmpty() && volumeIdentity(root) != volume)) {
                    if (tracing)
                        VaultTrace::event(QStringLiteral("scan.root_incomplete"), {{"scanId", generation}, {"rootPath", root}});
                    outcome.incomplete = true;
                    continue;
                }
                outcome.scanned = true;
                if (!*trusted) {
                    if (!commit(deferredMoves, {}, root, root, volume)) return outcome;
                    continue;
                }

                QList<VaultIndex::ScanLocation> missing, excluded;
                for (const auto& old : previous) {
                    if (syntheticPaths.contains(VaultLocation::normalize(old.path))
                        || VaultKit::ownerRootForPath(confirmedRoots, old.path) != root) continue;
                    if (scopePolicy.excludes(old.path) || VaultKit::pathHitsNeedle(old.path, needles)
                        || (deferComicArchives && (excludedMediaPath(old.path, old.kind)
                            || (!seen.contains(VaultLocation::normalize(old.path)) && isCompressedFile(old.path))))) {
                        excluded.append(old);
                    } else if (!seen.contains(VaultLocation::normalize(old.path))
                               && confirmedAbsent(old.path)) {
                        missing.append(old);
                    }
                }
                if (volumeIdentity(root) != volume) {
                    if (tracing)
                        VaultTrace::event(QStringLiteral("scan.root_incomplete"),
                            {{"scanId", generation}, {"rootPath", root}, {"reason", "volume-changed"}});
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
                    || !finishLocations(excluded, true)) return outcome;
                if (tracing)
                    VaultTrace::event(QStringLiteral("scan.root_finished"),
                        {{"scanId", generation}, {"rootPath", root}, {"seenFiles", seen.size()},
                         {"missingRows", missing.size()}, {"excludedRows", excluded.size()}, {"deferredMoves", deferredMoves.size()}});
            }

            if (requestedRoots.isEmpty() || requestedRoots.contains(syntheticRoot)) {
                QList<VaultIndex::FileRow> synthetic;
                for (const auto& row : extraRows)
                    if (!personal.excludesPhysical(row.path)
                        && (!deferComicArchives || (!excludedMediaPath(row.path, row.kind)
                            && !isCompressedFile(row.path)))) synthetic.append(row);
                activity->discovered += synthetic.size();
                activity->processing = true;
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
    if (VaultTrace::enabled())
        VaultTrace::event(QStringLiteral("scan.census_started"), {{"scanId", gen}, {"rootPath", root}});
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
