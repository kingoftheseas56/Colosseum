#include "ComicTorrentDownloader.h"

#include "ComicRequestLedger.h"
#include "ComicTorrentMagnet.h"
#include "TorrentResult.h"   // humanSize
#include "engine/ComicDownloader.h"
#include "engine/ComicEditionAssembler.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QJsonObject>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>

#include <QtConcurrentRun>

#include <utility>

namespace {
constexpr int kProgressThrottleMs = 500;
// Assembly-readiness poll: re-check the selected files' on-disk sizes every
// kAssembleReadyRetryMs until they match the manifest, up to kMaxAssembleReady
// Attempts (~30s). A real loopback flush lands in a frame or two; the ceiling
// only guards against a genuinely-never-arriving file, after which we assemble
// anyway so the extractor surfaces the real error instead of hanging.
constexpr int kAssembleReadyRetryMs = 120;
constexpr int kMaxAssembleReadyAttempts = 250;
}

using ComicEditionFileSelector::ComicPayloadKind;
using ComicEditionFileSelector::ComicSelectedFile;
using ComicEditionFileSelector::ComicSelectionFailure;

// ── Construction / teardown ─────────────────────────────────────────────────

ComicTorrentDownloader::ComicTorrentDownloader(IComicTorrentEngine* engine, QObject* parent)
    : ComicTorrentDownloader(engine, nullptr, QString(), QString(), QString(), parent)
{
}

ComicTorrentDownloader::ComicTorrentDownloader(IComicTorrentEngine* engine, ComicDownloader* ingestTarget,
                                               const QString& ledgerPath, const QString& saveRoot,
                                               const QString& stagingRoot, QObject* parent)
    : QObject(parent), m_engine(engine), m_ingestTarget(ingestTarget),
      m_packSaveRoot(saveRoot), m_stagingRoot(stagingRoot)
{
    if (m_engine) {
        connect(m_engine, &IComicTorrentEngine::metadataReady,
                this, &ComicTorrentDownloader::onMetadataReady);
        connect(m_engine, &IComicTorrentEngine::torrentProgress,
                this, &ComicTorrentDownloader::onEngineProgress);
        connect(m_engine, &IComicTorrentEngine::torrentFinished,
                this, &ComicTorrentDownloader::onEngineFinished);
        connect(m_engine, &IComicTorrentEngine::torrentError,
                this, &ComicTorrentDownloader::onEngineFailed);
        connect(m_engine, &IComicTorrentEngine::torrentAddFailed,
                this, &ComicTorrentDownloader::onEngineFailed);
    }
    if (!ledgerPath.isEmpty()) {
        m_ledger = new ComicRequestLedger(ledgerPath);
        m_ledger->load();
        if (m_ingestTarget) {
            connect(m_ingestTarget, &ComicDownloader::finished, this,
                    [this](const QString& id) {
                        if (m_ledger) m_ledger->setState(id, QStringLiteral("completed"));
                    });
            connect(m_ingestTarget, &ComicDownloader::failed, this,
                    [this](const QString& id, const QString&) {
                        if (m_ledger) m_ledger->setState(id, QStringLiteral("failed"));
                    });
        }
        replayPackActive();
    }
}

ComicTorrentDownloader::~ComicTorrentDownloader()
{
    for (const auto& cancel : std::as_const(m_assemblyCancels))
        if (cancel) cancel->store(true, std::memory_order_release);
    qDeleteAll(m_byHash);
    qDeleteAll(m_packJobs);
    delete m_ledger;
}

// ── Legacy single-archive path (COMPATIBILITY WRAPPER — unchanged behavior) ──

ComicTorrentDownloader::Job* ComicTorrentDownloader::jobForHash(const QString& infoHash) const
{
    return m_byHash.value(infoHash.toLower(), nullptr);
}

ComicTorrentDownloader::Job* ComicTorrentDownloader::jobForIssue(const QString& issueId) const
{
    return jobForHash(m_hashByIssue.value(issueId.trimmed()));
}

bool ComicTorrentDownloader::alive(Job* job) const
{
    return job && m_byHash.value(job->infoHash) == job;
}

void ComicTorrentDownloader::download(const QString& issueIdIn, const QString& infoHashIn,
                                      const QString& title, const QString& magnetUri)
{
    const QString issueId = issueIdIn.trimmed();
    const QString infoHash = infoHashIn.trimmed().toLower();
    if (issueId.isEmpty() || infoHash.size() != 40) {
        emit failed(issueId, QStringLiteral("bad issue id / infoHash"));
        return;
    }
    if (m_hashByIssue.contains(issueId)) return;
    if (m_byHash.contains(infoHash)) {
        emit failed(issueId, QStringLiteral("torrent already serves another comic"));
        return;
    }
    if (!m_engine) {
        emit failed(issueId, QStringLiteral("torrent engine unavailable"));
        return;
    }
    if (!m_engine->isRunning()) m_engine->start();

    auto* job = new Job;
    job->issueId = issueId;
    job->infoHash = infoHash;
    job->title = title;
    job->saveDir = dirFor(infoHash);
    m_byHash.insert(infoHash, job);
    m_hashByIssue.insert(issueId, infoHash);
    emit resolving(issueId);

    QDir().mkpath(job->saveDir);
    const QString added = m_engine->addMagnet(ComicTorrentMagnet::build(infoHash, magnetUri),
                                               job->saveDir, /*metadata only=*/true);
    if (added.isEmpty()) {
        failJob(job, QStringLiteral("engine rejected magnet"));
        return;
    }
    // Hybrid torrents may be requested by v1 BTIH while the engine reports its
    // canonical handle key from the v2 hash. Every engine signal uses the
    // returned key, so rebind immediately but retain the original save path.
    if (added != job->infoHash) {
        m_byHash.remove(job->infoHash);
        job->infoHash = added;
        m_byHash.insert(job->infoHash, job);
        m_hashByIssue.insert(issueId, job->infoHash);
    }
    const QJsonArray existing = m_engine->torrentFiles(added);
    if (!existing.isEmpty()) applyMetadata(job, existing);
}

