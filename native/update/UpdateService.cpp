#include "update/UpdateService.h"

#include "update/UpdateTrust.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QDateTime>

namespace Colosseum::Update {
namespace {

constexpr int kAutomaticCheckIntervalMs = 6 * 60 * 60 * 1000;

QString packageLabel(const QString& kind)
{
    if (kind == QStringLiteral("android-arm64-apk"))
        return QStringLiteral("Download APK");
    if (kind == QStringLiteral("linux-x64-appimage"))
        return QStringLiteral("Download AppImage");
    if (kind == QStringLiteral("linux-x64-deb"))
        return QStringLiteral("Download .deb");
    if (kind == QStringLiteral("macos-arm64-dmg"))
        return QStringLiteral("Download DMG");
    return {};
}
constexpr qint64 kArtworkCapBytes = 8LL * 1024LL * 1024LL;
constexpr int kServiceSchemaVersion = 1;

// Stable identity of an offered release for the seen/failed latches. Editions
// share a displayed version (no-account 1.1.9 vs account 1.1.9), so a
// sequenced manifest is keyed by its signed sequence; legacy manifests keep
// the version string (persisted latch values from older builds remain valid).
QString releaseKey(const Manifest& manifest)
{
    return manifest.sequence > 0
        ? QStringLiteral("seq:") + QString::number(manifest.sequence)
        : manifest.version.canonical();
}

QString normalizedRoot(QString root)
{
    return QDir::cleanPath(root.isEmpty() ? UpdateCache::productionRoot() : std::move(root));
}

void fail(QString* error, const QString& message)
{
    if (error) *error = message;
}

QString highlightKindName(HighlightKind kind)
{
    switch (kind) {
    case HighlightKind::Feature: return QStringLiteral("feature");
    case HighlightKind::Statistic: return QStringLiteral("statistic");
    case HighlightKind::BeforeAfter: return QStringLiteral("beforeAfter");
    case HighlightKind::Milestone: return QStringLiteral("milestone");
    }
    return {};
}

bool safeRelativePath(const QString& root, const QString& relative, QString* result)
{
    if (relative.isEmpty() || QDir::isAbsolutePath(relative))
        return false;
    const QString cleanRoot = QDir::cleanPath(root);
    const QString clean = QDir::cleanPath(QDir(cleanRoot).filePath(relative));
    if (clean != cleanRoot && !clean.startsWith(cleanRoot + QLatin1Char('/')))
        return false;
    if (result) *result = clean;
    return true;
}

QByteArray readVerifiedSignature(QByteArray bytes)
{
    const QByteArray text = bytes.trimmed();
    static const QRegularExpression hex(QStringLiteral("^[0-9a-fA-F]{128}$"));
    if (hex.match(QString::fromLatin1(text)).hasMatch())
        return QByteArray::fromHex(text);
    return bytes;
}

QVariantMap highlightMap(const Highlight& highlight, const QString& artworkRoot,
                         const QHash<QString, QByteArray>& artworkDigests)
{
    QVariantMap map;
    map.insert(QStringLiteral("kind"), highlightKindName(highlight.kind));
    map.insert(QStringLiteral("section"), highlight.section);
    map.insert(QStringLiteral("title"), highlight.title);
    map.insert(QStringLiteral("body"), highlight.body);
    map.insert(QStringLiteral("value"), highlight.value);
    map.insert(QStringLiteral("context"), highlight.context);
    map.insert(QStringLiteral("beforeCaption"), highlight.beforeCaption);
    map.insert(QStringLiteral("afterCaption"), highlight.afterCaption);

    QVariantList artwork;
    for (const QString& asset : highlight.artworkAssets) {
        const QString path = QDir(artworkRoot).filePath(asset);
        QFileInfo info(path);
        if (!info.isFile() || info.size() < 0 || info.size() > kArtworkCapBytes)
            continue;
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly))
            continue;
        QCryptographicHash hash(QCryptographicHash::Sha256);
        if (!hash.addData(&file))
            continue;
        const auto expected = artworkDigests.constFind(asset);
        if (expected == artworkDigests.constEnd() || hash.result() != expected.value())
            continue;
        artwork.append(QUrl::fromLocalFile(info.absoluteFilePath()).toString());
    }
    map.insert(QStringLiteral("artwork"), artwork);
    return map;
}

} // namespace

