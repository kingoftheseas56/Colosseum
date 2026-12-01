#include "SmartPlayBridge.h"
#include "SourceScorer.h"
#include "StreamParser.h"
#include <tuple>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>

namespace {
using namespace colosseum::stream;

int languagePreference(const QStringList& available, const QStringList& preferred)
{
    if (preferred.isEmpty()) return 0;
    for (int i = 0; i < preferred.size(); ++i)
        if (available.contains(preferred[i], Qt::CaseInsensitive))
            return preferred.size() - i;
    return available.isEmpty() || available.contains("Multi", Qt::CaseInsensitive) ? 0 : -1;
}

void applyDecodedFacts(ParsedStream& parsed, const QJsonObject& facts, const QStringList& preferred)
{
    const int width = facts.value("width").toInt(), height = facts.value("height").toInt();
    if (width > 0) {
        if (width >= 3800 || height >= 2160) parsed.resolution = Resolution::UHD;
        else if (width >= 1900 || height >= 1080) parsed.resolution = Resolution::P1080;
        else if (width >= 1260 || height >= 720) parsed.resolution = Resolution::P720;
        else parsed.resolution = height >= 480 ? Resolution::P480 : Resolution::SD;
    }
    const auto codec = facts.value("videoCodec").toString();
    if (!codec.isEmpty())
        parsed.codec = codec == "av1" ? Codec::Av1 : codec == "hevc" ? Codec::Hevc
                    : codec == "h264" ? Codec::Avc : Codec::Other;
    static const QHash<QString, AudioCodec> codecs{{"truehd", AudioCodec::TrueHd}, {"flac", AudioCodec::Flac},
        {"dts", AudioCodec::Dts}, {"eac3", AudioCodec::DdPlus}, {"ac3", AudioCodec::Ac3},
        {"aac", AudioCodec::Aac}, {"opus", AudioCodec::Opus}};
    QStringList detectedLanguages;
    std::tuple<int, bool, int> bestAudio{-2, false, 0};
    for (const auto& value : facts.value("audio").toArray()) {
        const auto track = value.toObject();
        const auto language = QLocale::codeToLanguage(track.value("lang").toString().section('-', 0, 0), QLocale::AnyLanguageCode);
        const QStringList names = language == QLocale::AnyLanguage ? QStringList{} : QStringList{QLocale::languageToString(language)};
        detectedLanguages.append(names);
        const auto codec = track.value("codec").toString();
        const int channels = track.value("channels").toInt();
        const bool lossless = codec == "truehd" || codec == "flac" || codec.startsWith("pcm_");
        const auto rank = std::make_tuple(languagePreference(names, preferred), lossless, channels);
        if (rank > bestAudio) {
            bestAudio = rank;
            if (channels > 0) parsed.audio.channels = channels;
            if (!codec.isEmpty()) parsed.audio.codec = codecs.value(codec, AudioCodec::Other);
        }
    }
    if (!detectedLanguages.isEmpty()) parsed.audio_languages = detectedLanguages;
}
}

// These rows have already passed Vault admission and belong to the same movie.
int SmartPlayBridge::preferredLocalMovie(const QVariantList &copies, const QStringList &languages) const
{
    using namespace colosseum::stream;
    ScoreOptions options;
    options.target_resolution = Resolution::UHD;
    for (const QString &code : languages) {
        const auto language = QLocale::codeToLanguage(code, QLocale::AnyLanguageCode);
        options.preferred_languages.append(language == QLocale::AnyLanguage ? code : QLocale::languageToString(language));
    }
    int best = -1;
    std::tuple<int, bool, int, double, int, quint64> bestRank;
    QString bestPath;
    for (int i = 0; i < copies.size(); ++i) {
        const auto row = copies[i].toMap();
        const auto path = row.value("localPath").toString();
        if (path.isEmpty() || !row.value("available").toBool()) continue;
        Stream stream;
        stream.behavior_hints.insert("filename", row.value("release").toString());
        stream.size = row.value("sizeBytes").toULongLong();
        auto parsed = StreamParser::parse(stream);
        if (parsed.resolution == Resolution::SD) {
            const auto quality = row.value("quality").toString();
            if (quality == "4K") parsed.resolution = Resolution::UHD;
            else if (quality == "1080p") parsed.resolution = Resolution::P1080;
            else if (quality == "720p") parsed.resolution = Resolution::P720;
        }
        applyDecodedFacts(parsed, QJsonDocument::fromJson(row.value("admissionDetail").toByteArray()).object(),
                          options.preferred_languages);
        const int languageRank = languagePreference(parsed.audio_languages, options.preferred_languages);
        const auto scored = SourceScorer::score(parsed, options, {});
        const auto rank = std::make_tuple(languageRank, scored.tier != Tier::Rough,
                -static_cast<int>(parsed.resolution), scored.score, parsed.audio.channels, *stream.size);
        if (best < 0 || rank > bestRank || (rank == bestRank && path < bestPath)) {
            best = i;
            bestRank = rank;
            bestPath = path;
        }
    }
    return best;
}