void ComicTorrentDownloader::applyMetadata(Job* job, const QJsonArray& files)
{
    const QList<ManifestFile> manifest = BookTorrentMagnet::filesToManifest(files);
    const ComicArchiveDecision decision = ComicTorrentFilePicker::decide(job->title, manifest);
    if (decision.candidates.isEmpty()) {
        m_engine->removeTorrent(job->infoHash, true);
        failJob(job, QStringLiteral("this torrent has no CBR/CBZ/CB7/CBT file (%1 file(s))")
                         .arg(manifest.size()));
        return;
    }
    if (decision.requiresChoice) {
        // Ambiguous / multi-volume: pause, zero every priority, and wait for the
        // user to pick one archive. Nothing downloads until chooseFile() lands.
        m_engine->pauseTorrent(job->infoHash);
        m_engine->setFilePriorities(job->infoHash, QVector<int>(manifest.size(), 0));
        job->choosing = true;
        job->candidates = decision.candidates;
        job->manifestSize = manifest.size();
        qInfo() << "[ComicTorrentDownloader]" << job->issueId << "awaiting archive choice among"
                << decision.candidates.size() << "candidates";
        emit fileSelectionRequired(job->issueId, toVariantFiles(decision.candidates));
        return;
    }
    qint64 bytes = 0;
    for (const ManifestFile& file : manifest)
        if (file.idx == decision.selected.idx) bytes = file.length;
    applyPickedFile(job, decision.selected.idx, decision.selected.name, bytes,
                    manifest.size(), true);
}

void ComicTorrentDownloader::applyPickedFile(Job* job, int pickedIdx, const QString& name,
                                             qint64 bytes, int fileCount, bool automatic)
{
    const bool wasChoosing = job->choosing;
    job->pickedIdx = pickedIdx;
    job->fileName = name;
    job->fileName.replace(QLatin1Char('\\'), QLatin1Char('/'));
    job->totalBytes = bytes;
    job->picked = true;
    job->choosing = false;
    job->candidates.clear();
    m_engine->setFilePriorities(job->infoHash,
        BookTorrentMagnet::pickToPriorities(pickedIdx, fileCount));
    startPayload(job, wasChoosing);
    qInfo() << "[ComicTorrentDownloader]" << job->issueId << job->infoHash
            << (automatic ? "auto-picked" : "user-picked") << job->fileName
            << job->totalBytes << "bytes";
    emit fileSelected(job->issueId, job->fileName, automatic);
}

void ComicTorrentDownloader::startPayload(Job *job, bool resume)
{
    if (!DownloadQueue::instance().enterTorrent(job->admission, this,
            QStringLiteral("comic-torrent:") + job->issueId,
            [this, job, resume] { startPayload(job, resume); })) return;
    job->admission->hash = job->infoHash;
    if (!DownloadQueue::instance().reserve(job->admission, job->saveDir, job->totalBytes)) {
        const auto hash = job->infoHash;
        QTimer::singleShot(0, this, [this, hash, weak = std::weak_ptr(job->admission)] {
            if (!weak.expired()) onEngineFailed(hash, tr("There is not enough space for this comic."));
        });
        return;
    }
    if (resume) m_engine->resumeTorrent(job->infoHash);
    else m_engine->startTorrent(job->infoHash, {});
}

bool ComicTorrentDownloader::chooseFile(const QString& issueId, int fileIndex)
{
    Job* job = jobForIssue(issueId);
    if (!alive(job) || !job->choosing) return false;
    // Only an eligible comic archive index is accepted — never a non-comic file.
    const ComicArchiveCandidate* chosen = nullptr;
    for (const ComicArchiveCandidate& c : job->candidates)
        if (c.index == fileIndex) { chosen = &c; break; }
    if (!chosen) return false;
    const int idx = chosen->index;
    const QString name = chosen->name;
    const qint64 bytes = chosen->bytes;
    applyPickedFile(job, idx, name, bytes, job->manifestSize, false);
    return true;
}

QVariantList ComicTorrentDownloader::toVariantFiles(
    const QList<ComicArchiveCandidate>& candidates) const
{
    QVariantList out;
    out.reserve(candidates.size());
    for (const ComicArchiveCandidate& c : candidates) {
        out.append(QVariantMap{
            {QStringLiteral("index"), c.index},
            {QStringLiteral("name"), c.name},
            {QStringLiteral("extension"), c.extension},
            {QStringLiteral("sizeBytes"), QVariant::fromValue(c.bytes)},
            {QStringLiteral("sizeText"), humanSize(c.bytes)},
            {QStringLiteral("exactTitle"), c.exactTitle},
            {QStringLiteral("tokenCoverage"), c.tokenCoverage}
        });
    }
    return out;
}

void ComicTorrentDownloader::finalizeJob(Job* job)
{
    const QString path = job->saveDir + QLatin1Char('/') + job->fileName;
    if (!QFileInfo::exists(path)) {
        m_engine->removeTorrent(job->infoHash, true);
        failJob(job, QStringLiteral("finished but comic archive is missing: %1")
                         .arg(job->fileName));
        return;
    }
    m_engine->removeTorrent(job->infoHash, false);
    const QString issueId = job->issueId;
    m_hashByIssue.remove(issueId);
    m_byHash.remove(job->infoHash);
    TransferJournal::instance().settle("comic-torrent:" + issueId, "completed");
    delete job;
    emit finished(issueId, path);
}

void ComicTorrentDownloader::failJob(Job* job, const QString& reason)
{
    const QString issueId = job->issueId;
    qWarning() << "[ComicTorrentDownloader] FAILED" << issueId << reason;
    m_hashByIssue.remove(issueId);
    m_byHash.remove(job->infoHash);
    TransferJournal::instance().settle("comic-torrent:" + issueId, reason == "cancelled by user" ? "cancelled" : "failed");
    delete job;
    emit failed(issueId, reason);
}

bool ComicTorrentDownloader::cancel(const QString& issueId)
{
    Job* job = jobForIssue(issueId);
    if (!alive(job)) return false;
    if (m_engine) m_engine->removeTorrent(job->infoHash, true);
    failJob(job, QStringLiteral("cancelled by user"));
    return true;
}

QVariantMap ComicTorrentDownloader::statusOf(const QString& issueId) const
{
    QVariantMap status{{QStringLiteral("state"), QStringLiteral("none")},
                       {QStringLiteral("done"), 0.0},
                       {QStringLiteral("total"), 0.0}};
    if (Job* job = jobForIssue(issueId)) {
        status[QStringLiteral("state")] = job->choosing ? QStringLiteral("choosing")
                                        : job->admission && !job->admission->running ? QStringLiteral("queued")
                                        : job->picked   ? QStringLiteral("downloading")
                                                        : QStringLiteral("resolving");
        status[QStringLiteral("done")] = static_cast<double>(job->received);
        status[QStringLiteral("total")] = static_cast<double>(job->totalBytes);
    }
    return status;
}

