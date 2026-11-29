#include "VaultPosterFetcher.h"
#include "VaultTrace.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QScopeGuard>
#include <QUrl>

VaultPosterFetcher::VaultPosterFetcher(QString cacheDir, QObject* parent)
    : QObject(parent), m_cacheDir(std::move(cacheDir)), m_nam(new QNetworkAccessManager(this))
{
    QDir().mkpath(postersDir());
}

VaultPosterFetcher::~VaultPosterFetcher()
{
    // No tmp files are ever created before a reply finishes (bytes are held in the
    // reply itself, not streamed to disk mid-flight), so teardown is just aborting
    // whatever is still in the air — nothing on disk to clean up.
    const QList<QNetworkReply*> inFlight = m_jobs.keys();
    for (QNetworkReply* reply : inFlight) {
        reply->disconnect(this);
        reply->abort();
        reply->deleteLater();
    }
    m_jobs.clear();
}

QString VaultPosterFetcher::postersDir() const
{
    return QDir(m_cacheDir).filePath(QStringLiteral("posters"));
}

QString VaultPosterFetcher::outputPathForId(const QString& identityId) const
{
    const QByteArray hash = QCryptographicHash::hash(identityId.toUtf8(), QCryptographicHash::Sha1).toHex();
    return QDir(postersDir()).filePath(QString::fromLatin1(hash) + QStringLiteral(".jpg"));
}

QString VaultPosterFetcher::cachedPosterPath(const QString& identityId) const
{
    if (identityId.isEmpty())
        return QString();
    const QString out = outputPathForId(identityId);
    return QFileInfo::exists(out) ? out : QString();
}

QString VaultPosterFetcher::requestPoster(const QString& identityId, const QString& url, bool priority)
{
    if (identityId.isEmpty() || url.isEmpty())
        return QString();

    const QString out = outputPathForId(identityId);

    // Idempotent cache-hit short-circuit — the negative control disables exactly this
    // branch to prove the "no re-download on a hit" test actually depends on it.
    if (QFileInfo::exists(out))
        return out;

    if (m_activeIds.contains(identityId))
        return QString();
    if (m_queuedUrls.contains(identityId)) {
        if (priority) {
            m_queue.removeOne(identityId);
            m_queue.prepend(identityId);
        }
        return QString();
    }
    const auto retry = m_retryAfter.find(identityId);
    if (retry != m_retryAfter.end()) {
        if (!retry->hasExpired()) return QString();
        m_retryAfter.erase(retry);
    }

    m_queuedUrls.insert(identityId, url);
    if (priority)
        m_queue.prepend(identityId);
    else
        m_queue.append(identityId);
    if (VaultTrace::enabled())
        VaultTrace::event(QStringLiteral("artwork.poster_queued"),
            {{"identityId", identityId}, {"priority", priority}, {"queueDepth", m_queue.size()}});
    startQueued();
    return QString();
}

void VaultPosterFetcher::prioritize(const QStringList& identities)
{
    m_priority = identities;
    startQueued();
}

void VaultPosterFetcher::startQueued()
{
    constexpr qsizetype maxActive = 4;
    while (m_jobs.size() < maxActive && !m_queue.isEmpty()) {
        QString id;
        for (const auto& candidate : m_priority) {
            if (m_queuedUrls.contains(candidate)) {
                id = candidate;
                break;
            }
        }
        if (id.isEmpty())
            id = m_queue.takeFirst();
        else
            m_queue.removeOne(id);

        QNetworkRequest request{QUrl(m_queuedUrls.take(id))};
        request.setTransferTimeout(12000);
        auto* reply = m_nam->get(request);
        m_activeIds.insert(id);
        m_jobs.insert(reply, id);
        if (VaultTrace::enabled())
            VaultTrace::event(QStringLiteral("artwork.poster_started"),
                {{"identityId", id}, {"active", m_jobs.size()}, {"queueDepth", m_queue.size()}});
        connect(reply, &QNetworkReply::finished, this, [this, reply] { finishJob(reply); });
    }
}

void VaultPosterFetcher::finishJob(QNetworkReply* reply)
{
    if (!m_jobs.contains(reply))
        return; // already reaped by teardown
    const QString identityId = m_jobs.take(reply);
    m_activeIds.remove(identityId);
    bool saved = false;
    const auto advanceQueue = qScopeGuard([this, &saved, identityId] {
        if (!saved)
            m_retryAfter.insert(identityId, QDeadlineTimer(30000));
        startQueued();
    });
    const char* outcome = "cache-write-failed";
    const auto networkError = reply->error();
    const bool tracing = VaultTrace::enabled();
    const int httpStatus = tracing
        ? reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() : 0;
    const auto report = qScopeGuard([&] {
        if (tracing)
            VaultTrace::event(QStringLiteral("artwork.poster_finished"),
                {{"identityId", identityId}, {"success", saved}, {"outcome", outcome},
                 {"networkError", int(networkError)}, {"httpStatus", httpStatus}});
    });

    const bool netOk = networkError == QNetworkReply::NoError;
    const QByteArray bytes = netOk ? reply->readAll() : QByteArray();
    reply->deleteLater();

    // Honest failure on ANY of: network/HTTP error (404 maps to a QNetworkReply error,
    // both for http(s):// and the file:// backend used in tests), or an empty body —
    // never a zero-byte or half-written file promoted to the cache.
    if (bytes.isEmpty()) {
        outcome = netOk ? "empty-response" : "network-error";
        return;
    }

    QDir().mkpath(postersDir());
    const QString out = outputPathForId(identityId);
    const QString tmp = out + QStringLiteral(".tmp");
    QFile::remove(tmp);

    QFile f(tmp);
    if (!f.open(QIODevice::WriteOnly))
        return; // couldn't even stage the tmp file — nothing to clean up, nothing promoted
    const bool wrote = f.write(bytes) == bytes.size();
    f.close();
    if (!wrote) {
        QFile::remove(tmp);
        return;
    }

    QFile::remove(out); // clear any stale leftover before the promote-rename
    saved = QFile::rename(tmp, out);
    if (saved) outcome = "cached";
    if (saved)
        emit posterReady(identityId, out);
    else
        QFile::remove(tmp); // honest failure — no half-written file left behind
}
