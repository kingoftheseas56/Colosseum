#include "VinylAlbumTorrents.h"
#include "VinylLocalSource.h"
#include "VinylMusicMetadata.h"
#include <QFutureWatcher>
#include <QtConcurrentRun>
#include "CollectionStore.h"
#include "engine/DownloadFileOps.h"
#include "player/downloadstore.h"
#include "torrent/TankorentSearchService.h"
#include "torrent/engine/TorrentEngine.h"

#include <QDir>
#include <QFileInfo>
#include <QDateTime>
#include <QFile>
#include <QSaveFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>
#include <QTemporaryDir>
#include <algorithm>
#include <utility>

VinylAlbumTorrents::VinylAlbumTorrents(TankorentSearchService *search, TorrentEngine *engine,
                                       DownloadStore *downloads, std::function<bool()> enabled,
                                       QObject *parent)
    : QObject(parent), m_search(search), m_engine(engine), m_downloads(downloads), m_enabled(std::move(enabled))
{
    connect(search, &TankorentSearchService::resultsReady, this,
            [this](const QString &handle, const QList<TorrentResult> &results) {
        auto state = m_searches.find(handle);
        if (state == m_searches.end()) return;
        state->answered = true;
        QVariantList rows;
        for (const auto &result : results) {
            const QString hash = canonicalizeInfoHash(result.infoHash);
            if (hash.isEmpty() || result.magnetUri.isEmpty()) continue;
            m_magnetHashes.insert(result.magnetUri, hash);
            rows.append(QVariantMap{{"infoHash", hash}, {"magnetUri", result.magnetUri},
                {"release", result.title}, {"addonName", result.sourceName},
                {"seeders", result.seeders}, {"size", humanSize(result.sizeBytes)},
                {"quality", QString()}, {"streamKind", QStringLiteral("Torrent")},
                {"streamLabel", tr("Album download")}});
        }
        emit rowsReady(handle, rows);
    }, Qt::QueuedConnection);
    connect(search, &TankorentSearchService::indexerError, this, [this](const QString &handle) {
        auto state = m_searches.find(handle);
        if (state != m_searches.end()) state->failed = true;
    }, Qt::QueuedConnection);
    connect(search, &TankorentSearchService::searchFinished, this, [this](const QString &handle) {
        if (!m_searches.contains(handle)) return;
        const auto state = m_searches.take(handle);
        emit searchFinished(handle, !state.answered && state.failed
            ? tr("Tankorent sources could not be reached. Try again.") : QString());
    }, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentProgress, this,
            [this](const QString &hash, float progress, int dlSpeed, int, int, int) { onProgress(hash, progress, dlSpeed); },
            Qt::QueuedConnection);
    connect(engine, &TorrentEngine::metadataReady, this,
            [this](const QString &hash, const QString &, qint64 totalSize, const QJsonArray &) {
        auto job = m_jobs.find(hash);
        if (job == m_jobs.end() || job->profileScope.isEmpty() || job->state == QStringLiteral("failed")) return;
        job->total = totalSize;
        notifyChanged();
    }, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentFinished, this, &VinylAlbumTorrents::finishAlbum, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentError, this, &VinylAlbumTorrents::failAlbum, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentAddFailed, this, &VinylAlbumTorrents::failAlbum, Qt::QueuedConnection);
}

bool VinylAlbumTorrents::isCurrentOwner(const QString &scope) const
{
    return !scope.isEmpty() && scope == m_profileScope;
}

void VinylAlbumTorrents::setProfileScope(const QString &scope, CollectionStore *collection)
{
    m_collection = collection;
    if (m_profileScope == scope) return;
    for (const auto &id : m_seedRequests.values()) releaseSeed(id);
    for (const auto &handle : m_searches.keys()) cancelSearch(handle);
    m_magnetHashes.clear();
    m_lastError.clear();
    m_profileScope = scope;
    notifyChanged();
    emit downloadedChanged();
}

