#include "SourceContentStore.h"
#include "CatalogRemote.h"
#include <QCryptographicHash>
#include <QFile>
#include <QFileInfo>
#include <QDir>
#include <QJsonDocument>
#include <QJsonArray>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <memory>
#include <utility>

namespace {
constexpr qint64 maxArtworkIndexBytes = 4 * 1024 * 1024;
constexpr auto artworkProviderPrefix = "image://universe-art/";

bool hash(const QString& value) {
    static const QRegularExpression expression(QStringLiteral("^[a-f0-9]{64}$"));
    return expression.match(value).hasMatch();
}
bool key(const QString& value) {
    static const QRegularExpression expression(QStringLiteral("^[a-z][a-z0-9-]{0,100}$"));
    return expression.match(value).hasMatch();
}

QString normalizedAssetPath(QString path) {
    while (path.startsWith(QStringLiteral("../"))) path.remove(0, 3);
    while (path.startsWith(QStringLiteral("./"))) path.remove(0, 2);
    if (!path.startsWith(QStringLiteral("assets/")) || path.contains(QStringLiteral(".."))
        || path.contains('\\') || path.contains('?') || path.contains('#')) return {};
    return path;
}

QUrl installedAsset(const QString& path) {
    if (path.isEmpty()) return {};
    const auto root = QFileInfo(QDir::current().filePath(QStringLiteral("assets"))).canonicalFilePath();
    const QFileInfo local(QDir::current().filePath(path));
    const auto canonical = local.canonicalFilePath();
    if (!root.isEmpty() && local.isFile() && canonical.startsWith(root + QLatin1Char('/')))
        return QUrl::fromLocalFile(canonical);
    return {};
}
}
SourceContentStore::SourceContentStore(QObject* parent)
    : QObject(parent), m_remote(new CatalogRemote(QStringLiteral("content"), this)) {
    m_remote->setResultValidator([this](const QString& method, const QJsonValue& result) {
        return method == QLatin1String("bundle") && result.isObject() && install(result.toObject(), false);
    });
    connect(m_remote, &CatalogRemote::changed, this, &SourceContentStore::synchronize);
    connect(m_remote, &CatalogRemote::failed, this, [this](const QString&, const QString& reason) { setError(reason); });
}
void SourceContentStore::configure(QNetworkAccessManager* nam, const QUrl& endpoint,
                                  const QString& cachePath, const QString& starterPath) {
    m_endpoint = endpoint;
    if (!endpoint.isEmpty() && (!endpoint.isValid() || !endpoint.userInfo().isEmpty()
        || !endpoint.query().isEmpty() || !endpoint.fragment().isEmpty()
        || (endpoint.scheme() != QLatin1String("https")
            && !(endpoint.scheme() == QLatin1String("http")
                && (endpoint.host() == QLatin1String("127.0.0.1") || endpoint.host() == QLatin1String("localhost")))))) m_endpoint = QUrl();
    QFile starter(starterPath);
    if (starter.open(QIODevice::ReadOnly) && starter.size() <= 4 * 1024 * 1024)
        install(QJsonDocument::fromJson(starter.readAll()).object());
    m_remote->configure(nam, m_endpoint, cachePath);
    synchronize();
}
QVariantMap SourceContentStore::document(const QString& name) const {
    return m_documents.value(name).toObject().toVariantMap();
}
QString SourceContentStore::assetUrl(const QString& relative) {
    if (relative.startsWith(QStringLiteral("https://"))) return relative;
    const QString path = normalizedAssetPath(relative);
    if (m_usePackagedArtwork && m_artworkAssets.contains(path)) return artworkUrl(path);
    if (m_endpoint.isEmpty() || path.isEmpty()) return installedAsset(path).toString();
    const auto asset = m_manifest.value(QStringLiteral("assets")).toObject().value(path).toObject();
    const auto target = asset.value(QStringLiteral("path")).toString();
    // Published artwork is always served online. Artwork the publication does not
    // declare is never stripped from a package (stage_api_content.py), so shipped
    // files such as the default wallpaper still resolve from the installation.
    if (target.isEmpty()) return installedAsset(path).toString();
    return m_endpoint.resolved(QUrl(target)).toString();
}
void SourceContentStore::refresh(const QString& name) {
    if (!name.isEmpty() && !key(name)) return;
    // One atomic presentation generation avoids mixing new atlas coordinates
    // with an older image manifest. refresh(key) deliberately refreshes the bundle.
    m_remote->read(QStringLiteral("bundle"), {}, QVariantMap(), true);
}
void SourceContentStore::setError(const QString& error) {
    if (m_error == error) return;
    m_error = error;
    emit lastErrorChanged();
}
bool SourceContentStore::install(const QJsonObject& bundle, bool commit) {
    const auto manifest = bundle.value(QStringLiteral("manifest")).toObject();
    const auto descriptions = manifest.value(QStringLiteral("documents")).toObject();
    const auto texts = bundle.value(QStringLiteral("documents")).toObject();
    if (manifest.value(QStringLiteral("schemaVersion")) != QJsonValue(1)
        || !hash(manifest.value(QStringLiteral("revision")).toString())
        || descriptions.isEmpty() || descriptions.size() > 64 || descriptions.size() != texts.size()) return false;
    const QStringList required = {QStringLiteral("universes-roster"), QStringLiteral("universe-one-piece"),
        QStringLiteral("universe-dcau"), QStringLiteral("universe-star-wars"), QStringLiteral("tribute-dcau"),
        QStringLiteral("tribute-star-wars"), QStringLiteral("tribute-one-piece-east-blue"),
        QStringLiteral("tribute-one-piece-paradise"), QStringLiteral("tribute-one-piece-new-world"),
        QStringLiteral("tribute-one-piece-final-sea")};
    for (const auto& name : required) if (!descriptions.contains(name)) return false;
    QJsonObject documents;
    for (auto it = descriptions.begin(); it != descriptions.end(); ++it) {
        if (!key(it.key()) || !it.value().isObject() || !texts.value(it.key()).isString()) return false;
        const auto bytes = texts.value(it.key()).toString().toUtf8();
        const auto description = it.value().toObject();
        if (bytes.size() > 512 * 1024 || !hash(description.value(QStringLiteral("sha256")).toString())
            || QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex())
                != description.value(QStringLiteral("sha256")).toString()) return false;
        QJsonParseError error;
        const auto parsed = QJsonDocument::fromJson(bytes, &error);
        const auto envelope = parsed.object();
        if (error.error != QJsonParseError::NoError || !parsed.isObject()
            || envelope.value(QStringLiteral("schemaVersion")) != QJsonValue(1)
            || !hash(envelope.value(QStringLiteral("revision")).toString())
            || envelope.value(QStringLiteral("revision")) != description.value(QStringLiteral("revision"))
            || !envelope.value(QStringLiteral("data")).isObject()) return false;
        const auto data = envelope.value(QStringLiteral("data")).toObject();
        if (it.key() == QLatin1String("universes-roster")
            && (!data.value(QStringLiteral("universes")).isArray()
                || data.value(QStringLiteral("universes")).toArray().isEmpty()
                || !data.value(QStringLiteral("archive")).isArray()
                || !data.value(QStringLiteral("shelfOverlays")).isObject())) return false;
        if (it.key().startsWith(QLatin1String("universe-"))) {
            const auto universe = data.value(QStringLiteral("universe")).toObject();
            if (universe.value(QStringLiteral("id")).toString().isEmpty()
                || universe.value(QStringLiteral("title")).toString().isEmpty()
                || !universe.value(QStringLiteral("sections")).isArray()
                || universe.value(QStringLiteral("sections")).toArray().isEmpty()) return false;
        }
        if (it.key().startsWith(QLatin1String("tribute-one-piece-"))
            && (!data.value(QStringLiteral("story")).toObject().value(QStringLiteral("arcs")).isArray()
                || data.value(QStringLiteral("story")).toObject().value(QStringLiteral("arcs")).toArray().isEmpty()
                || !data.value(QStringLiteral("atlas")).isObject()
                || !data.value(QStringLiteral("artByArc")).isObject())) return false;
        if (it.key() == QLatin1String("tribute-dcau")
            && (!data.value(QStringLiteral("hubs")).isArray() || data.value(QStringLiteral("hubs")).toArray().isEmpty())) return false;
        if (it.key() == QLatin1String("tribute-star-wars")
            && (!data.value(QStringLiteral("destinations")).isArray() || data.value(QStringLiteral("destinations")).toArray().isEmpty()
                || !data.value(QStringLiteral("skywalkerDestination")).isObject())) return false;
        documents.insert(it.key(), envelope.value(QStringLiteral("data")));
    }
    const auto assets = manifest.value(QStringLiteral("assets")).toObject();
    if (assets.size() > 20000) return false;
    static const QRegularExpression assetPath(QStringLiteral("^/assets/content/[a-f0-9]{64}\\.[a-z0-9]+$"));
    for (auto it = assets.begin(); it != assets.end(); ++it) {
        const auto asset = it.value().toObject();
        const auto size = asset.value(QStringLiteral("bytes")).toDouble(-1);
        if (!it.key().startsWith(QStringLiteral("assets/")) || it.key().contains(QStringLiteral(".."))
            || !assetPath.match(asset.value(QStringLiteral("path")).toString()).hasMatch()
            || !hash(asset.value(QStringLiteral("sha256")).toString())
            || !asset.value(QStringLiteral("path")).toString().contains(asset.value(QStringLiteral("sha256")).toString())
            || size < 0 || size > 25 * 1024 * 1024 || size != qint64(size)) return false;
    }
    if (!commit || (m_manifest == manifest && m_documents == documents)) return true;
    const auto old = m_documents;
    m_manifest = manifest;
    m_documents = documents;
    m_legacyArtworkKeys.clear();
    for (auto it = assets.begin(); it != assets.end(); ++it) {
        if (!it.key().startsWith(QLatin1String("assets/universes/"))) continue;
        const auto path = it.value().toObject().value(QStringLiteral("path")).toString();
        m_legacyArtworkKeys.insert(m_endpoint.resolved(QUrl(path)).toString(), it.key());
    }
    ++m_generation;
    setError({});
    for (auto it = documents.begin(); it != documents.end(); ++it)
        if (old.value(it.key()) != it.value()) emit documentChanged(it.key());
    emit generationChanged();
    return true;
}
void SourceContentStore::synchronize() {
    const auto result = m_remote->read(QStringLiteral("bundle"), {}, QVariantMap()).toMap();
    if (!result.isEmpty() && !install(QJsonObject::fromVariantMap(result))) setError(QStringLiteral("CONTENT_INVALID"));
}

