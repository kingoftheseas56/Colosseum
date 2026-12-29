#include "SceneFacts.h"

#include <QCryptographicHash>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>

#include "fixtures.h"

class SceneFactsTest final : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void rememberedMusicIsEditionAndProfileBound()
    {
        QTemporaryDir dir;
        const auto path = dir.filePath("private.mkv");
        const auto source = QUrl::fromLocalFile(path).toString();
        const auto cache = dir.filePath("profile-a");
        QVERIFY(write(path, sample));
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        quint64 generation = 0;
        const auto open = [&](const QString &key, const QString &url, const QString &profile, int audio) {
            spy.clear();
            owner.begin(++generation, key, url, metadata, profile, audio);
            owner.update(generation, 15000);
            QTRY_COMPARE(spy.size(), 2);
        };
        open(id, source, cache, 1);
        QVariantMap track{{"title", "Example"}, {"artist", "Band"}, {"source", "local"},
                          {"score", 0.89}, {"vinylId", "private-id"}, {"artwork", "private-cover"}};
        owner.rememberMusic(generation, 15000, track);
        track["score"] = 0.96;
        owner.rememberMusic(generation - 1, 15000, track);
        owner.update(generation, 15000);
        QVERIFY(!payload(spy).contains("track"));
        owner.rememberMusic(generation, 15000, track);
        owner.update(generation, 15000);
        QCOMPARE(payload(spy).value("track").toMap().value("title").toString(), "Example");
        owner.update(generation, 17000);
        QVERIFY(!payload(spy).contains("track"));
        const QDir folder(cache + "/scene-music-v1");
        QTRY_COMPARE(folder.entryList({"*.json"}, QDir::Files).size(), 1);
        QFile file(folder.filePath(folder.entryList({"*.json"}, QDir::Files).first()));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QVERIFY(!file.readAll().contains("private"));
        file.close();
        open(id, source, cache, 1);
        QCOMPARE(payload(spy).value("track").toMap().value("artist").toString(), "Band");
        QVERIFY(!payload(spy).value("track").toMap().contains("vinylId"));
        open(id, source, dir.filePath("profile-b"), 1);
        QVERIFY(!payload(spy).contains("track"));
        open(id, source, cache, 2);
        QVERIFY(!payload(spy).contains("track"));
        open("tt123:1:3", source, cache, 1);
        QVERIFY(!payload(spy).contains("track"));
        const auto other = dir.filePath("other.mkv");
        QVERIFY(write(other, sample));
        open(id, QUrl::fromLocalFile(other).toString(), cache, 1);
        QVERIFY(!payload(spy).contains("track"));
        QVERIFY(write(path, "xyz"));
        open(id, source, cache, 1);
        QVERIFY(!payload(spy).contains("track"));
    }

    void catalogue()
    {
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        const QVariantMap meta{{"id", "tt123"}, {"type", "series"}, {"description", "Spoiler"},
            {"director", QVariantList{"Director A", "Director B"}}, {"country", "UK"},
            {"videos", QVariantList{
                QVariantMap{{"id", "tt123:1:1"}, {"released", "2023-02-02"}},
                QVariantMap{{"id", id}, {"released", "2023-02-09T00:00:00Z"}, {"title", "Spoiler"}}}}};
        owner.begin(1, id, {}, meta);
        owner.update(1, 789);
        QCOMPARE(facts(spy).size(), 3);
        for (const auto &entry : facts(spy)) {
            QCOMPARE(entry.toMap().value("source").toString(), "Theatre catalogue");
            QCOMPARE(entry.toMap().value("scope").toString(), "title");
            QCOMPARE(entry.toMap().value("startMs").toLongLong(), -1);
            QVERIFY(!entry.toMap().value("text").toString().contains("Spoiler"));
        }
        QVERIFY(facts(spy).first().toMap().value("text").toString().contains("2023-02-09"));
        QVERIFY(facts(spy).at(1).toMap().value("text").toString().contains("Director A, Director B"));
        owner.begin(2, "tt122:1:2", {}, meta);
        owner.update(2, 0);
        QVERIFY(facts(spy).isEmpty());
        owner.begin(3, "tt124", {}, {{"id", "tt124"}, {"type", "movie"},
                                     {"director", "A"}, {"writer", "B"}, {"releaseInfo", "2023"},
                                     {"runtime", "91 min"}, {"cast", QVariantList{"Hidden actor"}}});
        owner.update(3, 0);
        QCOMPARE(facts(spy).size(), 4);
        QVERIFY(!payload(spy).contains("cast"));
    }

    void positionAndCancellation()
    {
        QTemporaryDir dir;
        const auto path = dir.filePath("sample movie.mkv");
        QVERIFY(write(path, sample));
        QVERIFY(write(path + ".scene.json", QJsonDocument(sheet()).toJson()));
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        owner.begin(10, id, QUrl::fromLocalFile(path).toString(), metadata);
        owner.update(10, 6250);
        owner.update(10, 1499);
        QCOMPARE(payload(spy).value("status").toString(), "loading");
        QTRY_COMPARE(payload(spy).value("status").toString(), "empty");
        QCOMPARE(spy.last().at(1).toLongLong(), 1499);
        QVERIFY(!payload(spy).contains("cast"));
        QVERIFY(QFile::remove(path + ".scene.json"));
        owner.update(10, 1500);
        QCOMPARE(facts(spy).size(), 1);
        const auto fact = facts(spy).first().toMap();
        QCOMPARE(fact.value("source").toString(), "Production notes");
        QCOMPARE(fact.value("sourceUrl").toString(), "https://example.org/notes");
        QCOMPARE(fact.value("scope").toString(), "scene");
        QCOMPARE(fact.value("startMs").toLongLong(), 1500);
        QCOMPARE(payload(spy).value("track").toMap().value("vinylId").toString(), "track-id");
        const auto actor = payload(spy).value("cast").toList().first().toMap();
        QCOMPARE(actor.value("name").toString(), "Example actor");
        QVERIFY(actor.value("portrait").toString().isEmpty());
        owner.update(10, 5000);
        QCOMPARE(payload(spy).value("status").toString(), "empty");
        QVERIFY(!payload(spy).contains("track"));
        owner.update(10, 6500);
        QCOMPARE(facts(spy).size(), 1);
        QVERIFY(facts(spy).first().toMap().value("sourceUrl").toString().isEmpty());
        owner.update(10, 1200);
        QVERIFY(facts(spy).isEmpty());

        QVERIFY(write(path + ".scene.json", QJsonDocument(sheet()).toJson()));
        owner.begin(11, id, path, metadata);
        owner.update(11, 6500);
        owner.begin(12, "other", {}, {});
        spy.clear();
        owner.update(11, 6500);
        owner.cancel();
        owner.update(12, 6500);
        QTest::qWait(50);
        QVERIFY(spy.isEmpty());
    }

    void invalidSheet()
    {
        QTemporaryDir dir;
        const auto path = dir.filePath("movie.mp4");
        QVERIFY(write(path, sample));
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        auto invalid = sheet();
        for (auto key : {"mediaId", "fileSha256", "version", "durationMs"}) {
            invalid = sheet();
            invalid.insert(key, QString("wrong"));
            QVERIFY(write(path + ".scene.json", QJsonDocument(invalid).toJson()));
            owner.begin(1, id, path, metadata);
            owner.update(1, 2000);
            QTRY_COMPARE(payload(spy).value("status").toString(), "error");
            QVERIFY(facts(spy).isEmpty());
        }
        for (const auto &data : {QByteArray(524289, 'x'), QByteArray("{"), QJsonDocument(sheet()).toJson()}) {
            QVERIFY(write(path + ".scene.json", data));
            owner.begin(2, id, path, {{"durationMs", 61000}});
            owner.update(2, 2000);
            QTRY_COMPARE(payload(spy).value("status").toString(), "error");
        }
    }

    void siblingNfo()
    {
        QTemporaryDir dir;
        const auto path = dir.filePath("Example.2024.mkv");
        const auto nfo = dir.filePath("Example.2024.nfo");
        QVERIFY(write(path, sample));
        const QByteArray movie = R"(<movie><uniqueid type="imdb">tt123</uniqueid>
            <director>Director</director><plot>Spoiler</plot><actor><name>Actor</name>
            <role>Role</role><thumb>https://example.org</thumb></actor></movie>)";
        QVERIFY(write(dir.filePath("movie.nfo"), movie));
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        auto check = [&](const QString &media) {
            spy.clear();
            owner.begin(1, media, path, metadata);
            owner.update(1, 0);
            QTRY_VERIFY(spy.size() >= 2);
        };
        check("tt123");
        QVERIFY(facts(spy).isEmpty());
        QVERIFY(write(nfo, movie));
        check("tt123");
        QCOMPARE(facts(spy).size(), 1);
        QCOMPARE(facts(spy).first().toMap().value("source").toString(), "Local NFO");
        const auto cast = payload(spy).value("localCast").toList();
        QCOMPARE(cast.size(), 1);
        QCOMPARE(cast.first().toMap().value("character").toString(), "Role");
        QVERIFY(!payload(spy).contains("cast"));
        QVERIFY(!QJsonDocument::fromVariant(payload(spy)).toJson().contains("example.org"));
        check("tt124");
        QVERIFY(facts(spy).isEmpty());
        QVERIFY(payload(spy).value("localCast").toList().isEmpty());
        check(id);
        QVERIFY(facts(spy).isEmpty());
        const QByteArray dtd = "<!DOCTYPE movie [<!ENTITY leak SYSTEM 'file:///private'>]>";
        QVERIFY(write(nfo, dtd + movie));
        check("tt123");
        QVERIFY(facts(spy).isEmpty());
        QVERIFY(write(nfo, "<episodedetails><season>1</season><episode>2</episode>"
                           "<credits>Writer</credits></episodedetails>"));
        check("tt123:1:1");
        QVERIFY(facts(spy).isEmpty());
        check(id);
        QCOMPARE(facts(spy).size(), 1);
    }

    void timeline()
    {
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        const QVariantMap intro{{"type", "intro"}, {"startMs", 100}, {"endMs", 200}, {"itemId", "current"}};
        QVariantMap meta{{"durationMs", 60000}, {"jellyfinItemId", "current"},
            {"mpvChapters", QVariantList{QVariantMap{{"startMs", 0}, {"title", "Spoiler"}},
                                        QVariantMap{{"startMs", 1500}}}},
            {"jellyfinSegments", QVariantList{intro,
                QVariantMap{{"type", "recap"}, {"itemId", "wrong"}, {"startMs", 0}, {"endMs", 50}}}},
            {"playerSegments", QVariantList{
                QVariantMap{{"type", "recap"}, {"startMs", 100}, {"endMs", 100}},
                QVariantMap{{"type", "intro"}, {"startMs", 1.2}, {"endMs", 150}},
                QVariantMap{{"type", "outro"}, {"startMs", 50000}, {"endMs", 60001}},
                QVariantMap{{"type", "outro"}, {"startMs", 50000}, {"endMs", 60000}}}}};
        owner.begin(1, id, {}, meta);
        owner.update(1, 50);
        const auto rows = payload(spy).value("segments").toList();
        QCOMPARE(rows.size(), 4);
        QCOMPARE(rows[0].toMap().value("title").toString(), "Chapter 1");
        QCOMPARE(rows[0].toMap().value("endMs").toLongLong(), 1500);
        QCOMPARE(rows[1].toMap().value("type").toString(), "intro");
        QCOMPARE(rows[2].toMap().value("endMs").toLongLong(), 60000);
        QCOMPARE(rows[3].toMap().value("type").toString(), "outro");
        QVERIFY(!QJsonDocument::fromVariant(rows).toJson().contains("Spoiler"));
        meta.insert("mpvChapters", QVariantList{QVariantMap{{"startMs", 200}}, QVariantMap{{"startMs", 100}}});
        meta.remove("jellyfinItemId");
        owner.begin(2, id, {}, meta);
        owner.update(2, 100);
        QCOMPARE(payload(spy).value("segments").toList().size(), 1);
        owner.begin(3, id, {}, metadata);
        owner.update(3, 100);
        QVERIFY(payload(spy).value("segments").toList().isEmpty());
    }

    void attributedFacts()
    {
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        const QVariantMap meta{{"id", "abc"}, {"type", "movie"}, {"awards", "Example award"},
            {"production_companies", QVariantList{QVariantMap{{"name", "Example studio"}}}},
            {"filmingLocations", QVariantList{"Example location"}}, {"trivia", "Unverified"}};
        owner.begin(1, "abc", {}, meta);
        owner.update(1, 0);
        QCOMPARE(facts(spy).size(), 3);
        QVERIFY(facts(spy)[1].toMap().value("text").toString().contains("Example studio"));
        QVERIFY(!QJsonDocument::fromVariant(facts(spy)).toJson().contains("Unverified"));
    }

    void streamIdentity()
    {
        QStandardPaths::setTestModeEnabled(true);
        QDir dir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation));
        QVERIFY(dir.mkpath("scene-cues"));
        const auto path = dir.filePath("scene-cues/" + digest + ".json");
        QVERIFY(!QFile::exists(path));
        const QString source = "https://example.org/media";
        auto doc = sheet();
        doc.insert("mediaId", "abc");
        doc.remove("fileSha256");
        doc.insert("sourceSha256", QString::fromLatin1(
            QCryptographicHash::hash(source.toUtf8(), QCryptographicHash::Sha256).toHex()));
        QVERIFY(write(path, QJsonDocument(doc).toJson()));
        SceneFacts owner;
        QSignalSpy spy(&owner, &SceneFacts::result);
        owner.begin(1, "abc", source, metadata);
        owner.update(1, 1800);
        QTRY_COMPARE(payload(spy).value("status").toString(), "ready");
        QCOMPARE(facts(spy).size(), 1);
        owner.begin(2, "abc", source + "/alternate", metadata);
        owner.update(2, 1800);
        QTRY_COMPARE(payload(spy).value("status").toString(), "error");
        QVERIFY(facts(spy).isEmpty());
        const auto alternate = source + "/alternate";
        const auto hash = QString::fromLatin1(QCryptographicHash::hash(alternate.toUtf8(), QCryptographicHash::Sha256).toHex());
        const auto alternatePath = dir.filePath("scene-cues/" + digest + "." + hash + ".json");
        QVERIFY(!QFile::exists(alternatePath));
        doc.insert("sourceSha256", hash);
        doc.remove("cues");
        doc.insert("titleFacts", QJsonArray{
            QJsonObject{{"text", "Studio fact"}, {"source", "Commentary"}, {"spoiler", false}},
            QJsonObject{{"text", "Spoiler"}, {"source", "Commentary"}, {"spoiler", true}},
            QJsonObject{{"text", "No source"}, {"spoiler", false}},
            QJsonObject{{"text", "Future"}, {"source", "Notes"}, {"spoiler", false}, {"revealMs", 2000}}});
        doc.insert("segments", QJsonArray{
            QJsonObject{{"type", "intro"}, {"source", "Disc"}, {"startMs", 50}, {"endMs", 1000}},
            QJsonObject{{"type", "recap"}, {"startMs", 1000}, {"endMs", 2000}}});
        QVERIFY(write(alternatePath, QJsonDocument(doc).toJson()));
        owner.begin(3, "abc", alternate, metadata);
        owner.update(3, 1800);
        QTRY_COMPARE(payload(spy).value("status").toString(), "ready");
        QCOMPARE(facts(spy).size(), 1);
        QCOMPARE(facts(spy).first().toMap().value("text").toString(), "Studio fact");
        QCOMPARE(payload(spy).value("segments").toList().size(), 1);
        owner.begin(4, "abc", source, metadata);
        owner.update(4, 1800);
        QTRY_COMPARE(payload(spy).value("status").toString(), "ready");
        QCOMPARE(facts(spy).first().toMap().value("scope").toString(), "scene");
        QVERIFY(payload(spy).value("segments").toList().isEmpty());
        QVERIFY(QFile::remove(alternatePath));
        QVERIFY(QFile::remove(path));
    }
};

QTEST_GUILESS_MAIN(SceneFactsTest)
#include "scene_facts_test.moc"
