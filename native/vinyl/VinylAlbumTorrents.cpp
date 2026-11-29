#include "VinylAlbumTorrents.h"
#include "VinylLocalSource.h"
#include "player/downloadstore.h"
#include "torrent/TankorentSearchService.h"
#include "torrent/engine/TorrentEngine.h"

#include <QDir>
#include <QFileInfo>
#include <QDateTime>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>
#include <QTemporaryDir>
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
        if (job == m_jobs.end()) return;
        job->total = totalSize;
        notifyChanged();
    }, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentFinished, this, &VinylAlbumTorrents::finishAlbum, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentError, this, &VinylAlbumTorrents::failAlbum, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentAddFailed, this, &VinylAlbumTorrents::failAlbum, Qt::QueuedConnection);
}

int VinylAlbumTorrents::activeCount() const
{
    int count = 0;
    for (const auto &job : m_jobs)
        if (job.state != QStringLiteral("failed")) ++count;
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
    if (category != QStringLiteral("music") || text.isEmpty() || !m_enabled()) return {};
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
    if (profileScope.isEmpty() || !m_enabled()) return fail(tr("Album downloads are not available right now."));
    const auto hash = canonicalizeInfoHash(row.value("infoHash").toString());
    const auto magnet = row.value("magnetUri").toString();
    // Accept only a row from the current, natively validated indexer results.
    if (hash.isEmpty() || m_magnetHashes.value(magnet) != hash) return fail(tr("This source is no longer available. Search again."));
    if (m_jobs.contains(hash)) {
        if (m_jobs.value(hash).state != QStringLiteral("failed"))
            return m_jobs.value(hash).profileScope == profileScope ? true : fail(tr("This album is already downloading."));
        dismissFailure(hash);   // a failed row is retried from scratch
    }
    for (const auto &done : std::as_const(m_done))
        if (done.id == hash) return fail(tr("This album is already in Downloads."));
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
    if (m_engine->addMagnet(magnet, path, false) != hash) return fail(tr("The torrent engine refused this album."));
    folder.setAutoRemove(false);
    AlbumJob job;
    job.folder = path;
    job.profileScope = profileScope;
    job.magnet = magnet;
    job.artist = row.value("albumArtist").toString().trimmed();
    job.title = row.value("albumTitle").toString().trimmed();
    if (job.title.isEmpty()) job.title = row.value("release").toString().trimmed();
    m_jobs.insert(hash, job);
    m_engine->startTorrent(hash, path);
    saveLedger();
    notifyChanged();
    return true;
}

void VinylAlbumTorrents::finishAlbum(const QString &hash)
{
    auto it = m_jobs.find(hash);
    if (it == m_jobs.end() || it->state == QStringLiteral("failed")) return;
    const auto job = it.value();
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
    m_engine->removeTorrent(hash, false);
    if (paths.isEmpty()) {
        it->state = QStringLiteral("failed");
        it->error = tr("No supported local audio was found in this download.");
        saveLedger();
        notifyChanged();
        emit albumFailed(job.profileScope, it->error);
        return;
    }
    m_jobs.erase(it);
    DoneAlbum done;
    done.id = hash; done.folder = job.folder; done.profileScope = job.profileScope;
    done.title = job.title; done.artist = job.artist; done.paths = paths; done.bytes = bytes;
    done.addedAt = QDateTime::currentSecsSinceEpoch();
    done.imported = false;   // durable until the Library import reports success
    m_done.prepend(done);
    saveLedger();
    notifyChanged();
    emit downloadedChanged();
    emit albumReady(job.profileScope, paths);
}

void VinylAlbumTorrents::failAlbum(const QString &hash)
{
    auto it = m_jobs.find(hash);
    if (it == m_jobs.end() || it->state == QStringLiteral("failed")) return;
    m_engine->removeTorrent(hash, false);
    it->state = QStringLiteral("failed");
    it->error = tr("The album download failed.");
    saveLedger();
    notifyChanged();
    emit albumFailed(it->profileScope, it->error);
}

void VinylAlbumTorrents::onProgress(const QString &hash, float progress, int dlSpeed)
{
    auto it = m_jobs.find(hash);
    if (it == m_jobs.end() || it->state == QStringLiteral("failed")) return;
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
        && info.dir().dirName() == QStringLiteral("Music");
}

QVariantList VinylAlbumTorrents::activeDownloads() const
{
    QVariantList out;
    for (auto it = m_jobs.cbegin(); it != m_jobs.cend(); ++it) {
        const auto &job = it.value();
        const bool failed = job.state == QStringLiteral("failed");
        const double ratio = job.total > 0 ? double(job.received) / double(job.total) : 0.0;
        out.append(QVariantMap{
            {"world", QStringLiteral("vinyl")}, {"id", it.key()}, {"title", job.title},
            {"artist", job.artist}, {"state", job.state}, {"error", job.error},
            {"received", job.received}, {"total", job.total}, {"ratio", ratio},
            {"speed", job.speed},
            {"etaSec", job.speed > 0 && job.total > job.received ? (job.total - job.received) / job.speed : 0},
            {"canPause", job.state == QStringLiteral("downloading")},
            {"canResume", job.state == QStringLiteral("paused")},
            {"canCancel", !failed}, {"canDismiss", failed}});
    }
    return out;
}

