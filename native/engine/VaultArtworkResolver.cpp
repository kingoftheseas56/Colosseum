#include "VaultArtworkResolver.h"

#include "VaultCacheKey.h"
#include "VaultPosterFetcher.h"
#include "VaultThumbnailer.h"
#include "VaultTrace.h"

#include <QUrl>

VaultArtworkResolver::VaultArtworkResolver(VaultThumbnailer* thumbnailer, VaultPosterFetcher* posterFetcher,
                                            QObject* parent)
    : QObject(parent), m_thumbnailer(thumbnailer), m_posterFetcher(posterFetcher)
{
    if (m_thumbnailer)
        connect(m_thumbnailer, &VaultThumbnailer::thumbReady, this, &VaultArtworkResolver::onThumbReady);
    if (m_posterFetcher)
        connect(m_posterFetcher, &VaultPosterFetcher::posterReady, this, &VaultArtworkResolver::onPosterReady);
}

QString VaultArtworkResolver::resolve(const RowFacts& facts)
{
    const bool tracing = VaultTrace::enabled();
    auto report = [&](const char* decision, const QString& thumbKey = {}) {
        if (tracing)
            VaultTrace::event(QStringLiteral("artwork.resolve"),
                {{"rowKey", facts.rowKey}, {"groupKey", facts.rowKey}, {"kind", facts.kind},
                 {"path", facts.path}, {"identityId", facts.identityId}, {"decision", decision},
                 {"hasPoster", !facts.posterUrl.isEmpty()}, {"thumbKey", thumbKey}, {"priority", facts.priority}});
    };
    // Rung 1: locked pick — reserved. No source exists yet for a user-locked image
    // ref, so this rung is an explicit, permanent no-op this slice; a later slice
    // fills it in without disturbing the rungs below.

    // Rung 2: local artwork the row already carries (adopted local poster for a
    // video group, or the comic/book cover ref VaultLibrary already derived). This
    // class receives it as-is — it never re-derives cover refs itself.
    if (!facts.localRef.isEmpty()) {
        m_pendingRows.remove(facts.rowKey);
        report("local-artwork");
        return facts.localRef;
    }

    m_pendingRows.remove(facts.rowKey);

    // Rung 3: canonical poster. Only meaningful once the row is identified (an
    // identityId) AND that identity carries a poster URL to fetch.
    if (m_posterFetcher && !facts.identityId.isEmpty() && !facts.posterUrl.isEmpty()) {
        const QString cached = m_posterFetcher->cachedPosterPath(facts.identityId);
        // VaultPosterFetcher's own contract (and its Qt Test) is a BARE filesystem path — never a
        // URL, so its own file-existence assertions stay plain QFileInfo checks. This is the ONE
        // seam where that bare path crosses into "a caller binds it straight to an Image source"
        // (this class's own promise, header comment above) — QUrl::fromLocalFile is the house
        // convention for that exact crossing everywhere else in the app (VaultEnricher::
        // findLocalArtwork, MangaVolumeIndex, ComicDownloader, …); skipping it here would hand
        // QML a bare "C:/…" string, which QUrl's RFC3986 parser reads as scheme "c" (a Windows
        // drive letter looks exactly like a URI scheme) — an Image with no error but no picture.
        if (!cached.isEmpty()) {
            m_pendingRows.remove(facts.rowKey);
            report("poster-cache");
            return QUrl::fromLocalFile(cached).toString();
        }
        m_pendingPosterRowKeys[facts.identityId].insert(facts.rowKey);
        m_pendingRows.insert(facts.rowKey, facts);
        report("poster-demand");
        m_posterFetcher->requestPoster(facts.identityId, facts.posterUrl, facts.priority);
        // Miss: fall through to rung 4 rather than block on the async fetch.
    }

    // Rung 4: frame-grab. Video-only — a Folder/Show/Season/comic/book row has no
    // own video file to grab a frame from and simply never matches this gate.
    if (m_thumbnailer && facts.kind == QStringLiteral("video") && !facts.path.isEmpty()) {
        const QString cached = m_thumbnailer->cachedThumbPath(facts.path, facts.size, facts.mtimeMs);
        // Same bare-path-to-URL crossing as rung 3 above (VaultThumbnailer's own contract/test is
        // a bare path too) — QUrl::fromLocalFile, not a plain return.
        if (!cached.isEmpty()) {
            report("thumbnail-cache");
            return QUrl::fromLocalFile(cached).toString();
        }
        // The producer records backend availability once per instance.
        if (!m_thumbnailer->canGenerate())
            return {};
        const QString key = VaultCacheKey::make(facts.path, facts.size, facts.mtimeMs);
        m_pendingThumbRowKeys[key].insert(facts.rowKey);
        m_pendingRows.insert(facts.rowKey, facts);
        report("thumbnail-demand", key);
        m_thumbnailer->requestThumb(facts.path, facts.size, facts.mtimeMs, facts.durationSec);
    }

    // Rung 5: typographic — the caller paints its own fallback for "".
    report("fallback");
    return QString();
}

void VaultArtworkResolver::clearPendingRows()
{
    if (VaultTrace::enabled() && !m_pendingRows.isEmpty())
        VaultTrace::event(QStringLiteral("artwork.pending_rows_cleared"), {{"count", m_pendingRows.size()}});
    m_pendingRows.clear();
    m_pendingPosterRowKeys.clear();
    m_pendingThumbRowKeys.clear();
}

void VaultArtworkResolver::resolvePendingRows(const QSet<QString>& rowKeys)
{
    for (const QString& rowKey : rowKeys) {
        const auto pending = m_pendingRows.constFind(rowKey);
        if (pending == m_pendingRows.cend()) continue;
        const RowFacts facts = pending.value();
        const QString coverUrl = resolve(facts);
        if (coverUrl.isEmpty()) continue;
        if (VaultTrace::enabled())
            VaultTrace::event(QStringLiteral("artwork.row_ready"),
                {{"rowKey", rowKey}, {"groupKey", rowKey}, {"path", facts.path}, {"identityId", facts.identityId}});
        emit artReady(rowKey, coverUrl);
        emit artResolved(rowKey);
    }
}

void VaultArtworkResolver::onPosterReady(const QString& identityId, const QString& /*filePath*/)
{
    resolvePendingRows(m_pendingPosterRowKeys.take(identityId));
}

void VaultArtworkResolver::onThumbReady(const QString& key, const QString& /*filePath*/)
{
    resolvePendingRows(m_pendingThumbRowKeys.take(key));
}
