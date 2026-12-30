#include "SceneCredits.h"

#include <QBuffer>
#include <QNetworkReply>
#include <QSignalSpy>
#include <QTest>

namespace {
class Reply final : public QNetworkReply
{
public:
    explicit Reply(const QNetworkRequest &request, QObject *parent) : QNetworkReply(parent)
    {
        setRequest(request);
        setUrl(request.url());
        open(QIODevice::ReadOnly);
    }
    void abort() override
    {
        setError(OperationCanceledError, "cancelled");
        finish({});
    }
    void finish(const QByteArray &data)
    {
        buffer.setData(data);
        buffer.open(QIODevice::ReadOnly);
        setFinished(true);
        Q_EMIT finished();
    }
    qint64 bytesAvailable() const override { return buffer.bytesAvailable() + QNetworkReply::bytesAvailable(); }
    qint64 readData(char *data, qint64 len) override { return buffer.read(data, len); }
private:
    QBuffer buffer;
};

class Network final : public QNetworkAccessManager
{
public:
    QList<QUrl> requests;
    Reply *current = nullptr;
    QNetworkReply *createRequest(Operation, const QNetworkRequest &request, QIODevice *) override
    {
        requests.append(request.url());
        current = new Reply(request, this);
        return current;
    }
};

constexpr auto show = "{\"id\":5,\"externals\":{\"imdb\":\"tt1234567\"},\"type\":\"Scripted\"}";
constexpr auto regular = "["
    " {\"person\":{\"id\":1,\"name\":\"A\",\"image\":{\"medium\":\"https://static.tvmaze.com/uploads/images/medium_portrait/0/11.jpg\"}},\"character\":{\"name\":\"Regular\"}},"
    " {\"person\":{\"id\":2,\"name\":\"B\",\"image\":{\"medium\":\"https://static.tvmaze.com/uploads/images/medium_portrait/0/12.jpg\"}}},"
    " {\"person\":{\"id\":3,\"name\":\"C\",\"image\":{\"medium\":\"https://static.tvmaze.com.evil.test/a.jpg\"}}},"
    " {\"voice\":true,\"person\":{\"id\":4,\"name\":\"D\",\"image\":{\"medium\":\"https://static.tvmaze.com/uploads/images/medium_portrait/0/14.jpg\"}}}"
    "]";
constexpr auto episode = "{\"id\":999,\"season\":1,\"number\":2,\"_links\":{\"show\":{\"href\":\"https://api.tvmaze.com/shows/5\"}}}";
constexpr auto guests = "["
    " {\"person\":{\"id\":6,\"name\":\"F\",\"image\":{\"medium\":\"https://static.tvmaze.com/uploads/images/medium_portrait/0/16.jpg\"}}},"
    " {\"person\":{\"id\":1,\"name\":\"A\",\"image\":{\"medium\":\"https://static.tvmaze.com/uploads/images/medium_portrait/0/11.jpg\"}},\"character\":{\"name\":\"Guest\"}}"
    "]";
constexpr auto film = "{\"id\":88,\"imdb_id\":\"tt1234567\",\"genres\":[{\"name\":\"Drama\"}],\"credits\":{\"cast\":["
    " {\"id\":10,\"name\":\"Actor\",\"profile_path\":\"/photo.jpg\"},"
    " {\"id\":11,\"name\":\"Other\",\"profile_path\":\"/../path.jpg\"},"
    " {\"id\":12,\"name\":\"Voice\",\"profile_path\":\"/sample.jpg\",\"character\":\"Role (voice) extra\"}"
    "]}}";
}

class SceneCreditsTest : public QObject
{
    Q_OBJECT
    const QVariantMap movie{{"id", "tt1234567"}, {"type", "movie"}};
    const QByteArray token = qgetenv("COLOSSEUM_TMDB_READ_TOKEN");
    const bool hadToken = qEnvironmentVariableIsSet("COLOSSEUM_TMDB_READ_TOKEN");

private slots:
    void init() { qputenv("COLOSSEUM_TMDB_READ_TOKEN", "test-only"); }
    void cleanup()
    {
        if (hadToken) qputenv("COLOSSEUM_TMDB_READ_TOKEN", token);
        else qunsetenv("COLOSSEUM_TMDB_READ_TOKEN");
    }

