#include "SceneFacts.h"

#include <QCryptographicHash>
#include <QDate>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPromise>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUrl>
#include <QXmlStreamReader>
#include <algorithm>
#include <mutex>

namespace {

constexpr qint64 maxDurationMs = 24 * 60 * 60 * 1000;
constexpr int maxSheetBytes = 512 * 1024;

QString plain(const QVariant &value, int limit = 160)
{
    if (value.typeId() != QMetaType::QString)
        return {};
    const auto s = value.toString();
    if (s.size() > limit || s.contains('<') || s.contains('>') || s.contains(QChar::Null))
        return {};
    return s.simplified();
}

QString names(const QVariant &field)
{
    if (field.typeId() == QMetaType::QString)
        return plain(field);
    const auto list = field.toList();
    QStringList parts;
    for (const auto &item : list) {
        const QString name = plain(item.typeId() == QMetaType::QVariantMap
                                       ? item.toMap().value("name") : item, 80);
        if (!name.isEmpty())
            parts.append(name);
        if (parts.size() == 4)
            break;
    }
    return parts.join(", ");
}

QVariantMap fact(const QString &text, const QString &source, const QString &url,
                 qint64 start = -1, qint64 end = -1)
{
    return {{"text", text}, {"source", source}, {"sourceUrl", url},
            {"startMs", start}, {"endMs", end}, {"scope", start < 0 ? "title" : "scene"}};
}

QString date(const QVariant &field)
{
    const QString raw = plain(field, 48);
    if (raw.size() > 10 && raw.at(10) != 'T')
        return {};
    return QDate::fromString(raw.left(10), Qt::ISODate).toString(Qt::ISODate);
}

// TheatreApi can fall back from Cinemeta to an extension. Never guess the provider,
// expose an episode synopsis, or present a series credit as an episode credit.
QVariantList titleFacts(const QString &id, const QVariantMap &meta)
{
    static const QRegularExpression episode(R"(^(.+):(\d+):(\d+)$)");
    const auto ep = episode.match(id);
    const QString root = ep.hasMatch() ? ep.captured(1) : id;
    const auto type = meta.value("type").toString();
    if (meta.value("id").toString() != root || (ep.hasMatch() && type != "series"))
        return {};

    QVariantList out;
    const auto append = [&](const QString &prefix, const QString &value) {
        if (!value.isEmpty() && value != "N/A")
            out.append(fact(prefix + value, "Theatre catalogue", {}));
    };
    if (ep.hasMatch()) {
        const auto videos = meta.value("videos").toList();
        if (videos.size() <= 5000) {
            for (const auto &item : videos) {
                const auto video = item.toMap();
                if (video.value("id").toString() == id) {
                    append("Episode release date · ", date(video.value("released")));
                    append("Episode directed by ", names(video.value("director")));
                    append("Episode written by ", names(video.value("writer")));
                    break;
                }
            }
        }
    }
    const bool series = type == "series";
    append(series ? "Series directors · " : "Directed by ", names(meta.value("director")));
    append(series ? "Series writers · " : "Written by ", names(meta.value("writer")));
    append(series ? "Series awards · " : "Awards · ", plain(meta.value("awards"), 300));
    append(series ? "Series production · " : "Production · ",
           names(meta.value("production_companies", meta.value("production"))));
    append(series ? "Series filming locations · " : "Filming locations · ",
           names(meta.value("filmingLocations")));
    append("Country of origin · ", names(meta.value("country", meta.value("production_countries"))));
    append("Original language · ", names(meta.value("originalLanguage")));
    QString release = date(meta.value("released"));
    if (release.isEmpty()) {
        const QString year = meta.value("year", meta.value("releaseInfo")).toString().left(4);
        if (year.size() == 4 && year.toInt() >= 1800 && year.toInt() <= 2200)
            release = year;
    }
    append(series ? "Series debut · " : "Released · ", release);
    if (!series) {
        static const QRegularExpression runtime(R"(^\d{1,4}\s*(min|minutes|m|h(\s*\d{1,2}\s*m)?)$)");
        const auto value = plain(meta.value("runtime"), 24);
        if (runtime.match(value).hasMatch())
            append("Catalogue runtime · ", value);
    }
    return out;
}

QString sha256(const QByteArray &bytes)
{
    return QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex());
}

