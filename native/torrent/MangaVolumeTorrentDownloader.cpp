#include "MangaVolumeTorrentDownloader.h"
#include <QJsonObject>

#include "MangaVolumeFilePicker.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>
#include <QUrlQuery>

using MangaTankoban::MangaNyaaCandidate;
using MangaTankoban::VolumeRecord;
using MangaTankoban::VolumeRequestRow;

namespace {
constexpr int kProgressThrottleMs = 500;

QStringList identities(const QString& magnet)
{
    auto keys = QUrlQuery(QUrl(magnet)).allQueryItemValues(QStringLiteral("xt"), QUrl::FullyDecoded);
    for (auto& key : keys) key = key.toLower();
    keys.sort();
    return keys;
}

bool validRequest(const QString& hash, const QString& magnet)
{
    static const QRegularExpression hex(QStringLiteral("^[0-9a-f]{40}$"));
    const auto keys = identities(magnet);
    return hash.size() == 40 && hex.match(hash).hasMatch() && QUrl(magnet).scheme() == "magnet"
        && keys.filter(QStringLiteral("urn:btih:")).size() == 1
        && keys.contains(QStringLiteral("urn:btih:") + hash)
        && keys.filter(QStringLiteral("urn:btmh:")).size() <= 1;
}

bool safeFile(const QString& dir, const QString& relative)
{
    if (relative.isEmpty() || relative.contains(':') || relative.contains('\\')
        || QDir::isAbsolutePath(relative) || QFileInfo(dir).isSymLink()) return false;
    QString path = dir;
    for (const auto& part : relative.split('/')) {
        if (part.isEmpty() || part == "." || part == "..") return false;
        path += '/' + part;
        if (QFileInfo(path).isSymLink()) return false;
    }
    return true;
}
} // namespace

MangaVolumeTorrentDownloader::MangaVolumeTorrentDownloader(IMangaTorrentEngine* engine,
                                                           const QString& ledgerPath,
                                                           const QString& saveRoot,
                                                           QObject* parent, bool deferReplay)
    : QObject(parent), m_engine(engine), m_ledger(ledgerPath), m_saveRoot(saveRoot)
{
    if (m_engine) {
        connect(m_engine, &IMangaTorrentEngine::metadataReady,
                this, &MangaVolumeTorrentDownloader::onMetadataReady);
        connect(m_engine, &IMangaTorrentEngine::torrentProgress,
                this, &MangaVolumeTorrentDownloader::onProgress);
        connect(m_engine, &IMangaTorrentEngine::torrentFinished,
                this, &MangaVolumeTorrentDownloader::onFinished);
        connect(m_engine, &IMangaTorrentEngine::torrentError,
                this, &MangaVolumeTorrentDownloader::onError);
    }
    if (!deferReplay) replayActive();
}

MangaVolumeTorrentDownloader::~MangaVolumeTorrentDownloader()
{
    qDeleteAll(m_jobs);
}

QString MangaVolumeTorrentDownloader::saveDirFor(const QString& infoHash) const
{
    return m_saveRoot + QLatin1Char('/') + infoHash.toLower();
}

QString MangaVolumeTorrentDownloader::reasonFor(int pickFailure)
{
    using MangaVolumeFilePicker::PickFailure;
    switch (static_cast<PickFailure>(pickFailure)) {
    case PickFailure::NoArchive:      return QStringLiteral("torrent has no comic archive");
    case PickFailure::TargetMissing:  return QStringLiteral("requested volume is not in this torrent");
    case PickFailure::Ambiguous:      return QStringLiteral("two archives match this volume equally");
    case PickFailure::CombinedArchive:return QStringLiteral("only a combined multi-volume archive covers this volume");
    case PickFailure::None:           break;
    }
    return QStringLiteral("could not isolate this volume");
}

