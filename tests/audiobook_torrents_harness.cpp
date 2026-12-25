#include "torrent/AudiobookTorrents.h"
#include "torrent/TankorentSearchService.h"
#include "torrent/TorrentIndexer.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QNetworkAccessManager>
#include <QSettings>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>

#include <cstdlib>
#include <functional>
#include <iostream>

namespace {
void require(bool condition, const char* message)
{
    if (condition)
        return;
    std::cerr << "FAIL: " << message << '\n';
    std::exit(1);
}

QString hash(QChar letter)
{
    return QString(40, letter);
}

TorrentResult row(const QString& title, QChar hashLetter, int seeders = 5,
                  const QString& category = QStringLiteral("102"))
{
    TorrentResult result;
    result.title = title;
    result.infoHash = hash(hashLetter);
    result.seeders = seeders;
    result.sizeBytes = 400LL * 1024 * 1024;
    result.sourceKey = QStringLiteral("piratebay");
    result.categoryId = category;
    return result;
}

QVariantMap recording(const QString& id, const QString& narrator)
{
    return {
        {"id", id}, {"workId", "the-time-machine"},
        {"narrators", QVariantList{QVariantMap{{"name", narrator}}}}
    };
}

// Projected from AudioSilo's /api/v1/works/the-time-machine, which returns an
// explicitly empty series array, H. G. Wells, and both of these recordings.
QVariantMap standalone()
{
    return {
        {"id", "the-time-machine"},
        {"title", "The Time Machine"},
        {"authors", QVariantList{QVariantMap{{"id", "h-g-wells"}, {"name", "H. G. Wells"}}}},
        {"series", QVariantList{}},
        {"recordings", QVariantList{
            recording("phil-chenevert", "Phil Chenevert"), recording("cliff-stone", "Cliff Stone")}}
    };
}

struct Response {
    QString token;
    QVariantList rows;
    QString error;
};

void observe(AudiobookTorrents& adapter, QList<Response>& responses)
{
    QObject::connect(&adapter, &AudiobookTorrents::searchFinished, &adapter,
        [&responses](const QString& token, const QVariantList& rows, const QString& error) {
            responses.append({token, rows, error});
        });
}

struct IndexerFixture {
    QList<TorrentResult> rows;
    bool fail = false;
    bool partial = false;
    QString mediaType;
    QString query;
    int calls = 0;
};

class MockIndexer : public TorrentIndexer {
public:
    explicit MockIndexer(IndexerFixture& fixture, QObject* parent, bool forceFailure = false)
        : TorrentIndexer(parent), m_fixture(fixture), m_forceFailure(forceFailure) {}