UpdateService::UpdateService(Version installedVersion, QString cacheRoot,
                             UpdateServiceHooks hooks, QObject* parent)
    : QObject(parent),
      m_installedVersion(installedVersion),
      m_cacheRoot(normalizedRoot(std::move(cacheRoot))),
      m_cache(m_cacheRoot),
      m_hooks(std::move(hooks))
{
    m_automaticTimer.setInterval(kAutomaticCheckIntervalMs);
    m_automaticTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_automaticTimer, &QTimer::timeout, this, &UpdateService::startAutomaticChecks);
    loadInstalledChronicle();
    loadPersisted();
    // Both loaders are best-effort: on a fresh cache (no persisted state, no
    // Lanista seed) neither calls rebuildPresentation(), so the initial gallery
    // would stay empty even when an installed chronicle loaded. Reconcile here
    // so construction always leaves the presentation coherent with whatever
    // chronicle (installed and/or offered) actually loaded. rebuildPresentation
    // is idempotent and cheap when nothing changed.
    rebuildPresentation();
}

QStringList UpdateService::availableManualPackages() const
{
    QStringList result;
    for (const QString& kind : m_hooks.manualPackageKinds) {
        if (m_manifest.downloads.contains(kind) && !packageLabel(kind).isEmpty())
            result.append(kind);
    }
    return result;
}

QStringList UpdateService::manualDownloadLabels() const
{
    QStringList labels;
    if (m_state == ManualUpdateRequired && m_updateAvailable) {
        for (const QString& kind : availableManualPackages())
            labels.append(packageLabel(kind));
    }
    return labels;
}

void UpdateService::openManualDownload(int index)
{
    if (m_state != ManualUpdateRequired || !m_updateAvailable || !m_hooks.openUrl)
        return;
    const QString kind = availableManualPackages().value(index);
    const auto it = m_manifest.downloads.constFind(kind);
    if (it == m_manifest.downloads.constEnd())
        return;
    if (!m_hooks.openUrl(platformDownloadUrl(m_manifest, *it))) {
        m_updateError = QStringLiteral("Could not open the download");
        emitChanged();
    }
}

double UpdateService::progress() const
{
    if (m_totalBytes <= 0)
        return 0.0;
    return qBound(0.0, static_cast<double>(m_receivedBytes)
                      / static_cast<double>(m_totalBytes), 1.0);
}

qint64 UpdateService::nowMs() const
{
    return m_hooks.nowMs ? m_hooks.nowMs() : QDateTime::currentMSecsSinceEpoch();
}

QString UpdateService::stateName(State state)
{
    switch (state) {
    case Idle: return QStringLiteral("Idle");
    case Checking: return QStringLiteral("Checking");
    case UpToDate: return QStringLiteral("UpToDate");
    case Available: return QStringLiteral("Available");
    case Downloading: return QStringLiteral("Downloading");
    case Paused: return QStringLiteral("Paused");
    case Verifying: return QStringLiteral("Verifying");
    case Ready: return QStringLiteral("Ready");
    case Installing: return QStringLiteral("Installing");
    case RecoverableError: return QStringLiteral("RecoverableError");
    case VerificationFailure: return QStringLiteral("VerificationFailure");
    case ManualUpdateRequired: return QStringLiteral("ManualUpdateRequired");
    }
    return QStringLiteral("Idle");
}

UpdateService::State UpdateService::stateFromName(const QString& name)
{
    for (const State state : {Idle, Checking, UpToDate, Available, Downloading, Paused,
                              Verifying, Ready, Installing, RecoverableError,
                              VerificationFailure, ManualUpdateRequired}) {
        if (stateName(state) == name)
            return state;
    }
    return Idle;
}

bool UpdateService::withinRoot(const QString& path) const
{
    const QString root = QDir::cleanPath(m_cacheRoot);
    const QString child = QDir::cleanPath(path);
    return child == root || child.startsWith(root + QLatin1Char('/'));
}

void UpdateService::setState(State state)
{
    if (m_state == state)
        return;
    m_state = state;
    emitChanged();
}

#ifdef COLOSSEUM_UPDATE_TESTING
void UpdateService::setTestingInstalledSequence(int sequence)
{
    m_installedSequence = qMax(0, sequence);
}