int VinylAlbumTorrents::activeCount() const
{
    int count = 0;
    for (const auto &job : m_jobs)
        if (isCurrentOwner(job.profileScope) && job.state != QStringLiteral("failed")) ++count;
    return count;
}

void VinylAlbumTorrents::notifyChanged()
{
    emit changed();
    const int count = activeCount();
    if (count == m_lastActiveCount) return;
    m_lastActiveCount = count;
    emit activeCountChanged();
}

QString VinylAlbumTorrents::startSearch(const QString &category, const QString &query)
{
    // The Vinyl runtime has one Sources sheet, so it owns one current search.
    for (const auto &handle : m_searches.keys()) cancelSearch(handle);
    m_magnetHashes.clear();
    const auto text = query.simplified();
    if (m_profileScope.isEmpty() || category != QStringLiteral("music") || text.isEmpty() || !m_enabled()) return {};
    const auto handle = m_search->startSearch(category, QStringLiteral("all"), text, 30);
    if (!handle.isEmpty()) m_searches.insert(handle, SearchState{});
    return handle;
}

void VinylAlbumTorrents::cancelSearch(const QString &handle)
{
    if (m_searches.remove(handle)) m_search->cancelSearch(handle);
}

bool VinylAlbumTorrents::downloadAlbum(const QVariantMap &row, const QString &profileScope)
{
    m_lastError.clear();
    const auto fail = [this](const QString &reason) { m_lastError = reason; return false; };
    if (!isCurrentOwner(profileScope) || !m_enabled()) return fail(tr("Album downloads are not available right now."));
    const auto hash = canonicalizeInfoHash(row.value("infoHash").toString());
    const auto magnet = row.value("magnetUri").toString();
    // Accept only a row from the current, natively validated indexer results.
    if (hash.isEmpty() || m_magnetHashes.value(magnet) != hash) return fail(tr("This source is no longer available. Search again."));
    const auto existingJob = m_jobs.constFind(hash);
    if (existingJob != m_jobs.cend()) {
        if (!isCurrentOwner(existingJob->profileScope))
            return fail(tr("This torrent is already in use."));
        if (existingJob->state != QStringLiteral("failed")) return true;
        dismissFailure(hash, profileScope);
    }
    for (const auto &done : std::as_const(m_done))
        if (isCurrentOwner(done.profileScope) && done.id == hash) return fail(tr("This album is already in Downloads."));
    // The shared engine can also be serving books/comics. Never adopt or move
    // an existing handle owned by another download.
    if (m_engine->hasTorrent(hash)) return fail(tr("This torrent is already downloading elsewhere."));
    const auto root = QDir(m_downloads->defaultDownloadDir()).filePath(QStringLiteral("Music"));
    if (!QDir().mkpath(root)) return fail(tr("The Music download folder could not be created."));
    QTemporaryDir folder(QDir(root).filePath(QStringLiteral("Album-XXXXXX")));
    if (!folder.isValid()) return fail(tr("The album download folder could not be created."));
    const auto path = QFileInfo(folder.path()).canonicalFilePath();
    if (path.isEmpty()) return fail(tr("The album download folder could not be created."));
    if (!m_engine->isRunning()) m_engine->start();
    if (m_engine->addMagnet(magnet, path, TorrentStartMode::Paused) != hash) return fail(tr("The torrent engine refused this album."));
    folder.setAutoRemove(false);
    AlbumJob job;
    job.folder = path;
    job.profileScope = profileScope;
    job.magnet = magnet;
    job.artist = row.value("albumArtist").toString().trimmed();
    job.title = row.value("albumTitle").toString().trimmed();
    job.albumEditionId = row.value("albumEditionId").toString();
    if (job.title.isEmpty()) job.title = row.value("release").toString().trimmed();
    m_jobs.insert(hash, job);
    admitAlbum(hash);
    saveLedger();
    notifyChanged();
    return true;
}