// ── Replay after restart ────────────────────────────────────────────────────
void MangaVolumeTorrentDownloader::replayActive(const std::function<bool(const QString&)>& alreadyReady)
{
    if (m_replayed) return;
    m_replayed = true;
    const auto rows = m_ledger.active();
    for (const auto& row : rows) {
        if (row.volumeId.isEmpty() || m_hashByVolume.contains(row.volumeId)) continue;
        if (alreadyReady && alreadyReady(row.volumeId)) {
            m_ledger.setState(row.volumeId, QStringLiteral("completed"));
            continue;
        }
        const QString dir = saveDirFor(row.infoHash);
        if (!validRequest(row.infoHash, row.magnetUri)
            || (row.state != "awaiting_metadata" && row.state != "downloading" && row.state != "validating")
            || (!row.savePath.isEmpty() && QDir::cleanPath(row.savePath) != QDir::cleanPath(dir))
            || QFileInfo(dir).isSymLink()) continue;

        const QString path = dir + '/' + row.pickedFilePath;
        if (row.state == "validating" && row.pickedFileIndex >= 0
            && (row.expectedFileIndex < 0 || (row.expectedFileIndex == row.pickedFileIndex
                && QDir::fromNativeSeparators(row.expectedFilePath) == row.pickedFilePath))
            && safeFile(dir, row.pickedFilePath) && QFileInfo(path).isFile()) {
            QMetaObject::invokeMethod(this, [this, id = row.volumeId, path] {
                if (m_ledger.row(id).state == "validating") emit finished(id, path);
            }, Qt::QueuedConnection);
            continue;
        }

        Job* job = m_jobs.value(row.infoHash);
        if (!job) {
            job = new Job;
            job->infoHash = row.infoHash;
            job->magnetUri = row.magnetUri;
            job->releaseTitle = row.releaseTitle;
            job->saveDir = dir;
            m_jobs.insert(row.infoHash, job);
        } else if (identities(job->magnetUri) != identities(row.magnetUri)) {
            continue;
        }
        Intent intent;
        intent.volumeId = row.volumeId;
        intent.volumeNumber = row.volumeNumber;
        intent.seriesId = row.seriesId;
        intent.expectIndex = row.expectedFileIndex;
        intent.expectPath = row.expectedFilePath;
        if (intent.expectIndex < 0 && !row.pickedFilePath.isEmpty()) {
            intent.expectIndex = row.pickedFileIndex;
            intent.expectPath = row.pickedFilePath;
            intent.resumed = true;
        }
        job->intents.append(intent);
        m_hashByVolume.insert(row.volumeId, row.infoHash);
    }
    const auto keys = m_jobs.keys();
    for (const auto& key : keys)
        if (Job* job = m_jobs.value(key); job && !job->generation) attach(job, true);
}

void MangaVolumeTorrentDownloader::attach(Job* job, bool replay)
{
    const QString hash = job->infoHash;
    const auto generation = job->generation = ++m_generation;
    job->replay = replay;
    if (!m_engine || QFileInfo(job->saveDir).isSymLink() || !QDir().mkpath(job->saveDir)
        || !QFileInfo(job->saveDir).isWritable()
        || !m_engine->openSelection(hash, job->magnetUri, job->saveDir, replay)) {
        m_jobs.remove(hash);
        for (auto& intent : job->intents) {
            m_hashByVolume.remove(intent.volumeId);
            if (!replay) failIntent(intent, QStringLiteral("cannot open torrent or destination"));
            else qWarning() << "[MangaVolumeTorrentDownloader] could not resume" << intent.volumeId << hash;
        }
        delete job;
        return;
    }
    const auto intents = job->intents;
    for (const auto& intent : intents) {
        emit resolving(intent.volumeId);
        if (m_jobs.value(hash) != job || job->generation != generation) return;
    }
    const auto files = m_engine->torrentFiles(hash);
    if (files.isEmpty()) return;
    auto deliver = [this, hash, generation, files] {
        const auto current = m_jobs.value(hash);
        if (current && current->generation == generation) onMetadataReady(hash, {}, 0, files);
    };
    if (replay) QMetaObject::invokeMethod(this, deliver, Qt::QueuedConnection);
    else deliver();
}

void MangaVolumeTorrentDownloader::importResult(const QString& id, bool success)
{
    if (m_ledger.row(id).state == "validating")
        m_ledger.setState(id, success ? QStringLiteral("completed") : QStringLiteral("failed"));
}

