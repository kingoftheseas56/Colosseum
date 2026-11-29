#include "VaultShelfEnrichment.h"

#include "VaultConfig.h"
#include "VaultEnricher.h"
#include "VaultKit.h"
#include "VaultTrace.h"
#include "player/MediaAdmissionProbe.h"

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QSet>
#include <QtConcurrentRun>
#include <optional>

namespace {

using FileRow = VaultIndex::FileRow;

bool isBook(const FileRow& row)
{
    return row.kind == QLatin1String("book");
}

bool needsWork(const FileRow& row)
{
    if (row.id.isEmpty() || row.away)
        return false;
    if (isBook(row)) {
        return row.errorState.isEmpty() && row.path.endsWith(QLatin1String(".epub"), Qt::CaseInsensitive)
            && (row.metadataSource.isEmpty()
                || (row.embeddedTitle.isEmpty() && row.identitySource == QLatin1String("EPUB")
                    && row.identityId.startsWith(QLatin1String("epub:vault:"))
                    && row.identityState != QLatin1String("manual") && !row.identitySuppressed));
    }
    return row.kind == QLatin1String("video") && row.errorState != QLatin1String("rejected")
        && (row.admissionVerdict.isEmpty() || (row.coverRef.isEmpty() && row.subtreePath != row.path));
}

bool sameFile(const FileRow& left, const FileRow& right)
{
    return left.id == right.id && left.path == right.path && left.rootPath == right.rootPath
        && left.subtreePath == right.subtreePath && left.groupKey == right.groupKey
        && left.kind == right.kind && left.size == right.size && left.mtimeMs == right.mtimeMs;
}

bool stillOnDisk(const FileRow& row)
{
    const QFileInfo info(row.path);
    return info.isFile() && info.size() == row.size
        && info.lastModified().toMSecsSinceEpoch() == row.mtimeMs;
}

struct Result {
    FileRow file;
    std::optional<VaultEnricher::BookFacts> book;
    std::optional<MediaAdmissionProbe::Result> admission;
    QString localPoster;
    qint64 probeMs = 0;
};

bool merge(FileRow& current, const Result& result)
{
    if (!sameFile(current, result.file) || !needsWork(current))
        return false;
    if (result.book) {
        current.format = QStringLiteral("epub");
        VaultEnricher::applyBookFacts(current, *result.book);
        return true;
    }
    bool changed = false;
    if (result.admission && current.admissionVerdict.isEmpty()) {
        const auto& admission = *result.admission;
        switch (admission.verdict) {
        case MediaAdmissionProbe::Verdict::Admitted:
            current.admissionVerdict = QStringLiteral("Admitted");
            break;
        case MediaAdmissionProbe::Verdict::RejectedNoVideo:
            current.admissionVerdict = QStringLiteral("RejectedNoVideo");
            break;
        case MediaAdmissionProbe::Verdict::RejectedError:
            current.admissionVerdict = QStringLiteral("RejectedError");
            break;
        case MediaAdmissionProbe::Verdict::RejectedTimeout:
            current.admissionVerdict = QStringLiteral("RejectedTimeout");
            break;
        }
        current.admissionDetail = admission.detail;
        if (admission.verdict != MediaAdmissionProbe::Verdict::Admitted) {
            current.errorState = QStringLiteral("rejected");
            current.errorDetail = admission.detail;
        }
        changed = true;
    }
    if (current.admissionVerdict == QLatin1String("Admitted") && current.coverRef.isEmpty()
        && !result.localPoster.isEmpty()) {
        current.coverRef = result.localPoster;
        changed = true;
    }
    return changed;
}
}

VaultShelfEnrichment::VaultShelfEnrichment(VaultIndex* index, VaultConfig* config, QObject* parent)
    : QObject(parent), m_index(index), m_config(config)
{
    m_timer.setSingleShot(true);
    m_timer.setInterval(180);
    connect(&m_timer, &QTimer::timeout, this, &VaultShelfEnrichment::runBatch);
    connect(index, &VaultIndex::personalPathsPrepared, this, [this](bool success) {
        if (success) refresh();
    });
}

VaultShelfEnrichment::~VaultShelfEnrichment()
{
    stop();
}