void VinylAlbumTorrents::admitAlbum(const QString &id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end()) return;
    it->state = QStringLiteral("queued");
    // The album ledger is profile-scoped. Never expose its hash in the
    // cross-profile admission list. The album controls check ownership.
    if (!DownloadQueue::instance().enterTorrent(it->admission, this, QString(),
            [this, id] { admitAlbum(id); notifyChanged(); })) return;
    it->state = QStringLiteral("downloading");
    m_engine->resumeTorrent(id);
}

bool VinylAlbumTorrents::setSeedLimit(const QString &id, const QString &scope, double ratio, int seconds)
{
    if (!isCurrentOwner(scope) || !(ratio >= 0 && ratio <= 100) || seconds < 0 || seconds > 604800)
        return false;
    const auto job = m_jobs.constFind(id);
    if (job == m_jobs.cend() || job->profileScope != scope || job->state != "downloading") {
        if (!m_seedRequests.contains(id) || job != m_jobs.cend()) return false;
    }
    if (!seconds && !ratio) releaseSeed(id);
    else {
        m_seedRequests.insert(id);
        m_engine->setSeedingRules(id, float(ratio), seconds);
    }
    return true;
}

void VinylAlbumTorrents::releaseSeed(const QString &id)
{
    if (!m_seedRequests.remove(id)) return;
    m_engine->setSeedingRules(id, 0, 0);
    if (!m_jobs.contains(id)) m_engine->removeTorrent(id, false);
}

void VinylAlbumTorrents::reapSeeds()
{
    if (m_seedRequests.isEmpty()) return;
    const auto statuses = m_engine->allStatuses();
    bool removed = false;
    for (const auto &id : m_seedRequests.values()) {
        if (m_jobs.contains(id)) continue;
        if (std::none_of(statuses.begin(), statuses.end(), [&](const auto &s) {
                return s.infoHash == id && s.stateString != "paused";
            })) {
            releaseSeed(id);
            removed = true;
        }
    }
    if (removed) notifyChanged();
}

QVariantList VinylAlbumTorrents::seedingAlbums() const
{
    QVariantList rows;
    for (const auto &album : m_done)
        if (m_seedRequests.contains(album.id) && isCurrentOwner(album.profileScope))
            rows.append(QVariantMap{{"id", album.id}, {"title", album.title}, {"state", "seeding"}});
    return rows;
}

void VinylAlbumTorrents::finishAlbum(const QString &hash)
{
    auto it = m_jobs.find(hash);
    if (it == m_jobs.end() || it->profileScope.isEmpty() || it->state == QStringLiteral("failed")) return;
    const auto job = it.value();
    // Engine signals carry only a hash. A result queued for a retired job cannot
    // settle a newer owner's download of the same torrent.
    const auto statuses = m_engine->allStatuses();
    const auto current = std::find_if(statuses.cbegin(), statuses.cend(), [&](const TorrentStatus &status) {
        return status.infoHash == hash && status.savePath == job.folder
            && (status.progress >= 1.f || status.stateString == QStringLiteral("seeding"));
    });
    if (current == statuses.cend()) return;
    QStringList paths;
    qint64 bytes = 0;
    const auto files = m_engine->torrentFiles(hash);
    const QString prefix = job.folder + QLatin1Char('/');
    for (const auto &file : files) {
        const QFileInfo info(QDir(job.folder).filePath(file.toObject().value("name").toString()));
        // Import only actual audio owned by this torrent, not artwork, links,
        // or an untrusted .vinyl.json manifest included in its payload.
        if (!VinylLocalSource::isAudioSuffix(info.suffix()) || !info.isFile() || info.isSymLink()) continue;
        const auto path = info.canonicalFilePath();
        if (path.startsWith(prefix)) { paths.append(path); bytes += info.size(); }
    }
    if (paths.isEmpty()) releaseSeed(hash);
    if (!m_seedRequests.contains(hash)) m_engine->removeTorrent(hash, false);
    if (paths.isEmpty()) {
        it->admission.reset();
        it->state = QStringLiteral("failed");
        it->error = tr("No supported local audio was found in this download.");
        saveLedger();
        notifyChanged();
        if (isCurrentOwner(job.profileScope)) emit albumFailed(job.profileScope, it->error);
        return;
    }
    m_jobs.erase(it);
    DoneAlbum done;
    done.id = hash; done.folder = job.folder; done.profileScope = job.profileScope;
    done.title = job.title; done.artist = job.artist; done.paths = paths; done.bytes = bytes;
    done.albumEditionId = job.albumEditionId;
    done.addedAt = QDateTime::currentSecsSinceEpoch();
    done.imported = false;   // durable until the Library import reports success
    m_done.prepend(done);
    saveLedger();
    notifyChanged();
    emit downloadedChanged();
    if (isCurrentOwner(job.profileScope)) emit albumReady(job.profileScope, paths);
}