void SourceContentStore::configureArtwork(QNetworkAccessManager* network,
                                          const QUrl& origin,
                                          const QString& cacheRoot,
                                          const QString& packagedIndex)
{
    if (m_artwork || !network || cacheRoot.isEmpty()) return;
    const bool fixture = origin.scheme() == QLatin1String("http")
        && origin.host() == QLatin1String("127.0.0.1") && origin.port() > 0;
    if (!origin.isValid() || (origin.scheme() != QLatin1String("https") && !fixture)
        || origin.host().isEmpty() || !origin.path().isEmpty() || !origin.userInfo().isEmpty()
        || origin.hasQuery() || origin.hasFragment())
        return;

    const QString partition = QString::fromLatin1(QCryptographicHash::hash(
        origin.toEncoded(), QCryptographicHash::Sha256).toHex());
    const QDir directory(QDir(cacheRoot).filePath(partition));
    if (!directory.exists() && !QDir().mkpath(directory.absolutePath())) return;
    m_artworkNetwork = network;
    m_artworkOrigin = origin;
    m_artworkIndexPath = directory.filePath(QStringLiteral("manifest.json"));
    m_artwork = new UniverseArtworkCache(this);
    m_artwork->configure(network, directory.filePath(QStringLiteral("files")));
    QFile packaged(packagedIndex);
    if (!packagedIndex.isEmpty() && packaged.open(QIODevice::ReadOnly)
        && packaged.size() <= maxArtworkIndexBytes && installArtwork(packaged.readAll())) {
        // The packaged files were pruned against this exact publication.
        m_usePackagedArtwork = true;
        return;
    }
    QFile index(m_artworkIndexPath);
    if (index.open(QIODevice::ReadOnly) && index.size() <= maxArtworkIndexBytes)
        installArtwork(index.readAll());
}