QString sampleHash(const QString &path)
{
    constexpr int chunk = 64 * 1024;
    QFile video(path);
    if (!QFileInfo(path).isFile() || !video.open(QIODevice::ReadOnly))
        return {};
    const qint64 size = video.size();
    if (size <= 0)
        return {};
    if (size <= 2 * chunk) {
        const auto bytes = video.read(size);
        return bytes.size() == size ? sha256(bytes) : QString();
    }
    const auto first = video.read(chunk);
    if (first.size() != chunk || !video.seek(size - chunk))
        return {};
    const auto last = video.read(chunk);
    return last.size() == chunk ? sha256(first + last) : QString();
}

QString https(const QString &value)
{
    const QUrl url(value, QUrl::StrictMode);
    if (!url.isValid() || url.scheme() != "https" || url.host().isEmpty() || !url.userInfo().isEmpty())
        return {};
    return url.toString(QUrl::FullyEncoded);
}

QVariantMap parseCue(const QJsonObject &cue, qint64 duration)
{
    const auto start = cue.value("startMs").toInteger(-1);
    const auto end = cue.value("endMs").toInteger(-1);
    const auto reveal = cue.contains("revealMs") ? cue.value("revealMs").toInteger(-1) : start;
    const QString source = plain(cue.value("source").toString());
    if (start < 0 || end <= start || end > duration || reveal < start || reveal >= end
        || source.isEmpty() || cue.value("spoiler").toBool(cue.contains("spoiler")))
        return {};

    QVariantMap result{{"startMs", reveal}, {"endMs", end}};
    const auto text = plain(cue.value("text").toString(), 500);
    if (!text.isEmpty())
        result.insert("fact", fact(text, source, https(cue.value("sourceUrl").toString()), reveal, end));

    const auto track = cue.value("track").toObject();
    const auto title = plain(track.value("title").toString());
    const auto artist = plain(track.value("artist").toString());
    if (!title.isEmpty() && !artist.isEmpty()) {
        result.insert("track", QVariantMap{{"title", title}, {"artist", artist}, {"source", source},
            {"album", plain(track.value("album").toString())},
            {"recordingId", plain(track.value("recordingId").toString())},
            {"vinylId", plain(track.value("vinylId").toString())}});
    }

    QVariantList cast;
    const auto credits = cue.value("cast").toArray();
    for (const auto &row : credits) {
        const auto actor = row.toObject();
        const auto name = plain(actor.value("name").toString());
        if (!name.isEmpty()) {
            // A sidecar must never trigger a request to an arbitrary portrait host.
            cast.append(QVariantMap{{"id", plain(actor.value("id").toString())}, {"name", name},
                {"character", plain(actor.value("character").toString())}, {"portrait", QString()},
                {"source", source}});
        }
        if (cast.size() == 12)
            break;
    }
    if (!cast.isEmpty())
        result.insert("cast", cast);
    return result.size() > 2 ? result : QVariantMap{};
}

// Labels are generated because chapter names can reveal future events.
QVariantMap segment(QString type, qint64 start, qint64 end, qint64 duration, int chapter = 0)
{
    if (start < 0 || start >= end || end > duration || duration > maxDurationMs)
        return {};
    static const QMap<QString, QString> labels{{"intro", "Intro"}, {"outro", "Outro"},
        {"recap", "Recap"}, {"preview", "Preview"}, {"commercial", "Commercial"}};
    type = type.toLower();
    const auto title = type == "chapter" && chapter > 0
        ? QStringLiteral("Chapter %1").arg(chapter) : labels.value(type);
    if (title.isEmpty())
        return {};
    return {{"type", type}, {"startMs", start}, {"endMs", end}, {"title", title}};
}

void sortTimeline(QVariantList &rows)
{
    std::stable_sort(rows.begin(), rows.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("startMs").toLongLong() < b.toMap().value("startMs").toLongLong();
    });
}