QVariantList VinylAlbumTorrents::downloadedAlbums() const
{
    QVariantList out;
    for (const auto &album : m_done) {
        bool missing = album.paths.isEmpty();
        for (const auto &path : album.paths) if (!QFileInfo::exists(path)) { missing = true; break; }
        out.append(QVariantMap{{"world", QStringLiteral("vinyl")}, {"id", album.id}, {"title", album.title},
            {"artist", album.artist}, {"bytes", album.bytes}, {"addedAt", album.addedAt},
            {"trackCount", album.paths.size()}, {"missing", missing}, {"path", album.folder},
            {"paths", album.paths}, {"imported", album.imported},
            {"canRetry", !album.imported && !missing}});
    }
    return out;
}

QVariantList VinylAlbumTorrents::pendingImports(const QString &profileScope) const
{
    QVariantList out;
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
        if (album.imported) continue;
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

bool VinylAlbumTorrents::retryImport(const QString &id)
{
    for (const auto &album : std::as_const(m_done)) {
        if (album.id != id) continue;
        if (album.imported || album.paths.isEmpty()) return false;
        for (const auto &path : album.paths) if (!QFileInfo::exists(path)) return false;
        emit albumReady(album.profileScope, album.paths);
        return true;
    }
    return false;
}

void VinylAlbumTorrents::pauseDownload(const QString &id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || it->state != QStringLiteral("downloading")) return;
    m_engine->pauseTorrent(id);
    it->state = QStringLiteral("paused");
    it->speed = 0;
    saveLedger();
    notifyChanged();
}

void VinylAlbumTorrents::resumeDownload(const QString &id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || it->state != QStringLiteral("paused")) return;
    m_engine->resumeTorrent(id);
    it->state = QStringLiteral("downloading");
    saveLedger();
    notifyChanged();
}

void VinylAlbumTorrents::cancelDownload(const QString &id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end()) return;
    const auto folder = it->folder;
    if (it->state != QStringLiteral("failed")) m_engine->removeTorrent(id, true);
    m_jobs.erase(it);
    saveLedger();
    notifyChanged();
    if (!ownedFolder(folder)) return;
    QDir(folder).removeRecursively();
    // libtorrent can still hold handles for a moment after removal.
    QTimer::singleShot(2000, this, [folder] { if (QDir(folder).exists()) QDir(folder).removeRecursively(); });
}

void VinylAlbumTorrents::dismissFailure(const QString &id)
{
    const auto it = m_jobs.constFind(id);
    if (it == m_jobs.cend() || it->state != QStringLiteral("failed")) return;
    cancelDownload(id);
}

QVariantMap VinylAlbumTorrents::deleteAlbum(const QString &id)
{
    for (int i = 0; i < m_done.size(); ++i) {
        if (m_done.at(i).id != id) continue;
        const auto folder = m_done.at(i).folder;
        if (!ownedFolder(folder))
            return {{"success", false}, {"message", tr("This album folder is outside the Vinyl download area.")}};
        if (QDir(folder).exists() && !QDir(folder).removeRecursively())
            return {{"success", false}, {"message", tr("The album files could not be deleted.")}};
        m_done.removeAt(i);
        saveLedger();
        notifyChanged();
        emit downloadedChanged();
        emit albumDeleted(folder);
        return {{"success", true}};
    }
    return {{"success", false}, {"message", tr("This download could not be found.")}};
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
        album.addedAt = o.value("addedAt").toInteger();
        album.imported = o.value("imported").toBool(true);   // ledgers from before this flag were already filed
        for (const auto &path : o.value("paths").toArray()) album.paths.append(path.toString());
        if (!album.id.isEmpty()) m_done.append(album);
    }
    m_lastActiveCount = activeCount();   // the initial QML read already sees these jobs
}

void VinylAlbumTorrents::saveLedger() const
{
    if (m_ledgerPath.isEmpty()) return;
    QJsonArray active, done;
    for (auto it = m_jobs.cbegin(); it != m_jobs.cend(); ++it) {
        const auto &j = it.value();
        active.append(QJsonObject{{"id", it.key()}, {"folder", j.folder}, {"scope", j.profileScope},
            {"title", j.title}, {"artist", j.artist}, {"magnet", j.magnet}, {"state", j.state}, {"error", j.error}});
    }
    for (const auto &a : m_done)
        done.append(QJsonObject{{"id", a.id}, {"folder", a.folder}, {"scope", a.profileScope}, {"title", a.title},
            {"artist", a.artist}, {"bytes", a.bytes}, {"addedAt", a.addedAt}, {"imported", a.imported},
            {"paths", QJsonArray::fromStringList(a.paths)}});
    QDir().mkpath(QFileInfo(m_ledgerPath).absolutePath());
    QFile file(m_ledgerPath);
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        file.write(QJsonDocument(QJsonObject{{"active", active}, {"done", done}}).toJson(QJsonDocument::Compact));
}

// After a restart the ledger's unfinished albums rejoin the shared engine; libtorrent
// rechecks the files already in the album folder and carries on. Completion then
// imports exactly as in-session (VinylRuntime handles albumReady for the active profile).
void VinylAlbumTorrents::restoreJobs()
{
    bool started = false;
    for (auto it = m_jobs.begin(); it != m_jobs.end(); ++it) {
        if (it->state == QStringLiteral("failed")) continue;
        if (!started) { if (!m_engine->isRunning()) m_engine->start(); started = true; }
        const bool paused = it->state == QStringLiteral("paused");
        if (m_engine->hasTorrent(it.key())) continue;
        if (m_engine->addMagnet(it->magnet, it->folder, paused) != it.key()) {
            it->state = QStringLiteral("failed");
            it->error = tr("The album download could not be resumed.");
        } else if (!paused) {
            m_engine->startTorrent(it.key(), it->folder);
        }
    }
    notifyChanged();
}
