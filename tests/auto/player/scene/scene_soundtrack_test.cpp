#include "SceneSoundtrack.h"

#include <QJsonArray>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTest>

class SceneSoundtrackTest : public QObject
{
    Q_OBJECT
    const QString id = "tt0816692";
    const QString group = "4513c7b9-854e-457f-81d6-3dbeb001beb8";
    const QVariantMap metadata{{"id", id}, {"name", "Example film"}, {"title", "Private local filename.mkv"}};

    QJsonObject link(const QString &mbid) const
    {
        return {{"type", "IMDb"}, {"target-type", "release_group"},
                {"release_group", QJsonObject{{"id", mbid}, {"title", "Example"}, {"first-release-date", "2014"}}}};
    }
    QJsonObject links() const
    {
        return {{"resource", "https://www.imdb.com/title/tt0816692/"},
                {"relations", QJsonArray{link(group), link(group)}}};
    }
    QJsonObject album() const
    {
        return {{"id", group}, {"title", "Example"}, {"primary-type", "Album"},
                {"secondary-types", QJsonArray{"Soundtrack"}},
                {"artist-credit", QJsonArray{QJsonObject{{"name", "A"}, {"joinphrase", " & "}},
                                              QJsonObject{{"name", "B"}}}}};
    }
private Q_SLOTS:
    void incompleteLookupNeverOffersSearch()
    {
        SceneSoundtrack s;
        QSignalSpy spy(&s, &SceneSoundtrack::finished);
        s.lookup(id, metadata);
        s.receive(links());
        s.receive({});
        QVERIFY(spy.takeFirst().first().toMap().isEmpty());
        QVERIFY(s.m_cache.isEmpty());
        s.lookup(id, metadata);
        s.receive({});
        QVERIFY(spy.takeFirst().first().toMap().isEmpty());
    }

    void missingAlbumNeverFallsBackToFilmTitle()
    {
        SceneSoundtrack s;
        QSignalSpy spy(&s, &SceneSoundtrack::finished);
        const QVariantMap movie{{"id", "tt0080684"}, {"name", "Star Wars: Episode V - The Empire Strikes Back"}};
        s.lookup("tt0080684", movie);
        s.receive({{"resource", s.m_resource}, {"relations", QJsonArray{}}});
        QVERIFY(spy.takeFirst().first().toMap().isEmpty());
        // A cached miss is independent of the current profile's catalogue text.
        for (const auto &name : {"Another title", "C:/Private/Example.mkv", "private.mp4", "https://private/?token=a"}) {
            s.lookup("tt0080684", {{"id", "tt0080684"}, {"name", name}});
            QVERIFY(spy.takeFirst().first().toMap().isEmpty());
        }
        s.lookup("tt1234567", {{"id", id}, {"name", "Mismatched title"}});
        QVERIFY(spy.takeFirst().first().toMap().isEmpty());
    }

    void privateOrConflictingIdentity()
    {
        SceneSoundtrack s;
        QSignalSpy spy(&s, &SceneSoundtrack::finished);
        s.lookup("C:/Private/tt0816692.mkv", metadata);
        s.lookup("tt1234567", metadata);
        s.lookup(id, {});
        QCOMPARE(spy.size(), 3);
        QVERIFY(!s.m_timer.isActive());
        QVERIFY(s.m_resource.isEmpty());
    }
    void cancelBeforeDispatch()
    {
        SceneSoundtrack s;
        QSignalSpy spy(&s, &SceneSoundtrack::finished);
        s.lookup(id + ":1:2", metadata);
        QCOMPARE(s.m_resource, links().value("resource").toString());
        s.receive(links());
        QVERIFY(s.m_timer.isActive());
        s.cancel();
        QVERIFY(!s.m_timer.isActive());
        QVERIFY(s.m_group.isEmpty());
        QVERIFY(spy.isEmpty());
    }
    void refuseAmbiguityAndWrongIdentity()
    {
        SceneSoundtrack s;
        QSignalSpy spy(&s, &SceneSoundtrack::finished);
        auto payload = links();
        payload["resource"] = "https://www.imdb.com/title/tt1234567/";
        s.lookup(id, metadata);
        s.receive(payload);
        QVERIFY(s.m_cache.isEmpty());
        payload = links();
        payload["relations"] = QJsonArray{link(group), link("11111111-854e-457f-81d6-3dbeb001beb8")};
        s.lookup(id, metadata);
        s.receive(payload);
        s.lookup(id, metadata);
        QCOMPARE(spy.size(), 3);
        for (const auto &result : spy)
            QVERIFY(result.first().toMap().isEmpty());
        QVERIFY(!s.m_timer.isActive());
    }
    void requireConfirmedSoundtrackAlbum()
    {
        for (const QString &key : QStringList{"id", "primary-type", "secondary-types", "artist-credit"}) {
            SceneSoundtrack s;
            QSignalSpy spy(&s, &SceneSoundtrack::finished);
            auto bad = album();
            bad[key] = "Single";
            s.lookup(id, metadata);
            s.receive(links());
            s.receive(bad);
            QCOMPARE(spy.size(), 1);
            QVERIFY(spy.first().first().toMap().isEmpty());
        }
    }
    void albumAndCache()
    {
        SceneSoundtrack s;
        QSignalSpy spy(&s, &SceneSoundtrack::finished);
        s.lookup(id, metadata);
        s.receive(links());
        QCOMPARE(s.m_group, group);
        s.receive(album());
        s.lookup(id, metadata);
        QCOMPARE(spy.size(), 2);
        QCOMPARE(spy.first(), spy.last());
        const auto result = spy.first().first().toMap();
        QCOMPARE(result.value("query").toString(), "Example A & B");
        QCOMPARE(result.value("sourceUrl").toString(), "https://musicbrainz.org/release-group/" + group);
        QVERIFY(!s.m_timer.isActive());
    }
};

QTEST_GUILESS_MAIN(SceneSoundtrackTest)
#include "scene_soundtrack_test.moc"
