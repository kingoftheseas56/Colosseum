#include "vinyl/VinylTorrentProvider.h"
#include "player/streamserver.h"
#include "torrent/TankorentSearchService.h"
#include "torrent/TorrentIndexer.h"
#include "torrent/TankorentWorkerIndexer.h"
#include <QNetworkAccessManager>
#include <QElapsedTimer>
#include <QSignalSpy>
#include <QTest>
#include <QSettings>
#include <QTemporaryDir>

class InspectMusicRoutes : public TankorentSearchService {
public:
    explicit InspectMusicRoutes(QNetworkAccessManager *network) : TankorentSearchService(network) {}
    QStringList ids(const QString &type, const QString &source = QStringLiteral("all")) {
        const auto indexers = buildIndexersFor(type, source);
        QStringList result;
        for (auto *indexer : indexers) result.append(indexer->id());
        qDeleteAll(indexers);
        result.sort();
        return result;
    }
};

class MusicMockIndexer : public TorrentIndexer {
    Q_OBJECT
public:
    QList<TorrentResult> rows;
    bool stall = false;
    using TorrentIndexer::TorrentIndexer;
    QString id() const override { return QStringLiteral("mock"); }
    QString displayName() const override { return id(); }
    IndexerHealth health() const override { return IndexerHealth::Ok; }
    QDateTime lastSuccess() const override { return {}; }
    QString lastError() const override { return {}; }
    qint64 lastResponseMs() const override { return 0; }
    void search(const QString &, int, const QString &) override {
        if (!stall) emit searchFinished(rows); // exercise synchronous injected indexers
    }
    void publish(const QList<TorrentResult> &results) { emit searchFinished(results); }
};

class MusicMockSearch : public TankorentSearchService {
public:
    explicit MusicMockSearch(QNetworkAccessManager *network) : TankorentSearchService(network) {}
    QStringList media;
    QList<TorrentResult> rows;
    QList<QList<TorrentResult>> rowsByQuery;
    int queryCount = 0;
    bool stall = false;
    bool slowCompanion = false;
    QList<MusicMockIndexer *> slowIndexers;
protected:
    QList<TorrentIndexer *> buildIndexersFor(const QString &type, const QString &) override {
        media.append(type);
        const auto queryRows = queryCount < rowsByQuery.size() ? rowsByQuery.at(queryCount) : rows;
        ++queryCount;
        auto *indexer = new MusicMockIndexer(this);
        indexer->rows = queryRows;
        indexer->stall = stall;
        if(!slowCompanion)return {indexer};
        auto *slow=new MusicMockIndexer(this);slow->stall=true;
        slowIndexers.append(slow);
        return {indexer,slow};
    }
};

class MusicMockStream : public StreamServer {
public:
    QStringList manifestIds, hashes, cancelled;
    QString fileId;
    int fileIndex = -1;
    void requestManifest(const QString &id, const QString &hash) override {
        manifestIds.append(id); hashes.append(hash);
    }
    void requestFile(const QString &id, const QString &hash, int index) override {
        fileId = id; fileIndex = index;
        emit torrentStreamReady(id, QStringLiteral("http://127.0.0.1:11470/%1/%2").arg(hash).arg(index), hash, index);
    }
    int preparedIndex = -1;
    bool prepareFails = false;
    void prepareFile(const QString &id, const QString &hash, int index) override {
        preparedIndex = index;
        if (prepareFails) emit torrentRequestError(id, QStringLiteral("The torrent file did not start."));
        else emit torrentStreamReady(id, QStringLiteral("http://127.0.0.1:11470/%1/%2").arg(hash).arg(index), hash, index);
    }
    void cancelRequest(const QString &id) override { cancelled.append(id); }
    void manifest(int attempt, const QVariantList &files) {
        emit torrentManifestReady(manifestIds.at(attempt), hashes.at(attempt), files);
    }
};

