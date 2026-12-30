#include "SceneCoordinator.h"

#include "../mpvitem.h"
#include "../../vinyl/VinylLocalSource.h"

#include <QFileInfo>
#include <QCryptographicHash>
#include <QDir>
#include <QStandardPaths>
#include <utility>

namespace {
const auto lane = QStringLiteral("theatre-scene");
constexpr int maxReferences = 12;
constexpr qint64 frameAgeMs = 2000;
constexpr qint64 songAgeMs = 16000;

QVariantMap state(const QString &status, const QString &message)
{
    return {{"status", status}, {"message", message}};
}

int selectedAudio(MpvItem *player)
{
    const auto id = player->audioTrack();
    int ordinal = 0;
    for (const auto &value : player->audioTracks()) {
        const auto track = value.toMap();
        if (track.value("external").toBool()) continue;
        ++ordinal;
        if (track.value("id").toString() == id) return ordinal;
    }
    return -1;
}
}

SceneCoordinator::SceneCoordinator(QObject *parent) : QObject(parent)
{
    m_clock.setInterval(250);
    connect(&m_clock, &QTimer::timeout, this, &SceneCoordinator::tick);
    connect(&m_people, &ScenePeople::profileReady, this, [this](const QVariantMap &person) {
        if (m_player) publish(m_person, person);
    });
    connect(&m_people, &ScenePeople::animeReady, this, [this](const QVariantList &rows) {
        if (!m_player || !anime()) return;
        m_gallery = rows;
        m_provider = rows.isEmpty() ? QString() : QStringLiteral("AniList");
        m_providerUrl = rows.value(0).toMap().value("sourceUrl").toUrl();
        publish(m_visual, state(rows.isEmpty() ? "empty" : "characters", {}));
    });
    connect(&m_soundtrack, &SceneSoundtrack::finished, this, [this](const QVariantMap &album) {
        if (m_player) publish(m_album, album);
    });
    connect(&m_facts, &SceneFacts::result, this,
            [this](quint64 id, qint64 at, const QVariantMap &data) {
        if (m_player && id == m_factId && !m_player->coreSeeking() && qAbs(position() - at) < 500)
            publish(m_knowledge, data);
    });
    connect(&m_audio, &SceneAudio::result, this,
            [this](quint64 id, qint64 at, const QVariantMap &data) {
        if (m_player && id == m_songId && !m_player->coreSeeking() && qAbs(position() - at) < songAgeMs) {
            if (data.value("status") == "ready")
                m_facts.rememberMusic(m_factId, at, data.value("track").toMap());
            publish(m_music, data);
        }
    });
    connect(&m_credits, &SceneCredits::finished, this,
            [this](const QVariantList &rows, const QString &provider, const QUrl &url, const QString &error) {
        if (!m_player) return;
        m_provider = provider;
        m_providerUrl = url;
        m_gallery = rows;
        if (rows.isEmpty()) {
            publish(m_visual, state("unavailable", error));
            return;
        }
        if (!m_matching || rows.first().toMap().value("displayOnly").toBool()) {
            m_matching = false;
            m_visual = state("credits", {});
            Q_EMIT changed();
            return;
        }
        m_faces.begin(++m_castId, rows, false);
        Q_EMIT changed();
        tick();
    });
    connect(&m_faces, &SceneVisual::result, this,
            [this](quint64 id, qint64 at, const QVariantMap &data) {
        if (!m_player || id != m_castId) return;
        if (at >= 0 && (m_player->coreSeeking() || qAbs(position() - at) >= frameAgeMs)) return;
        // Title credits are still useful when frame identification is unavailable.
        m_facePosition = data.value("status") == "ready" ? at : -1;
        publish(m_visual, data);
    });
}

SceneCoordinator::~SceneCoordinator() { stop(); }

void SceneCoordinator::publish(QVariantMap &current, const QVariantMap &value)
{
    if (current == value) return;
    current = value;
    Q_EMIT changed();
}