    QString id() const override { return QStringLiteral("piratebay"); }
    QString displayName() const override { return id(); }
    QString categoryFor(const QString& mediaType) const override
    {
        m_fixture.mediaType = mediaType;
        return QStringLiteral("102");
    }
    void search(const QString& query, int, const QString&) override
    {
        m_fixture.query = query;
        ++m_fixture.calls;
        const QList<TorrentResult> results = m_fixture.rows;
        const bool fail = m_fixture.fail || m_forceFailure;
        QTimer::singleShot(5, this, [this, results, fail] {
            if (fail)
                emit searchError(QStringLiteral("Network failure"));
            else
                emit searchFinished(results);
        });
    }
    IndexerHealth health() const override { return IndexerHealth::Ok; }
    QDateTime lastSuccess() const override { return {}; }
    QString lastError() const override { return {}; }
    qint64 lastResponseMs() const override { return 0; }

private:
    IndexerFixture& m_fixture;
    bool m_forceFailure;
};

class TestableSearchService : public TankorentSearchService {
public:
    explicit TestableSearchService(IndexerFixture& fixture)
        : TankorentSearchService(nullptr), m_fixture(fixture) {}

protected:
    QList<TorrentIndexer*> buildIndexersFor(const QString&, const QString&) override
    {
        QList<TorrentIndexer*> indexers{new MockIndexer(m_fixture, this)};
        if (m_fixture.partial)
            indexers.append(new MockIndexer(m_fixture, this, true));
        return indexers;
    }

private:
    IndexerFixture& m_fixture;
};

void pump(const std::function<bool()>& done, int timeoutMs = 5000)
{
    QElapsedTimer clock;
    clock.start();
    while (!done() && clock.elapsed() < timeoutMs) {
        QCoreApplication::processEvents();
        QThread::msleep(1);
    }
    require(done(), "search completion timed out");
}

void search(AudiobookTorrents& adapter, const QString& token,
            const QVariantMap& work = standalone(), const QString& recordingId = "phil-chenevert")
{
    adapter.search(token, work, recordingId, QStringLiteral("the time machine|h g wells"));
}

void testEligibility()
{
    IndexerFixture fixture;
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    require(adapter.isEligible(standalone()), "complete standalone work must be eligible");

    auto missingSeries = standalone();
    missingSeries.remove("series");
    auto malformedSeries = standalone();
    malformedSeries.insert("series", QVariantMap{});
    auto seriesWork = standalone();
    seriesWork.insert("series", QVariantList{QVariantMap{{"name", "Series"}}});
    auto franchiseWork = standalone();
    franchiseWork.insert("franchiseId", "franchise");
    auto incomplete = standalone();
    incomplete.remove("recordings");
    auto ambiguous = standalone();
    ambiguous.insert("recordings", QVariantList{
        recording("phil-chenevert", "Phil Chenevert"), recording("phil-chenevert", "Cliff Stone")});

    for (const auto& rejected : {missingSeries, malformedSeries, seriesWork, franchiseWork, incomplete}) {
        require(!adapter.isEligible(rejected), "unknown, series or franchise work must be unavailable");
        search(adapter, "ineligible", rejected);
    }
    search(adapter, "unknown-edition", standalone(), "unrelated-recording");
    search(adapter, "ambiguous-edition", ambiguous);
    require(fixture.calls == 0, "ineligible or ambiguous selection must not contact Tankorent");
    require(responses.size() == 7, "every ineligible selection must settle the picker");
    for (const auto& response : responses)
        require(response.rows.isEmpty() && !response.error.isEmpty(), "ineligible selection must explain no rows");
}

void testBookDiscovery()
{
    IndexerFixture fixture;
    fixture.rows = {
        row("Red Rising (Unabridged) by Pierce Brown", 'a', 6),
        row("Red Rising - Graphic Audio - [Chapterised] - Pierce Brown", 'b', 8),
        row("Red Rising Trilogy by Pierce Brown EPUB", 'c', 999),
        row("Red Rising 2 Pierce Brown MP3", 'd', 90),
        row("Red Rising by Pierce Brown EPUB", 'e', 10),
        row("Red Rising Book 1 - 5 Dramatized - Pierce Brown", 'f', 30),
        row("Golden Son Book II of the Red Rising Trilogy Pierce Brown mp3", '7', 99)
    };
    for (auto& item : fixture.rows) {
        item.sourceKey = "torrentscsv";
        item.categoryId.clear();
        item.category.clear();
    }
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    int hits = 0;
    QObject::connect(&adapter, &AudiobookTorrents::searchProgress,
        [&](const QString& token, const QVariantList& rows) { if (token == "book") hits = rows.size(); });
    adapter.searchBook("book", "Red Rising", "Pierce Brown", "red-pair", {});
    pump([&] { return !responses.isEmpty(); });
    require(hits == 2 && responses.first().rows.size() == 2, "single volume without a catalogue recording");
    const auto request = responses.first().rows.first().toMap().value("request").toMap();
    require(request.value("pairKey") == "red-pair" && request.value("workId").toString().isEmpty()
            && request.value("sourceKind") == "tankorent", "retain pair without inventing catalogue ID");
}

void testReleaseLabels()
{
    IndexerFixture fixture;
    fixture.rows = {
        row("The Martian - Andy Weir - Audible Audiobook MP3 CBR 64k", 'a', 67),
        row("The Martian: A Novel - Andy Weir - Audiobook MP3", 'b', 5),
        row("The Martian Audiobook by Andy Weir [EarReaders]", 'c', 11),
        row("The Martian by Andy Weir Audiobook (FLAC) [hnsnpls]", 'd', 8),
        row("The Martian by Andy Weir Audiobook [Sample]", 'e', 999),
        row("The Martian by Andy Weir Audiobook [Book 2]", 'f', 999),
        row("The Martian Returns by Andy Weir Audiobook", '7', 999),
        row("Andy Weir - The Martian", '8', 7)
    };
    for (auto& r : fixture.rows) { r.categoryId.clear(); r.sourceKey="torrentscsv"; }
    fixture.rows.last().category="Audiobooks";
    fixture.rows.last().sourceKey="blackholebay";
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    adapter.searchBook("book","The Martian","Andy Weir","martian",{});
    pump([&]{return !responses.isEmpty();});
    require(responses.first().rows.size()==5, "audio descriptions, uploader tags and confirmed audio category");
    for (const auto& item : responses.first().rows)
        require(item.toMap().value("seeders").toInt()!=999, "reject samples, volume conflicts and sequels");
}

void testSeriesLabel()
{
    IndexerFixture fixture;
    fixture.rows = {
        row("Red Rising Book 02 - Golden Son by Pierce Brown M4B", 'a', 3),
        row("Red Rising Book 03 - Golden Son by Pierce Brown M4B", 'b', 30),
        row("Red Rising Book 02 - Morning Star by Pierce Brown M4B", 'c', 30),
        row("Red Rising Books 1-3 - Golden Son by Pierce Brown M4B", 'd', 30)
    };
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    adapter.searchBook("series", "Golden Son", "Pierce Brown", "gold", {{"seriesName", "Red Rising"}, {"volume", 2}});
    pump([&] { return !responses.isEmpty(); });
    const auto rows = responses.first().rows;
    require(rows.size() == 2 && rows.first().toMap().value("title").toString().contains("02 - Golden"), "single book outranks a collection");
    require(rows.last().toMap().value("request").toMap().value("selectFromPack").toBool()
        && rows.last().toMap().value("title").toString().contains("Books 1-3"), "range requires file verification");
}

void testManualRows()
{
    IndexerFixture fixture;
    fixture.rows = {
        row("The Time Machine by H G Wells [Audiobook M4B]", 'a', 3), // edition unknown
        row("H. G. Wells - The Time Machine (Cliff Stone) MP3", 'b', 8), // alternate
        row("The Time Machine H.G. Wells", 'c', 2), // explicit audiobook category
        row("The Time Machine H G Wells read by Avery Reader M4B", 'd', 2),
        row("The Time Machine H G Wells [Audiobook M4B]", 'a', 6), // same hash
        row("The Time Machine 2 H G Wells mp3", 'e', 999),
        row("The Time Machine H G Wells Books 1-4 audiobook m4b", 'e', 999),
        row("The Time Machine H G Wells Foundation and Dune m4b", 'e', 999),
        row("The Time Machine H G Wells Part 1 of 2 audiobook m4b", 'e', 999),
        row("The Time Machine H G Wells BluRay x265", 'e', 999, "201"),
        row("The Time Machine H G Wells MP3", 'e', 999, "201"),
        row("The Time Machine H G Wells", 'e', 999, "101"),
        row("The Time Machine H G Wells.epub", 'e', 999, "601"),
        row("The Time Machine H G Wells.aax", 'e', 999),
        row("The Time Machine H G Wells sample mp3", 'e', 999),
        row("The Time Machine Unknown Author m4b", 'e', 999),
        row("The Time Machine audiobook mp3", 'e', 999),
        row("The Time Machine H G Wells [Audiobook M4B]", 'x', 999)
    };
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    search(adapter, "standalone");
    pump([&] { return !responses.isEmpty(); });
    require(fixture.mediaType == "audiobooks" && fixture.query == "The Time Machine H. G. Wells",
            "adapter must use Tankorent's existing audiobook search");
    const auto response = responses.first();
    require(response.token == "standalone" && response.error.isEmpty() && response.rows.size() == 4,
            "only four proved standalone audio listings should reach the picker");

    QStringList hashes;
    for (const auto& item : response.rows) {
        const auto offer = item.toMap();
        const auto request = offer.value("request").toMap();
        const auto infoHash = request.value("infoHash").toString();
        hashes.append(infoHash);
        require(offer.value("sourceLabel") == "Tankorent" && offer.value("unresolved").toBool()
                && !offer.value("recommended").toBool(),
                "Tankorent listing facts are for manual selection");
        require(request.value("sourceKind") == "tankorent" && request.value("workId") == "the-time-machine"
                && request.value("title") == "The Time Machine" && request.value("author") == "H. G. Wells",
                "picker request must preserve work identity and Tankorent provenance");
        require(request.value("recordingKey") == "the time machine|h g wells#src:" + infoHash
                && !request.contains("audiosiloRecordingId") && !request.value("bundle").toBool(),
                "unknown or alternate editions must use the selected listing's hash identity");
    }
    require(hashes.first() == hash('b') && hashes.at(1) == hash('a') && hashes.contains(hash('c'))
            && hashes.contains(hash('d')), "deduplicate proved hashes and sort by seeders");
    const auto alternate = response.rows.at(0).toMap();
    require(alternate.value("title") == "H. G. Wells - The Time Machine (Cliff Stone) MP3"
            && alternate.value("narrators").toStringList() == QStringList{"Cliff Stone"},
            "alternate narration must preserve the actual listing and its printed credit");
    const auto sparse = response.rows.at(1).toMap();
    require(sparse.value("narrators").toStringList().isEmpty() && sparse.value("format") == "M4B"
            && sparse.value("seeders").toInt() == 6,
            "sparse listing must use available facts without borrowing catalogue narration");
}

void testCancellation()
{
    IndexerFixture fixture;
    fixture.rows = {row("The Time Machine H G Wells audiobook", 'a')};
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    search(adapter, "superseded");
    fixture.rows = {row("The Time Machine H G Wells Audiobook MP3", 'b')};
    search(adapter, "current");
    adapter.cancel("superseded");
    pump([&] { return !responses.isEmpty(); });
    require(responses.size() == 1 && responses.first().token == "current",
            "superseded token must not deliver or cancel the active search");

    search(adapter, "closed");
    adapter.cancel("closed");
    bool settled = false;
    QTimer::singleShot(25, &adapter, [&] { settled = true; });
    pump([&] { return settled; });
    require(responses.size() == 1, "cancelled picker must receive no rows");
}

void testIndexerStates()
{
    IndexerFixture fixture;
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);