QVariantList playbackTimeline(const QVariantMap &meta, qint64 duration)
{
    QVariantList result;
    if (duration <= 0 || duration > maxDurationMs)
        return result;
    // These inputs are populated by the player for the current edition only.
    const auto chapters = meta.value("mpvChapters").toList();
    if (chapters.size() <= 1024) {
        qint64 end = duration;
        for (int i = int(chapters.size()) - 1; i >= 0; --i) {
            const auto start = QJsonValue::fromVariant(chapters[i].toMap().value("startMs")).toInteger(-1);
            const auto row = segment("chapter", start, end, duration, i + 1);
            if (row.isEmpty()) {
                result.clear();
                break;
            }
            result.append(row);
            end = start;
        }
    }
    const QString itemId = plain(meta.value("jellyfinItemId"));
    for (const auto key : {QStringLiteral("jellyfinSegments"), QStringLiteral("playerSegments")}) {
        const auto entries = meta.value(key).toList();
        if (entries.size() > 256)
            continue;
        for (const auto &entry : entries) {
            const auto obj = QJsonObject::fromVariantMap(entry.toMap());
            if (key == "jellyfinSegments" && (itemId.isEmpty() || obj.value("itemId").toString() != itemId))
                continue;
            const auto row = segment(obj.value("type").toString(), obj.value("startMs").toInteger(-1),
                                     obj.value("endMs").toInteger(-1), duration);
            if (!row.isEmpty() && !result.contains(row))
                result.append(row);
        }
    }
    sortTimeline(result);
    return result;
}

struct Sheet {
    QVariantList cues;
    QString error;
    QVariantList title;
    QVariantList segments;
    QVariantList localCast;
    QString musicPath;
    QJsonArray observations;
};

// A reused stream URL and duration cannot prove the same cut. Only local
// files participate. All file access runs on a worker.
QString musicPath(const QString &cache, const QString &id, const QString &source,
                  qint64 duration, int audioTrack)
{
    const QUrl url(source);
    if (cache.isEmpty() || duration <= 0 || duration > maxDurationMs || audioTrack < 1
        || !url.isLocalFile() || !url.authority().isEmpty() || url.hasQuery() || url.hasFragment())
        return {};
    const QFileInfo video(url.toLocalFile());
    if (!video.isAbsolute() || video.filePath().startsWith("//") || !video.isFile() || video.isSymLink())
        return {};
    const auto sample = sampleHash(video.filePath());
    if (sample.isEmpty())
        return {};
    const QJsonArray key{id, source, duration, audioTrack, video.size(),
                         video.lastModified().toMSecsSinceEpoch(), sample};
    const auto digest = sha256(QJsonDocument(key).toJson(QJsonDocument::Compact));
    return QDir(cache).filePath("scene-music-v1/" + digest + ".json");
}

constexpr int maxObservations = 128;
std::mutex musicMutex;
QJsonArray readMusic(const QString &path)
{
    QFile file(path);
    if (QFileInfo(path).isSymLink() || !file.open(QIODevice::ReadOnly) || file.size() > maxSheetBytes)
        return {};
    const auto rows = QJsonDocument::fromJson(file.read(maxSheetBytes)).array();
    return rows.size() <= maxObservations ? rows : QJsonArray{};
}

void addObservation(QJsonArray &rows, const QJsonObject &entry)
{
    for (auto i = rows.size(); i > 0; --i) {
        if (rows.at(i - 1).toObject().value("at") == entry.value("at"))
            rows.removeAt(i - 1);
    }
    if (rows.size() >= maxObservations)
        rows.removeFirst();
    rows.append(entry);
}