void MangaVolumeTorrentDownloader::writeLedgerRow(Job* job, const VolumeRecord& volume,
                                                  const QString& state,
                                                  const MangaVolumeExpectation& expectation)
{
    VolumeRequestRow row;
    row.volumeId        = volume.id;
    row.infoHash        = job->infoHash;
    row.magnetUri       = job->magnetUri;
    row.seriesId        = volume.seriesId;
    row.coverUrl        = volume.seriesCoverUrl;
    row.volumeNumber    = volume.number;
    row.savePath        = job->saveDir;
    row.releaseTitle    = job->releaseTitle;
    row.pickedFileIndex = -1;
    row.expectedFileIndex = expectation.fileIndex;
    row.expectedFilePath  = expectation.filePath;
    row.state           = state;
    m_ledger.upsert(row);
}

void MangaVolumeTorrentDownloader::addIntent(Job* job, const VolumeRecord& volume,
                                             const QString& state,
                                             const MangaVolumeExpectation& expectation)
{
    Intent intent;
    intent.volumeId     = volume.id;
    intent.volumeNumber = volume.number;
    intent.seriesId     = volume.seriesId;
    intent.expectIndex  = expectation.fileIndex;
    intent.expectPath   = expectation.filePath;
    job->intents.append(intent);
    m_hashByVolume.insert(volume.id, job->infoHash);
    writeLedgerRow(job, volume, state, expectation);
}

MangaVolumeTorrentDownloader::Intent*
MangaVolumeTorrentDownloader::intentFor(Job* job, const QString& volumeId) const
{
    for (Intent& intent : job->intents)
        if (intent.volumeId == volumeId)
            return &intent;
    return nullptr;
}

void MangaVolumeTorrentDownloader::download(const VolumeRecord& volume,
                                            const MangaNyaaCandidate& candidate,
                                            const MangaVolumeExpectation& expectation)
{
    const QString volumeId = volume.id;
    const QString hash = candidate.infoHash.trimmed().toLower();
    if (volumeId.isEmpty() || !validRequest(hash, candidate.magnetUri)) {
        emit failed(volumeId, QStringLiteral("bad volume id / infoHash"));
        return;
    }
    if (m_hashByVolume.contains(volumeId) || m_ledger.row(volumeId).state == "validating")
        return;  // this exact volume is already requested
    if (!m_engine) {
        emit failed(volumeId, QStringLiteral("torrent engine unavailable"));
        return;
    }

    Job* job = m_jobs.value(hash);
    if (!job) {
        job = new Job;
        job->infoHash  = hash;
        job->magnetUri = candidate.magnetUri;
        job->releaseTitle = candidate.title;
        job->saveDir   = saveDirFor(hash);
        m_jobs.insert(hash, job);

        addIntent(job, volume, QStringLiteral("awaiting_metadata"), expectation);
        attach(job, false);
        return;
    }

    if (identities(job->magnetUri) != identities(candidate.magnetUri)) {
        emit failed(volumeId, QStringLiteral("conflicting torrent identity"));
        return;
    }

    // Existing torrent: join it, grow the union. Never re-add the magnet.
    // A prior request for this volume may have gone terminal (finished / failed /
    // cancelled removes it from m_hashByVolume, so the dedup guard above lets it
    // through). REVIVE that same intent in place rather than appending a duplicate
    // or silently rewinding an unrelated terminal ledger row.
    if (Intent* existing = intentFor(job, volumeId)) {
        if (!existing->terminal)
            return;  // already live on this job — nothing to do
        existing->terminal         = false;
        existing->pickedIndex      = -1;
        existing->pickedName.clear();
        existing->fileSize         = 0;
        existing->received         = 0;
        existing->lastProgressEmit = 0;
        existing->expectIndex      = expectation.fileIndex;
        existing->expectPath       = expectation.filePath;
        existing->resumed          = false;
        existing->choices.clear();
        m_hashByVolume.insert(volumeId, job->infoHash);
        writeLedgerRow(job, volume, QStringLiteral("awaiting_metadata"), expectation); // deliberate revive
        emit resolving(volumeId);
        if (job->metadataKnown)
            resolveJob(job);
        return;
    }

    addIntent(job, volume, QStringLiteral("awaiting_metadata"), expectation);
    emit resolving(volumeId);
    if (job->metadataKnown)
        resolveJob(job);
}