void VinylAlbumTorrents::failAlbum(const QString &hash)
{
    auto it = m_jobs.find(hash);
    if (it == m_jobs.end() || it->profileScope.isEmpty() || it->state == QStringLiteral("failed")) return;
    releaseSeed(hash);
    m_engine->removeTorrent(hash, false);
    it->admission.reset();
    it->state = QStringLiteral("failed");
    it->error = tr("The album download failed.");
    saveLedger();
    notifyChanged();
    if (isCurrentOwner(it->profileScope)) emit albumFailed(it->profileScope, it->error);
}

void VinylAlbumTorrents::onProgress(const QString &hash, float progress, int dlSpeed)
{
    auto it = m_jobs.find(hash);
    if (it == m_jobs.end() || it->profileScope.isEmpty() || it->state == QStringLiteral("failed")) return;
    if (it->state != QStringLiteral("downloading")) return; // late progress after pause
    const qint64 knownTotal = it->total;
    // metadataReady fires once per handle; a job that rejoined the engine after a
    // restart can miss it, so ask the engine for the size instead of waiting forever.
    if (it->total <= 0) {
        for (const auto &status : m_engine->allStatuses()) {
            if (status.totalWanted > 0 && status.infoHash.compare(hash, Qt::CaseInsensitive) == 0) {
                it->total = status.totalWanted;
                break;
            }
        }
    }
    const qint64 received = it->total > 0 ? qint64(double(it->total) * double(progress)) : 0;
    if (it->admission && it->total > 0) {
        const auto remaining = qMax<qint64>(0, it->total - received);
        if (it->admission->volume.isEmpty()) {
            if (!DownloadQueue::instance().reserve(it->admission, it->folder, remaining)) {
                // Release the global slot and keep the partial album for a later resume.
                m_engine->pauseTorrent(hash);
                it->admission.reset();
                it->state = QStringLiteral("paused");
                it->error = tr("There is not enough space for this album.");
                it->speed = 0;
                saveLedger();
                notifyChanged();
                return;
            }
        } else it->admission->reserved = remaining;
    }
    // The engine ticks at 1 Hz per torrent; only repaint the Downloads page for a real change.
    if (received == it->received && dlSpeed == it->speed && it->total == knownTotal) return;
    it->received = received;
    it->speed = dlSpeed;
    notifyChanged();
}

bool VinylAlbumTorrents::ownedFolder(const QString &folder)
{
    const QFileInfo info(folder);
    return !folder.isEmpty() && info.fileName().startsWith(QStringLiteral("Album-"))
        && info.dir().dirName() == QStringLiteral("Music") && !info.isSymLink()
        && (!info.exists() || (info.isDir() && info.canonicalFilePath() == QDir::cleanPath(folder)));
}