void UpdateService::setTestingPresentationState(State state, qint64 received, qint64 total)
{
    if (!m_hasChronicle)
        return;
    if (state != Downloading && state != Paused && state != Verifying && state != Ready)
        return;

    total = qMax<qint64>(0, total);
    received = qBound<qint64>(0, received, total);
    m_state = state;
    m_receivedBytes = received;
    m_totalBytes = total;
    emitChanged();
}
#endif

void UpdateService::emitChanged()
{
    emit changed();
}

void UpdateService::loadPersisted()
{
    QFile file(QDir(m_cacheRoot).filePath(QStringLiteral("service-state.json")));
    if (!file.open(QIODevice::ReadOnly)) {
        loadSeedState();
        return;
    }
    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !document.isObject()) {
        loadSeedState();
        return;
    }
    const QJsonObject object = document.object();
    if (object.value(QStringLiteral("schemaVersion")).toInt(-1) != kServiceSchemaVersion) {
        loadSeedState();
        return;
    }

    const QString persistedSeenVersion = object.value(QStringLiteral("seenVersion")).toString();
    const QString persistedFailedVersion = object.value(QStringLiteral("failedVersion")).toString();
    const QByteArray manifestBytes = QByteArray::fromBase64(
        object.value(QStringLiteral("manifestBase64")).toString().toLatin1());
    const QByteArray signatureBytes = QByteArray::fromHex(
        object.value(QStringLiteral("signatureHex")).toString().toLatin1());
    QString error;
    QString trustError;
    if (manifestBytes.isEmpty() || signatureBytes.isEmpty()
        || !verifyEd25519Raw(manifestBytes, signatureBytes, embeddedUpdatePublicKey(), &trustError)) {
        loadSeedState();
        return;
    }

    // A signed but older cached feed is not the latest release once a newer
    // binary is installed. Do not restore its misleading UpToDate state, old
    // ETag, or six-hour check throttle; let the bundled chronicle represent the
    // installed release while the next automatic check fetches current data.
    const auto persistedManifest = parseManifest(manifestBytes, &error);
    if (persistedManifest && persistedManifest->version.compare(m_installedVersion) < 0)
        return;

    // Only an authenticated persisted manifest may restore the metadata that can
    // suppress or mark a future offer. This matters across signing-key rotation:
    // state written by the retired trust root must fail closed without poisoning
    // the newly installed release's seen/failed version state.
    m_seenVersion = persistedSeenVersion;
    m_failedVersion = persistedFailedVersion;
    {
        const QString persistedReleaseKey =
            object.value(QStringLiteral("latestReleaseKey")).toString();
        const QString persistedOfferKey = persistedReleaseKey.isEmpty()
            ? object.value(QStringLiteral("latestVersion")).toString()
            : persistedReleaseKey;
        if (!restoreManifest(manifestBytes, signatureBytes,
                             stateFromName(object.value(QStringLiteral("state")).toString()),
                             persistedSeenVersion.isEmpty()
                                 ? false
                                 : persistedSeenVersion == persistedOfferKey,
                             &error)) {
            m_seenVersion.clear();
            m_failedVersion.clear();
            loadSeedState();
            return;
        }
    }
    m_lastCheckMs = object.value(QStringLiteral("lastCheckMs")).toInteger(-1);
    m_etag = object.value(QStringLiteral("etag")).toString();
    m_receivedBytes = object.value(QStringLiteral("receivedBytes")).toInteger();
    m_totalBytes = object.value(QStringLiteral("totalBytes")).toInteger();
    m_installerPath = object.value(QStringLiteral("installerPath")).toString();
    const QUrl persistedInstallerUrl(object.value(QStringLiteral("installerUrl")).toString());
    if (persistedInstallerUrl.isValid())
        m_assetUrls.insert(m_manifest.installerAsset, persistedInstallerUrl);
    // Installing is only true while this process is handing off to the
    // installer. A successful install restarts as the newer version (UpToDate
    // above), so a persisted Installing that survives to here means the
    // installer never finished. Offer the restart again instead of an
    // action-less "updating" screen that also suppresses automatic checks.
    if (m_state == Installing)
        m_state = Ready;
    if (m_state == Ready &&(m_installerPath.isEmpty() || !QFileInfo(m_installerPath).isFile()))
        m_state = Paused;
    rebuildPresentation();
}