Sheet loadCues(const QString &id, const QString &source, qint64 duration)
{
    const QUrl url(source);
    const auto path = QDir::fromNativeSeparators(url.isLocalFile() ? url.toLocalFile() : source);
    const bool local = QDir::isAbsolutePath(path) && !path.startsWith("//") && !path.startsWith(':');
    QString sheetPath;
    if (local) {
        sheetPath = path + ".scene.json";
    } else {
        const auto data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        if (data.isEmpty() || duration <= 0 || !url.isValid() || url.host().isEmpty()
            || (url.scheme() != "http" && url.scheme() != "https"))
            return {};
        const auto base = QDir(data).filePath("scene-cues/" + sha256(id.toUtf8()));
        sheetPath = base + "." + sha256(source.toUtf8()) + ".json";
        if (!QFileInfo::exists(sheetPath))
            sheetPath = base + ".json";
    }
    const QFileInfo info(sheetPath);
    if (!info.exists())
        return {};
    const Sheet malformed{{}, "Could not read this scene cue sheet."};
    QFile file(sheetPath);
    if (!info.isFile() || info.isSymLink() || info.size() > maxSheetBytes || !file.open(QIODevice::ReadOnly))
        return malformed;
    const auto bytes = file.read(maxSheetBytes + 1);
    if (bytes.size() > maxSheetBytes || file.error() != QFile::NoError)
        return malformed;
    const auto doc = QJsonDocument::fromJson(bytes).object();
    const qint64 expected = doc.value("durationMs").toInteger(-1);
    const auto cues = doc.value("cues").toArray();
    const auto segments = doc.value("segments").toArray();
    const auto title = doc.value("titleFacts").toArray();
    if (doc.value("version").toInteger() != 1 || expected <= 0 || expected > maxDurationMs
        || (!doc.contains("cues") && segments.isEmpty() && title.isEmpty())
        || (doc.contains("cues") && !doc.value("cues").isArray()) || cues.size() > 1024
        || segments.size() > 1024 || title.size() > 32)
        return malformed;
    const Sheet mismatch{{}, "Scene cues do not match this edition."};
    if (doc.value("mediaId").toString() != id || (duration > 0 && qAbs(duration - expected) > 500))
        return mismatch;
    const auto hash = local ? sampleHash(path) : sha256(source.toUtf8());
    if (hash.isEmpty() || doc.value(local ? "fileSha256" : "sourceSha256").toString() != hash)
        return mismatch;

    Sheet sheet;
    const auto limit = duration > 0 ? qMin(duration, expected) : expected;
    for (const auto &entry : title) {
        const auto obj = entry.toObject();
        const auto text = plain(obj.value("text").toString(), 500);
        const auto sourceName = plain(obj.value("source").toString());
        if (!text.isEmpty() && !sourceName.isEmpty() && !obj.value("spoiler").toBool(true)
            && !obj.contains("startMs") && !obj.contains("endMs") && !obj.contains("revealMs"))
            sheet.title.append(fact(text, sourceName, https(obj.value("sourceUrl").toString())));
    }
    int chapter = 1;
    qint64 chapterEnd = 0;
    for (const auto &entry : segments) {
        const auto obj = entry.toObject();
        if (plain(obj.value("source").toString()).isEmpty() || obj.value("spoiler").toBool(obj.contains("spoiler")))
            continue;
        const auto start = obj.value("startMs").toInteger(-1);
        const auto end = obj.value("endMs").toInteger(-1);
        const auto row = segment(obj.value("type").toString(), start, end, limit, chapter);
        if (row.isEmpty())
            continue;
        if (row.value("type") == "chapter") {
            if (start < chapterEnd)
                continue;
            ++chapter;
            chapterEnd = end;
        }
        sheet.segments.append(row);
    }
    for (const auto &entry : cues) {
        const auto cue = parseCue(entry.toObject(), limit);
        if (!cue.isEmpty())
            sheet.cues.append(cue);
    }
    return sheet;
}