QVariantList ComicTorrentDownloader::activeJobs() const
{
    QVariantList rows;
    for (Job* job : m_byHash) {
        rows.append(QVariantMap{
            {QStringLiteral("id"), job->issueId},
            {QStringLiteral("label"), job->title},
            {QStringLiteral("state"), job->choosing ? QStringLiteral("choosing")
                                    : job->admission && !job->admission->running ? QStringLiteral("queued")
                                    : job->picked   ? QStringLiteral("downloading")
                                                    : QStringLiteral("resolving")},
            {QStringLiteral("done"), static_cast<double>(job->received)},
            {QStringLiteral("total"), static_cast<double>(job->totalBytes)}
        });
    }
    for (const auto *pack : m_packJobs) {
        for (const auto &intent : pack->intents) {
            if (intent.terminal) continue;
            rows.append(QVariantMap{{"id", intent.editionId}, {"groupKey", pack->infoHash},
                {"groupUnit", "comic-pack"}, {"seriesId", intent.target.seriesId},
                {"seriesTitle", intent.target.seriesTitle}, {"label", intent.target.editionTitle},
                {"done", intent.received}, {"total", intent.fileSize},
                {"state", intent.awaitingChoice ? "choosing" : intent.assembling ? "assembling"
                    : pack->admission && !pack->admission->running ? "queued"
                    : pack->started ? "downloading" : "resolving"}});
        }
    }
    return rows;
}

QString ComicTorrentDownloader::baseDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/comics-torrent");
}

QString ComicTorrentDownloader::dirFor(const QString& infoHash) const
{
    return baseDir() + QLatin1Char('/') + infoHash.toLower();
}

// ── Edition pack transport (Task 9) ─────────────────────────────────────────

QString ComicTorrentDownloader::packSaveDirFor(const QString& infoHash) const
{
    return m_packSaveRoot + QLatin1Char('/') + infoHash.toLower();
}

QString ComicTorrentDownloader::reasonForFailure(ComicSelectionFailure failure)
{
    switch (failure) {
    case ComicSelectionFailure::TargetMissing:
        return QStringLiteral("this torrent has no file matching the edition");
    case ComicSelectionFailure::Ambiguous:
        return QStringLiteral("two files match this edition equally");
    case ComicSelectionFailure::CombinedOnly:
        return QStringLiteral("only a combined multi-edition archive covers this edition");
    case ComicSelectionFailure::IncompleteIssueSet:
        return QStringLiteral("the pack is missing required issues for this edition");
    case ComicSelectionFailure::UnsupportedPayload:
        return QStringLiteral("this torrent's payload type is not supported");
    case ComicSelectionFailure::None:
        break;
    }
    return QStringLiteral("could not isolate this edition");
}

QList<ComicEditionFileSelector::ManifestFile> ComicTorrentDownloader::toManifest(const QJsonArray& files)
{
    QList<ComicEditionFileSelector::ManifestFile> out;
    out.reserve(files.size());
    for (const QJsonValue& v : files) {
        const QJsonObject o = v.toObject();
        ComicEditionFileSelector::ManifestFile mf;
        mf.index = o.value(QStringLiteral("index")).toInt(-1);
        mf.path = o.value(QStringLiteral("name")).toString();
        mf.path.replace(QLatin1Char('\\'), QLatin1Char('/'));
        mf.bytes = static_cast<qint64>(o.value(QStringLiteral("size")).toDouble());
        out.append(mf);
    }
    return out;
}

QList<int> ComicTorrentDownloader::indicesOf(const ComicEditionFileSelector::ComicPayloadDecision& decision)
{
    QList<int> idx;
    idx.reserve(decision.files.size());
    for (const ComicSelectedFile& f : decision.files) idx.append(f.index);
    return idx;
}

void ComicTorrentDownloader::replayPackActive()
{
    if (!m_ledger) return;
    const QList<ComicEditionRequestRow> rows = m_ledger->active();
    for (const ComicEditionRequestRow& row : rows) {
        PackJob* job = m_packJobs.value(row.infoHash);
        if (!job) {
            job = new PackJob;
            job->infoHash = row.infoHash;
            job->magnetUri = row.magnetUri;
            job->saveDir = row.savePath.isEmpty() ? packSaveDirFor(row.infoHash) : row.savePath;
            m_packJobs.insert(row.infoHash, job);
        }
        EditionIntent intent;
        intent.editionId = row.editionId;
        intent.target.editionId = row.editionId;
        intent.target.seriesId = row.seriesId;
        intent.target.seriesTitle = row.seriesTitle;
        intent.target.editionTitle = row.editionTitle;
        intent.target.format = row.format;
        intent.target.ordinal = row.ordinal;
        intent.target.isbnDigits = row.isbnDigits;
        intent.target.collectedIssues = row.collectedIssues;
        // Restore the identity-SAFETY flags exactly as they were journaled. The
        // ledger now persists both, so a partially-parsed collected-issue set
        // (some issues parsed, but not all) stays collectedIssuesComplete=false
        // across a restart and is never promoted to auto-downloadable. The old
        // reconstruction (`!collectedIssues.isEmpty()`) silently turned any
        // non-empty partial parse into a "complete" set on replay.
        intent.target.collectedIssuesComplete = row.collectedIssuesComplete;
        intent.target.formatAmbiguous = row.formatAmbiguous;
        job->intents.append(intent);
        m_hashByEdition.insert(row.editionId, row.infoHash);
        m_ledger->setState(row.editionId, QStringLiteral("awaiting_metadata"));
    }
    // Same engine-lifecycle guard as downloadEdition() (see its comment) —
    // a restart that resumes an in-flight edition-pack row must start the
    // engine itself; nothing else is guaranteed to have done so first. Only
    // touched when there is actually something to replay (an idle app with
    // an empty ledger starts no engine, no network — untouched doctrine).
    if (m_engine && !m_packJobs.isEmpty() && !m_engine->isRunning()) m_engine->start();
    // Snapshot the jobs before mutating m_packJobs inside the loop (the
    // canonical-hash rebind below re-keys it) — iterating a QHash while
    // inserting/removing its own keys is unsafe.
    const QList<PackJob*> jobsToResume = m_packJobs.values();
    for (PackJob* job : jobsToResume) {
        QDir().mkpath(job->saveDir);
        if (!m_engine) continue;
        const QString added = m_engine->addMagnet(job->magnetUri, job->saveDir, /*paused=*/true);
        // Same hybrid v1/v2 canonical-hash rebind as downloadEdition() (see
        // its comment) — a replayed row's ledger-persisted infoHash can be
        // the v1 BTIH it was originally requested by, but every engine
        // signal from here on reports the canonical "best" hash.
        if (!added.isEmpty() && added != job->infoHash) {
            m_packJobs.remove(job->infoHash);
            job->infoHash = added;
            m_packJobs.insert(job->infoHash, job);
            for (const EditionIntent& intent : job->intents)
                m_hashByEdition.insert(intent.editionId, job->infoHash);
        }
    }
}