    void guestPriorityAndCacheScope()
    {
        Network network;
        SceneCredits credits(network);
        QSignalSpy spy(&credits, &SceneCredits::finished);
        credits.load("tt1234567:1:2", {});
        network.current->finish(show);
        network.current->finish(regular);
        QCOMPARE(network.requests.last().query(), "season=1&number=2");
        network.current->finish(episode);
        QCOMPARE(network.requests.last().path(), "/episodes/999/guestcast");
        network.current->finish(guests);
        QCOMPARE(spy.size(), 1);
        const auto rows = spy.last()[0].toList();
        QCOMPARE(rows.size(), 3);
        QCOMPARE(rows[0].toMap().value("id").toString(), "tvmaze:6");
        QCOMPARE(rows[1].toMap().value("character").toString(), "Guest");
        QCOMPARE(rows[2].toMap().value("id").toString(), "tvmaze:2");
        QCOMPARE(spy.last()[1].toString(), "TVmaze");
        QCOMPARE(spy.last()[2].toUrl(), QUrl("https://www.tvmaze.com/shows/5"));

        credits.load("tt1234567:1:2", {});
        QCOMPARE(spy.size(), 2);
        QCOMPARE(spy.last()[0].toList(), rows);
        QCOMPARE(network.requests.size(), 4);
        credits.load("tt1234567:1:3", {});
        QCOMPARE(network.requests.size(), 5);
        QCOMPARE(network.requests.last().query(), "season=1&number=3");
        network.current->finish(episode); // wrong episode must never yield the prior guests
        QCOMPARE(spy.last()[0].toList().size(), 2);
        QCOMPARE(spy.last()[0].toList().first().toMap().value("character").toString(), "Regular");
        credits.load("tt1234567:1:3", {});
        QCOMPARE(network.requests.size(), 6);
        network.current->abort();
        QCOMPARE(spy.size(), 4);
        QCOMPARE(spy.last()[0].toList().size(), 2);
        credits.load("tt1234567:1:2", {{"genres", QStringList{"Animation"}}});
        QVERIFY(spy.last()[0].toList().isEmpty());
        QCOMPARE(network.requests.size(), 6);
    }

    void publicMoviePortraits()
    {
        qunsetenv("COLOSSEUM_TMDB_READ_TOKEN");
        Network network;
        SceneCredits credits(network);
        QSignalSpy spy(&credits, &SceneCredits::finished);
        auto info = movie;
        info.insert("cast", QStringList{"Private local name"});
        credits.load("tt1234567", info);
        QCOMPARE(network.requests.last().path(), "/meta/movie/tt1234567.json");
        network.current->finish("{\"meta\":{\"id\":\"tt0000000\",\"type\":\"movie\",\"cast\":[\"A\"]}}");
        QCOMPARE(network.requests.size(), 1);
        QVERIFY(spy.takeLast().first().toList().isEmpty());
        credits.load("tt1234567", info);
        network.current->finish("{\"meta\":{\"id\":\"tt1234567\",\"type\":\"movie\",\"cast\":[\"A\",\"B\",\"C\"]}}");
        QCOMPARE(network.requests.last().query(), "q=A");
        network.current->finish(regular);
        QCOMPARE(network.requests.last().query(), "q=B");
        network.current->finish("[{\"person\":{\"id\":2,\"name\":\"B\",\"image\":{\"medium\":\"https://static.tvmaze.com/uploads/images/medium_portrait/0/12.jpg\"}}},{\"person\":{\"id\":4,\"name\":\"B\"}}]");
        network.current->finish(regular);
        const auto result = spy.last().first().toList();
        QCOMPARE(result.size(), 3);
        QCOMPARE(result.first().toMap().value("id").toString(), "tvmaze:1");
        QVERIFY(result.first().toMap().value("displayOnly").toBool());
        QVERIFY(!result[1].toMap().contains("portrait"));
        QVERIFY(!result[2].toMap().contains("portrait"));
        credits.load("tt1234567", info);
        QCOMPARE(network.requests.size(), 5);
        QCOMPARE(spy.last().first().toList(), result);
    }