bool VaultShelfEnrichment::busy() const
{
    return m_cancel || !m_pending.isEmpty();
}

void VaultShelfEnrichment::pause()
{
    m_timer.stop();
    if (m_cancel) m_cancel->cancel();
    m_pending.clear();
    m_attempted.clear();
    m_inFlight.clear();
    m_books.clear();
    m_videos.clear();
}

void VaultShelfEnrichment::stop()
{
    m_stopped = true;
    pause();
}

void VaultShelfEnrichment::refresh()
{
    if (m_stopped || m_index->isPreparingPersonalPaths())
        return;
    enqueue(m_index->rowsForKind(QStringLiteral("book")));
    const auto videos = m_index->rowsForKind(QStringLiteral("video"));
    enqueue(videos);
    if (!busy()) emit drained();
}

void VaultShelfEnrichment::enqueue(const QList<FileRow>& rows)
{
    if (m_stopped || m_index->isPreparingPersonalPaths())
        return;
    for (const auto& row : rows)
        queueRow(row, m_priority.contains(row.groupKey));
    schedule();
}

void VaultShelfEnrichment::queueRow(const FileRow& row, bool priority)
{
    if (!needsWork(row))
        return;
    const auto attempted = m_attempted.constFind(row.id);
    if (attempted != m_attempted.cend() && sameFile(*attempted, row))
        return;
    if (m_inFlight.contains(row.id) && sameFile(m_inFlight.value(row.id), row))
        return;
    const auto queued = m_pending.constFind(row.id);
    bool alreadyQueued = queued != m_pending.cend();
    if (alreadyQueued && isBook(*queued) != isBook(row)) {
        auto& previous = isBook(*queued) ? m_books : m_videos;
        previous.removeAll(row.id);
        alreadyQueued = false;
    }
    m_pending.insert(row.id, row);
    auto& queue = isBook(row) ? m_books : m_videos;
    if (priority) {
        queue.removeAll(row.id);
        queue.prepend(row.id);
    } else if (!alreadyQueued) {
        queue.enqueue(row.id);
    }
}

void VaultShelfEnrichment::prioritize(const QStringList& groupKeys)
{
    if (m_stopped || m_index->isPreparingPersonalPaths())
        return;
    const auto keys = groupKeys.mid(0, 20);
    if (m_priority == keys)
        return;
    m_priority = keys;
    for (auto key = keys.crbegin(); key != keys.crend(); ++key) {
        const auto rows = m_index->rowsForGroup(*key);
        for (auto row = rows.crbegin(); row != rows.crend(); ++row)
            queueRow(*row, true);
    }
    schedule();
}

void VaultShelfEnrichment::schedule()
{
    if (!m_stopped && !m_cancel && !m_pending.isEmpty() && !m_timer.isActive())
        m_timer.start();
}

