#pragma once

#include <QRegularExpression>
#include <QVariantMap>

namespace SceneIdentity {
// Only known catalogue keys may drive external requests. Never derive a title from
// a release filename, stream URL or a local history key.
struct Title {
    QString id;
    QString root;
    bool episode = false;
    bool animated = false;
    QVariantMap metadata;
};

inline Title resolve(const QString &playbackId, const QVariantMap &meta)
{
    static const QRegularExpression film(
        R"(^(tt[0-9]{5,12}|tmdb:movie:[1-9][0-9]{0,9}|(?:tmdb|tvdb):tv:[1-9][0-9]{0,9})(?::([0-9]{1,5}):([0-9]{1,6}))?$)");
    static const QRegularExpression anime(
        R"(^((?:mal|anilist):[1-9][0-9]{0,9})(?::[0-9]{1,6}){0,2}$)");
    const auto identity = meta.value("id").toString();
    const auto cartoon = anime.match(playbackId);
    if (cartoon.hasMatch()) {
        const auto root = cartoon.captured(1);
        if (!identity.isEmpty() && identity != root && identity != playbackId) return {};
        return {playbackId, root, playbackId != root, true, meta};
    }
    const auto match = film.match(playbackId);
    if (!match.hasMatch()) return {};
    const auto root = match.captured(1);
    const bool episode = match.capturedStart(2) >= 0;
    if ((episode && root.startsWith("tmdb:movie:")) || (!episode && root.contains(":tv:"))) return {};
    if (!identity.isEmpty() && identity != root && identity != playbackId) return {};
    const auto type = meta.value("type").toString();
    if (!type.isEmpty() && type != (episode ? "series" : "movie")) return {};

    auto verified = meta;
    verified.insert("id", root);
    verified.insert("type", episode ? "series" : "movie");
    if (episode) verified.insert("videoId", playbackId);
    if (root.startsWith("tmdb:movie:")) verified.insert("moviedb_id", root.section(':', -1).toInt());
    // A server-only external ID must agree with the playback key before it can
    // supply a missing identifier. Never change the progress or cue sheet key.
    const auto server = meta.value("sceneServerIdentity").toMap();
    const auto imdb = server.value("imdbId").toString();
    const auto external = root.startsWith("tvdb:") ? "tvdbId" : "tmdbId";
    const bool same = root.startsWith("tt") ? root == imdb
        : server.value(external).toString() == root.section(':', -1);
    const bool numbered = server.contains("season") && server.contains("episode");
    if (same && server.value("type") == verified.value("type")
        && (episode ? numbered && server.value("season").toInt() == match.captured(2).toInt()
                       && server.value("episode").toInt() == match.captured(3).toInt()
                    : !server.contains("season") && !server.contains("episode"))) {
        if (!episode && server.value("tmdbId").toInt() > 0 && !verified.contains("moviedb_id"))
            verified.insert("moviedb_id", server.value("tmdbId").toInt());
        static const QRegularExpression imdbId(R"(^tt[0-9]{5,12}$)");
        if (imdb != root && imdbId.match(imdb).hasMatch()) {
            const QString id = imdb + playbackId.mid(root.size());
            verified.insert("id", imdb);
            if (episode) verified.insert("videoId", id);
            return {id, imdb, episode, false, verified};
        }
    }
    return {playbackId, root, episode, false, verified};
}
} // namespace SceneIdentity