// Never read folder-wide NFOs, plots, artwork URLs or inferred series IDs.
Sheet loadSheet(const QString &id, const QString &source, qint64 duration)
{
    Sheet sheet = loadCues(id, source, duration);
    const QUrl url(source);
    const auto path = QDir::fromNativeSeparators(url.isLocalFile() ? url.toLocalFile() : source);
    const QFileInfo video(path);
    if (!QDir::isAbsolutePath(path) || path.startsWith("//") || path.startsWith(':')
        || !video.isFile() || video.isSymLink() || video.completeBaseName().isEmpty())
        return sheet;
    const QFileInfo info(video.dir(), video.completeBaseName() + ".nfo");
    QFile file(info.filePath());
    if (!info.isFile() || info.isSymLink() || info.size() > maxSheetBytes || !file.open(QIODevice::ReadOnly))
        return sheet;
    const auto bytes = file.read(maxSheetBytes + 1);
    if (bytes.size() > maxSheetBytes || file.error() != QFile::NoError)
        return sheet;

    static const QRegularExpression episode(R"(^(.+):(\d+):(\d+)$)");
    const auto ep = episode.match(id);
    QXmlStreamReader xml(bytes);
    xml.setEntityExpansionLimit(128);
    QVariantList cast;
    QStringList stack, directors, writers, studios;
    QString actor, role;
    int season = -1, number = -1;
    while (!xml.atEnd()) {
        const auto token = xml.readNext();
        if (token == QXmlStreamReader::DTD || token == QXmlStreamReader::EntityReference)
            return sheet;
        if (xml.isEndElement()) {
            if (stack.size() == 2 && stack.back() == "actor" && !actor.isEmpty() && cast.size() < 32)
                cast.append(QVariantMap{{"name", actor}, {"character", role}});
            stack.removeLast();
            continue;
        }
        if (!xml.isStartElement())
            continue;
        const auto tag = xml.name().toString().toLower();
        stack.append(tag);
        if (stack.size() > 32 || !xml.namespaceUri().isEmpty())
            return sheet;
        if (stack.size() == 1) {
            if (tag != (ep.hasMatch() ? "episodedetails" : "movie"))
                return sheet;
            continue;
        }
        if (stack.size() == 2 && tag == "actor") {
            actor.clear();
            role.clear();
            continue;
        }
        const bool credit = stack.size() == 3 && stack.at(1) == "actor" && (tag == "name" || tag == "role");
        const bool imdb = tag == "imdbid" || tag == "id"
            || (tag == "uniqueid" && xml.attributes().value("type").toString().toLower() == "imdb");
        if (!credit && !(stack.size() == 2 && (imdb || tag == "director" || tag == "credits"
                            || tag == "studio" || tag == "season" || tag == "episode")))
            continue;
        const auto value = plain(xml.readElementText());
        stack.removeLast();
        if (value.isEmpty() || value.contains('/') || value.contains('\\') || value.contains(':'))
            continue;
        if (imdb) {
            if (!ep.hasMatch() && id.startsWith("tt") && value.startsWith("tt") && value != id)
                return sheet;
        } else if (tag == "season" || tag == "episode") {
            bool ok;
            const int index = value.toInt(&ok);
            int &field = tag == "season" ? season : number;
            if (!ok || index < 0 || field >= 0)
                return sheet;
            field = index;
        } else if (tag == "name") {
            actor = value;
        } else if (tag == "role") {
            role = value;
        } else {
            auto &list = tag == "director" ? directors : tag == "credits" ? writers : studios;
            if (list.size() < 4 && !list.contains(value))
                list.append(value);
        }
    }
    if (xml.hasError() || (ep.hasMatch() && (season != ep.captured(2).toInt() || number != ep.captured(3).toInt())))
        return sheet;
    sheet.localCast = cast;
    const auto add = [&](const QString &prefix, const QStringList &values) {
        if (!values.isEmpty())
            sheet.title.append(fact(prefix + values.join(", "), "Local NFO", {}));
    };
    add(ep.hasMatch() ? "Episode directed by " : "Directed by ", directors);
    add(ep.hasMatch() ? "Episode written by " : "Written by ", writers);
    add("Studio · ", studios);
    return sheet;
}

} // namespace

SceneFacts::SceneFacts(QObject *parent) : QObject(parent) {}

void SceneFacts::cancel()
{
    m_active = false;
    m_position = -1;
    m_title.clear();
    m_cues.clear();
    m_segments.clear();
    m_localCast.clear();
    m_musicPath.clear();
    m_observations = {};
    m_error.clear();
    if (m_loading) {
        m_loading->cancel();
        delete m_loading;
        m_loading = nullptr;
    }
}

void SceneFacts::begin(quint64 generation, const QString &mediaId, const QString &mediaSource,
                       const QVariantMap &metadata, const QString &profileCache, int audioTrack)
{
    cancel();
    m_generation = generation;
    m_active = true;
    if (mediaId.trimmed().isEmpty() || mediaId.size() > 1024)
        return;
    m_title = titleFacts(mediaId, metadata);
    const auto duration = metadata.value("durationMs").toLongLong();
    m_segments = playbackTimeline(metadata, duration);
    if (mediaSource.isEmpty() || mediaSource.size() > 8192 || mediaSource.contains(QChar::Null))
        return;

    auto *watcher = new QFutureWatcher<Sheet>(this);
    m_loading = watcher;
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, generation] {
        m_loading = nullptr;
        watcher->deleteLater();
        if (watcher->isCanceled() || !m_active || generation != m_generation)
            return;
        const auto sheet = watcher->result();
        m_cues = sheet.cues;
        m_localCast = sheet.localCast;
        m_musicPath = sheet.musicPath;
        m_observations = sheet.observations;
        for (const auto &entry : sheet.title) {
            const auto text = entry.toMap().value("text");
            if (std::none_of(m_title.cbegin(), m_title.cend(), [&](const QVariant &existing) {
                    return existing.toMap().value("text") == text;
                }))
                m_title.append(entry);
        }
        const bool hasChapters = std::any_of(m_segments.cbegin(), m_segments.cend(), [](const QVariant &row) {
            return row.toMap().value("type") == "chapter";
        });
        for (const auto &row : sheet.segments) {
            if (!(hasChapters && row.toMap().value("type") == "chapter") && !m_segments.contains(row))
                m_segments.append(row);
        }
        sortTimeline(m_segments);
        m_error = sheet.error;
        if (m_position >= 0)
            update(generation, m_position);
    });
    QPromise<Sheet> work;
    work.start();
    watcher->setFuture(work.future());
    QThreadPool::globalInstance()->start(
        [work = std::move(work), mediaId, mediaSource, duration, profileCache, audioTrack]() mutable {
            if (!work.isCanceled()) {
                auto sheet = loadSheet(mediaId, mediaSource, duration);
                sheet.musicPath = musicPath(profileCache, mediaId, mediaSource, duration, audioTrack);
                if (!sheet.musicPath.isEmpty()) {
                    std::lock_guard lock(musicMutex);
                    sheet.observations = readMusic(sheet.musicPath);
                }
                work.addResult(sheet);
            }
            work.finish();
        });
}