ComicTorrentDownloader::EditionIntent*
ComicTorrentDownloader::packIntentFor(PackJob* job, const QString& editionId) const
{
    for (EditionIntent& intent : job->intents)
        if (intent.editionId == editionId) return &intent;
    return nullptr;
}

void ComicTorrentDownloader::writePackLedgerRow(PackJob* job,
                                                const ComicEditionIdentity::ComicEditionTarget& target,
                                                const QString& state)
{
    if (!m_ledger) return;
    ComicEditionRequestRow row;
    row.editionId = target.editionId;
    row.infoHash = job->infoHash;
    row.magnetUri = job->magnetUri;
    row.seriesId = target.seriesId;
    row.seriesTitle = target.seriesTitle;
    row.editionTitle = target.editionTitle;
    row.format = target.format;
    row.ordinal = target.ordinal;
    row.isbnDigits = target.isbnDigits;
    row.collectedIssues = target.collectedIssues;
    // Persist the identity-safety flags so a restart re-derives the SAME
    // safe/unsafe verdict instead of guessing from collectedIssues alone.
    row.collectedIssuesComplete = target.collectedIssuesComplete;
    row.formatAmbiguous = target.formatAmbiguous;
    row.savePath = job->saveDir;
    row.pickedFileIndices = {};
    row.payloadKind = ComicPayloadKind::None;
    row.state = state;
    m_ledger->upsert(row);
}

void ComicTorrentDownloader::addPackIntent(PackJob* job,
                                           const ComicEditionIdentity::ComicEditionTarget& target,
                                           const QString& state)
{
    EditionIntent intent;
    intent.editionId = target.editionId;
    intent.target = target;
    intent.generation = ++m_nextIntentGeneration;
    job->intents.append(intent);
    m_hashByEdition.insert(target.editionId, job->infoHash);
    writePackLedgerRow(job, target, state);
}

void ComicTorrentDownloader::downloadEdition(const ComicEditionIdentity::ComicEditionTarget& targetIn,
                                             const QString& infoHashIn, const QString& magnetUri)
{
    ComicEditionIdentity::ComicEditionTarget target = targetIn;
    target.editionId = target.editionId.trimmed();
    const QString editionId = target.editionId;
    const QString hash = infoHashIn.trimmed().toLower();
    if (editionId.isEmpty() || hash.size() != 40) {
        emit failed(editionId, QStringLiteral("bad edition id / infoHash"));
        return;
    }
    if (m_hashByEdition.contains(editionId)) return;   // already live
    if (!m_engine) {
        emit failed(editionId, QStringLiteral("torrent engine unavailable"));
        return;
    }
    if (!m_ledger) {
        emit failed(editionId, QStringLiteral("edition transport unavailable"));
        return;
    }
    // The legacy single-archive path (download(), above) always guards its
    // addMagnet with this same check; the pack transport had silently
    // dropped it, so a session where a comics edition-pack was the FIRST
    // torrent request ever added a magnet to a session whose network
    // threads/alert loop had never started — the torrent sat inert forever
    // (no connection attempt, no metadata, no timeout, no error). Caught by
    // the real-engine DLTEST gate (Task 11): a fake-engine harness can never
    // exercise engine lifecycle bugs like this one.
    if (!m_engine->isRunning()) m_engine->start();

    PackJob* job = m_packJobs.value(hash);
    if (!job) {
        // Brand-new torrent: add PAUSED, journal the intent, and wait for
        // metadata before touching the payload.
        job = new PackJob;
        job->infoHash = hash;
        job->magnetUri = magnetUri;
        job->saveDir = packSaveDirFor(hash);
        m_packJobs.insert(hash, job);

        QDir().mkpath(job->saveDir);
        const QString added = m_engine->addMagnet(magnetUri, job->saveDir, /*paused=*/true);
        // Hybrid (v1+v2) torrents are requested by v1 BTIH but the engine's
        // OWN signals (metadataReady/torrentProgress/torrentFinished) always
        // report its "best" hash — v2 when both are present (TorrentEngine::
        // hashToHex() -> info_hashes().get_best()). Without this rebind,
        // every engine signal for a hybrid torrent silently misses
        // m_packJobs under the wrong key and the job sits in
        // awaiting_metadata forever — no error, no timeout, nothing arrives.
        // Mirrors the legacy download() path's identical rebind above in
        // this file. Caught by the real-engine DLTEST gate (Task 11): the
        // fake-engine unit harness never constructs a real hybrid
        // torrent_handle, so it could never exercise this.
        if (!added.isEmpty() && added != job->infoHash) {
            m_packJobs.remove(job->infoHash);
            job->infoHash = added;
            m_packJobs.insert(job->infoHash, job);
        }
        addPackIntent(job, target, QStringLiteral("awaiting_metadata"));
        emit resolving(editionId);

        // Mirror the legacy path: if the engine already holds metadata (e.g. a
        // re-add of a live torrent) resolve immediately instead of waiting.
        const QJsonArray existing = m_engine->torrentFiles(job->infoHash);
        if (!existing.isEmpty()) {
            job->metadataKnown = true;
            job->files = existing;
            resolvePackJob(job, job->payloadFinished);
        }
        return;
    }

    // Existing torrent: join it, grow the union. Never re-add the magnet. A
    // prior request for this edition may have gone terminal — revive that
    // same intent in place rather than appending a duplicate.
    if (EditionIntent* existing = packIntentFor(job, editionId)) {
        if (!existing->terminal) return;   // already live on this job
        EditionIntent fresh;
        fresh.editionId = editionId;
        fresh.target = target;
        fresh.generation = ++m_nextIntentGeneration;
        *existing = fresh;
        m_hashByEdition.insert(editionId, job->infoHash);
        writePackLedgerRow(job, target, QStringLiteral("awaiting_metadata"));
        emit resolving(editionId);
        if (job->metadataKnown) resolvePackJob(job, job->payloadFinished);
        return;
    }

    addPackIntent(job, target, QStringLiteral("awaiting_metadata"));
    emit resolving(editionId);
    if (job->metadataKnown) resolvePackJob(job, job->payloadFinished);
}