QVariantList VinylAlbumTorrents::activeDownloads() const
{
    QVariantList out;
    for (auto it = m_jobs.cbegin(); it != m_jobs.cend(); ++it) {
        const auto &job = it.value();
        if (!isCurrentOwner(job.profileScope)) continue;
        const bool failed = job.state == QStringLiteral("failed");
        const double ratio = job.total > 0 ? double(job.received) / double(job.total) : 0.0;
        out.append(QVariantMap{
            {"world", QStringLiteral("vinyl")}, {"id", it.key()}, {"title", job.title},
            {"profileScope", job.profileScope}, {"artist", job.artist}, {"state", job.state}, {"error", job.error},
            {"jobToken", job.jobToken}, {"albumEditionId", job.albumEditionId},
            {"received", job.received}, {"total", job.total}, {"ratio", ratio},
            {"speed", job.speed},
            {"etaSec", job.speed > 0 && job.total > job.received ? (job.total - job.received) / job.speed : 0},
            {"canPause", job.state == QStringLiteral("downloading") || job.state == QStringLiteral("queued")},
            {"canResume", job.state == QStringLiteral("paused")},
            {"canCancel", !failed}, {"canDismiss", failed}});
    }
    return out;
}

void VinylAlbumTorrents::requestCover(DoneAlbum &album)
{
    if (album.coverRequested || !ownedFolder(album.folder)) return;
    album.coverRequested = true;
    auto *watcher = new QFutureWatcher<QString>(this);
    connect(watcher, &QFutureWatcher<QString>::finished, this,
            [this, watcher, id = album.id, folder = album.folder, scope = album.profileScope, added = album.addedAt] {
        watcher->deleteLater();
        const auto cover = watcher->result();
        if (cover.isEmpty()) return;
        for (auto &row : m_done) {
            if (row.id != id || row.folder != folder || row.profileScope != scope || row.addedAt != added) continue;
            row.cover = cover;
            if (isCurrentOwner(scope)) {
                emit downloadedChanged();
                emit changed();
            }
            return;
        }
    });
    watcher->setFuture(QtConcurrent::run(VinylMusicMetadata::downloadedCover, album.folder, album.paths));
}

QVariantList VinylAlbumTorrents::downloadedAlbums()
{
    QVariantList out;
    for (auto &album : m_done) {
        if (!isCurrentOwner(album.profileScope)) continue;
        const auto availability = DownloadFileOps::audioAvailability(album.folder, album.paths);
        if (availability.ready()) requestCover(album);
        out.append(QVariantMap{{"world", QStringLiteral("vinyl")}, {"id", album.id}, {"title", album.title},
            {"profileScope", album.profileScope}, {"artist", album.artist}, {"bytes", album.bytes}, {"addedAt", album.addedAt},
            {"albumEditionId", album.albumEditionId}, {"cover", album.cover},
            {"trackCount", album.paths.size()}, {"missing", !availability.ready()}, {"path", album.folder},
            {"availability", availability.state}, {"availableCount", availability.availableCount},
            {"paths", album.paths}, {"imported", album.imported},
            {"canRetry", !album.imported && availability.ready()}});
    }
    return out;
}

QVariantList VinylAlbumTorrents::pendingImports(const QString &profileScope) const
{
    QVariantList out;
    if (!isCurrentOwner(profileScope)) return out;
    for (const auto &album : m_done) {
        if (album.imported || album.profileScope != profileScope || album.paths.isEmpty()) continue;
        bool present = true;
        for (const auto &path : album.paths) if (!QFileInfo::exists(path)) { present = false; break; }
        if (present) out.append(QVariantMap{{"id", album.id}, {"paths", album.paths}});
    }
    return out;
}

void VinylAlbumTorrents::markImported(const QStringList &paths)
{
    if (paths.isEmpty()) return;
    bool any = false;
    for (auto &album : m_done) {
        if (!isCurrentOwner(album.profileScope) || album.imported) continue;
        for (const auto &path : album.paths) {
            if (!paths.contains(path)) continue;
            album.imported = true;
            any = true;
            break;
        }
    }
    if (!any) return;
    saveLedger();
    notifyChanged();
    emit downloadedChanged();
}