// ── Resolve every live intent against known metadata, then start the payload ──
void MangaVolumeTorrentDownloader::resolveJob(Job* job)
{
    QVector<int> picked;
    QList<QPair<QString, QVariantList>> asked;
    for (Intent& intent : job->intents) {
        if (intent.terminal)
            continue;
        if (intent.pickedIndex >= 0) {   // already resolved on a prior pass
            picked.append(intent.pickedIndex);
            continue;
        }
        if (!intent.choices.isEmpty())
            continue;                    // waiting for the user's pick
        // Arc 18 M6: an indexed intent re-resolves the canonical volume with the
        // live metadata and must land on EXACTLY the persisted file. A pick
        // failure, a different index, or a different path is an identity
        // contradiction: fail closed, flag the store row for revalidation, and
        // NEVER fall back to a different archive of the same torrent.
        if (intent.expectIndex >= 0) {
            QString expectedPath = intent.expectPath;
            expectedPath.replace(QLatin1Char('\\'), QLatin1Char('/'));
            // A resumed download already chose its file, possibly with the user's
            // help, so it only has to be the same file again.
            MangaVolumeFilePicker::MangaVolumePick p;
            if (intent.resumed) {
                for (const auto& value : job->files) {
                    const auto file = value.toObject();
                    if (file.value("index").toInt(-1) != intent.expectIndex) continue;
                    p.index = intent.expectIndex;
                    p.path = file.value("name").toString();
                    p.size = file.value("size").toInteger();
                }
            } else {
                p = MangaVolumeFilePicker::pick(intent.volumeNumber, job->files);
            }
            QString livePath = p.path;
            livePath.replace(QLatin1Char('\\'), QLatin1Char('/'));
            const bool confirmed =
                p.index == intent.expectIndex
                && p.failure == MangaVolumeFilePicker::PickFailure::None
                && livePath == expectedPath;
            if (!confirmed) {
                emit expectationViolated(intent.volumeId, job->infoHash, intent.expectIndex);
                failIntent(intent, QStringLiteral(
                    "indexed file expectation no longer matches this torrent — "
                    "marked for revalidation"));
                continue;
            }
            intent.pickedIndex = p.index;
            intent.pickedName  = livePath;
            intent.fileSize    = p.size;
        } else {
            const MangaVolumeFilePicker::MangaVolumePick p =
                MangaVolumeFilePicker::pick(intent.volumeNumber, job->files, job->releaseTitle);
            if (p.index < 0 || p.failure != MangaVolumeFilePicker::PickFailure::None) {
                using MangaVolumeFilePicker::PickFailure;
                if (p.failure == PickFailure::Ambiguous || p.failure == PickFailure::TargetMissing) {
                    for (const auto& choice : MangaVolumeFilePicker::choices(intent.volumeNumber, job->files))
                        intent.choices.append(QVariantMap{{"index", choice.index},
                            {"name", QDir::fromNativeSeparators(choice.path)}, {"sizeBytes", choice.size}});
                    if (!intent.choices.isEmpty()) {
                        qInfo() << "[MangaVolumeTorrentDownloader]" << intent.volumeId << job->infoHash
                                << "asking which of" << intent.choices.size() << "files it is";
                        asked.append({intent.volumeId, intent.choices});
                        continue;
                    }
                }
                failIntent(intent, reasonFor(static_cast<int>(p.failure)));
                continue;
            }
            intent.pickedIndex = p.index;
            intent.pickedName  = p.path;
            intent.pickedName.replace(QLatin1Char('\\'), QLatin1Char('/'));
            intent.fileSize    = p.size;
        }
        if (intent.pickedIndex >= job->files.size() || intent.fileSize <= 0
            || !safeFile(job->saveDir, intent.pickedName)) {
            failIntent(intent, QStringLiteral("invalid archive path or size"));
            continue;
        }
        picked.append(intent.pickedIndex);
        m_ledger.markDownloading(intent.volumeId, intent.pickedIndex, intent.pickedName);
    }

    if (!hasLiveIntent(job)) {
        // Every requested volume failed to resolve — nothing worth keeping.
        tearDown(job, /*deleteFiles=*/true);
        return;
    }
    if (!asked.isEmpty())   // queued: an answer may re-enter this job
        QMetaObject::invokeMethod(this, [this, asked] {
            for (const auto& [volumeId, files] : asked)
                if (statusOf(volumeId).value(QStringLiteral("state")) == QStringLiteral("choosing"))
                    emit fileChoiceRequired(volumeId, files);
        }, Qt::QueuedConnection);
    if (picked.isEmpty())
        return;   // every volume left is waiting for the user's pick

    const QVector<int> priorities =
        MangaVolumeFilePicker::unionPriorities(picked, job->files.size());
    m_engine->setFilePriorities(job->infoHash, priorities);
    if (!job->started && DownloadQueue::instance().enterTorrent(job->admission, this,
            QStringLiteral("volume-torrent:") + job->infoHash, [this, job] { resolveJob(job); })) {
        job->admission->hash = job->infoHash;
        qint64 remaining = 0;
        for (int i = 0; i < priorities.size(); ++i) {
            if (!priorities[i]) continue;
            const auto file = job->files.at(i).toObject();
            const auto bytes = file.value("size").toInteger();
            if (bytes > 0) remaining += qint64(bytes * (1. - qBound(0., file.value("progress").toDouble(), 1.)));
        }
        if (!DownloadQueue::instance().reserve(job->admission, job->saveDir, remaining)) {
            onError(job->infoHash, tr("There is not enough space for the selected volumes."));
            return;
        }
        job->started = true;
        m_engine->startTorrent(job->infoHash, job->saveDir);
    }
}