// ── Resolve every live, unresolved intent against known metadata, union the
// live selections into one priority vector, then start the payload. Intents
// already resolved on a prior pass are left untouched. When the job's payload
// has ALREADY finished (a later edition joining an already-downloaded pack),
// any intent that resolves safely on THIS pass assembles immediately instead
// of waiting for another torrentFinished — libtorrent fires that signal once.
void ComicTorrentDownloader::resolvePackJob(PackJob* job, bool payloadAlreadyFinished)
{
    const QList<ComicEditionFileSelector::ManifestFile> manifest = toManifest(job->files);
    QList<EditionIntent*> justResolvedLive;

    for (EditionIntent& intent : job->intents) {
        if (intent.terminal) continue;
        if (!intent.resolved) {
            intent.decision = ComicEditionFileSelector::select(intent.target, manifest);
            intent.resolved = true;
            if (intent.decision.failure == ComicSelectionFailure::None) {
                intent.awaitingChoice = false;
                qint64 sum = 0;
                for (const ComicSelectedFile& f : intent.decision.files) sum += f.bytes;
                intent.fileSize = sum;
                if (m_ledger) {
                    m_ledger->setSelection(intent.editionId, indicesOf(intent.decision), intent.decision.kind);
                    m_ledger->setState(intent.editionId, QStringLiteral("downloading"));
                }
                justResolvedLive << &intent;
            } else if (intent.decision.failure == ComicSelectionFailure::TargetMissing
                    || intent.decision.failure == ComicSelectionFailure::UnsupportedPayload) {
                intent.terminal = true;
                if (m_ledger) m_ledger->setState(intent.editionId, QStringLiteral("failed"));
                m_hashByEdition.remove(intent.editionId);
                emit failed(intent.editionId, reasonForFailure(intent.decision.failure));
                continue;
            } else {
                // Ambiguous / CombinedOnly / IncompleteIssueSet: zero priority,
                // await chooseFiles()/confirmCombined() — never auto-download.
                intent.awaitingChoice = true;
                emitTypedSelection(intent);
                continue;
            }
        }
    }

    if (!hasLivePackIntent(job)) {
        maybeTearDownPackJob(job);
        return;
    }

    reapplyPackPriorities(job);

    if (payloadAlreadyFinished) {
        // Snapshot edition ids first — tryAssembleWhenReady() may re-key/tear
        // down m_packJobs, invalidating the justResolvedLive pointers.
        const QString hash = job->infoHash;
        QStringList editionIds;
        for (EditionIntent* intent : justResolvedLive)
            if (!intent->terminal && !intent->awaitingChoice)
                editionIds << intent->editionId;
        for (const QString& editionId : editionIds) {
            if (PackJob* current = m_packJobs.value(hash)) {
                if (EditionIntent* currentIntent = packIntentFor(current, editionId))
                    tryAssembleWhenReady(hash, editionId, currentIntent->generation, 0);
            }
        }
        if (PackJob* stillThere = m_packJobs.value(hash)) maybeTearDownPackJob(stillThere);
    }
}

void ComicTorrentDownloader::emitTypedSelection(const EditionIntent& intent)
{
    switch (intent.decision.failure) {
    case ComicSelectionFailure::Ambiguous:
        emit fileSelectionRequired(intent.editionId, intent.decision.manualCandidates);
        break;
    case ComicSelectionFailure::CombinedOnly: {
        QVariantList files;
        for (const ComicSelectedFile& f : intent.decision.files) {
            files.append(QVariantMap{
                {QStringLiteral("index"), f.index},
                {QStringLiteral("path"), f.path},
                {QStringLiteral("bytes"), QVariant::fromValue(f.bytes)}
            });
        }
        emit combinedArchiveConfirmationRequired(intent.editionId, files);
        break;
    }
    case ComicSelectionFailure::IncompleteIssueSet:
        emit incompleteIssueSetDetected(intent.editionId, intent.decision.missingIssues);
        break;
    default:
        break;
    }
}

void ComicTorrentDownloader::reapplyPackPriorities(PackJob* job)
{
    if (!m_engine || !job->metadataKnown) return;
    QList<ComicEditionFileSelector::ComicPayloadDecision> live;
    for (const EditionIntent& intent : job->intents)
        if (!intent.terminal && !intent.awaitingChoice && intent.resolved
            && intent.decision.failure == ComicSelectionFailure::None)
            live << intent.decision;
    const QVector<int> priorities = ComicEditionFileSelector::unionPriorities(live, job->files.size());
    m_engine->setFilePriorities(job->infoHash, priorities);
    if (live.isEmpty() || job->payloadFinished) {
        if (job->admission && job->admission->running && !job->payloadFinished)
            m_engine->pauseTorrent(job->infoHash);
        job->admission.reset();
    } else if ((!job->admission || !job->admission->running) &&
               DownloadQueue::instance().enterTorrent(job->admission, this,
                   QStringLiteral("comic-pack:") + job->infoHash,
                   [this, job] { reapplyPackPriorities(job); })) {
        job->admission->hash = job->infoHash;
        qint64 remaining = 0;
        for (int i = 0; i < priorities.size(); ++i) {
            if (!priorities[i]) continue;
            const auto file = job->files.at(i).toObject();
            const auto bytes = file.value("size").toInteger();
            if (bytes > 0) remaining += qint64(bytes * (1. - qBound(0., file.value("progress").toDouble(), 1.)));
        }
        if (!DownloadQueue::instance().reserve(job->admission, job->saveDir, remaining)) {
            QTimer::singleShot(0, this, [this, hash = job->infoHash, weak = std::weak_ptr(job->admission)] {
                if (!weak.expired()) onEngineFailed(hash, tr("There is not enough space for this edition."));
            });
            return;
        }
        if (job->started) {
            m_engine->resumeTorrent(job->infoHash);
        } else {
            job->started = true;
            m_engine->startTorrent(job->infoHash, job->saveDir);
        }
    }
}