bool VinylAlbumTorrents::retryImport(const QString &id, const QString &expectedProfileScope)
{
    if (!isCurrentOwner(expectedProfileScope)) return false;
    for (const auto &album : std::as_const(m_done)) {
        if (!isCurrentOwner(album.profileScope) || album.id != id) continue;
        if (album.imported || !DownloadFileOps::audioAvailability(album.folder, album.paths).ready())
            return false;
        emit albumReady(album.profileScope, album.paths);
        return true;
    }
    return false;
}

void VinylAlbumTorrents::pauseDownload(const QString &id, const QString &expectedProfileScope)
{
    if (!isCurrentOwner(expectedProfileScope)) return;
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || !isCurrentOwner(it->profileScope)
        || (it->state != QStringLiteral("downloading") && it->state != QStringLiteral("queued"))) return;
    if (it->state == QStringLiteral("downloading")) m_engine->pauseTorrent(id);
    it->admission.reset();
    it->state = QStringLiteral("paused");
    it->speed = 0;
    saveLedger();
    notifyChanged();
}

void VinylAlbumTorrents::resumeDownload(const QString &id, const QString &expectedProfileScope)
{
    if (!isCurrentOwner(expectedProfileScope)) return;
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || !isCurrentOwner(it->profileScope) || it->state != QStringLiteral("paused")) return;
    it->error.clear();
    admitAlbum(id);
    saveLedger();
    notifyChanged();
}

void VinylAlbumTorrents::cancelDownload(const QString &id, const QString &expectedProfileScope)
{
    if (!isCurrentOwner(expectedProfileScope)) return;
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || !isCurrentOwner(it->profileScope)) return;
    const auto folder = it->folder;
    releaseSeed(id);
    if (it->state != QStringLiteral("failed")) m_engine->removeTorrent(id, ownedFolder(folder));
    m_jobs.erase(it);
    saveLedger();
    notifyChanged();
    if (!ownedFolder(folder)) return;
    QDir(folder).removeRecursively();
    // libtorrent can still hold handles for a moment after removal.
    QTimer::singleShot(2000, this, [folder] {
        if (ownedFolder(folder) && QDir(folder).exists()) QDir(folder).removeRecursively();
    });
}

void VinylAlbumTorrents::dismissFailure(const QString &id, const QString &expectedProfileScope)
{
    if (!isCurrentOwner(expectedProfileScope)) return;
    const auto it = m_jobs.constFind(id);
    if (it == m_jobs.cend() || !isCurrentOwner(it->profileScope) || it->state != QStringLiteral("failed")) return;
    cancelDownload(id, expectedProfileScope);
}

QVariantMap VinylAlbumTorrents::dismissMissingAlbum(const QString &id, const QString &expectedProfileScope,
                                                    const QString &expectedFolder, qint64 expectedAddedAt)
{
    if (isCurrentOwner(expectedProfileScope)) {
        for (qsizetype i = 0; i < m_done.size(); ++i) {
            const auto &album = m_done.at(i);
            if (album.id != id || album.profileScope != expectedProfileScope)
                continue;
            if (album.folder != expectedFolder || album.addedAt != expectedAddedAt
                || DownloadMediaPaths::moving()
                || !DownloadFileOps::audioAvailability(album.folder, album.paths).missing())
                break;
            const auto removed = m_done.takeAt(i);
            if (!saveLedger()) {
                m_done.insert(i, removed);
                return DownloadFileOps::toMap({false, tr("The album entry could not be saved.")});
            }
            notifyChanged();
            emit downloadedChanged();
            return DownloadFileOps::toMap({true, {}});
        }
    }
    return DownloadFileOps::toMap({false, tr("This album changed. Refresh files before dismissing it.")});
}