void MangaVolumeTorrentDownloader::onMetadataReady(const QString& infoHash, const QString&,
                                                   qint64, const QJsonArray& files)
{
    Job* job = m_jobs.value(infoHash.toLower());
    if (!job || job->metadataKnown || files.isEmpty())
        return;
    job->metadataKnown = true;
    job->files = files;
    resolveJob(job);
}

void MangaVolumeTorrentDownloader::onProgress(const QString& infoHash, float,
                                              int, int, int, int)
{
    Job* job = m_jobs.value(infoHash.toLower());
    if (!job)
        return;
    if (!job->metadataKnown) {
        onMetadataReady(infoHash, {}, 0, m_engine->torrentFiles(job->infoHash));
        return;
    }
    const auto bytes = m_engine->verifiedBytes(job->infoHash);
    if (bytes.isEmpty()) return;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const auto generation = job->generation;
    const auto hash = job->infoHash;
    for (auto& intent : job->intents) {
        if (intent.terminal || intent.pickedIndex < 0) continue;
        const auto received = bytes.at(intent.pickedIndex).toInteger();
        if (job->admission && received > intent.received) job->admission->written(received - intent.received);
        intent.received = received;
        if (intent.lastProgressEmit == 0 || now - intent.lastProgressEmit >= kProgressThrottleMs) {
            intent.lastProgressEmit = now;
            emit progress(intent.volumeId, double(intent.received), double(intent.fileSize));
            if (m_jobs.value(hash) != job || job->generation != generation) return;
        }
    }
    reconcile(job, bytes);
}

void MangaVolumeTorrentDownloader::onFinished(const QString& infoHash)
{
    if (Job* job = m_jobs.value(infoHash.toLower()); job && job->started)
        reconcile(job, m_engine->verifiedBytes(job->infoHash));
}

