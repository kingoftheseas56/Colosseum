#include "VinylAlbumTorrents.h"
#include "VinylLocalSource.h"
#include "player/downloadstore.h"
#include "torrent/TankorentSearchService.h"
#include "torrent/engine/TorrentEngine.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonObject>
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
    connect(engine, &TorrentEngine::torrentFinished, this, &VinylAlbumTorrents::finishAlbum, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentError, this, &VinylAlbumTorrents::failAlbum, Qt::QueuedConnection);
    connect(engine, &TorrentEngine::torrentAddFailed, this, &VinylAlbumTorrents::failAlbum, Qt::QueuedConnection);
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
    if (profileScope.isEmpty() || !m_enabled()) return false;
    const auto hash = canonicalizeInfoHash(row.value("infoHash").toString());
    const auto magnet = row.value("magnetUri").toString();
    // Accept only a row from the current, natively validated indexer results.
    if (hash.isEmpty() || m_magnetHashes.value(magnet) != hash) return false;
    if (m_jobs.contains(hash)) return m_jobs.value(hash).profileScope == profileScope;
    // The shared engine can also be serving books/comics. Never adopt or move
    // an existing handle owned by another download.
    if (m_engine->hasTorrent(hash)) return false;
    const auto root = QDir(m_downloads->defaultDownloadDir()).filePath(QStringLiteral("Music"));
    if (!QDir().mkpath(root)) return false;
    QTemporaryDir folder(QDir(root).filePath(QStringLiteral("Album-XXXXXX")));
    if (!folder.isValid()) return false;
    const auto path = QFileInfo(folder.path()).canonicalFilePath();
    if (path.isEmpty()) return false;
    if (!m_engine->isRunning()) m_engine->start();
    if (m_engine->addMagnet(magnet, path, false) != hash) return false;
    folder.setAutoRemove(false);
    m_jobs.insert(hash, AlbumJob{path, profileScope});
    m_engine->startTorrent(hash, path);
    return true;
}

void VinylAlbumTorrents::finishAlbum(const QString &hash)
{
    if (!m_jobs.contains(hash)) return;
    const auto job = m_jobs.take(hash);
    QStringList paths;
    const auto files = m_engine->torrentFiles(hash);
    const QString prefix = job.folder + QLatin1Char('/');
    for (const auto &file : files) {
        const QFileInfo info(QDir(job.folder).filePath(file.toObject().value("name").toString()));
        // Import only actual audio owned by this torrent, not artwork, links,
        // or an untrusted .vinyl.json manifest included in its payload.
        if (!VinylLocalSource::isAudioSuffix(info.suffix()) || !info.isFile() || info.isSymLink()) continue;
        const auto path = info.canonicalFilePath();
        if (path.startsWith(prefix)) paths.append(path);
    }
    m_engine->removeTorrent(hash, false);
    if (paths.isEmpty()) emit albumFailed(job.profileScope, tr("No supported local audio was found in this download."));
    else emit albumReady(job.profileScope, paths);
}

void VinylAlbumTorrents::failAlbum(const QString &hash)
{
    if (!m_jobs.contains(hash)) return;
    const auto job = m_jobs.take(hash);
    m_engine->removeTorrent(hash, false);
    emit albumFailed(job.profileScope, tr("The album download failed."));
}