void VaultShelfEnrichment::runBatch()
{
    if (m_stopped || m_index->isPreparingPersonalPaths() || m_cancel)
        return;
    const bool books = !m_books.isEmpty() && (m_preferBooks || m_videos.isEmpty());
    auto& queue = books ? m_books : m_videos;
    m_preferBooks = !books;
    QList<FileRow> files;
    const int limit = books ? 6 : 1;
    while (!queue.isEmpty() && files.size() < limit) {
        const auto id = queue.dequeue();
        const auto expected = m_pending.take(id);
        if (expected.id.isEmpty())
            continue;
        const auto current = m_index->rowForId(id);
        if (sameFile(expected, current) && needsWork(current))
            files.append(current);
    }
    if (files.isEmpty()) {
        schedule();
        if (!busy()) emit drained();
        return;
    }

    QSet<QString> syntheticRoots;
    for (const auto& value : m_config->roots()) {
        const auto root = value.toMap();
        if (root.value(QStringLiteral("synthetic")).toBool())
            syntheticRoots.insert(root.value(QStringLiteral("path")).toString());
    }
    auto cancel = std::make_shared<VaultKit::CancellationToken>();
    m_cancel = cancel;
    for (const auto& file : files)
        m_inFlight.insert(file.id, file);
    const bool tracing = VaultTrace::enabled();
    if (tracing)
        VaultTrace::event(QStringLiteral("artwork.probe_batch_start"),
            {{"kind", books ? "book" : "video"}, {"files", files.size()}, {"queued", m_pending.size()}});
    auto* watcher = new QFutureWatcher<QList<Result>>(this);
    connect(watcher, &QFutureWatcher<QList<Result>>::finished, this, [this, watcher, cancel, tracing] {
        const auto results = watcher->result();
        watcher->deleteLater();
        m_cancel.reset();
        m_inFlight.clear();
        if (!cancel->isCancelled() && !m_index->isPreparingPersonalPaths()) {
            QList<FileRow> updates;
            QList<FileRow> missingPosters;
            QStringList readyGroups;
            for (const auto& result : results) {
                auto current = m_index->rowForId(result.file.id);
                if (!sameFile(current, result.file) || current.away) {
                    if (tracing)
                        VaultTrace::event(QStringLiteral("artwork.probe_discarded"),
                            {{"fileId", result.file.id}, {"groupKey", result.file.groupKey}, {"reason", "stale-location"}});
                    continue;
                }
                const bool changed = merge(current, result);
                if (tracing)
                    VaultTrace::event(QStringLiteral("artwork.probe_result"),
                        {{"fileId", current.id}, {"groupKey", current.groupKey}, {"rootPath", current.rootPath},
                         {"path", current.path}, {"kind", current.kind}, {"admissionVerdict", current.admissionVerdict},
                         {"bookFacts", result.book && result.book->ok}, {"localPoster", !result.localPoster.isEmpty()},
                         {"hasCover", !current.coverRef.isEmpty()}, {"errorState", current.errorState},
                         {"changed", changed}, {"durationMs", result.probeMs}});
                if (changed)
                    updates.append(current);
                if (current.admissionVerdict == QLatin1String("Admitted")) {
                    if (current.coverRef.isEmpty())
                        missingPosters.append(current);
                    if (current.subfolder.isEmpty())
                        readyGroups.append(current.groupKey);
                }
            }
            const bool saved = updates.isEmpty() || m_index->upsertMany(updates);
            if (tracing)
                VaultTrace::event(QStringLiteral("artwork.probe_batch_finished"),
                    {{"results", results.size()}, {"updates", updates.size()}, {"saved", saved},
                     {"videoMatchReady", readyGroups.size()}, {"missingPosters", missingPosters.size()}});
            if (saved) {
                for (const auto& row : missingPosters)
                    m_attempted.insert(row.id, row);
                if (!readyGroups.isEmpty())
                    emit videoReady(readyGroups);
            }
        } else if (tracing) {
            VaultTrace::event(QStringLiteral("artwork.probe_batch_cancelled"),
                {{"cancelled", cancel->isCancelled()}, {"awaitingPolicy", m_index->isPreparingPersonalPaths()}});
        }
        schedule();
        if (!busy() && !m_stopped) emit drained();
    });
    watcher->setFuture(QtConcurrent::run([files = std::move(files), cancel, syntheticRoots, tracing,
                                         personal = m_index->personalPaths()] {
        QList<Result> results;
        for (const auto& file : files) {
            if (cancel->isCancelled()) break;
            if (personal.excludes(file.path) || personal.excludesPhysical(file.path)
                || (!syntheticRoots.contains(file.rootPath) && !QDir(file.rootPath).exists())
                || !stillOnDisk(file))
                continue;
            Result result;
            result.file = file;
            QElapsedTimer timer;
            if (tracing) timer.start();
            if (isBook(file)) {
                result.book = VaultEnricher::readBookFacts(file.path);
            } else {
                if (file.admissionVerdict.isEmpty())
                    result.admission = MediaAdmissionProbe::probe(file.path);
                if (file.coverRef.isEmpty() && file.subtreePath != file.path
                    && (!result.admission || result.admission->verdict == MediaAdmissionProbe::Verdict::Admitted)) {
                    const auto folder = file.subtreePath.isEmpty() ? QFileInfo(file.path).absolutePath() : file.subtreePath;
                    result.localPoster = VaultEnricher::findLocalArtwork(folder, personal, cancel.get());
                }
            }
            if (tracing) result.probeMs = timer.elapsed();
            if (!cancel->isCancelled() && stillOnDisk(file))
                results.append(std::move(result));
        }
        return results;
    }));
}