void UpdateService::loadSeedState()
{
    QFile file(QDir(m_cacheRoot).filePath(QStringLiteral("state.json")));
    if (!file.open(QIODevice::ReadOnly))
        return;
    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !document.isObject())
        return;
    const QJsonObject object = document.object();
    QString manifestPath;
    QString signaturePath;
    if (!safeRelativePath(m_cacheRoot, object.value(QStringLiteral("manifest")).toString(),
                           &manifestPath)
        || !safeRelativePath(m_cacheRoot, object.value(QStringLiteral("signature")).toString(),
                              &signaturePath))
        return;
    QFile manifestFile(manifestPath);
    QFile signatureFile(signaturePath);
    if (!manifestFile.open(QIODevice::ReadOnly) || !signatureFile.open(QIODevice::ReadOnly))
        return;
    const State requested = stateFromName(object.value(QStringLiteral("state")).toString());
    const bool seen = object.value(QStringLiteral("seen")).toBool(false);
    QString error;
    if (!restoreManifest(manifestFile.readAll(), readVerifiedSignature(signatureFile.readAll()),
                         requested, seen, &error))
        return;
    m_seenVersion = seen ? m_latestReleaseKey : QString();
    rebuildPresentation();
}

bool UpdateService::restoreManifest(const QByteArray& manifestBytes,
                                    const QByteArray& signatureBytes, State requestedState,
                                    bool seen, QString* error)
{
    QString verifyError;
    if (!verifyEd25519Raw(manifestBytes, signatureBytes, embeddedUpdatePublicKey(), &verifyError)) {
        fail(error, QStringLiteral("invalid_manifest_signature"));
        return false;
    }
    const auto parsed = parseManifest(manifestBytes, error);
    if (!parsed)
        return false;
    return applyManifest(*parsed, manifestBytes, signatureBytes, requestedState, seen, error);
}

bool UpdateService::applyManifest(const Manifest& manifest, const QByteArray& manifestBytes,
                                  const QByteArray& signatureBytes, State requestedState,
                                  bool seen, QString* error)
{
    const bool hasPlatformDownloads = manifest.schemaVersion == 2;
    if ((manifest.schemaVersion != 1 && !hasPlatformDownloads)
        || (hasPlatformDownloads && !m_hooks.openUrl)
        || manifest.version.canonical().isEmpty()) {
        fail(error, QStringLiteral("invalid_manifest"));
        return false;
    }
    m_manifest = manifest;
    m_latestVersion = manifest.version.canonical();
    m_latestReleaseKey = releaseKey(manifest);
    m_verifiedManifestBytes = manifestBytes;
    m_verifiedSignatureBytes = signatureBytes;
    m_hasChronicle = true;
    if (seen)
        m_seenVersion = m_latestReleaseKey;

    // Signed release ordering with downgrade protection. Sequences
    // distinguish approved builds at the SAME displayed version (no-account
    // 1.1.9 -> account 1.1.9); both ends are signed (manifest field, and the
    // installed side read from the verified chronicle seed in
    // loadInstalledChronicle). Rules:
    //   - Sequenced offer vs verified installed sequence: a strictly OLDER
    //     displayed version is never offered regardless of sequence; equal or
    //     newer displayed versions order by sequence, so the later approved
    //     account build reaches the earlier no-account build while
    //     equal/older sequences stay UpToDate (no repeat offers).
    //   - Legacy (unsequenced) offers keep version-only order.
    //   - A sequenced offer against a MISSING/CORRUPT/unverified installed
    //     identity (sequence 0) does NOT treat the sequence as proof: with no
    //     trusted installed ordering identity, only a strictly newer
    //     displayed version may be offered.
    const int installedComparison = manifest.version.compare(m_installedVersion);
    int order;
    if (manifest.sequence > 0 && m_installedSequence > 0) {
        order = installedComparison < 0
            ? -1
            : (manifest.sequence == m_installedSequence
                   ? 0
                   : (manifest.sequence > m_installedSequence ? 1 : -1));
    } else {
        order = installedComparison;
    }
    if (m_hooks.openUrl) {
        m_updateAvailable = installedComparison > 0 && !availableManualPackages().isEmpty();
        m_unseenUpdate = m_updateAvailable && m_seenVersion != m_latestReleaseKey;
        m_state = installedComparison > 0 ? ManualUpdateRequired : UpToDate;
    } else if (manifest.minimumUpdaterVersion.compare(m_installedVersion) > 0) {
        m_updateAvailable = false;
        m_unseenUpdate = false;
        m_state = ManualUpdateRequired;
    } else if (order <= 0) {
        m_updateAvailable = false;
        m_unseenUpdate = false;
        m_state = UpToDate;
    } else if (m_failedVersion == m_latestReleaseKey) {
        m_updateAvailable = false;
        m_unseenUpdate = false;
        m_state = VerificationFailure;
    } else {
        m_updateAvailable = true;
        m_unseenUpdate = m_seenVersion != m_latestReleaseKey;
        if (requestedState == Ready || requestedState == Installing || requestedState == Paused
            || requestedState == RecoverableError || requestedState == VerificationFailure
            || requestedState == ManualUpdateRequired)
            m_state = requestedState;
        else
            m_state = Available;
    }
    rebuildPresentation();
    return true;
}