void SceneCoordinator::begin(QObject *player, const QString &mediaId, const QVariantMap &metadata,
                             const QString &trustedStreamUrl, QObject *vinylSource, const QString &profileId)
{
    stop();
    m_player = qobject_cast<MpvItem *>(player);
    if (!m_player || m_player->currentUrl().isEmpty()) {
        invalidate();
        return;
    }
    m_mediaId = mediaId;
    const auto cache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const auto scope = QCryptographicHash::hash(profileId.toUtf8(), QCryptographicHash::Sha256).toHex();
    m_profileCache = profileId.isEmpty() || cache.isEmpty() ? QString()
        : QDir(cache).filePath(QStringLiteral("profiles/") + QString::fromLatin1(scope));
    m_faces.setCacheRoot(m_profileCache);
    m_source = m_player->currentUrl().toString(QUrl::FullyEncoded);
    m_trusted = !trustedStreamUrl.isEmpty() && m_source == trustedStreamUrl;
    m_vinyl = qobject_cast<VinylLocalSource *>(vinylSource);
    if (m_vinyl) {
        connect(m_vinyl, &VinylLocalSource::completed, this, &SceneCoordinator::received);
        connect(m_vinyl, &VinylLocalSource::profileLeaving, this, &SceneCoordinator::invalidate);
    }
    connect(m_player, &MpvItem::playbackGenerationChanged, this, &SceneCoordinator::invalidate);
    connect(m_player, &MpvItem::currentUrlChanged, this, &SceneCoordinator::invalidate);
    connect(m_player, &QObject::destroyed, this, &SceneCoordinator::invalidate);
    connect(m_player, &MpvItem::audioTrackChanged, this, [this] {
        clearMusic();
        refreshFacts();
    });
    connect(m_player, &MpvItem::durationChanged, this, &SceneCoordinator::refreshFacts);
    connect(m_player, &MpvItem::chaptersChanged, this, &SceneCoordinator::refreshFacts);
    connect(m_player, &MpvItem::coreSeekingChanged, this, [this] {
        if (m_player->coreSeeking()) seek();
        else tick();
    });
    m_metadata = metadata;
    m_title = SceneIdentity::resolve(mediaId, metadata);
    Q_EMIT changed();
    loadCredits();
    refreshFacts();
    m_clock.start();
    tick();
}

void SceneCoordinator::invalidate()
{
    stop();
    Q_EMIT ended();
}

void SceneCoordinator::stop()
{
    m_clock.stop();
    disconnect(m_frame);
    if (m_player) disconnect(m_player, nullptr, this, nullptr);
    m_player.clear();
    clearMusic();
    if (m_vinyl) disconnect(m_vinyl, nullptr, this, nullptr);
    m_vinyl.clear();
    ++m_castId;
    ++m_factId;
    m_credits.cancel();
    m_faces.cancel();
    m_facts.cancel();
    m_profileCache.clear();
    m_metadata.clear();
    m_knowledge.clear();
    resetTitle();
    m_lastSample = m_facePosition = m_previous = -1;
    m_sampleClock.invalidate();
}

void SceneCoordinator::resetTitle()
{
    m_matching = false;
    m_people.cancel();
    m_soundtrack.cancel();
    m_title = {};
    m_album.clear();
    m_person.clear();
    m_gallery.clear();
    m_visual.clear();
    m_provider.clear();
    m_providerUrl.clear();
}

qint64 SceneCoordinator::position() const
{
    return m_player ? qMax<qint64>(0, qRound64(m_player->position() * 1000)) : -1;
}

void SceneCoordinator::updateMetadata(const QVariantMap &metadata)
{
    if (!m_player || m_metadata == metadata) return;
    const auto next = SceneIdentity::resolve(m_mediaId, metadata);
    const bool changedTitle = next.id != m_title.id;
    if (changedTitle) {
        clearMusic();
        disconnect(m_frame);
        m_frame = {};
        ++m_castId;
        m_credits.cancel();
        m_faces.cancel();
        m_lastSample = m_facePosition = -1;
        resetTitle();
    }
    m_title = next;
    m_metadata = metadata;
    Q_EMIT changed();
    if (changedTitle) loadCredits();
    refreshFacts();
}

