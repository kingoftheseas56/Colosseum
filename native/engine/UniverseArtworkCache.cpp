
#include "UniverseArtworkCache.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QImage>
#include <QImageReader>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QtConcurrentRun>
#include <memory>

namespace {
constexpr qint64 maxArtworkBytes = 25 * 1024 * 1024;
constexpr qsizetype maxConcurrent = 4;
const QStringList fileSuffixes{QStringLiteral("jpg"), QStringLiteral("png"), QStringLiteral("webp"),
    QStringLiteral("svg"), QStringLiteral("gif"), QStringLiteral("avif"), QStringLiteral("bmp"),
    QStringLiteral("ico")};

bool allowedUrl(const QUrl& url)
{
    const bool fixture = url.scheme() == QLatin1String("http")
        && url.host() == QLatin1String("127.0.0.1") && url.port() > 0;
    return url.isValid() && !url.host().isEmpty() && (url.scheme() == QLatin1String("https") || fixture)
           && url.userInfo().isEmpty() && !url.hasFragment();
}

QUrl verifyAndSave(const QString& base, QByteArray bytes, const UniverseArtworkCache::Candidate& candidate)
{
    if (bytes.isEmpty() || bytes.size() > maxArtworkBytes
        || (candidate.bytes >= 0 && bytes.size() != candidate.bytes))
        return {};
    if (!candidate.sha256.isEmpty()
        && QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex() != candidate.sha256)
        return {};

    QBuffer input(&bytes);
    input.open(QIODevice::ReadOnly);
    QImageReader reader(&input);
    reader.setDecideFormatFromContent(true);
    QString suffix = QString::fromLatin1(reader.format());
    if (suffix == QLatin1String("jpeg")) suffix = QStringLiteral("jpg");
    const QSize dimensions = reader.size();
    if (!fileSuffixes.contains(suffix) || !dimensions.isValid()
        || qint64(dimensions.width()) * qint64(dimensions.height()) > 64000000)
        return {};
    reader.setScaledSize(dimensions.scaled(64, 64, Qt::KeepAspectRatio));
    if (reader.read().isNull()) return {};
    const QString filename = base + QLatin1Char('.') + suffix;
    QSaveFile file(filename);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
        return {};
    return QUrl::fromLocalFile(filename);
}

QUrl verifyCached(const QString& path, const QByteArray& digest)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly) || file.size() > maxArtworkBytes) return {};
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!hash.addData(&file) || hash.result().toHex() != digest) return {};
    return QUrl::fromLocalFile(path);
}
}

UniverseArtworkCache::UniverseArtworkCache(QObject* parent) : QObject(parent) {}

void UniverseArtworkCache::configure(QNetworkAccessManager* network, const QString& directory)
{
    m_network = network;
    if (!directory.isEmpty() && QDir().mkpath(directory)) m_directory = directory;
}

QString UniverseArtworkCache::baseName(const Candidate& candidate) const
{
    const QString digest = QString::fromLatin1(candidate.sha256);
    static const QRegularExpression key(QStringLiteral("^[a-f0-9]{64}$"));
    return key.match(digest).hasMatch() ? QDir(m_directory).filePath(digest) : QString();
}

QString UniverseArtworkCache::existingFile(const Candidate& candidate) const
{
    if (m_directory.isEmpty()) return {};
    const QString base = baseName(candidate);
    if (base.isEmpty()) return {};
    for (const auto& suffix : fileSuffixes) {
        const QFileInfo file(base + QLatin1Char('.') + suffix);
        if (!file.isFile() || file.isSymLink() || file.size() <= 0 || file.size() > maxArtworkBytes
            || (candidate.bytes >= 0 && file.size() != candidate.bytes))
            continue;
        return file.absoluteFilePath();
    }
    return {};
}

QUrl UniverseArtworkCache::verifiedFile(const Candidate& candidate) const
{
    const QString path = existingFile(candidate);
    const auto verified = m_verifiedFiles.constFind(path);
    if (verified != m_verifiedFiles.constEnd() && *verified == QFileInfo(path).lastModified())
        return QUrl::fromLocalFile(path);
    return {};
}

void UniverseArtworkCache::rememberFile(const QUrl& file)
{
    const QString path = file.toLocalFile();
    m_verifiedFiles.insert(path, QFileInfo(path).lastModified());
}

QUrl UniverseArtworkCache::cachedFile(const QList<Candidate>& candidates) const
{
    for (const auto& candidate : candidates) {
        const auto file = verifiedFile(candidate);
        if (!file.isEmpty()) return file;
    }
    return {};
}