    void movieLookupAndValidation()
    {
        Network network;
        SceneCredits credits(network);
        QSignalSpy spy(&credits, &SceneCredits::finished);
        credits.load("tt1234567", movie);
        QCOMPARE(network.requests.last().path(), "/3/find/tt1234567");
        network.current->finish("{\"movie_results\":[{\"id\":88}]}");
        QCOMPARE(network.requests.last().path(), "/3/movie/88");
        network.current->finish(film);
        QCOMPARE(spy.size(), 1);
        QCOMPARE(spy.last()[0].toList().size(), 1);
        QCOMPARE(spy.last()[0].toList().first().toMap().value("id").toString(), "tmdb:10");
        QCOMPARE(spy.last()[1].toString(), "TMDB");
        qunsetenv("COLOSSEUM_TMDB_READ_TOKEN");
        credits.load("tt1234567", movie);
        QCOMPARE(spy.size(), 2);
        QCOMPARE(spy.last()[0].toList().size(), 1);
        QCOMPARE(network.requests.size(), 2);

        qputenv("COLOSSEUM_TMDB_READ_TOKEN", "test-only");
        auto other = movie;
        other.insert("id", "tt9999999");
        other.insert("moviedb_id", 88);
        credits.load("tt9999999", other);
        QCOMPARE(network.requests.size(), 3);
        network.current->finish(film);
        QVERIFY(spy.last()[0].toList().isEmpty());
        credits.load("tt9999999", other);
        network.current->finish(QByteArray(film).replace("tt1234567", "tt9999999").replace("Drama", "Animation"));
        QVERIFY(spy.last()[0].toList().isEmpty());
    }

    void directProviderIds()
    {
        Network network;
        SceneCredits credits(network);
        QSignalSpy spy(&credits, &SceneCredits::finished);
        QVariantMap info{{"id", "tmdb:movie:88"}, {"type", "movie"}};
        credits.load("tmdb:movie:88", info);
        QCOMPARE(network.requests.last().path(), "/3/movie/88");
        network.current->finish(QByteArray(film).replace("\"imdb_id\":\"tt1234567\",", ""));
        QCOMPARE(spy.size(), 1);
        QCOMPARE(spy.last()[0].toList().size(), 1);
        info.insert("moviedb_id", 89);
        credits.load("tmdb:movie:88", info);
        QVERIFY(spy.last()[0].toList().isEmpty());
        QCOMPARE(network.requests.size(), 1);

        const QVariantMap series{{"id", "tvdb:tv:42"}, {"type", "series"}};
        credits.load("tvdb:tv:42:1:2", series);
        QCOMPARE(network.requests.last().query(), "thetvdb=42");
        network.current->finish("{\"id\":5,\"externals\":{\"thetvdb\":41}}");
        QVERIFY(spy.last()[0].toList().isEmpty());
        credits.load("tvdb:tv:42:1:2", series);
        network.current->finish("{\"id\":5,\"externals\":{\"thetvdb\":42}}");
        network.current->finish(regular);
        network.current->finish(episode);
        network.current->finish(guests);
        QCOMPARE(spy.size(), 4);
        QCOMPARE(spy.last()[0].toList().size(), 3);
    }

    void rejectAndCancel()
    {
        Network network;
        SceneCredits credits(network);
        QSignalSpy spy(&credits, &SceneCredits::finished);
        credits.load("tt9999999", movie);
        credits.load("tt1234567:1:2\n", {});
        QCOMPARE(spy.size(), 2);
        QVERIFY(network.requests.isEmpty());
        credits.load("tt1234567:1:2", {});
        credits.cancel();
        QCOMPARE(spy.size(), 2);
        credits.load("tt9999999:1:2", {});
        network.current->finish(show);
        QCOMPARE(spy.size(), 3);
        QVERIFY(spy.last()[0].toList().isEmpty());
        QCOMPARE(network.requests.size(), 2);
    }
};

QTEST_GUILESS_MAIN(SceneCreditsTest)
#include "scene_credits_test.moc"