QVariantMap VinylAlbumTorrents::deleteAlbum(const QString &id, const QString &expectedProfileScope,
                                           const QString &expectedFolder, qint64 expectedAddedAt,
                                           bool allowIncomplete)
{
    if (!isCurrentOwner(expectedProfileScope))
        return {{"success", false}, {"message", tr("The profile changed before this album could be deleted.")}};
    for (int i = 0; i < m_done.size(); ++i) {
        const auto &album = m_done.at(i);
        if (album.id != id || album.profileScope != expectedProfileScope)
            continue;
        const auto folder = album.folder;
        const bool exactCopy = allowIncomplete || !expectedFolder.isEmpty() || expectedAddedAt >= 0;
        if (exactCopy && (expectedFolder.isEmpty() || folder != expectedFolder
                          || album.addedAt != expectedAddedAt))
            return DownloadFileOps::toMap({false, tr("This album changed. Refresh files before deleting it.")});
        const auto availability = DownloadFileOps::audioAvailability(folder, album.paths);
        if (DownloadMediaPaths::moving() || availability.state == QStringLiteral("offline"))
            return DownloadFileOps::toMap({false, tr("The download location is unavailable.")});
        if (!allowIncomplete && !availability.ready())
            return DownloadFileOps::toMap({false, tr("This album is incomplete. Refresh files before deleting it.")});
        if (!ownedFolder(folder))
            return {{"success", false}, {"message", tr("This album folder is outside the Vinyl download area.")}};
        releaseSeed(id);
        if (QDir(folder).exists() && !QDir(folder).removeRecursively())
            return {{"success", false}, {"message", tr("The album files could not be deleted.")}};
        if (!forgetLocalAlbumsUnder(folder))
            return {{"success", false}, {"message", tr("The deleted album could not be removed from your Library.")}};
        const auto removed = m_done.takeAt(i);
        if (!saveLedger()) {
            m_done.insert(i, removed);
            notifyChanged();
            emit downloadedChanged();
            return {{"success", false}, {"message", tr("The album entry could not be saved.")}};
        }
        notifyChanged();
        emit downloadedChanged();
        return {{"success", true}};
    }
    return {{"success", false}, {"message", tr("This download could not be found.")}};
}

bool VinylAlbumTorrents::forgetLocalAlbumsUnder(const QString &folder)
{
    if (!m_collection) return false;
    const QString prefix = QDir::cleanPath(folder) + QLatin1Char('/');
#ifdef Q_OS_WIN
    constexpr auto pathCase = Qt::CaseInsensitive;
#else
    constexpr auto pathCase = Qt::CaseSensitive;
#endif
    QStringList removed;
    for (const auto &value : m_collection->items(QStringLiteral("Vinyl"))) {
        const auto entry = value.toMap();
        const auto album = entry.value("payload").toMap().value("album").toMap();
        if (album.value("origin").toString() != QStringLiteral("local")) continue;
        const auto tracks = album.value("tracks").toList();
        if (tracks.isEmpty()) continue;
        bool underFolder = true;
        for (const auto &track : tracks) {
            const auto path = QDir::fromNativeSeparators(track.toMap().value("localPath").toString());
            if (!QDir::cleanPath(path).startsWith(prefix, pathCase)) {
                underFolder = false;
                break;
            }
        }
        if (underFolder) removed.append(entry.value("id").toString());
    }
    return removed.isEmpty() || m_collection->replaceItems(QStringLiteral("Vinyl"), removed, {});
}

void VinylAlbumTorrents::setLedgerPath(const QString &path)
{
    m_ledgerPath = path;
    loadLedger();
    if (!m_jobs.isEmpty()) QTimer::singleShot(0, this, &VinylAlbumTorrents::restoreJobs);
}