class TorrentProviderContracts : public QObject {
    Q_OBJECT
    QTemporaryDir m_settings;
    QSettings::Format m_oldFormat = QSettings::defaultFormat();
    QString m_oldOrganization, m_oldApplication;
    static QVariantMap track() {
        return {{"artist", "Artist"}, {"album", "Album"}, {"title", "Song"}, {"trackNumber", 1}};
    }
    static QVariantMap file(int index = 7) {
        return {{"fileIdx", index}, {"path", "Artist/Album/01 Song.flac"}, {"length", 100000}};
    }
    static TorrentResult candidate(int number) {
        TorrentResult row;
        row.infoHash = QStringLiteral("%1").arg(number, 40, 16, QChar('0'));
        row.title = QStringLiteral("Artist Album"); row.seeders = 100 - number;
        return row;
    }
private slots:
    void initTestCase() {
        QVERIFY(m_settings.isValid());
        m_oldOrganization = QCoreApplication::organizationName();
        m_oldApplication = QCoreApplication::applicationName();
        QCoreApplication::setOrganizationName(QStringLiteral("ColosseumIsolatedTests"));
        QCoreApplication::setApplicationName(QStringLiteral("MusicTorrentRoutes"));
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, m_settings.path());
        QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, m_settings.path());
    }
    void cleanupTestCase() {
        QSettings::setDefaultFormat(m_oldFormat);
        QCoreApplication::setOrganizationName(m_oldOrganization);
        QCoreApplication::setApplicationName(m_oldApplication);
    }
    void existingMediaRoutesAndCategoriesRemainStable() {
        QNetworkAccessManager network; InspectMusicRoutes search(&network);
        const QStringList three{QStringLiteral("exttorrents"), QStringLiteral("piratebay"), QStringLiteral("torrentscsv")};
        QCOMPARE(search.ids(QStringLiteral("audiobooks")), QStringList{QStringLiteral("blackholebay")} + three);
        for (const auto &type : {QStringLiteral("books"),
                                 QStringLiteral("comics"), QStringLiteral("music")})
            QCOMPARE(search.ids(type), three);
        // An unknown media type has no allowlist, so every general indexer
        // is eligible. Knaben is gone (Hemanth, 2026-12-16).
        QCOMPARE(search.ids(QStringLiteral("videos")), three);
        QCOMPARE(search.ids(QStringLiteral("unknown")), three);
        QCOMPARE(search.ids(QString()), three);
        QVERIFY(search.ids(QStringLiteral("music"), QStringLiteral("knaben")).isEmpty());
        // The live Pirate Bay path is the Worker adapter; assert its real mapping.
        TankorentWorkerIndexer pirateBay(&network, QStringLiteral("piratebay"));
        QCOMPARE(pirateBay.categoryFor(QStringLiteral("books")), QStringLiteral("601"));
        QCOMPARE(pirateBay.categoryFor(QStringLiteral("audiobooks")), QStringLiteral("102"));
        QVERIFY(pirateBay.categoryFor(QStringLiteral("videos")).isEmpty());
    }
    void exactFileUsesScopedStream() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1)};
        VinylTorrentProvider provider(&search, &stream, nullptr, 1000);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        QSignalSpy video(&stream, &StreamServer::streamReady);
        QSignalSpy downloads(&stream, &StreamServer::fetchReady);
        const int id = provider.resolve(track());
        QCOMPARE(completed.count(), 0);
        QTRY_COMPARE(stream.manifestIds.size(), 1);
        QVERIFY(!search.media.isEmpty());
        for (const auto &media : search.media) QCOMPARE(media, QStringLiteral("music"));
        stream.manifest(0, {file()});
        QCOMPARE(completed.count(), 1);
        QCOMPARE(completed.first().at(0).toInt(), id);
        QVERIFY(completed.first().at(2).toString().isEmpty());
        const auto data = completed.first().at(1).toMap();
        QCOMPARE(data.value("fileIdx").toInt(), 7);
        QCOMPARE(data.value("provider").toString(), QStringLiteral("torrent"));
        QVERIFY(data.value("url").toString().endsWith(QStringLiteral("/7")));
        QCOMPARE(stream.fileIndex, 7);
        QCOMPARE(video.count(), 0); QCOMPARE(downloads.count(), 0);
    }
    void usefulBatchStartsManifestBeforeSlowIndexersFinish() {
        QNetworkAccessManager network;MusicMockSearch search(&network);MusicMockStream stream;
        search.rows={candidate(1)};search.slowCompanion=true;
        VinylTorrentProvider provider(&search,&stream,nullptr,2500);
        QSignalSpy completed(&provider,&VinylTorrentProvider::completed);
        provider.resolve(track());
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(),1,250);
        const auto token=stream.manifestIds.first();
        // Expiry of the search collection window must not replace an already
        // admitted, pending manifest request with the next candidate.
        QTest::qWait(1100);
        QCOMPARE(stream.manifestIds.size(),1);
        QVERIFY(!stream.cancelled.contains(token));
        stream.manifest(0,{file()});
        QCOMPARE(completed.size(),1);
        QCOMPARE(completed.first().at(1).toMap().value("provider").toString(),QString("torrent"));
    }
    void lateCollectionTimeoutAfterCancellationLeavesNewSearchActive() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.slowCompanion = true; // each search remains open after its empty first indexer
        VinylTorrentProvider provider(&search, &stream, nullptr, 2500);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);

        provider.resolve(track());
        QTRY_COMPARE_WITH_TIMEOUT(search.slowIndexers.size(), 1, 250);
        QTest::qWait(700); // leave less than the 1s collection timeout on request 1
        provider.cancel();

        auto nextTrack = track();
        nextTrack["title"] = QStringLiteral("New Song");
        const int current = provider.resolve(nextTrack);
        QTRY_COMPARE_WITH_TIMEOUT(search.slowIndexers.size(), 2, 250);
        QTest::qWait(400); // request 1's timeout fires; request 2's has not

        search.slowIndexers.last()->publish({candidate(2)});
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 1, 250);
        auto exactFile = file();
        exactFile["path"] = QStringLiteral("Artist/Album/01 New Song.flac");
        stream.manifest(0, {exactFile});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(0).toInt(), current);
        QCOMPARE(completed.first().at(1).toMap().value("provider").toString(), QStringLiteral("torrent"));
    }
    void laterUsefulBatchSurvivesFirstManifestRejection() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1)};
        search.slowCompanion = true;
        VinylTorrentProvider provider(&search, &stream, nullptr, 2500);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        QSignalSpy searchFinished(&search, &TankorentSearchService::searchFinished);

        provider.resolve(track());
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 1, 250);
        const QString firstToken = stream.manifestIds.first();
        search.slowIndexers.last()->publish({candidate(2)});
        QTRY_COMPARE_WITH_TIMEOUT(searchFinished.size(), 1, 250);
        QTest::qWait(10); // drain the provider's queued partial-result delivery
        QCOMPARE(stream.manifestIds.size(), 1);
        QVERIFY(!stream.cancelled.contains(firstToken));

        stream.manifest(0, {}); // first candidate has no admissible exact file
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 2, 250);
        QVERIFY(stream.cancelled.contains(firstToken));
        stream.manifest(1, {file()});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(1).toMap().value("provider").toString(), QStringLiteral("torrent"));
        QCOMPARE(stream.fileIndex, 7);
    }
    void lateHighSeederBatchRacesHangingManifestWithinDeadline() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(99)}; // one seeder; its manifest never answers
        search.slowCompanion = true;
        VinylTorrentProvider provider(&search, &stream, nullptr); // keep the 4s global deadline
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        QElapsedTimer elapsed;
        elapsed.start();

        provider.resolve(track());
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 1, 250);
        const QString loserToken = stream.manifestIds.first();
        QTest::qWait(1300); // the useful batch arrives after the old 1s collection cutoff
        search.slowIndexers.last()->publish({candidate(0)}); // 100 seeders

        // The stronger candidate must be admitted while the first manifest's
        // 3s stage is still pending, without resetting the overall 4s deadline.
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 2, 500);
        QVERIFY2(elapsed.elapsed() < 3000, "second manifest was not requested before the first candidate stage expired");
        stream.manifest(1, {file()});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(1).toMap().value("provider").toString(), QStringLiteral("torrent"));
        QCOMPARE(completed.first().at(1).toMap().value("infoHash").toString(), candidate(0).infoHash);
        QCOMPARE(stream.fileIndex, 7);
        QVERIFY2(elapsed.elapsed() < 4000, "winning candidate exceeded the unchanged global deadline");
        QVERIFY(stream.cancelled.contains(loserToken));

        // A canceled, late loser callback must not replace the accepted result.
        stream.manifest(0, {file(99)});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(1).toMap().value("fileIdx").toInt(), 7);
        QCOMPARE(completed.first().at(1).toMap().value("infoHash").toString(), candidate(0).infoHash);
        QCOMPARE(stream.fileIndex, 7);
    }
    void laterQueryRacesPendingManifestWithinInflightBound() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rowsByQuery = {{candidate(99)}, {candidate(0)}, {candidate(2)}};
        VinylTorrentProvider provider(&search, &stream, nullptr);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        QElapsedTimer elapsed;
        elapsed.start();

        provider.resolve(track());
        QTRY_VERIFY_WITH_TIMEOUT(stream.manifestIds.size() >= 1, 250);
        const QString firstToken = stream.manifestIds.at(0);
        QTRY_COMPARE_WITH_TIMEOUT(search.queryCount, 2, 500);
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 2, 500);
        QVERIFY(elapsed.elapsed() < 3000);
        QCOMPARE(search.queryCount, 2); // pending limit prevents starting query 3

        stream.manifest(1, {file()});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(1).toMap().value("infoHash").toString(), candidate(0).infoHash);
        QVERIFY(stream.cancelled.contains(firstToken));
        stream.manifest(0, {file(99)});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(1).toMap().value("infoHash").toString(), candidate(0).infoHash);
        QCOMPARE(stream.manifestIds.size(), 2);
    }
    void supersessionAndCancellationIgnoreLateReplies() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1)};
        VinylTorrentProvider provider(&search, &stream, nullptr, 1000);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        provider.resolve(track()); QTRY_COMPARE(stream.manifestIds.size(), 1);
        const int current = provider.resolve(track());
        stream.manifest(0, {file()});
        QCOMPARE(completed.count(), 0); QCOMPARE(stream.fileIndex, -1);
        QTRY_COMPARE(stream.manifestIds.size(), 2);
        stream.manifest(1, {file()});
        QCOMPARE(completed.count(), 1); QCOMPARE(completed.first().at(0).toInt(), current);
        provider.resolve(track()); QTRY_COMPARE(stream.manifestIds.size(), 3);
        provider.cancel(); // profile leaving uses this same retirement seam
        stream.manifest(2, {file()});
        QCOMPARE(completed.count(), 1);
        QVERIFY(stream.cancelled.contains(stream.manifestIds.at(2)));
    }
    void supersessionRetiresBothRacingManifestRequests() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1), candidate(2)};
        VinylTorrentProvider provider(&search, &stream, nullptr);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);

        provider.resolve(track());
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 1, 250);
        const QString firstToken = stream.manifestIds.at(0);
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 2, 1800);
        const QString secondToken = stream.manifestIds.at(1);

        auto replacementTrack = track();
        replacementTrack["title"] = QStringLiteral("New Song");
        const int replacementRequest = provider.resolve(replacementTrack);
        QVERIFY(stream.cancelled.contains(firstToken));
        QVERIFY(stream.cancelled.contains(secondToken));
        QTRY_COMPARE_WITH_TIMEOUT(stream.manifestIds.size(), 3, 250);
        const QString replacementToken = stream.manifestIds.at(2);

        // Canceled replies from both old candidates cannot complete or alter
        // the replacement request, even after its token is live.
        stream.manifest(0, {file(98)});
        stream.manifest(1, {file(99)});
        QCOMPARE(completed.size(), 0);
        QCOMPARE(stream.fileIndex, -1);

        auto replacementFile = file();
        replacementFile["path"] = QStringLiteral("Artist/Album/01 New Song.flac");
        stream.manifest(2, {replacementFile});
        QCOMPARE(completed.size(), 1);
        QCOMPARE(completed.first().at(0).toInt(), replacementRequest);
        QCOMPARE(completed.first().at(1).toMap().value("infoHash").toString(), candidate(1).infoHash);
        QCOMPARE(stream.fileId, replacementToken);
        QCOMPARE(stream.fileIndex, 7);
    }
    void ambiguousCandidatesNeverPlayAndAttemptsAreBounded() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        for (int i = 1; i <= 8; ++i) search.rows.append(candidate(i));
        VinylTorrentProvider provider(&search, &stream, nullptr, 2000);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        provider.resolve(track());
        for (int i = 0; i < 3; ++i) {
            QTRY_COMPARE(stream.manifestIds.size(), i + 1);
            stream.manifest(i, {file(7), file(8)});
        }
        QCOMPARE(stream.manifestIds.size(), 3); QCOMPARE(stream.fileIndex, -1);
        QCOMPARE(completed.count(), 1);
        QVERIFY(!completed.first().at(2).toString().isEmpty());
        QVERIFY(completed.first().at(1).toMap().isEmpty());
    }
    void nextSongOfAnOpenAlbumNeedsNoSearch() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1)};
        VinylTorrentProvider provider(&search, &stream, nullptr, 2000);
        QSignalSpy done(&provider, &VinylTorrentProvider::completed);
        const QVariantList album{file(7), QVariantMap{{"fileIdx", 8}, {"path", "Artist/Album/02 Next.flac"}, {"length", 100000}}};
        auto next = track(); next["title"] = "Next"; next["trackNumber"] = 2; next["prepare"] = true;
        auto first = track(); first["prepare"] = true;
        provider.resolve(first);
        QTRY_COMPARE(stream.manifestIds.size(), 1);
        stream.manifest(0, album);
        QTRY_COMPARE(done.size(), 1);
        QCOMPARE(stream.preparedIndex, 7);
        QCOMPARE(stream.fileIndex, -1);            // never the unproven route
        const int searches = search.queryCount;
        provider.resolve(next);
        QTRY_COMPARE(stream.manifestIds.size(), 2);
        stream.manifest(1, album);
        QTRY_COMPARE(done.size(), 2);
        QCOMPARE(stream.preparedIndex, 8);
        QCOMPARE(search.queryCount, searches);
        QCOMPARE(done.at(1).at(1).toMap().value("provider").toString(), QStringLiteral("torrent"));
    }
    void torrentThatDoesNotDeliverIsPassedOver() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1), candidate(2)};
        VinylTorrentProvider provider(&search, &stream, nullptr, 2000);
        QSignalSpy done(&provider, &VinylTorrentProvider::completed);
        auto song = track(); song["prepare"] = true;
        provider.resolve(song);
        QTRY_COMPARE(stream.manifestIds.size(), 1);
        stream.prepareFails = true;
        stream.manifest(0, {file()});
        QTRY_COMPARE(stream.manifestIds.size(), 2);
        QCOMPARE(done.size(), 0);
        stream.prepareFails = false;
        stream.manifest(1, {file()});
        QTRY_COMPARE(done.size(), 1);
        QCOMPARE(done.at(0).at(1).toMap().value("infoHash").toString(), candidate(2).infoHash);
    }
    // Real search and real swarms, only when asked: COLOSSEUM_LIVE_SONGS="artist|album|title|number|year;..."
    // beside a colosseum-stream on COLOSSEUM_LIVE_PORT. COLOSSEUM_LIVE_PREPARE=1 also fetches each song's opening.
    void liveSongs() {
        const auto songs = qEnvironmentVariable("COLOSSEUM_LIVE_SONGS");
        if (songs.isEmpty()) QSKIP("live songs not requested");
        QNetworkAccessManager network; StreamServer stream(quint16(qEnvironmentVariableIntValue("COLOSSEUM_LIVE_PORT")), nullptr);
        VinylTorrentProvider provider(&network, &stream, nullptr, qEnvironmentVariableIntValue("COLOSSEUM_LIVE_PREPARE") == 1 ? 4000 : 20000);
        QSignalSpy done(&provider, &VinylTorrentProvider::completed);
        const bool prepare = qEnvironmentVariableIntValue("COLOSSEUM_LIVE_PREPARE") == 1;
        for (const auto &line : songs.split(';', Qt::SkipEmptyParts)) {
            const auto f = line.split('|');
            QCOMPARE(f.size(), 5);
            QElapsedTimer time; time.start(); done.clear();
            provider.resolve({{"artist", f[0]}, {"album", f[1]}, {"title", f[2]}, {"trackNumber", f[3].toInt()},
                              {"releaseYear", f[4].toInt()}, {"prepare", prepare}});
            QTRY_COMPARE_WITH_TIMEOUT(done.size(), 1, 70000);
            const auto r = done.at(0).at(1).toMap();
            qInfo().noquote() << "LIVE" << f[0] << "-" << f[2] << time.elapsed() << "ms"
                              << (r.isEmpty() ? "NONE " + done.at(0).at(2).toString() : r.value("filePath").toString());
        }
    }
    void stalledSearchHasOneTerminalDeadline() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.stall = true;
        VinylTorrentProvider provider(&search, &stream, nullptr, 40);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        provider.resolve(track());
        QTRY_COMPARE(completed.count(), 1);
        QVERIFY(!completed.first().at(2).toString().isEmpty());
        QCOMPARE(stream.manifestIds.size(), 0);
        QTest::qWait(60); QCOMPARE(completed.count(), 1);
    }
    void stalledManifestDeadlineCancelsScopedTransport() {
        QNetworkAccessManager network; MusicMockSearch search(&network); MusicMockStream stream;
        search.rows = {candidate(1)};
        VinylTorrentProvider provider(&search, &stream, nullptr, 100);
        QSignalSpy completed(&provider, &VinylTorrentProvider::completed);
        provider.resolve(track());
        QTRY_COMPARE(stream.manifestIds.size(), 1);
        const QString token = stream.manifestIds.first();
        QTRY_COMPARE(completed.count(), 1);
        QVERIFY(stream.cancelled.contains(token));
        stream.manifest(0, {file()});
        QCOMPARE(completed.count(), 1); QCOMPARE(stream.fileIndex, -1);
    }
};

QTEST_GUILESS_MAIN(TorrentProviderContracts)
#include "torrent_provider_contracts.moc"