void UpdateService::rebuildPresentation()
{
    // Offered-release selector: choose the manifest the gallery renders.
    // When a verified newer release is offered, render its chapters; otherwise
    // render the installed chronicle's (the bundled signed seed). The selector
    // is the single authority — the renderer never branches on version identity.
    //
    // Third branch — the loaded-manifest fallback: if a chronicle is loaded
    // (m_hasChronicle) but no installed chronicle verified AND no newer release
    // is offered, still render the loaded manifest's release metadata. This
    // covers two real cases without special-casing either: (1) a test-key build
    // where the production-signed installed chronicle cannot verify, so the
    // gallery would otherwise drop to its empty JS fallback and lose the
    // fixture's release title/summary/chapters; (2) any shipping build where
    // the installed seed is absent or unreadable but a fetched manifest is
    // present. Restores the pre-installed-chronicle behavior of using m_manifest
    // directly whenever no better authority is available.
    const bool offerNewer = newerReleaseOffered();
    const Manifest* active = nullptr;
    QString artworkRoot;
    if (offerNewer) {
        active = &m_manifest;
        artworkRoot = QDir(m_cacheRoot).filePath(QStringLiteral("artwork"));
    } else if (m_installedChronicle) {
        active = &m_installedChronicle->manifest;
        artworkRoot = m_installedChronicle->artworkRoot;
    } else if (m_hasChronicle) {
        active = &m_manifest;
        artworkRoot = QDir(m_cacheRoot).filePath(QStringLiteral("artwork"));
    }

    m_release.clear();
    m_highlights.clear();
    if (active) {
        m_release.insert(QStringLiteral("version"), active->version.canonical());
        m_release.insert(QStringLiteral("tag"), active->tag);
        m_release.insert(QStringLiteral("eyebrow"), active->eyebrow);
        m_release.insert(QStringLiteral("title"), active->title);
        m_release.insert(QStringLiteral("summary"), active->summary);
        m_release.insert(QStringLiteral("notesUrl"), active->notesUrl);
        m_release.insert(QStringLiteral("installerAsset"), active->installerAsset);
        m_release.insert(QStringLiteral("installerSize"), active->installerSize);
        m_release.insert(QStringLiteral("minimumUpdaterVersion"),
                         active->minimumUpdaterVersion.canonical());

        QHash<QString, QByteArray> artworkDigests;
        for (const Artwork& artwork : active->artwork)
            artworkDigests.insert(artwork.assetName, artwork.sha256);
        for (const Highlight& highlight : active->highlights)
            m_highlights.append(highlightMap(highlight, artworkRoot, artworkDigests));
    }

    // The offered-release identity changed signal is discrete: it fires only
    // when offerNewer differs from the last-emitted state, never on every
    // changed(). This is the reliable trigger for the gallery's chronicle-swap
    // crossfade + chapter-index reset, including the same-chapter-count path
    // (5↔5) that onChapterCountChanged cannot detect.
    if (offerNewer != m_offeredIsNewer) {
        m_offeredIsNewer = offerNewer;
        emit offeredReleaseChanged();
    }
    emitChanged();
}

bool UpdateService::newerReleaseOffered() const
{
    // A verified compatible offer shows its own chronicle while actionable.
    if (!m_hasChronicle || !m_updateAvailable)
        return false;
    switch (m_state) {
    case Available:
    case Downloading:
    case Paused:
    case Verifying:
    case Ready:
        return true;
    case ManualUpdateRequired:
        return m_manifest.schemaVersion == 2;
    default:
        return false;
    }
}