void VinylAlbumTorrents::loadLedger()
{
    m_done.clear();
    m_jobs.clear();
    QFile file(m_ledgerPath);
    if (m_ledgerPath.isEmpty() || !file.open(QIODevice::ReadOnly)) return;
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    for (const auto &value : root.value("active").toArray()) {
        const auto o = value.toObject();
        const auto id = canonicalizeInfoHash(o.value("id").toString());
        if (id.isEmpty() || !ownedFolder(o.value("folder").toString())) continue;
        AlbumJob job;
        job.folder = o.value("folder").toString(); job.profileScope = o.value("scope").toString();
        job.title = o.value("title").toString(); job.artist = o.value("artist").toString();
        job.albumEditionId = o.value("albumEditionId").toString();
        job.magnet = o.value("magnet").toString(); job.state = o.value("state").toString();
        job.error = o.value("error").toString();
        if (job.state != QStringLiteral("paused") && job.state != QStringLiteral("failed"))
            job.state = QStringLiteral("downloading");
        m_jobs.insert(id, job);
    }
    for (const auto &value : root.value("done").toArray()) {
        const auto o = value.toObject();
        DoneAlbum album;
        album.id = o.value("id").toString(); album.folder = o.value("folder").toString();
        album.profileScope = o.value("scope").toString(); album.title = o.value("title").toString();
        album.artist = o.value("artist").toString(); album.bytes = o.value("bytes").toInteger();
        album.albumEditionId = o.value("albumEditionId").toString();
        album.addedAt = o.value("addedAt").toInteger();
        album.imported = o.value("imported").toBool(true);   // ledgers from before this flag were already filed
        for (const auto &path : o.value("paths").toArray()) album.paths.append(path.toString());
        if (!album.id.isEmpty()) m_done.append(album);
    }
    m_lastActiveCount = activeCount();   // the initial QML read already sees these jobs
}

bool VinylAlbumTorrents::saveLedger() const
{
    if (m_ledgerPath.isEmpty()) return false;
    QJsonArray active, done;
    for (auto it = m_jobs.cbegin(); it != m_jobs.cend(); ++it) {
        const auto &j = it.value();
        active.append(QJsonObject{{"id", it.key()}, {"folder", j.folder}, {"scope", j.profileScope},
            {"title", j.title}, {"artist", j.artist}, {"albumEditionId", j.albumEditionId},
            {"magnet", j.magnet}, {"state", j.state}, {"error", j.error}});
    }
    for (const auto &a : m_done)
        done.append(QJsonObject{{"id", a.id}, {"folder", a.folder}, {"scope", a.profileScope}, {"title", a.title},
            {"artist", a.artist}, {"albumEditionId", a.albumEditionId},
            {"bytes", a.bytes}, {"addedAt", a.addedAt}, {"imported", a.imported},
            {"paths", QJsonArray::fromStringList(a.paths)}});
    QDir().mkpath(QFileInfo(m_ledgerPath).absolutePath());
    QSaveFile file(m_ledgerPath);
    const auto bytes = QJsonDocument(QJsonObject{{"active", active}, {"done", done}}).toJson(QJsonDocument::Compact);
    return file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.commit();
}

// After a restart the ledger's unfinished albums rejoin the shared engine; libtorrent
// rechecks the files already in the album folder and carries on. Completion then
// imports exactly as in-session (VinylRuntime handles albumReady for the active profile).
void VinylAlbumTorrents::restoreJobs()
{
    bool started = false;
    for (auto it = m_jobs.begin(); it != m_jobs.end(); ++it) {
        if (it->profileScope.isEmpty() || it->state == QStringLiteral("failed")) continue;
        if (!started) { if (!m_engine->isRunning()) m_engine->start(); started = true; }
        const bool paused = it->state == QStringLiteral("paused");
        const auto mode = TorrentStartMode::Paused;
        if (m_engine->hasTorrent(it.key()) || m_engine->addMagnet(it->magnet, it->folder, mode) != it.key()) {
            it->state = QStringLiteral("failed");
            it->error = tr("The album download could not be resumed.");
        } else if (!paused) {
            admitAlbum(it.key());
        }
    }
    notifyChanged();
}