void MangaVolumeTorrentDownloader::reconcile(Job* job, const QJsonArray& bytes)
{
    if (!job->started || bytes.size() != job->files.size()) return;
    for (const auto& intent : job->intents)
        if (!intent.terminal && bytes.at(intent.pickedIndex).toInteger(-1) < intent.fileSize) return;

    // Emit finished per requested volume INDEPENDENTLY so each can be ingested
    // on its own; verify the resolved archive exists before claiming success.
    bool anySuccess = false;
    for (Intent& intent : job->intents) {
        if (intent.terminal || intent.pickedIndex < 0)
            continue;
        const QString path = job->saveDir + QLatin1Char('/') + intent.pickedName;
        if (!safeFile(job->saveDir, intent.pickedName) || !QFileInfo(path).isFile()) {
            failIntent(intent, QStringLiteral("finished but archive is missing: %1")
                                   .arg(intent.pickedName));
            continue;
        }
        intent.terminal = true;
        m_ledger.setState(intent.volumeId, QStringLiteral("validating"));
        m_hashByVolume.remove(intent.volumeId);
        anySuccess = true;
        emit finished(intent.volumeId, path);
    }

    if (!hasLiveIntent(job)) {
        // Keep the files when at least one volume landed; delete a wholly-missing
        // payload (mirrors ComicTorrentDownloader::finalizeJob).
        tearDown(job, /*deleteFiles=*/!anySuccess);
    }
}

void MangaVolumeTorrentDownloader::onError(const QString& infoHash, const QString& message)
{
    Job* job = m_jobs.value(infoHash.toLower());
    if (!job)
        return;
    const QString reason = message.isEmpty() ? QStringLiteral("engine error") : message;
    for (Intent& intent : job->intents)
        if (!intent.terminal)
            failIntent(intent, reason);
    tearDown(job, /*deleteFiles=*/true);
}

bool MangaVolumeTorrentDownloader::chooseFile(const QString& volumeId, int fileIndex)
{
    Job* job = m_jobs.value(m_hashByVolume.value(volumeId));
    Intent* intent = job ? intentFor(job, volumeId) : nullptr;
    if (!intent || intent->terminal)
        return false;
    for (const auto& value : std::as_const(intent->choices)) {
        const auto file = value.toMap();
        if (file.value(QStringLiteral("index")).toInt() != fileIndex)
            continue;
        const QString name = file.value(QStringLiteral("name")).toString();
        if (!safeFile(job->saveDir, name)) return false;
        intent->pickedIndex = fileIndex;
        intent->pickedName  = name;
        intent->fileSize    = file.value(QStringLiteral("sizeBytes")).toLongLong();
        intent->choices.clear();
        m_ledger.markDownloading(volumeId, fileIndex, name);
        qInfo() << "[MangaVolumeTorrentDownloader]" << volumeId << job->infoHash << "user picked" << name;
        resolveJob(job);
        return true;
    }
    return false;
}

bool MangaVolumeTorrentDownloader::cancel(const QString& volumeId)
{
    const QString hash = m_hashByVolume.value(volumeId);
    Job* job = m_jobs.value(hash);
    if (!job) {
        if (m_ledger.row(volumeId).state != "validating") return false;
        m_ledger.setState(volumeId, QStringLiteral("cancelled"));
        return true;
    }

    bool found = false;
    for (Intent& intent : job->intents) {
        if (intent.volumeId == volumeId && !intent.terminal) {
            intent.terminal = true;
            m_ledger.setState(volumeId, QStringLiteral("cancelled"));
            m_hashByVolume.remove(volumeId);
            found = true;
            break;
        }
    }
    if (!found)
        return false;

    if (hasLiveIntent(job)) {
        // Other volumes still ride this torrent — stop only the cancelled file by
        // re-narrowing the priority union to the survivors.
        const QVector<int> priorities =
            MangaVolumeFilePicker::unionPriorities(livePickedIndices(job), job->files.size());
        if (job->metadataKnown)
            m_engine->setFilePriorities(job->infoHash, priorities);
        return true;
    }

    // Last live intent cancelled — tear the torrent down.
    tearDown(job, /*deleteFiles=*/true);
    return true;
}