void UpdateService::loadInstalledChronicle()
{
    if (m_hooks.installedChronicleManifestPath.isEmpty()
        || m_hooks.installedChronicleSignaturePath.isEmpty())
        return;
    QString error;
    auto loaded = InstalledChronicle::load(m_hooks.installedChronicleManifestPath,
                                           m_hooks.installedChronicleSignaturePath,
                                           m_hooks.installedChronicleArtworkRoot,
                                           m_installedVersion, &error);
    if (loaded) {
        // The bundled seed is signed, so its sequence is the trusted
        // installed-side ordering identity for edition comparisons.
        m_installedSequence = loaded->manifest.sequence;
        m_installedChronicle = std::move(loaded);
    }
    // On failure (bad signature, corrupt manifest, version mismatch) we leave
    // m_installedChronicle empty — the gallery degrades honestly to the
    // empty-list fallback at rest. No unverified chronicle is ever exposed.
}

void UpdateService::fetchMissingArtwork()
{
    if (!m_hooks.fetchArtwork || m_assetUrls.isEmpty())
        return;
    for (const Artwork& artwork : m_manifest.artwork) {
        QString pathError;
        const QString path = m_cache.artworkPath(artwork.assetName, &pathError);
        if (path.isEmpty())
            continue;
        QFileInfo info(path);
        bool valid = info.isFile() && info.size() >= 0 && info.size() <= kArtworkCapBytes;
        if (valid) {
            QFile file(path);
            valid = file.open(QIODevice::ReadOnly)
                && QCryptographicHash::hash(file.readAll(), QCryptographicHash::Sha256)
                       == artwork.sha256;
        }
        if (valid)
            continue;
        const auto url = m_assetUrls.value(artwork.assetName);
        if (!url.isValid())
            continue;
        m_hooks.fetchArtwork(artwork.assetName, url, kArtworkCapBytes,
            [this, assetName = artwork.assetName](const QByteArray& bytes) {
                for (const Artwork& expected : m_manifest.artwork) {
                    if (expected.assetName != assetName)
                        continue;
                    m_cache.writeArtwork(assetName, bytes, expected.sha256, nullptr);
                    rebuildPresentation();
                    return;
                }
            },
            [](const QString&) {});
    }
}

void UpdateService::persist()
{
    if (!m_hasChronicle || m_verifiedManifestBytes.isEmpty() || m_verifiedSignatureBytes.isEmpty())
        return;
    if (!QDir().mkpath(m_cacheRoot))
        return;
    QJsonObject object;
    object.insert(QStringLiteral("schemaVersion"), kServiceSchemaVersion);
    // Rediscover the separate signed descriptor after restarting the app.
    // A cached ZIP must never be restored through the full-installer path.
    const bool deltaState = m_windowsDelta.has_value();
    object.insert(QStringLiteral("state"), stateName(
        deltaState && (m_readyWindowsDelta || m_state == Downloading || m_state == Verifying)
            ? Available : m_state));
    object.insert(QStringLiteral("latestVersion"), m_latestVersion);
    object.insert(QStringLiteral("lastCheckMs"), m_lastCheckMs);
    object.insert(QStringLiteral("etag"), deltaState ? QString{} : m_etag);
    // loadPersisted() re-keys the seen latch from this flag after restoring
    // the manifest; writing it keeps a seen release seen across restarts
    // (legacy and sequenced release keys alike). Older state files without
    // the flag keep their historical reload behavior.
    object.insert(QStringLiteral("seen"),
                  !m_latestReleaseKey.isEmpty()
                      && m_seenVersion == m_latestReleaseKey);
    object.insert(QStringLiteral("seenVersion"), m_seenVersion);
    // Release identity for restoring the seen/failed latches: the release
    // key ("seq:N" for sequenced manifests, canonical version for legacy).
    // Older state files without it keep the legacy latestVersion comparison.
    object.insert(QStringLiteral("latestReleaseKey"), m_latestReleaseKey);
    object.insert(QStringLiteral("failedVersion"), m_failedVersion);
    object.insert(QStringLiteral("receivedBytes"), m_receivedBytes);
    object.insert(QStringLiteral("totalBytes"), m_totalBytes);
    object.insert(QStringLiteral("installerPath"), m_readyWindowsDelta ? QString{} : m_installerPath);
    object.insert(QStringLiteral("installerUrl"),
                  m_assetUrls.value(m_manifest.installerAsset).toString());
    object.insert(QStringLiteral("manifestBase64"), QString::fromLatin1(
        m_verifiedManifestBytes.toBase64()));
    object.insert(QStringLiteral("signatureHex"), QString::fromLatin1(
        m_verifiedSignatureBytes.toHex()));
    QSaveFile file(QDir(m_cacheRoot).filePath(QStringLiteral("service-state.json")));
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(object).toJson(QJsonDocument::Compact));
        file.commit();
    }
}

