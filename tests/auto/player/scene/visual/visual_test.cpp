#include "SceneVisual.h"
#if defined(COLOSSEUM_SCENE_RECOGNITION)
#include "SceneGallery.h"
#endif

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>

namespace {
QVariantMap credit(const QString &id, const QString &portrait)
{
    return {{"id", id}, {"name", "Person " + id}, {"character", "Lead"}, {"portrait", portrait}};
}

QString status(const QSignalSpy &spy)
{
    return spy.last()[2].toMap().value("status").toString();
}
} // namespace

class SceneVisualTest : public QObject
{
    Q_OBJECT
private slots:
    void unavailableAndCancellation()
    {
        SceneVisual visual;
        QSignalSpy spy(&visual, &SceneVisual::result);
        const QVariantList cast{credit("1", "https://image.tmdb.org/t/p/w185/example.jpg")};
        visual.begin(1, cast, true);
        QCOMPARE(spy.size(), 1);
        QCOMPARE(status(spy), "unavailable");
        QVERIFY(spy.last()[2].toMap().value("matches").toList().isEmpty());
        visual.submit(1, 500, {});
        QCOMPARE(spy.last()[1].toLongLong(), 500);
        QCOMPARE(status(spy), "unavailable");
        visual.cancel();
        visual.submit(1, 600, {});
        QCOMPARE(spy.size(), 2);

        // Even a well-formed public URL must not start a fetch without the models.
        QTemporaryDir empty;
        QVERIFY(empty.isValid());
        const auto previous = qgetenv("COLOSSEUM_SCENE_MODEL_DIR");
        qputenv("COLOSSEUM_SCENE_MODEL_DIR", empty.path().toUtf8());
        visual.begin(2, cast, false);
        if (previous.isNull())
            qunsetenv("COLOSSEUM_SCENE_MODEL_DIR");
        else
            qputenv("COLOSSEUM_SCENE_MODEL_DIR", previous);
        QCOMPARE(status(spy), "unavailable");
        QCOMPARE(spy.size(), 3);
        visual.submit(1, 700, {});
        QCOMPARE(spy.size(), 3);
    }

    void invalidPortraits()
    {
        SceneVisual visual;
        QSignalSpy spy(&visual, &SceneVisual::result);
        QVariantList cast;
        for (const QString &url : {"https://image.tmdb.org.attacker.invalid/p.jpg",
                                   "https://user@static.tvmaze.com/p.jpg",
                                   "http://image.tmdb.org/p.jpg", "file://example.com/x.jpg",
                                   "file:relative.jpg", "https://image.tmdb.org:8443/x.jpg"})
            cast.append(credit("1", url));
        visual.begin(1, cast, false);
        QCOMPARE(status(spy), "unavailable");
#if defined(COLOSSEUM_SCENE_RECOGNITION)
        QVERIFY(spy.last()[2].toMap().value("message").toString().contains("portraits"));
#endif
    }

#if defined(COLOSSEUM_SCENE_RECOGNITION)
    void profileGallery()
    {
        using namespace theatre::scene;
        QTemporaryDir root, other;
        QVERIFY(root.isValid() && other.isValid());
        const QUrl url("https://image.tmdb.org/t/p/w185/example.jpg");
        const SceneGallery gallery(root.path(), "v1", "tmdb:123", url);
        QVERIFY(!gallery.read());
        gallery.write(Feature{1});
        auto restored = SceneGallery(root.path(), "v1", "tmdb:123", url).read();
        QVERIFY(restored && restored->front() == 1);
        QVERIFY(!SceneGallery(other.path(), "v1", "tmdb:123", url).read());
        QVERIFY(!SceneGallery(root.path(), "v2", "tmdb:123", url).read());
        QVERIFY(!SceneGallery(root.path(), "v1", "tvmaze:123", url).read());
        QVERIFY(!SceneGallery(root.path(), "v1", "tmdb:123", QUrl("https://image.tmdb.org/new")).read());
        QVERIFY(!SceneGallery(root.path(), "v1", "123", url).enabled());
        QVERIFY(!SceneGallery(root.path(), "v1", "tmdb:123", QUrl::fromLocalFile(root.path())).enabled());
        QVERIFY(!SceneGallery({}, "v1", "tmdb:123", url).enabled());
        const QDir dir(root.filePath("scene-gallery"));
        const auto files = dir.entryList({"*.face"}, QDir::Files);
        QCOMPARE(files.size(), 1);
        QFile file(dir.filePath(files.first()));
        QVERIFY(file.open(QIODevice::ReadWrite));
        QCOMPARE(file.write("x"), 1);
        file.close();
        QVERIFY(!gallery.read());
        gallery.write(Feature{2}); // Even an intact checksum requires a unit vector.
        QVERIFY(!gallery.read());
        gallery.write(Feature{1});
        QVERIFY(file.resize(10));
        QVERIFY(!gallery.read());
    }

