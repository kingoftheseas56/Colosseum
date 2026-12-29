#include "ScenePeople.h"

#include <QSignalSpy>
#include <QTest>

class ScenePeopleTest final : public QObject
{
    Q_OBJECT
    using Stage = ScenePeople::Stage;

private Q_SLOTS:
    void rejectUnverifiedInput();
    void useEpisodeReleaseOnly();
    void actorIdentityAgeAndWorks();
    void verifyAnimeAndVoices();
};

void ScenePeopleTest::rejectUnverifiedInput()
{
    ScenePeople p;
    QSignalSpy profiles(&p, &ScenePeople::profileReady);
    QSignalSpy anime(&p, &ScenePeople::animeReady);
    p.profile("tvmaze:4?secret", {});
    p.profile("tmdb:0", {});
    p.anime("mal:9:1:2", {{"id", "mal:10"}});
    p.anime("anilist:123\n", {});
    p.anime("mal:9999999999", {});
    QCOMPARE(profiles.size(), 2);
    QCOMPARE(anime.size(), 3);
    QVERIFY(!p.m_profileReply && !p.m_animeReply);
    QVERIFY(profiles.first().first().toMap().isEmpty());
    QVERIFY(anime.first().first().toList().isEmpty());
}

void ScenePeopleTest::useEpisodeReleaseOnly()
{
    QVariantMap meta{{"type", "series"}, {"released", "2001-01-01"}, {"videoId", "tt12345:2:4"}};
    QVERIFY(!ScenePeople::releaseDate(meta).isValid());
    meta["videos"] = QVariantList{
        QVariantMap{{"id", "tt12345:2:3"}, {"released", "2002-02-01"}},
        QVariantMap{{"id", "tt12345:2:4"}, {"released", "2002-02-08T00:00:00.000Z"}}};
    QCOMPARE(ScenePeople::releaseDate(meta), QDate(2002, 2, 8));
    QVERIFY(!ScenePeople::releaseDate({{"type", "movie"}, {"released", "2005"}}).isValid());
}

void ScenePeopleTest::actorIdentityAgeAndWorks()
{
    ScenePeople p;
    QSignalSpy spy(&p, &ScenePeople::profileReady);
    p.m_personId = 43;
    const QByteArray data = R"({"id":42,"name":"A","birthday":"1980-04-20","deathday":"2022-05-01",
      "biography":"About A","combined_credits":{"cast":[{"title":"Film"},{"name":"Series"},{"title":"Film"}]}})";
    p.receive(Stage::Tmdb, data);
    QVERIFY(spy.takeFirst().first().toMap().isEmpty());
    p.m_personId = 42;
    p.m_release = QDate(2020, 4, 19);
    p.receive(Stage::Tmdb, data);
    const auto row = spy.takeFirst().first().toMap();
    QCOMPARE(row.value("ageAtRelease").toInt(), 39);
    QCOMPARE(row.value("biography").toString(), QString("About A"));
    QCOMPARE(row.value("works").toStringList(), QStringList({"Film", "Series"}));
    p.m_release = QDate(2020, 4, 20);
    p.receive(Stage::Tmdb, data);
    QCOMPARE(spy.takeFirst().first().toMap().value("ageAtRelease").toInt(), 40);
    p.m_release = QDate(2023, 1, 1);
    p.receive(Stage::Tmdb, data);
    QVERIFY(!spy.takeFirst().first().toMap().contains("ageAtRelease"));
    p.m_person = {{"name", "A"}};
    p.receive(Stage::TvWorks, R"([{"_embedded":{"show":{"name":"Show"}}}])");
    QCOMPARE(spy.takeFirst().first().toMap().value("works").toStringList(), QStringList{"Show"});
}

void ScenePeopleTest::verifyAnimeAndVoices()
{
    ScenePeople p;
    QSignalSpy spy(&p, &ScenePeople::animeReady);
    const QByteArray data = R"({"data":{"Media":{"id":54,"idMal":8,"characters":{"edges":[
      {"node":{"id":12,"name":{"full":"Hero"},"image":{"large":"https://s4.anilist.co/file/anilistcdn/character/large/a.jpg"}},
       "jp":[{"name":{"full":"Actor A"}}],"en":[{"name":{"full":"Actor B"}}]},
      {"node":{"id":13,"name":{"full":"Friend"},"image":{"large":"https://untrusted.example/image"}}}
    ]}}}})";
    p.m_animeId = 8;
    p.receive(Stage::Anime, data);
    QVERIFY(spy.takeFirst().first().toList().isEmpty());
    p.m_mal = true;
    p.receive(Stage::Anime, data);
    const auto rows = spy.takeFirst().first().toList();
    QCOMPARE(rows.size(), 2);
    const auto hero = rows.first().toMap();
    QCOMPARE(hero.value("name").toString(), QString("Hero"));
    QCOMPARE(hero.value("character").toString(), QStringLiteral("Japanese · Actor A\nEnglish · Actor B"));
    QVERIFY(!hero.value("portrait").toString().isEmpty());
    QVERIFY(rows.last().toMap().value("portrait").toString().isEmpty());
    p.cancel();
    p.receive(Stage::Anime, data);
    QVERIFY(spy.takeFirst().first().toList().isEmpty());
}
QTEST_GUILESS_MAIN(ScenePeopleTest)
#include "scene_people_test.moc"