    search(adapter, "empty");
    pump([&] { return responses.size() == 1; });
    require(responses.first().rows.isEmpty() && responses.first().error.isEmpty(),
            "successful empty response must remain a no-match");

    fixture.fail = true;
    search(adapter, "network");
    pump([&] { return responses.size() == 2; });
    require(responses.last().rows.isEmpty() && !responses.last().error.isEmpty(),
            "all indexers failing must surface an error");

    fixture.fail = false;
    fixture.partial = true;
    search(adapter, "partial");
    pump([&] { return responses.size() == 3; });
    require(responses.last().rows.isEmpty() && !responses.last().error.isEmpty(),
            "one failure alongside no matches must remain an incomplete search");

    QTemporaryDir config;
    require(config.isValid(), "create isolated indexer configuration");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, config.path());
    QCoreApplication::setOrganizationName("ColosseumTankorentHarness");
    QCoreApplication::setApplicationName("DisabledIndexers");
    QSettings settings;
    for (const auto* id : {"piratebay", "exttorrents", "torrentscsv", "blackholebay"})
        settings.setValue(QStringLiteral("tankorent/indexers/%1/enabled").arg(QLatin1String(id)), false);
    settings.sync();
    QNetworkAccessManager network;
    AudiobookTorrents disabled(&network);
    QList<Response> disabledResponses;
    observe(disabled, disabledResponses);
    search(disabled, "disabled");
    require(disabledResponses.size() == 1 && disabledResponses.first().rows.isEmpty()
            && !disabledResponses.first().error.isEmpty(),
            "real search service must settle immediately when its audio indexers are disabled");
}
}