void SceneFacts::rememberMusic(quint64 generation, qint64 positionMs, const QVariantMap &track)
{
    if (!m_active || generation != m_generation || m_musicPath.isEmpty() || positionMs < 0
        || track.value("source") != "local" || track.value("vinylId").toString().isEmpty()
        || !(track.value("score").toDouble() >= 0.90))
        return;
    const auto title = plain(track.value("title"));
    const auto artist = plain(track.value("artist"));
    if (title.isEmpty() || artist.isEmpty())
        return;
    const QJsonObject entry{{"at", positionMs}, {"title", title}, {"artist", artist}};
    addObservation(m_observations, entry);
    QThreadPool::globalInstance()->start([path = m_musicPath, entry] {
        std::lock_guard lock(musicMutex);
        if (!QDir().mkpath(QFileInfo(path).absolutePath()))
            return;
        auto rows = readMusic(path);
        addObservation(rows, entry);
        QSaveFile file(path);
        const auto bytes = QJsonDocument(rows).toJson(QJsonDocument::Compact);
        if (file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size())
            file.commit();
    });
}

void SceneFacts::update(quint64 generation, qint64 positionMs)
{
    if (!m_active || generation != m_generation)
        return;
    m_position = positionMs;
    QVariantMap payload;
    QVariantList facts;
    for (const auto &entry : std::as_const(m_cues)) {
        const auto cue = entry.toMap();
        if (positionMs < cue.value("startMs").toLongLong() || positionMs >= cue.value("endMs").toLongLong())
            continue;
        if (cue.contains("fact") && facts.size() < 6)
            facts.append(cue.value("fact"));
        if (cue.contains("cast") && !payload.contains("cast"))
            payload.insert("cast", cue.value("cast"));
        if (cue.contains("track") && !payload.contains("track"))
            payload.insert("track", cue.value("track"));
    }

    // Keep a small tolerance around a sample, never infer a full song interval.
    // Explicit edition cues take precedence. Cached text cannot navigate by ID.
    if (!payload.contains("track") && positionMs >= 0 && positionMs <= maxDurationMs) {
        qint64 nearest = 2000;
        for (const auto &row : std::as_const(m_observations)) {
            const auto obj = row.toObject();
            const auto at = obj.value("at").toInteger(-1);
            if (at < 0 || at > maxDurationMs || qAbs(positionMs - at) >= nearest)
                continue;
            const auto title = plain(obj.value("title").toString());
            const auto artist = plain(obj.value("artist").toString());
            if (!title.isEmpty() && !artist.isEmpty()) {
                nearest = qAbs(positionMs - at);
                payload.insert("track", QVariantMap{{"title", title}, {"artist", artist}, {"source", "Vinyl"}});
            }
        }
    }
    const bool timed = !facts.isEmpty() || !payload.isEmpty();
    facts.append(m_title);
    QString status = "ready";
    QString message;
    if (!timed && facts.isEmpty()) {
        if (m_loading) {
            status = "loading";
            message = "Checking for scene cues…";
        } else if (!m_error.isEmpty()) {
            status = "error";
            message = m_error;
        } else if (m_cues.isEmpty()) {
            status = "unavailable";
            message = "No sourced facts available for this title.";
        } else {
            status = "empty";
            message = "No facts for this scene.";
        }
    } else if (!timed) {
        message = m_error.isEmpty() ? QStringLiteral("About this title") : m_error;
    }
    payload.insert("status", status);
    payload.insert("message", message);
    payload.insert("facts", facts);
    payload.insert("segments", m_segments);
    payload.insert("localCast", m_localCast);
    Q_EMIT result(generation, positionMs, payload);
}
