#include "ScenePeople.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QTimer>

namespace {
constexpr int maxBytes = 2 * 1024 * 1024;

void stop(QPointer<QNetworkReply> &slot)
{
    auto *reply = slot.data();
    slot.clear(); // abort() may synchronously emit finished()
    if (reply) {
        reply->abort();
        reply->deleteLater();
    }
}

QString plain(const QJsonValue &field, int limit = 120)
{
    auto value = field.toString().simplified();
    if (value.contains('<') || value.contains('>')) return {};
    return value.left(limit);
}

QStringList works(const QJsonArray &credits, bool tvmaze)
{
    QStringList titles;
    for (const auto &item : credits) {
        auto show = item.toObject();
        if (tvmaze)
            show = show.value("_embedded").toObject().value("show").toObject();
        const auto title = plain(show.value(show.contains("title") ? "title" : "name"));
        if (!title.isEmpty() && !titles.contains(title))
            titles.append(title);
        if (titles.size() == 16) break;
    }
    return titles;
}

QVariantList characters(const QJsonObject &media, int id, bool mal)
{
    QVariantList rows;
    if (media.value(mal ? "idMal" : "id").toInt() != id || id <= 0) return rows;
    const auto edges = media.value("characters").toObject().value("edges").toArray();
    for (const auto &item : edges) {
        const auto edge = item.toObject();
        const auto node = edge.value("node").toObject();
        const auto name = plain(node.value("name").toObject().value("full"));
        const int characterId = node.value("id").toInt();
        if (name.isEmpty() || characterId <= 0) continue;
        const auto art = node.value("image").toObject().value("large").toString();
        const QUrl url(art, QUrl::StrictMode);
        const bool trusted = url.isValid() && url.scheme() == "https"
            && url.authority() == "s4.anilist.co" && url.path().startsWith("/file/anilistcdn/character/");
        QStringList voices;
        for (const auto &key : {"jp", "en"}) {
            const auto actors = edge.value(key).toArray();
            QStringList names;
            for (const auto &actor : actors) {
                const auto voice = plain(actor.toObject().value("name").toObject().value("full"));
                if (!voice.isEmpty() && !names.contains(voice)) names.append(voice);
                if (names.size() == 3) break;
            }
            if (!names.isEmpty())
                voices.append((QString::fromLatin1(key) == "jp" ? ScenePeople::tr("Japanese · ")
                                                                : ScenePeople::tr("English · ")) + names.join(", "));
        }
        rows.append(QVariantMap{{"name", name}, {"character", voices.join("\n")},
                               {"portrait", trusted ? art : QString()}, {"source", "AniList"},
                               {"sourceUrl", QStringLiteral("https://anilist.co/character/%1").arg(characterId)}});
        if (rows.size() == 24) break;
    }
    return rows;
}
}

ScenePeople::ScenePeople(QObject *parent) : QObject(parent) {}
ScenePeople::~ScenePeople() { cancel(); }

void ScenePeople::cancel()
{
    stop(m_profileReply);
    stop(m_animeReply);
    m_person.clear();
    m_release = {};
    m_personId = m_animeId = 0;
}

QDate ScenePeople::releaseDate(const QVariantMap &metadata)
{
    const auto date = [](const QVariant &field) {
        const auto value = field.toString();
        return value.size() == 10 ? QDate::fromString(value, Qt::ISODate)
                                  : QDateTime::fromString(value, Qt::ISODate).date();
    };
    if (metadata.value("type") == "movie") return date(metadata.value("released"));
    if (metadata.value("type") != "series") return {};
    if (metadata.contains("episodeReleased")) return date(metadata.value("episodeReleased"));
    const auto id = metadata.value("videoId").toString();
    const auto videos = metadata.value("videos").toList();
    if (!id.isEmpty() && videos.size() <= 5000) {
        for (const auto &video : videos) {
            const auto row = video.toMap();
            if (row.value("id") == id) return date(row.value("released"));
        }
    }
    return {}; // A series premiere cannot establish an actor's age in this episode.
}

void ScenePeople::profile(const QString &personId, const QVariantMap &metadata)
{
    stop(m_profileReply);
    m_person.clear();
    static const QRegularExpression pattern(R"(\A(tvmaze|tmdb):([1-9][0-9]{0,9})\z)");
    const auto match = pattern.match(personId);
    m_personId = match.captured(2).toInt();
    const bool tv = match.captured(1) == "tvmaze";
    if (m_personId <= 0 || (!tv && qEnvironmentVariableIsEmpty("COLOSSEUM_TMDB_READ_TOKEN"))) {
        Q_EMIT profileReady({});
        return;
    }
    m_release = releaseDate(metadata);
    if (tv)
        request(Stage::TvPerson, QUrl(QStringLiteral("https://api.tvmaze.com/people/%1").arg(m_personId)));
    else
        request(Stage::Tmdb, QUrl(QStringLiteral("https://api.themoviedb.org/3/person/%1?append_to_response=combined_credits").arg(m_personId)));
}