// Live listings for "A Game of Thrones George R. R. Martin" (2026-12-18): the
// miok 2003 recording is on Pirate Bay, Black Hole Bay and ExtraTorrents.
void testGameOfThronesListings()
{
    IndexerFixture fixture;
    fixture.rows = {
        row("A Game of Thrones - George R.R. Martin - 2003 (miok) [Audiobook] (Fantasy)", 'a', 49),
        row("A Game of Thrones George R R Martin 2003 miok Audiobook Fantasy", 'b', 47, "Books"),
        row("A Game of Thrones - George R. R. Martin", 'c', 2, "Books"),
        row("George R. R. Martin - A Game of Thrones - Epub", 'd', 42, ""),
        row("A Game of Thrones 5 AudioBook Set - Plus 3 Extra Books - George R. R. Martin", 'e', 39, "")
    };
    fixture.rows[1].sourceKey = "exttorrents";
    fixture.rows[2].sourceKey = "exttorrents";
    fixture.rows[3].sourceKey = "torrentscsv";
    fixture.rows[4].sourceKey = "torrentscsv";
    AudiobookTorrents adapter(new TestableSearchService(fixture));
    QList<Response> responses;
    observe(adapter, responses);
    adapter.searchBook("got", "A Game of Thrones", "George R. R. Martin", "got-pair", {});
    pump([&] { return !responses.isEmpty(); });
    QStringList titles;
    for (const auto& r : responses.first().rows) titles << r.toMap().value("title").toString();
    require(titles.contains("A Game of Thrones - George R.R. Martin - 2003 (miok) [Audiobook] (Fantasy)")
            && titles.contains("A Game of Thrones George R R Martin 2003 miok Audiobook Fantasy"),
            "year, genre and uploader tag do not hide a single-book audiobook");
    require(!titles.contains("George R. R. Martin - A Game of Thrones - Epub")
            && !titles.contains("A Game of Thrones - George R. R. Martin"), "ebooks and unproven listings stay out");
}