void SceneCoordinator::refreshFacts()
{
    if (!m_player) return;
    auto info = m_metadata;
    QVariantList chapters;
    for (const auto &chapter : m_player->chapters()) {
        const double start = chapter.toMap().value("startSec", -1).toDouble();
        if (start >= 0 && start < 864000)
            chapters.append(QVariantMap{{"startMs", qRound64(start * 1000)}});
    }
    info.insert("mpvChapters", chapters);
    info.insert("durationMs", qRound64(m_player->duration() * 1000));
    m_facts.begin(++m_factId, m_mediaId, m_source, info,
                  m_title.id == m_mediaId ? m_profileCache : QString(), selectedAudio(m_player));
    if (!m_player->coreSeeking()) m_facts.update(m_factId, position());
}

void SceneCoordinator::seek()
{
    disconnect(m_frame);
    m_frame = {};
    m_previous = m_lastSample = m_facePosition = -1;
    m_sampleClock.invalidate();
    clearMusic();
    publish(m_knowledge, {});
    if (m_matching && !m_gallery.isEmpty() && m_visual.value("status") != "unavailable")
        m_faces.begin(++m_castId, m_gallery, false);
}

void SceneCoordinator::tick()
{
    if (!m_player || m_player->coreSeeking()) return;
    const auto now = position();
    if (m_previous >= 0 && (now + 150 < m_previous || now > m_previous + 2000)) seek();
    if (m_previous != now) m_facts.update(m_factId, now);
    m_previous = now;
    if (m_facePosition >= 0 && qAbs(now - m_facePosition) >= frameAgeMs) {
        m_facePosition = -1;
        publish(m_visual, state("loading", tr("Checking the current frame…")));
    }
    if (m_songPosition >= 0 && qAbs(now - m_songPosition) >= songAgeMs) clearMusic();
    if (m_matching && !m_gallery.isEmpty() && m_visual.value("status") != "unavailable") sample(now);
}

void SceneCoordinator::sample(qint64 now)
{
    if (m_frame || now == m_lastSample || (m_sampleClock.isValid() && m_sampleClock.elapsed() < 950)) return;
    if (!m_player->requestVideoSample(true)) return; // Yield to an outstanding HUD capture.
    m_lastSample = now;
    m_sampleClock.start();
    const auto id = m_castId;
    m_frame = connect(m_player, &MpvItem::videoSampleReady, this, [this, id, now](const QImage &frame) {
        m_frame = {};
        if (!m_player || id != m_castId || m_player->coreSeeking()) return;
        if (frame.isNull()) m_lastSample = -1;
        m_faces.submit(id, now, frame);
    }, Qt::SingleShotConnection);
}

void SceneCoordinator::identifyCast()
{
    m_matching = !anime();
    loadCredits();
}

void SceneCoordinator::loadCredits()
{
    if (!m_player || m_title.id.isEmpty()) return;
    disconnect(m_frame);
    m_frame = {};
    m_lastSample = m_facePosition = -1;
    ++m_castId;
    m_faces.cancel();
    m_gallery.clear();
    m_provider.clear();
    m_providerUrl.clear();
    publish(m_visual, state("loading", tr("Checking cast credits…")));
    if (anime()) m_people.anime(m_title.id, m_title.metadata);
    else m_credits.load(m_title.id, m_title.metadata);
}

void SceneCoordinator::showPerson(const QString &id)
{
    if (!m_player || anime()) return;
    if (id.isEmpty()) {
        m_people.cancel();
        publish(m_person, {});
        return;
    }
    for (const auto &item : std::as_const(m_gallery)) {
        if (item.toMap().value("id").toString() != id) continue;
        publish(m_person, {{"loading", true}});
        m_people.profile(id, m_title.metadata);
        return;
    }
}

void SceneCoordinator::discoverAlbum()
{
    if (!m_player || !m_title.id.startsWith("tt") || m_album.value("loading").toBool()) return;
    publish(m_album, {{"loading", true}});
    m_soundtrack.lookup(m_title.id, m_title.metadata);
}

void SceneCoordinator::clearMusic()
{
    ++m_songId;
    m_audio.cancel();
    if (m_request >= 0 && m_vinyl) m_vinyl->cancel(lane);
    m_request = m_candidate = -1;
    m_songPosition = -1;
    m_references.clear();
    m_destinations.clear();
    publish(m_music, {});
}

