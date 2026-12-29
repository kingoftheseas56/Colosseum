#include "SceneIdentity.h"
#include <QtTest>

class IdentityTest : public QObject {
    Q_OBJECT
private Q_SLOTS:
    void exactIds() {
        using SceneIdentity::resolve;
        QVERIFY(resolve("local:C:/private/movie.mkv", {{"id","tt1234567"}}).id.isEmpty());
        QVERIFY(resolve("tt1234567:2:1", {{"id","tt1234568"}}).id.isEmpty());
        QVERIFY(resolve("tt1234567:2:1", {{"type","movie"}}).id.isEmpty());
        QCOMPARE(resolve("tt1234567:0:1", {}).metadata.value("videoId").toString(), QString("tt1234567:0:1"));
        QVERIFY(resolve("mal:123:4", {{"id","mal:123"}}).animated);
        QVERIFY(resolve("anilist:123:1:4", {}).animated);
        QVERIFY(resolve("tmdb:movie:20:1:2", {}).id.isEmpty());
    }
    void serverAliases() {
        QVariantMap server{{"type","series"},{"tvdbId",33},{"imdbId","tt1234567"},{"season",2},{"episode",1}};
        const QString id = "tvdb:tv:33:2:1";
        QCOMPARE(SceneIdentity::resolve(id, {{"sceneServerIdentity",server}}).id, QString("tt1234567:2:1"));
        server["episode"] = 2;
        QCOMPARE(SceneIdentity::resolve(id, {{"sceneServerIdentity",server}}).id, id);
        server["episode"] = 1;
        server["tvdbId"] = 34;
        QCOMPARE(SceneIdentity::resolve(id, {{"sceneServerIdentity",server}}).id, id);
    }
};
QTEST_GUILESS_MAIN(IdentityTest)
#include "scene_identity_test.moc"