// Starts assembly on a worker. The worker receives only value-copied request
// data plus an atomic cancellation flag; it never reads or mutates PackJob,
// EditionIntent, the ledger, or the ingest target. The watcher completion
// callback is the sole owner-thread publication/state transition point.
void ComicTorrentDownloader::assembleAndPublish(PackJob* job, EditionIntent& intent,
                                                 quint64 generation)
{
    intent.assemblyWorkerStarted = true;
    if (m_ledger) m_ledger->setState(intent.editionId, QStringLiteral("assembling"));

    ComicAssembleRequest req;
    req.editionId = intent.editionId;
    req.jobRoot = job->saveDir;
    req.kind = intent.decision.kind;
    req.files = intent.decision.files;
    // A revived edition must never share the deterministic
    // <editionId>.staging path with its prior generation. Keeping the
    // generation in the root makes stale-worker cleanup disjoint from a newer
    // publication, even when both workers overlap.
    req.stagingRoot = QDir(m_stagingRoot).filePath(
        QStringLiteral("generation-%1").arg(generation));

    const QString editionId = intent.editionId;
    const QString infoHash = job->infoHash;
    const ComicEditionFileSelector::ComicPayloadKind payloadKind = intent.decision.kind;
    const QString editionTitle = intent.target.editionTitle;
    const QString seriesId = intent.target.seriesId;
    const QString seriesTitle = intent.target.seriesTitle;
    const auto cancel = std::make_shared<std::atomic_bool>(false);
    m_assemblyCancels.insert(editionId, cancel);

    auto* watcher = new QFutureWatcher<ComicEditionAssembler::Result>(this);
    connect(watcher, &QFutureWatcher<ComicEditionAssembler::Result>::finished, this,
            [this, watcher, editionId, infoHash, payloadKind, editionTitle, seriesId,
         seriesTitle, generation, cancel]() {
            const ComicEditionAssembler::Result result = watcher->result();
            watcher->deleteLater();

            const auto currentCancel = m_assemblyCancels.value(editionId);
            if (currentCancel == cancel) m_assemblyCancels.remove(editionId);

            PackJob* currentJob = m_packJobs.value(infoHash);
            EditionIntent* currentIntent = currentJob
                ? packIntentFor(currentJob, editionId) : nullptr;
            const bool stale = cancel->load(std::memory_order_acquire)
                || currentCancel != cancel
                || !currentIntent || currentIntent->generation != generation
                || currentIntent->terminal;
            if (stale) {
                // A cancelled/superseded worker may finish after its job has
                // been torn down or the same edition has been re-requested.
                // Never let its staging directory leak or publish into the
                // newer intent.
                if (!result.stagingDir.isEmpty()) QDir(result.stagingDir).removeRecursively();
                return;
            }

            currentIntent->terminal = true;
            m_hashByEdition.remove(editionId);
            if (!result.ok) {
                if (m_ledger) m_ledger->setState(editionId, QStringLiteral("failed"));
                emit failed(editionId, result.error);
                maybeTearDownPackJob(currentJob);
                return;
            }

            currentJob->anySuccess = true;
            if (m_ledger) m_ledger->setState(editionId, QStringLiteral("publishing"));
            if (m_ingestTarget) {
                // A confirmed CombinedWholeArchive publishes under its own
                // release title, never falsely as the requested edition.
                const QString label = publishLabel(payloadKind, editionTitle,
                                                   currentIntent->decision.files);
                m_ingestTarget->ingestAssembledEdition(editionId, seriesId, seriesTitle,
                    label, result.stagingDir, result.orderedFiles, result.groups);
            } else if (m_ledger) {
                m_ledger->setState(editionId, QStringLiteral("completed"));
            }
            maybeTearDownPackJob(currentJob);
        }, Qt::QueuedConnection);

    watcher->setFuture(QtConcurrent::run([req, cancel]() {
        return ComicEditionAssembler::assembleDetached(req, cancel);
    }));
}

// Classify the selected files' on-disk state. Mirrors the assembler's own path
// join (cleanPath(jobRoot + '/' + rel)) so the readiness check and the
// extraction target are the same file. A missing file short-circuits to Missing
// (a genuine error, not the flush race); an existing-but-short file yields
// Flushing (the race to wait out); all-present-and-full yields Ready.
ComicTorrentDownloader::DiskReadiness ComicTorrentDownloader::diskReadiness(
    const QString& saveDir,
    const QList<ComicEditionFileSelector::ComicSelectedFile>& files)
{
    bool anyFlushing = false;
    for (const ComicEditionFileSelector::ComicSelectedFile& f : files) {
        const QString abs = QDir::cleanPath(saveDir + QLatin1Char('/') + f.path);
        const QFileInfo fi(abs);
        if (!fi.exists() || !fi.isFile()) return DiskReadiness::Missing;
        if (f.bytes > 0 && fi.size() < f.bytes) anyFlushing = true;
    }
    return anyFlushing ? DiskReadiness::Flushing : DiskReadiness::Ready;
}

// Assemble as soon as the selected files are fully on disk; while any is still
// flushing (exists but short), re-check on a short timer. Re-looks-up the
// job/intent by id every call (never holds a pointer across the timer) so a
// teardown/rebind in between is safe.
void ComicTorrentDownloader::tryAssembleWhenReady(const QString& infoHash,
                                                  const QString& editionId,
                                                  quint64 generation, int attempt)
{
    PackJob* job = m_packJobs.value(infoHash);
    if (!job) return;                                   // torn down meanwhile
    EditionIntent* intent = packIntentFor(job, editionId);
    if (!intent || intent->generation != generation || intent->terminal
        || intent->awaitingChoice || intent->assembling || !intent->resolved) return;
    if (intent->decision.failure != ComicSelectionFailure::None) return;

    intent->assembling = true;

    // Even the readiness probe is filesystem work. Snapshot only value data
    // before dispatching it, then re-look-up the job/intent in the queued
    // completion callback because cancellation or teardown may race it.
    const QString saveDir = job->saveDir;
    const QList<ComicSelectedFile> files = intent->decision.files;
    QtConcurrent::run([saveDir, files]() {
        return diskReadiness(saveDir, files);
    }).then(this, [this, infoHash, editionId, generation, attempt](DiskReadiness readiness) {
        PackJob* currentJob = m_packJobs.value(infoHash);
        EditionIntent* currentIntent = currentJob
            ? packIntentFor(currentJob, editionId) : nullptr;
        if (!currentJob || !currentIntent) return;
        if (currentIntent->generation != generation) return;
        if (currentIntent->terminal
            || currentIntent->awaitingChoice
            || !currentIntent->resolved
            || currentIntent->decision.failure != ComicSelectionFailure::None) {
            currentIntent->assembling = false;
            return;
        }

        if (readiness == DiskReadiness::Flushing && attempt < kMaxAssembleReadyAttempts) {
            // This readiness pass is complete; allow the next timer pass
            // to dispatch a fresh filesystem probe instead of treating it
            // as a duplicate assembly.
            currentIntent->assembling = false;
            QTimer::singleShot(kAssembleReadyRetryMs, this,
                [this, infoHash, editionId, generation, attempt]() {
                    tryAssembleWhenReady(infoHash, editionId, generation, attempt + 1);
                });
            return;
        }
        if (readiness == DiskReadiness::Flushing) {
            qWarning() << "[ComicTorrentDownloader]" << editionId << "assembling after"
                       << attempt << "readiness retries with files still short — the"
                       << "extractor will surface any real error";
        }
        // Ready (success), Missing (assembler fails cleanly), or
        // Flushing-exhausted.
        assembleAndPublish(currentJob, *currentIntent, generation);
        maybeTearDownPackJob(currentJob);
    });

}