void SceneCoordinator::identifyMusic(const QString &albumQuery)
{
    if (!m_player || m_player->coreSeeking()) return;
    clearMusic();
    m_songPosition = position();
    if (m_vinyl && !albumQuery.trimmed().isEmpty())
        m_request = m_vinyl->request(lane, "search", albumQuery.trimmed());
    if (m_request < 0) {
        publish(m_music, state("unavailable", tr("Choose local music files to compare.")));
        return;
    }
    publish(m_music, state("loading", tr("Checking your Vinyl library…")));
}

void SceneCoordinator::received(const QString &key, int request, const QVariant &data, const QString &error)
{
    if (!m_player || !m_vinyl || key != lane || request != m_request) return;
    m_request = -1;
    if (m_candidate < 0) {
        for (const auto &value : data.toList()) {
            const auto album = value.toMap();
            if (album.value("origin") != "local") continue;
            const auto tracks = album.value("tracks").toList();
            for (int i = 0; i < tracks.size() && m_references.size() < maxReferences; ++i) {
                const auto track = tracks.at(i).toMap();
                const auto id = track.value("id").toString();
                if (id.isEmpty() || m_destinations.contains(id)) continue;
                auto artist = track.value("artists").toStringList().join(", ");
                if (artist.isEmpty()) artist = album.value("artists").toStringList().join(", ");
                m_references.append(QVariantMap{{"vinylId", id}, {"title", track.value("title")},
                    {"album", album.value("title")}, {"artist", artist}, {"artwork", album.value("artwork")}});
                m_destinations.insert(id, {{"record", album}, {"trackIndex", i}, {"trackId", id},
                    {"destination", QVariantMap{{"kind", "song"}, {"id", id}}}});
            }
            if (m_references.size() >= maxReferences) break;
        }
        if (m_references.isEmpty()) {
            publish(m_music, state("empty", tr("No matching local album. Choose tracks to compare.")));
            return;
        }
    } else if (error.isEmpty()) {
        const auto resolved = data.toMap();
        auto item = m_references.at(m_candidate).toMap();
        if (resolved.value("origin") == "local" && resolved.value("trackId") == item.value("vinylId")) {
            item.insert("path", resolved.value("url"));
            m_references[m_candidate] = item;
        }
    }
    nextReference();
}

void SceneCoordinator::nextReference()
{
    // Resolve identity one at a time in Vinyl's private request lane, including renamed files.
    while (++m_candidate < m_references.size()) {
        const auto id = m_references.at(m_candidate).toMap().value("vinylId").toString();
        m_request = m_vinyl->request(lane, "resolve", id);
        if (m_request >= 0) return;
    }
    match();
}

void SceneCoordinator::compareFiles(const QList<QUrl> &files)
{
    if (!m_player || m_player->coreSeeking() || files.isEmpty()) return;
    clearMusic();
    m_songPosition = position();
    for (const auto &url : files) {
        if (!url.isLocalFile() || !url.authority().isEmpty()) continue;
        const QFileInfo file(url.toLocalFile());
        if (!VinylLocalSource::isAudioSuffix(file.suffix())) continue;
        m_references.append(QVariantMap{{"path", url.toString(QUrl::FullyEncoded)},
                                       {"title", file.completeBaseName()}});
        if (m_references.size() >= maxReferences) break;
    }
    match();
}

void SceneCoordinator::match()
{
    m_audio.identify(m_songId, m_songPosition, m_source, selectedAudio(m_player), m_references, m_trusted);
}

QVariantMap SceneCoordinator::vinylTarget() const
{
    // Only an identity resolved by the current profile may navigate directly. A cue sheet
    // or a file name supplies plain search text, never a trusted Vinyl record or URL.
    const auto local = m_music.value("track").toMap();
    const auto track = local.isEmpty() ? m_knowledge.value("track").toMap() : local;
    if (track.isEmpty()) return {};
    const auto id = local.value("vinylId").toString();
    if (m_destinations.contains(id)) return m_destinations.value(id);
    return {{"query", (track.value("title").toString() + " " + track.value("artist").toString()).trimmed()}};
}