    void realGallery()
    {
        // Private, optional test data. portrait.jpg and probe.jpg are different
        // photographs of one consenting/public fixture subject. other.jpg is unrelated.
        if (!qEnvironmentVariableIsSet("COLOSSEUM_SCENE_TEST_IMAGES"))
            QSKIP("No external portrait fixtures configured");
        const QDir fixtures(qEnvironmentVariable("COLOSSEUM_SCENE_TEST_IMAGES"));
        QTemporaryDir local;
        QVERIFY(local.isValid());
        const auto path = local.filePath("portrait.jpg");
        QVERIFY(QFile::copy(fixtures.filePath("portrait.jpg"), path));
        const auto url = QUrl::fromLocalFile(path).toString();
        const auto probe = QImage(fixtures.filePath("probe.jpg")).scaledToHeight(600);
        const auto other = QImage(fixtures.filePath("other.jpg")).scaledToHeight(512);
        QVERIFY(!probe.isNull());
        QVERIFY(!other.isNull());
        const QVariantList cast{credit("1", url), credit("1", url), credit("2", local.filePath("missing.jpg"))};
        SceneVisual visual;
        QSignalSpy spy(&visual, &SceneVisual::result);
        visual.begin(1, cast, false);
        QCOMPARE(status(spy), "loading");
        visual.submit(1, 500, other);
        visual.begin(2, cast, false); // Seek while the gallery is loading.
        spy.clear();
        visual.submit(1, 600, other);
        visual.submit(2, 700, other);
        visual.submit(2, 800, probe);
        QTRY_COMPARE_WITH_TIMEOUT(spy.size(), 1, 20000);
        QCOMPARE(spy.last()[0].toULongLong(), 2u);
        QCOMPARE(spy.last()[1].toLongLong(), 800);
        QCOMPARE(status(spy), "ready");
        const auto matches = spy.last()[2].toMap().value("matches").toList();
        QCOMPARE(matches.size(), 1);
        const auto hit = matches.first().toMap();
        QCOMPARE(hit.value("id").toString(), "1");
        QCOMPARE(hit.value("name").toString(), "Person 1");
        QCOMPARE(hit.value("character").toString(), "Lead");
        QCOMPARE(hit.value("portrait").toString(), url);
        QVERIFY(hit.value("score").toDouble() >= 0.5);

        // The file disappears and the same gallery still works across a seek.
        QVERIFY(QFile::remove(path));
        visual.submit(2, 900, probe);
        visual.begin(3, cast, false);
        spy.clear();
        visual.submit(3, 1000, other);
        QTRY_COMPARE_WITH_TIMEOUT(spy.size(), 1, 10000);
        QCOMPARE(status(spy), "empty");
        QVERIFY(spy.last()[2].toMap().value("matches").toList().isEmpty());
        visual.submit(3, 1100, probe);
        QTRY_COMPARE_WITH_TIMEOUT(spy.size(), 2, 10000);
        QCOMPARE(status(spy), "ready");

        const auto original = fixtures.filePath("portrait.jpg");
        visual.begin(4, {credit("1", original), credit("2", original)}, false);
        spy.clear();
        visual.submit(4, 1200, probe);
        QTRY_COMPARE_WITH_TIMEOUT(spy.size(), 1, 10000);
        QCOMPARE(status(spy), "empty");
        visual.begin(5, cast, false);
        visual.submit(5, 1300, probe);
        visual.cancel();
        spy.clear();
        QVERIFY(!spy.wait(250));
    }
#endif
};

QTEST_GUILESS_MAIN(SceneVisualTest)
#include "visual_test.moc"