void UpdateService::startAutomaticChecks()
{
    if (!m_automaticTimer.isActive())
        m_automaticTimer.start();
    if (m_checkInFlight || m_state == Downloading || m_state == Paused
        || m_state == Verifying || m_state == Ready || m_state == Installing)
        return;
    const qint64 current = nowMs();
    if (m_lastCheckMs >= 0 && current >= m_lastCheckMs
        && current - m_lastCheckMs < kAutomaticCheckIntervalMs)
        return;
    checkNow();
}

void UpdateService::checkNow()
{
    if (m_checkInFlight || m_state == Installing)
        return;
    if (!m_hooks.checkLatest) {
        if (m_hasChronicle)
            setState(m_state);
        else
            setState(Idle);
        return;
    }
    m_checkInFlight = true;
    m_updateError.clear();
    m_stateBeforeCheck = m_state;
    m_lastCheckMs = nowMs();
    if (m_automaticTimer.isActive())
        m_automaticTimer.start();
    setState(Checking);
    persist();
    m_hooks.checkLatest(m_etag, [this](const ReleaseCheckResult& result) {
        handleRelease(result);
    });
}

void UpdateService::handleRelease(const ReleaseCheckResult& result)
{
    m_checkInFlight = false;
    if (result.status == ReleaseCheckResult::Status::NotModified) {
        setState(m_hasChronicle ? m_stateBeforeCheck : UpToDate);
        persist();
        emitChanged();
        return;
    }
    const bool manualUpdateRequired =
        result.status == ReleaseCheckResult::Status::ManualUpdateRequired;
    if (result.status != ReleaseCheckResult::Status::Valid && !manualUpdateRequired) {
        m_updateError = result.status == ReleaseCheckResult::Status::NetworkError
            ? QStringLiteral("Could not check for updates")
            : QStringLiteral("Could not verify the release");
        setState(m_hasChronicle ? m_stateBeforeCheck : Idle);
        persist();
        emitChanged();
        return;
    }

    if (m_failedVersion != releaseKey(result.manifest))
        m_failedVersion.clear();
    const bool seen = m_seenVersion == releaseKey(result.manifest);
    QString error;
    bool accepted = false;
    if (!result.verifiedManifestBytes.isEmpty() && !result.verifiedSignatureBytes.isEmpty()) {
        accepted = restoreManifest(result.verifiedManifestBytes, result.verifiedSignatureBytes,
                                   manualUpdateRequired ? ManualUpdateRequired : Available,
                                   seen, &error);
    } else {
        accepted = applyManifest(result.manifest, {}, {},
                                 manualUpdateRequired ? ManualUpdateRequired : Available,
                                 seen, &error);
    }
    if (!accepted) {
        m_updateError = QStringLiteral("Could not verify the release");
        setState(m_hasChronicle ? m_stateBeforeCheck : Idle);
        persist();
        return;
    }
    m_etag = result.etag;
    m_assetUrls = result.assetUrls;
    m_windowsDelta = result.windowsDelta;
    m_windowsDeltaBytes = result.windowsDeltaBytes;
    m_windowsDeltaSignature = result.windowsDeltaSignature;
    m_readyWindowsDelta = false;
    m_installerPath.clear();
    m_receivedBytes = 0;
    m_totalBytes = result.manifest.installerSize;
    persist();
    fetchMissingArtwork();
    emitChanged();
}

void UpdateService::download()
{
    if (!m_hasChronicle || !m_updateAvailable
        || (m_state != Available && m_state != Paused && m_state != RecoverableError))
        return;
    if (!m_hooks.startDownload) {
        handleDownloadFailed(QStringLiteral("download_unavailable"), true);
        return;
    }

    const bool useDelta = m_windowsDelta && m_hooks.canUseWindowsDelta && m_hooks.installWindowsDelta
        && m_windowsDelta->baseVersion.compare(m_installedVersion) == 0
        && m_hooks.canUseWindowsDelta(*m_windowsDelta);
    startPackageDownload(useDelta);
}