// Live listings of 2026-12-26, for which Read Along had one or two recordings, or none.
void testNamesThatOnlyListeningCanSettle()
{
    struct Case { QString title, author, series; int volume; QStringList sure, unsure, out; };
    const QList<Case> cases{
        {"The Way of Kings", "Brandon Sanderson", {}, 0,
         {"Brandon Sanderson - The Way of Kings (The Stormlight Archive #1)", "Brandon Sanderson - The Way of Kings",
          "The Way of Kings (Stormlight Archive book 01) by Brandon Sanderson", "Brandon Sanderson - The Way of Kings (Macmillan Audio, 2010)"}, {},
         {"Brandon Sanderson - The Way of Kings (5 of 5) [GraphicAudio]"}},
        {"Words of Radiance", "Brandon Sanderson", "The Stormlight Archive", 2,
         {"Brandon Sanderson - Words of Radiance (The Stormlight Archive #2"}, {},
         {"Brandon Sanderson - Words of Radiance (The Stormlight Archive #3)"}},
        {"Lolita", "Vladimir Nabokov", {}, 0, {"Vladimir Nabokov - Lolita"}, {"Nabokov_Lolita_Jeremy_Irons_MP3_128kbps"},
         {"TRANSPARENT THINGS - Vladimir Nabokov (Lolita author) mp3", "Reading Lolita in Tehran: A Memoir in Books - Azar Nafisi"}},
        {"The Hobbit", "J. R. R. Tolkien", {}, 0, {"The.Hobbit.J.R.R.Tolkien.Audiobook.MP3-JD07"},
         {"JRR Tolkien's The Hobbit Audiobook with Rob Inglis", "THE HOBBIT - JRR Tolkien. Read Nicol Williamson-Abr-{FerraBit}"},
         {"Tolkien Lord Of The Rings Hobbit audiobook Rob Inglis 56 CD MP3", "Tolkien Reads Excerpts From The Hobbit from Facsimile Gift Edition CD 2018 FLAC",
          "De Hobbit - J.R.R. Tolkien luisterboek audioboek"}},
        {"Dune", "Frank Herbert", {}, 0, {"Frank Herbert - Dune (Dune #1)", "Frank Herbert - Dune"}, {"Frank Herbert - Dune Messiah"},
         {"Brian Herbert, Kevin J. Anderson - Mentats of Dune", "THE WINDS OF DUNE - Brian Herbert. Scott Brick. {FerraBit}", "Frank Herbert - 02 - Dune"}}};
    for (const auto& c : cases) {
        IndexerFixture fixture;
        int n = 0;
        for (const auto& name : c.unsure + c.out + c.sure)      // the unsure ones have more seeders
            fixture.rows.append(row(name, QLatin1Char("0123456789abcdef"[n]), 50 - n)), ++n;
        AudiobookTorrents adapter(new TestableSearchService(fixture));
        QList<Response> responses;
        observe(adapter, responses);
        adapter.searchBook("t", c.title, c.author, "pair", {{"seriesName", c.series}, {"volume", c.volume}});
        pump([&] { return !responses.isEmpty(); });
        QStringList sure, unsure;
        for (const auto& item : responses.first().rows) {
            const auto r = item.toMap();
            require(!r.value("request").toMap().value("unsure").toBool() || sure.size() == c.sure.size(), "the clear names come first");
            (r.value("request").toMap().value("unsure").toBool() ? unsure : sure) << r.value("title").toString();
        }
        if (sure != c.sure || unsure != c.unsure)
            std::cerr << qPrintable(c.title) << "\n sure: " << qPrintable(sure.join(" | ")) << "\n unsure: " << qPrintable(unsure.join(" | ")) << '\n';
        require(sure == c.sure && unsure == c.unsure, "real listings are sorted into clear, likely and wrong");
        require(fixture.query == c.title + ' ' + c.author.section(' ', -1), "sites are asked with the surname");
    }
}

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    testEligibility();
    testBookDiscovery();
    testSeriesLabel();
    testReleaseLabels();
    testManualRows();
    testCancellation();
    testIndexerStates();
    testGameOfThronesListings();
    testNamesThatOnlyListeningCanSettle();
    std::cout << "audiobook_torrents_harness PASS\n";
}