QString UniverseArtworkCache::requestKey(const QList<Candidate>& candidates)
{
    QCryptographicHash key(QCryptographicHash::Sha256);
    for (const auto& candidate : candidates) key.addData(candidate.sha256);
    return QString::fromLatin1(key.result().toHex());
}

void UniverseArtworkCache::resolve(const QList<Candidate>& candidates, Completion complete, bool visible)
{
    if (candidates.isEmpty()) {
        if (complete) complete({});
        return;
    }
    const QUrl file = cachedFile(candidates);
    if (!file.isEmpty() || m_directory.isEmpty()) {
        if (complete) complete(file);
        return;
    }
    const QString key = requestKey(candidates);
    auto entry = m_work.find(key);
    if (entry == m_work.end()) {
        entry = m_work.insert(key, Work{candidates, {}});
        m_queue.append(key);
    }
    if (complete) entry->consumers.append(std::move(complete));
    if (visible && !entry->running) {
        entry->visible = true;
        m_queue.removeOne(key);
        m_queue.prepend(key);
    }
    drain();
}

void UniverseArtworkCache::drain()
{
    while (m_active < maxConcurrent && !m_queue.isEmpty()) {
        // A visible image must not wait behind an entire background batch.
        if (m_active == maxConcurrent - 1 && !m_work.value(m_queue.first()).visible) return;
        const QString key = m_queue.takeFirst();
        m_work[key].running = true;
        ++m_active;
        nextCandidate(key);
    }
}

void UniverseArtworkCache::nextCandidate(const QString& key)
{
    auto entry = m_work.find(key);
    if (entry == m_work.end()) return;
    if (entry->next == entry->candidates.size()) {
        if (!entry->checkingDisk) return settle(key, {});
        entry->checkingDisk = false;
        entry->next = 0;
    }
    const Candidate candidate = entry->candidates.at(entry->next++);
    const QUrl verified = verifiedFile(candidate);
    if (!verified.isEmpty()) return settle(key, verified);
    if (!entry->checkingDisk) return fetchCandidate(key, candidate);
    const QString path = existingFile(candidate);
    if (path.isEmpty()) return nextCandidate(key);
    auto* validator = new QFutureWatcher<QUrl>(this);
    connect(validator, &QFutureWatcher<QUrl>::finished, this, [this, validator, key] {
        const QUrl file = validator->result();
        validator->deleteLater();
        if (file.isEmpty()) {
            nextCandidate(key);
        } else {
            rememberFile(file);
            settle(key, file);
        }
    });
    validator->setFuture(QtConcurrent::run(verifyCached, path, candidate.sha256));
}

void UniverseArtworkCache::fetchCandidate(const QString& key, const Candidate& candidate)
{
    if (!m_network || !allowedUrl(candidate.url) || baseName(candidate).isEmpty()) {
        nextCandidate(key);
        return;
    }
    QNetworkRequest request(candidate.url);
    request.setTransferTimeout(12000);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
    consume(m_network->get(request), key, candidate);
}

void UniverseArtworkCache::consume(QNetworkReply* reply, const QString& key, Candidate candidate)
{
    const auto data = std::make_shared<QByteArray>();
    const auto cap = candidate.bytes >= 0 ? qMin(maxArtworkBytes, candidate.bytes) : maxArtworkBytes;
    reply->setReadBufferSize(cap + 1);
    connect(reply, &QNetworkReply::readyRead, this, [reply, data, cap] {
        data->append(reply->read(cap + 1 - data->size()));
        if (data->size() > cap) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, data, cap, key, candidate] {
        const bool ok = reply->error() == QNetworkReply::NoError
                        && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
        if (ok && data->size() <= cap) data->append(reply->read(cap + 1 - data->size()));
        reply->deleteLater();
        if (!ok || data->size() > cap) return nextCandidate(key);
        auto* validator = new QFutureWatcher<QUrl>(this);
        connect(validator, &QFutureWatcher<QUrl>::finished, this, [this, validator, key] {
            const QUrl file = validator->result();
            validator->deleteLater();
            if (file.isEmpty()) {
                nextCandidate(key);
            } else {
                rememberFile(file);
                settle(key, file);
            }
        });
        validator->setFuture(QtConcurrent::run(verifyAndSave, baseName(candidate), std::move(*data), candidate));
    });
}

void UniverseArtworkCache::settle(const QString& key, const QUrl& file)
{
    const auto consumers = m_work.take(key).consumers;
    --m_active;
    for (const auto& consume : consumers) consume(file);
    // An empty or completely warm batch can settle synchronously.
    QMetaObject::invokeMethod(this, &UniverseArtworkCache::drain, Qt::QueuedConnection);
}