void ScenePeople::anime(const QString &mediaId, const QVariantMap &metadata)
{
    stop(m_animeReply);
    static const QRegularExpression pattern(R"(\A((mal|anilist):([1-9][0-9]{0,9}))(?::[0-9]{1,6}){0,2}\z)");
    const auto match = pattern.match(mediaId);
    const auto metaId = metadata.value("id").toString();
    m_animeId = match.captured(3).toInt();
    if (m_animeId <= 0 || (!metaId.isEmpty() && metaId != match.captured(1) && metaId != mediaId)) {
        Q_EMIT animeReady({});
        return;
    }
    m_mal = match.captured(2) == "mal";
    const auto query = QStringLiteral(R"(
        query($id:Int!) {
            Media(%1:$id,type:ANIME) {
                id idMal
                characters(page:1,perPage:24,sort:[ROLE,ID]) {
                    edges {
                        node { id name { full } image { large } }
                        jp:voiceActors(language:JAPANESE) { name { full } }
                        en:voiceActors(language:ENGLISH) { name { full } }
                    }
                }
            }
        })").arg(m_mal ? "idMal" : "id");
    const QJsonObject payload{{"query", query}, {"variables", QJsonObject{{"id", m_animeId}}}};
    request(Stage::Anime, QUrl("https://graphql.anilist.co"), QJsonDocument(payload).toJson(QJsonDocument::Compact));
}

void ScenePeople::request(Stage stage, const QUrl &url, const QByteArray &body)
{
    QNetworkRequest req(url);
    req.setTransferTimeout(8000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Colosseum/Theatre"));
    if (stage == Stage::Tmdb)
        req.setRawHeader("Authorization", "Bearer " + qgetenv("COLOSSEUM_TMDB_READ_TOKEN"));
    if (!body.isEmpty()) req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    auto *reply = body.isEmpty() ? m_network.get(req) : m_network.post(req, body);
    (stage == Stage::Anime ? m_animeReply : m_profileReply) = reply;
    reply->setReadBufferSize(maxBytes + 1);
    QTimer::singleShot(12000, reply, [reply] { if (reply->isRunning()) reply->abort(); });
    connect(reply, &QNetworkReply::readyRead, reply, [reply] {
        if (reply->bytesAvailable() > maxBytes) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, stage, reply] {
        auto &active = stage == Stage::Anime ? m_animeReply : m_profileReply;
        if (active != reply) return;
        active.clear();
        reply->deleteLater();
        const bool ok = reply->error() == QNetworkReply::NoError
            && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200
            && reply->bytesAvailable() <= maxBytes;
        receive(stage, ok ? reply->readAll() : QByteArray());
    });
}

void ScenePeople::receive(Stage stage, const QByteArray &body)
{
    const auto doc = QJsonDocument::fromJson(body);
    const auto obj = doc.object();
    if (stage == Stage::Anime) {
        const auto media = obj.value("data").toObject().value("Media").toObject();
        Q_EMIT animeReady(characters(media, m_animeId, m_mal));
        return;
    }
    if (stage == Stage::TvWorks) {
        m_person.insert("works", works(doc.array(), true));
        const auto result = m_person;
        m_person.clear();
        Q_EMIT profileReady(result);
        return;
    }

    const auto name = plain(obj.value("name"));
    if (m_personId <= 0 || obj.value("id").toInt() != m_personId || name.isEmpty()) {
        Q_EMIT profileReady({});
        return;
    }
    const bool tv = stage == Stage::TvPerson;
    const auto born = QDate::fromString(obj.value("birthday").toString(), Qt::ISODate);
    const auto death = QDate::fromString(obj.value("deathday").toString(), Qt::ISODate);
    auto biography = plain(obj.value("biography"), 1200);
    if (tv && born.isValid()) biography = tr("Born %1").arg(born.toString(Qt::ISODate));
    if (tv && death.isValid()) {
        if (!biography.isEmpty()) biography += " · ";
        biography += tr("Died %1").arg(death.toString(Qt::ISODate));
    }
    const auto link = tv ? QStringLiteral("https://www.tvmaze.com/people/%1")
                         : QStringLiteral("https://www.themoviedb.org/person/%1");
    QVariantMap person{{"name", name}, {"biography", biography},
                       {"source", tv ? "TVmaze" : "TMDB"}, {"sourceUrl", link.arg(m_personId)}};
    if (born.isValid() && m_release.isValid() && m_release >= born
        && (!death.isValid() || m_release <= death) && m_release <= QDate::currentDate()) {
        int age = m_release.year() - born.year();
        if (born.addYears(age) > m_release) --age;
        if (age <= 125) person.insert("ageAtRelease", age);
    }
    if (tv) {
        m_person = person;
        request(Stage::TvWorks, QUrl(QStringLiteral("https://api.tvmaze.com/people/%1/castcredits?embed=show").arg(m_personId)));
        return;
    }
    const auto credits = obj.value("combined_credits").toObject();
    const auto cast = credits.value("id").toInt(m_personId) == m_personId
        ? credits.value("cast").toArray() : QJsonArray();
    person.insert("works", works(cast, false));
    Q_EMIT profileReady(person);
}