bool SourceContentStore::installArtwork(const QByteArray& bytes)
{
    QJsonParseError error;
    const QJsonObject index = QJsonDocument::fromJson(bytes, &error).object();
    if (error.error != QJsonParseError::NoError
        || index.value(QStringLiteral("schemaVersion")).toInt() != 1
        || !hash(index.value(QStringLiteral("revision")).toString()))
        return false;

    const QJsonObject assets = index.value(QStringLiteral("assets")).toObject();
    if (assets.isEmpty() || assets.size() > 20000) return false;
    static const QRegularExpression deliveryPath(
        QStringLiteral("^/assets/content/([a-f0-9]{64})\\.[a-z0-9]+$"));
    const QJsonObject external = index.value(QStringLiteral("external")).toObject();
    if (assets.size() + external.size() > 20000) return false;
    const auto validObject = [](const QJsonValue& entry) {
        const auto metadata = entry.toObject();
        const auto digest = deliveryPath.match(metadata.value(QStringLiteral("path")).toString());
        const double size = metadata.value(QStringLiteral("bytes")).toDouble(-1);
        const double sourceSize = metadata.value(QStringLiteral("sourceBytes")).toDouble(-1);
        const auto sourceHash = metadata.value(QStringLiteral("sourceSha256")).toString();
        const QUrl primary(metadata.value(QStringLiteral("primaryUrl")).toString());
        if (metadata.contains(QStringLiteral("sourceBytes"))
            && (sourceSize <= 0 || sourceSize > 25 * 1024 * 1024
                || sourceSize != qint64(sourceSize) || !hash(sourceHash)))
            return false;
        if (!primary.isEmpty() && (!primary.isValid() || primary.scheme() != QLatin1String("https")
            || primary.host().isEmpty() || !primary.userInfo().isEmpty() || primary.hasFragment()))
            return false;
        return digest.hasMatch()
            && digest.captured(1) == metadata.value(QStringLiteral("sha256")).toString()
            && size > 0 && size <= 25 * 1024 * 1024 && size == qint64(size);
    };
    for (auto it = assets.constBegin(); it != assets.constEnd(); ++it) {
        const QString& key = it.key();
        if (!key.startsWith(QStringLiteral("assets/universes/"))
            || key.contains(QLatin1Char('\\')) || key.contains(QLatin1Char('?'))
            || key.contains(QLatin1Char('#')) || key.contains(QStringLiteral(".."))
            || !validObject(it.value()))
            return false;
    }
    for (auto it = external.constBegin(); it != external.constEnd(); ++it) {
        const QUrl key(it.key());
        if (!key.isValid() || key.scheme() != QLatin1String("https") || key.host().isEmpty()
            || !key.userInfo().isEmpty() || key.hasFragment() || !validObject(it.value()))
            return false;
    }

    const QJsonObject groups = index.value(QStringLiteral("groups")).toObject();
    for (auto it = groups.constBegin(); it != groups.constEnd(); ++it) {
        if (it.key().isEmpty() || !it.value().isArray()) return false;
        for (const auto& key : it.value().toArray()) {
            if (!key.isString() || (!assets.contains(key.toString()) && !external.contains(key.toString())))
                return false;
        }
    }

    const QString revision = index.value(QStringLiteral("revision")).toString();
    if (m_artworkRevision == revision) return true;
    m_artworkRevision = revision;
    m_artworkAssets = assets;
    m_externalArtwork = external;
    m_artworkGroups = groups;
    ++m_artworkGeneration;
    emit artworkGenerationChanged();
    for (const auto& world : std::as_const(m_openArtworkGroups))
        primeArtworkGroup(world);
    return true;
}