QVariantMap MangaVolumeTorrentDownloader::statusOf(const QString& volumeId) const
{
    QVariantMap status{{QStringLiteral("state"), QStringLiteral("none")},
                       {QStringLiteral("done"), 0.0},
                       {QStringLiteral("total"), 0.0}};
    const QString hash = m_hashByVolume.value(volumeId);
    if (Job* job = m_jobs.value(hash)) {
        for (const Intent& intent : job->intents) {
            if (intent.volumeId != volumeId || intent.terminal)
                continue;
            status[QStringLiteral("state")] =
                !intent.choices.isEmpty() ? QStringLiteral("choosing") :
                job->admission && !job->admission->running ? QStringLiteral("queued") :
                (job->metadataKnown && intent.pickedIndex >= 0) ? QStringLiteral("downloading")
                                                                : QStringLiteral("resolving");
            status[QStringLiteral("done")]  = static_cast<double>(intent.received);
            status[QStringLiteral("total")] = static_cast<double>(intent.fileSize);
            if (!intent.choices.isEmpty()) {
                status[QStringLiteral("files")] = intent.choices;
                status[QStringLiteral("infoHash")] = job->infoHash;
            }
            return status;
        }
    }
    // No live intent in memory — fall back to the journal so a terminal or
    // restart-restored outcome survives (never reports "none" for a volume the
    // ledger still remembers as completed / failed / cancelled).
    const VolumeRequestRow row = m_ledger.row(volumeId);
    if (!row.volumeId.isEmpty())
        status[QStringLiteral("state")] = row.state;
    return status;
}

MangaVolumeTorrentDownloader::PartialArchive
MangaVolumeTorrentDownloader::partialArchive(const QString& volumeId) const
{
    const Job* job = m_jobs.value(m_hashByVolume.value(volumeId));
    if (!job) return {};
    if (!job->started) return {job->infoHash, {}, -1, 0};
    for (const Intent& intent : job->intents)
        if (intent.volumeId == volumeId && !intent.terminal && intent.pickedIndex >= 0)
            return {job->infoHash, job->saveDir + QLatin1Char('/') + intent.pickedName,
                    intent.pickedIndex, intent.fileSize};
    return {};
}

VolumeRequestRow MangaVolumeTorrentDownloader::ledgerRow(const QString& volumeId) const
{
    return m_ledger.row(volumeId);
}

void MangaVolumeTorrentDownloader::failIntent(Intent& intent, const QString& reason)
{
    intent.terminal = true;
    m_ledger.setState(intent.volumeId, QStringLiteral("failed"));
    m_hashByVolume.remove(intent.volumeId);
    emit failed(intent.volumeId, reason);
}

bool MangaVolumeTorrentDownloader::hasLiveIntent(const Job* job) const
{
    for (const Intent& intent : job->intents)
        if (!intent.terminal)
            return true;
    return false;
}

QVector<int> MangaVolumeTorrentDownloader::livePickedIndices(const Job* job) const
{
    QVector<int> indices;
    for (const Intent& intent : job->intents)
        if (!intent.terminal && intent.pickedIndex >= 0)
            indices.append(intent.pickedIndex);
    return indices;
}

void MangaVolumeTorrentDownloader::tearDown(Job* job, bool deleteFiles)
{
    // Idempotent guard: if this job is no longer the one registered under its
    // hash, a prior tearDown already handled it (e.g. a re-entrant engine signal).
    if (m_jobs.value(job->infoHash) != job)
        return;

    // Detach from every map FIRST. If m_engine->removeTorrent() synchronously
    // re-emits torrentError / torrentFinished (the real adapter can), the re-entrant
    // slot looks the job up, finds nothing, and returns — no double free.
    const QString hash = job->infoHash;
    for (const Intent& intent : job->intents)
        m_hashByVolume.remove(intent.volumeId);
    TransferJournal::instance().settle("volume-torrent:" + hash, deleteFiles ? "closed" : "completed");
    m_jobs.remove(hash);

    for (const auto& row : m_ledger.active())
        if (row.infoHash == hash) deleteFiles = false;
    if (m_engine)
        m_engine->removeTorrent(hash, deleteFiles && !job->replay);
    delete job;
}