QString ComicTorrentDownloader::publishLabel(
    ComicEditionFileSelector::ComicPayloadKind kind, const QString& editionTitle,
    const QList<ComicEditionFileSelector::ComicSelectedFile>& files)
{
    if (kind == ComicEditionFileSelector::ComicPayloadKind::CombinedWholeArchive
        && !files.isEmpty()) {
        const QString release = QFileInfo(files.first().path).completeBaseName().trimmed();
        if (!release.isEmpty()) return release;
    }
    return editionTitle;
}

bool ComicTorrentDownloader::cancelEdition(const QString& editionId)
{
    PackJob* job = m_packJobs.value(m_hashByEdition.value(editionId));
    if (!job) return false;
    EditionIntent* intent = packIntentFor(job, editionId);
    if (!intent || intent->terminal) return false;

    if (const auto cancel = m_assemblyCancels.value(editionId))
        cancel->store(true, std::memory_order_release);
    intent->terminal = true;
    if (m_ledger) m_ledger->setState(editionId, QStringLiteral("cancelled"));
    m_hashByEdition.remove(editionId);

    if (hasLivePackIntent(job)) {
        // Other editions still ride this torrent — stop only the cancelled
        // file(s) by re-narrowing the priority union to the survivors.
        reapplyPackPriorities(job);
        return true;
    }
    // Last live intent cancelled — tear the torrent down (unless an earlier
    // intent already succeeded, in which case the job stays resident).
    maybeTearDownPackJob(job);
    return true;
}

bool ComicTorrentDownloader::chooseFiles(const QString& editionId, const QList<int>& indices)
{
    PackJob* job = m_packJobs.value(m_hashByEdition.value(editionId));
    if (!job) return false;
    EditionIntent* intent = packIntentFor(job, editionId);
    if (!intent || !intent->awaitingChoice) return false;
    if (intent->decision.failure != ComicSelectionFailure::Ambiguous) return false;
    if (indices.isEmpty()) return false;

    QSet<int> allowed;
    for (const QVariant& c : intent->decision.manualCandidates)
        allowed.insert(c.toMap().value(QStringLiteral("index")).toInt());

    const QList<ComicEditionFileSelector::ManifestFile> manifest = toManifest(job->files);
    QList<ComicSelectedFile> chosen;
    for (int idx : indices) {
        if (!allowed.contains(idx)) return false;
        ComicSelectedFile f;
        f.index = idx;
        f.order = chosen.size();
        for (const ComicEditionFileSelector::ManifestFile& mf : manifest) {
            if (mf.index == idx) { f.path = mf.path; f.bytes = mf.bytes; break; }
        }
        chosen.append(f);
    }
    if (chosen.isEmpty()) return false;

    intent->decision.kind = chosen.size() > 1 ? ComicPayloadKind::IssueArchiveSet
                                              : ComicPayloadKind::SingleArchive;
    intent->decision.failure = ComicSelectionFailure::None;
    intent->decision.files = chosen;
    intent->awaitingChoice = false;
    qint64 sum = 0;
    for (const ComicSelectedFile& f : chosen) sum += f.bytes;
    intent->fileSize = sum;

    if (m_ledger) {
        m_ledger->setSelection(editionId, indicesOf(intent->decision), intent->decision.kind);
        m_ledger->setState(editionId, QStringLiteral("downloading"));
    }
    reapplyPackPriorities(job);
    // If the payload already finished, the user's choice arrived right at (or
    // after) completion — gate assembly on the chosen files being flushed.
    if (job->payloadFinished)
        tryAssembleWhenReady(job->infoHash, editionId, intent->generation, 0);
    return true;
}

bool ComicTorrentDownloader::confirmCombined(const QString& editionId)
{
    PackJob* job = m_packJobs.value(m_hashByEdition.value(editionId));
    if (!job) return false;
    EditionIntent* intent = packIntentFor(job, editionId);
    if (!intent || !intent->awaitingChoice) return false;
    if (intent->decision.failure != ComicSelectionFailure::CombinedOnly) return false;

    intent->decision.failure = ComicSelectionFailure::None;
    intent->awaitingChoice = false;
    qint64 sum = 0;
    for (const ComicSelectedFile& f : intent->decision.files) sum += f.bytes;
    intent->fileSize = sum;

    if (m_ledger) {
        m_ledger->setSelection(editionId, indicesOf(intent->decision), intent->decision.kind);
        m_ledger->setState(editionId, QStringLiteral("downloading"));
    }
    reapplyPackPriorities(job);
    // If the payload already finished, the user's choice arrived right at (or
    // after) completion — gate assembly on the chosen files being flushed.
    if (job->payloadFinished)
        tryAssembleWhenReady(job->infoHash, editionId, intent->generation, 0);
    return true;
}