void SourceContentStore::warmUniverseArtwork(const QString& world)
{
    if (world.isEmpty() || m_artworkOrigin.isEmpty() || !m_artwork) return;
    m_openArtworkGroups.insert(world);
    primeArtworkGroup(world);
    requestArtworkIndex();
}

void SourceContentStore::requestArtworkIndex()
{
    if (m_usePackagedArtwork || m_artworkRequested || !m_artworkNetwork ||
        (m_artworkAttempt.isValid() && !m_artworkAttempt.hasExpired(10000))) return;

    m_artworkAttempt.start();
    m_artworkRequested = true;
    QNetworkRequest request(m_artworkOrigin.resolved(QUrl(QStringLiteral("/manifest.json"))));
    request.setTransferTimeout(10000);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
    auto* reply = m_artworkNetwork->get(request);

    reply->setReadBufferSize(maxArtworkIndexBytes + 1);
    const auto payload = std::make_shared<QByteArray>();
    connect(reply, &QNetworkReply::readyRead, this, [reply, payload] {
        payload->append(reply->read(maxArtworkIndexBytes + 1 - payload->size()));
        if (payload->size() > maxArtworkIndexBytes) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, payload] {
        const auto success = reply->error() == QNetworkReply::NoError
            && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
        if (success && payload->size() <= maxArtworkIndexBytes)
            payload->append(reply->read(maxArtworkIndexBytes + 1 - payload->size()));
        reply->deleteLater();
        if (!success || payload->size() > maxArtworkIndexBytes || !installArtwork(*payload)) {
            m_artworkRequested = false;
            return;
        }
        QSaveFile cached(m_artworkIndexPath);
        if (cached.open(QIODevice::WriteOnly) && cached.write(*payload) == payload->size()) cached.commit();
    });
}