QVariantMap SmartPlayBridge::pick(const QVariantList &rows, const QString &quality,
                                const QVariantMap &context) const {
    using namespace colosseum::stream;
    if (quality == "off")
        return {{"index", -1}, {"reason", "off"}};
    QList<Stream> streams;
    streams.reserve(rows.size());
    for (qsizetype i = 0; i < rows.size(); ++i) {
        auto row = QJsonObject::fromVariantMap(rows[i].toMap());
        if (row.value("name").toString().isEmpty())
            row.insert("name", row.value("quality"));
        streams.push_back(stream_from_json(row, int(i)));
    }
    TrustOptions trust;
    const auto metadata = context.value("metadata").toMap();
    trust.kind = context.value("type").toString();
    if (trust.kind == "tv") trust.kind = "series";
    trust.expected_title = context.value("title", metadata.value("name")).toString();
    trust.imdb_id = context.value("imdbId").toString();
    if (context.value("year").toInt() > 0)
        trust.expected_year = context.value("year").toInt();
    if (context.contains("season")) trust.expected_season = context.value("season").toInt();
    if (context.contains("episode")) trust.expected_episode = context.value("episode").toInt();
    const auto id = context.value("id").toString();
    const auto episode = QRegularExpression("^(tt\\d+):(\\d+):(\\d+)$").match(id);
    if (episode.hasMatch()) {
        trust.imdb_id = episode.captured(1);
        if (!trust.expected_season) trust.expected_season = episode.captured(2).toInt();
        if (!trust.expected_episode) trust.expected_episode = episode.captured(3).toInt();
    }
    trust.release_date = QDate::fromString(
        context.value("releaseDate", metadata.value("released")).toString().left(10), Qt::ISODate);
    if (!trust.expected_year && trust.release_date.isValid()) trust.expected_year = trust.release_date.year();
    trust.expected_titles = context.value("aliases", metadata.value("aliases")).toStringList();
    if (!trust.expected_titles.isEmpty() && !trust.expected_title.isEmpty())
        trust.expected_titles.push_front(trust.expected_title);
    trust.is_anime = context.value("isAnime").toBool() || id.startsWith("kitsu:")
        || metadata.value("sourceId").toString().startsWith("kitsu:");
    ScoreOptions score;
    score.prefer_fast_start = true;
    score.target_resolution = quality == "4k" ? Resolution::UHD : Resolution::P1080;
    score.release_date = trust.release_date;
    int runtime = context.value("runtimeMinutes").toInt();
    if (runtime <= 0) {
        const auto minutes = QRegularExpression("^\\s*(\\d+)\\s*(?:min(?:utes)?\\b)?\\s*$",
            QRegularExpression::CaseInsensitiveOption).match(metadata.value("runtime").toString());
        if (minutes.hasMatch()) runtime = minutes.captured(1).toInt();
    }
    if (runtime > 0) score.runtime_minutes = runtime;
    for (const auto &code : context.value("preferredLanguages").toStringList()) {
        const auto language = QLocale::codeToLanguage(code, QLocale::AnyLanguageCode);
        if (!code.trimmed().isEmpty()) score.preferred_languages.push_back(
            language == QLocale::AnyLanguage ? code : QLocale::languageToString(language));
    }
    const auto result = SourceScorer::evaluate(streams, trust, score);
    return {{"index", result.primary ? result.primary->parsed.stream.input_index : -1},
            {"reason", result.selection_reasons.value(0)}};
}