QVariantMap ComicTorrentDownloader::statusOfEdition(const QString& editionId) const
{
    QVariantMap status{{QStringLiteral("state"), QStringLiteral("none")},
                       {QStringLiteral("done"), 0.0},
                       {QStringLiteral("total"), 0.0}};
    const QString hash = m_hashByEdition.value(editionId);
    if (PackJob* job = m_packJobs.value(hash)) {
        for (const EditionIntent& intent : job->intents) {
            if (intent.editionId != editionId || intent.terminal) continue;
            const bool downloading = job->metadataKnown && intent.resolved && !intent.awaitingChoice
                && intent.decision.failure == ComicSelectionFailure::None;
            status[QStringLiteral("state")] = intent.assemblyWorkerStarted ? QStringLiteral("assembling")
                                             : intent.awaitingChoice ? QStringLiteral("choosing")
                                             : job->admission && !job->admission->running ? QStringLiteral("queued")
                                             : downloading           ? QStringLiteral("downloading")
                                                                      : QStringLiteral("resolving");
            status[QStringLiteral("done")] = static_cast<double>(intent.received);
            status[QStringLiteral("total")] = static_cast<double>(intent.fileSize);
            return status;
        }
    }
    // No live intent in memory — fall back to the journal so a terminal or
    // restart-restored outcome survives.
    if (m_ledger) {
        for (const ComicEditionRequestRow& row : m_ledger->all()) {
            if (row.editionId == editionId) {
                status[QStringLiteral("state")] = row.state;
                break;
            }
        }
    }
    return status;
}

bool ComicTorrentDownloader::hasLivePackIntent(const PackJob* job) const
{
    for (const EditionIntent& intent : job->intents)
        if (!intent.terminal) return true;
    return false;
}

void ComicTorrentDownloader::maybeTearDownPackJob(PackJob* job)
{
    if (hasLivePackIntent(job)) return;
    job->admission.reset();
    if (job->anySuccess) return;   // stays resident — see header comment
    tearDownPackJob(job, /*deleteFiles=*/true);
}

void ComicTorrentDownloader::tearDownPackJob(PackJob* job, bool deleteFiles)
{
    // Idempotent guard: if this job is no longer the one registered under its
    // hash, a prior tearDown already handled it.
    if (m_packJobs.value(job->infoHash) != job) return;

    const QString hash = job->infoHash;
    for (const EditionIntent& intent : job->intents)
        m_hashByEdition.remove(intent.editionId);
    TransferJournal::instance().settle("comic-pack:" + hash, job->anySuccess ? "completed" : "closed");
    m_packJobs.remove(hash);

    if (m_engine) m_engine->removeTorrent(hash, deleteFiles);
    delete job;
}

// ── Unified engine dispatch (both subsystems share one engine signal set) ──

void ComicTorrentDownloader::onMetadataReady(const QString& infoHash, const QString&,
                                             qint64, const QJsonArray& files)
{
    if (Job* job = jobForHash(infoHash)) {
        if (alive(job) && !job->picked) applyMetadata(job, files);
        return;
    }
    if (PackJob* job = m_packJobs.value(infoHash.toLower())) {
        job->metadataKnown = true;
        job->files = files;
        resolvePackJob(job, /*payloadAlreadyFinished=*/false);
    }
}

void ComicTorrentDownloader::onEngineProgress(const QString& infoHash, float fraction,
                                              int, int, int, int)
{
    if (Job* job = jobForHash(infoHash)) {
        if (alive(job) && job->picked && job->totalBytes > 0) {
            job->received = static_cast<qint64>(fraction * static_cast<float>(job->totalBytes));
            if (job->admission) job->admission->reserved = qMax<qint64>(0, job->totalBytes - job->received);
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            if (job->lastProgressEmit == 0 || now - job->lastProgressEmit >= kProgressThrottleMs) {
                job->lastProgressEmit = now;
                emit progress(job->issueId, static_cast<double>(job->received),
                              static_cast<double>(job->totalBytes));
            }
        }
        return;
    }
    if (PackJob* job = m_packJobs.value(infoHash.toLower())) {
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        for (EditionIntent& intent : job->intents) {
            if (intent.terminal || intent.awaitingChoice || !intent.resolved) continue;
            if (intent.decision.failure != ComicSelectionFailure::None) continue;
            if (intent.fileSize <= 0) continue;
            intent.received = static_cast<qint64>(fraction * static_cast<float>(intent.fileSize));
            if (intent.lastProgressEmit == 0 || now - intent.lastProgressEmit >= kProgressThrottleMs) {
                intent.lastProgressEmit = now;
                emit progress(intent.editionId, static_cast<double>(intent.received),
                              static_cast<double>(intent.fileSize));
            }
        }
    }
}

void ComicTorrentDownloader::onEngineFinished(const QString& infoHash)
{
    if (Job* job = jobForHash(infoHash)) {
        if (alive(job) && job->picked) finalizeJob(job);
        return;
    }
    if (PackJob* job = m_packJobs.value(infoHash.toLower())) {
        job->payloadFinished = true;
        job->admission.reset();
        // Snapshot the assemblable edition ids first: tryAssembleWhenReady()
        // may tear the job down, so iterating job->intents across the calls is
        // unsafe. Each intent assembles once its own files are flushed.
        const QString hash = infoHash.toLower();
        QStringList editionIds;
        for (const EditionIntent& intent : job->intents) {
            if (intent.terminal || intent.awaitingChoice || !intent.resolved) continue;
            if (intent.decision.failure != ComicSelectionFailure::None) continue;
            editionIds << intent.editionId;
        }
        for (const QString& editionId : editionIds) {
            if (EditionIntent* currentIntent = packIntentFor(job, editionId))
                tryAssembleWhenReady(hash, editionId, currentIntent->generation, 0);
        }
        // Handles the no-assemblable-intent case (e.g. all already terminal):
        // clean up a fully-dead job. No-ops while any intent is still live or
        // pending a readiness retry.
        if (PackJob* stillThere = m_packJobs.value(hash)) maybeTearDownPackJob(stillThere);
    }
}

void ComicTorrentDownloader::onEngineFailed(const QString& infoHash, const QString& message)
{
    if (Job* job = jobForHash(infoHash)) {
        if (alive(job)) {
            m_engine->removeTorrent(infoHash, true);
            failJob(job, message.isEmpty() ? QStringLiteral("engine error") : message);
        }
        return;
    }
    if (PackJob* job = m_packJobs.value(infoHash.toLower())) {
        const QString reason = message.isEmpty() ? QStringLiteral("engine error") : message;
        for (EditionIntent& intent : job->intents) {
            if (intent.terminal) continue;
            if (const auto cancel = m_assemblyCancels.value(intent.editionId))
                cancel->store(true, std::memory_order_release);
            intent.terminal = true;
            if (m_ledger) m_ledger->setState(intent.editionId, QStringLiteral("failed"));
            m_hashByEdition.remove(intent.editionId);
            emit failed(intent.editionId, reason);
        }
        tearDownPackJob(job, /*deleteFiles=*/true);
    }
}