void UpdateService::startPackageDownload(bool useDelta)
{
    DownloadRequest request;
    request.version = m_manifest.version;
    request.assetName = useDelta ? m_windowsDelta->assetName : m_manifest.installerAsset;
    request.url = m_assetUrls.value(request.assetName);
    request.expectedSize = useDelta ? m_windowsDelta->assetSize : m_manifest.installerSize;
    request.expectedSha256 = useDelta ? m_windowsDelta->assetSha256 : m_manifest.installerSha256;
    m_readyWindowsDelta = false;
    m_state = Downloading;
    m_receivedBytes = 0;
    m_totalBytes = request.expectedSize;
    emitChanged();
    persist();
    m_hooks.startDownload(request,
        [this](qint64 received, qint64 total, qint64) {
            m_receivedBytes = qMax<qint64>(0, received);
            m_totalBytes = qMax<qint64>(0, total);
            setState(m_totalBytes > 0 && m_receivedBytes >= m_totalBytes ? Verifying
                                                                         : Downloading);
            emitChanged();
            persist();
        },
        [this, useDelta](const QString& path) {
            m_readyWindowsDelta = useDelta;
            m_installerPath = path;
            m_receivedBytes = m_totalBytes;
            setState(Ready);
            persist();
            emitChanged();
        },
        [this, useDelta](const QString& errorCode, bool resumable) {
            if (useDelta && errorCode != QStringLiteral("cancelled")) {
                m_windowsDelta.reset();
                m_etag.clear();
                startPackageDownload(false);
                return;
            }
            handleDownloadFailed(errorCode, resumable);
        });
}

void UpdateService::handleDownloadFailed(const QString& errorCode, bool resumable)
{
    if (errorCode == QStringLiteral("cancelled")) {
        setState(Paused);
    } else if (errorCode.contains(QStringLiteral("sha256"))
               || errorCode.contains(QStringLiteral("signature"))
               || errorCode == QStringLiteral("verification_failed")) {
        m_failedVersion = m_latestReleaseKey;
        m_updateAvailable = false;
        m_unseenUpdate = false;
        setState(VerificationFailure);
    } else {
        setState(resumable ? Paused : RecoverableError);
    }
    persist();
    emitChanged();
}

void UpdateService::cancelDownload()
{
    if (m_state != Downloading && m_state != Verifying)
        return;
    if (m_hooks.cancelDownload)
        m_hooks.cancelDownload();
    setState(Paused);
    persist();
}

void UpdateService::markSeen()
{
    if (!m_hasChronicle || m_latestVersion.isEmpty())
        return;
    m_seenVersion = m_latestReleaseKey;
    m_unseenUpdate = false;
    persist();
    emitChanged();
}

void UpdateService::restartAndUpdate()
{
    if (m_state != Ready || m_installerPath.isEmpty()
        || (!m_hooks.installLauncher && !m_hooks.verifyAndInstallFull))
        return;
    QString error;
    setState(Installing);
    if (m_readyWindowsDelta) {
        if (!m_windowsDelta || !m_hooks.installWindowsDelta(
                m_installerPath, *m_windowsDelta, m_windowsDeltaBytes, m_windowsDeltaSignature,
                m_verifiedManifestBytes, m_verifiedSignatureBytes, &error)) {
            m_windowsDelta.reset();
            m_readyWindowsDelta = false;
            m_installerPath.clear();
            m_etag.clear();
            startPackageDownload(false);
            return;
        }
    } else if (m_hooks.verifyAndInstallFull) {
        m_hooks.verifyAndInstallFull(m_installerPath, m_manifest,
                                    [this](bool launched) { finishInstallHandoff(launched); });
        return;
    } else if (!m_hooks.installLauncher(m_installerPath, m_manifest.version, &error)) {
        finishInstallHandoff(false);
        return;
    }
    finishInstallHandoff(true);
}

void UpdateService::finishInstallHandoff(bool launched)
{
    if (!launched) {
        m_installerPath.clear();
        setState(RecoverableError);
        persist();
        return;
    }
    persist();
    // Installer holds /WAITPID=<our PID>; request our own shutdown so it
    // doesn't idle out its wait. State is already persisted above.
    if (m_hooks.requestShutdown)
        m_hooks.requestShutdown();
}

} // namespace Colosseum::Update