QList<UniverseArtworkCache::Candidate> SourceContentStore::artworkCandidates(const QString& key) const
{
    const bool fromProvider = m_externalArtwork.contains(key);
    const auto metadata = fromProvider ? m_externalArtwork.value(key).toObject()
                                       : m_artworkAssets.value(key).toObject();
    if (metadata.isEmpty()) return {};

    QList<UniverseArtworkCache::Candidate> result;
    // primaryUrl is emitted only for an exact provider role that passed projection
    // qualification. Read failures are handled by moving to the immutable object.
    const QUrl primary(fromProvider ? key : metadata.value(QStringLiteral("primaryUrl")).toString());
    const auto pinnedHash = metadata.value(QStringLiteral("sha256")).toString().toLatin1();
    const auto pinnedBytes = qint64(metadata.value(QStringLiteral("bytes")).toDouble());
    const auto sourceHash = metadata.value(QStringLiteral("sourceSha256")).toString().toLatin1();
    const auto sourceBytes = qint64(metadata.value(QStringLiteral("sourceBytes")).toDouble(-1));
    if (!m_usePackagedArtwork && !primary.isEmpty())
        result.append({primary, sourceHash.isEmpty() ? pinnedHash : sourceHash,
                       sourceBytes < 0 ? pinnedBytes : sourceBytes});
    result.append({m_artworkOrigin.resolved(QUrl(metadata.value(QStringLiteral("path")).toString())),
                   pinnedHash, pinnedBytes});
    return result;
}

void SourceContentStore::primeArtworkGroup(const QString& world)
{
    for (const auto& item : m_artworkGroups.value(world).toArray())
        m_artwork->resolve(artworkCandidates(item.toString()), {}, false);
}

QString SourceContentStore::artworkKey(const QString& source) const
{
    if (m_externalArtwork.contains(source)) return source;
    const auto legacy = m_legacyArtworkKeys.constFind(source);
    if (legacy != m_legacyArtworkKeys.cend()) return legacy.value();

    QString path = normalizedAssetPath(source);
    if (path.isEmpty()) {
        const QUrl url(source);
        if (url.isLocalFile()) {
            const auto relative = QDir::current().relativeFilePath(url.toLocalFile());
            if (relative.startsWith(QLatin1String("assets/universes/"))) path = normalizedAssetPath(relative);
        }
    }
    return path.startsWith(QLatin1String("assets/universes/")) ? path : QString{};
}

QString SourceContentStore::artworkUrl(const QString& source)
{
    if (!m_artwork || source.isEmpty()) return {};
    const QString key = artworkKey(source);
    if (!m_artworkAssets.contains(key) && !m_externalArtwork.contains(key)) {
        if (!key.isEmpty() || source.startsWith(QLatin1String("https://"))) requestArtworkIndex();
        return {};
    }
    return QLatin1String(artworkProviderPrefix)
        + QString::fromLatin1(key.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals))
        + QLatin1Char('/') + m_artworkRevision;
}

QUrl SourceContentStore::artworkLocalFile(const QString& providerUrl) const
{
    const QLatin1String prefix(artworkProviderPrefix);
    if (!m_artwork || !providerUrl.startsWith(prefix)) return {};
    const auto encoded = providerUrl.sliced(prefix.size()).section(QLatin1Char('/'), 0, 0);
    const auto key = QString::fromUtf8(QByteArray::fromBase64(encoded.toLatin1(), QByteArray::Base64UrlEncoding));
    const auto candidates = artworkCandidates(key);
    if (candidates.isEmpty()) return {};
    const auto cached = m_artwork->cachedFile(candidates);
    return cached.isEmpty() ? installedAsset(normalizedAssetPath(key)) : cached;
}

void SourceContentStore::resolveArtwork(const QString& key, UniverseArtworkCache::Completion complete)
{
    const auto candidates = artworkCandidates(key);
    if (!m_artwork || candidates.isEmpty()) {
        complete({});
        return;
    }
    m_artwork->resolve(candidates, [key, complete = std::move(complete)](const QUrl& file) {
        complete(file.isEmpty() ? installedAsset(normalizedAssetPath(key)) : file);
    });
}
