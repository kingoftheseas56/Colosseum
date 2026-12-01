#include <QtTest>

#include "engine/ComicsCatalog.h"
#include "engine/ImdbCatalog.h"
#include "engine/MalCatalog.h"
#include "engine/VaultIdentifier.h"
#include "engine/VaultIndex.h"
#include "engine/VaultKit.h"

#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QUuid>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QTimer>
#include <algorithm>

namespace {

bool execSql(QSqlQuery& query, const QString& sql)
{
    query.prepare(sql);
    return query.exec();
}

// Vault ux uplift S16 — the remake fixture: TWO Dune rows, 1984 and 2021, sharing the
// normalized title (the exact shape that renders the cleaned title "Dune" ambiguous, and the
// kind/table shape ImdbCatalog::matchByTitle expects — the tst_vault_imdb_match schema).
bool buildImdbDuneFixture(const QString& path)
{
    const QString connection = QStringLiteral("vault_identifier_imdb_%1")
        .arg(QUuid::createUuid().toString(QUuid::WithoutBraces));
    bool ok = false;
    {
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        db.setDatabaseName(path);
        if (db.open()) {
            QSqlQuery q(db);
            ok = execSql(q, QStringLiteral(
                "CREATE TABLE title ("
                "tt TEXT PRIMARY KEY, type TEXT, title TEXT, "
                "norm_title TEXT NOT NULL, year INTEGER, endYear INTEGER, runtimeMin INTEGER, "
                "genres TEXT, rating REAL, votes INTEGER, episodes INTEGER, "
                "origLang TEXT, isAnime INTEGER)"));
            if (ok) {
                ok = execSql(q, QStringLiteral(
                    "INSERT INTO title VALUES "
                    "('tt0000001','movie','Dune','dune',1984,0,137,'[\"Sci-Fi\"]',7.1,6000,0,'en',0),"
                    "('tt0000002','movie','Dune','dune',2021,0,155,'[\"Sci-Fi\",\"Adventure\"]',8.1,30000,0,'en',0),"
                    "('tt0062622','movie','2001: A Space Odyssey','%1',1968,0,149,'[\"Sci-Fi\"]',8.3,30000,0,'en',0)")
                    .arg(VaultKit::normalizedTitle(QStringLiteral("2001: A Space Odyssey"))));
            }
            db.close();
        }
    }
    QSqlDatabase::removeDatabase(connection);
    return ok;
}

bool buildMalFixture(const QString& path, bool ambiguous)
{
    const QString connection = QStringLiteral("vault_identifier_mal_%1")
        .arg(QUuid::createUuid().toString(QUuid::WithoutBraces));
    bool ok = false;
    {
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        db.setDatabaseName(path);
        if (db.open()) {
            QSqlQuery q(db);
            ok = execSql(q, QStringLiteral(
                "CREATE TABLE anime ("
                "mal_id INTEGER PRIMARY KEY, title TEXT, title_english TEXT, "
                "norm_title TEXT NOT NULL, norm_title_english TEXT NOT NULL, "
                "type TEXT, score REAL, year INTEGER, cover TEXT, synopsis TEXT, "
                "credits TEXT, tags TEXT, episodes INTEGER)"));
            if (ok) {
                ok = execSql(q, QStringLiteral(
                    "CREATE TABLE manga ("
                    "mal_id INTEGER PRIMARY KEY, title TEXT, title_english TEXT, "
                    "norm_title TEXT NOT NULL, norm_title_english TEXT NOT NULL, "
                    "type TEXT, score REAL, year INTEGER, cover TEXT, synopsis TEXT, "
                    "credits TEXT, tags TEXT, volumes INTEGER, chapters INTEGER)"));
            }
            if (ok) {
                // norm_title is 'matrix', NOT 'the matrix' — VaultKit::normalizedTitle() strips a
                // leading "the"/"a"/"an" article (VaultIdentifier's own lookup path), so a fixture
                // row storing the un-stripped article would silently never match ANY real lookup
                // title and both rows would look like zero candidates, not two (a pre-existing
                // vacuous-fixture gap fixed here so the ambiguity path is genuinely exercised).
                const QString rows = ambiguous
                    ? QStringLiteral(
                        "INSERT INTO manga VALUES "
                        "(1,'The Matrix','','matrix','', 'Manga',8.0,1999,'cover-1','synopsis-1','[]','[]',1,0),"
                        "(2,'The Matrix','','matrix','', 'Manga',7.0,2003,'cover-2','synopsis-2','[]','[]',1,0)")
                    : QStringLiteral(
                        "INSERT INTO manga VALUES "
                        "(3,'Cowboy Bebop','','cowboy bebop','', 'Manga',8.8,1998,'cover-3','synopsis-3','[]','[]',3,0),"
                        "(75989,'Boku no Hero Academia','My Hero Academia','boku no hero academia','my hero academia',"
                        "'Manga',8,2014,'','','[]','[]',42,0),"
                        "(16765,'Kingdom','','kingdom','','Manga',8,2006,'','','[]','[]',0,0),"
                        "(1,'Monster','','monster','','Manga',8,1994,'','','[]','[]',18,0),"
                        "(13,'One Piece','','one piece','','Manga',8,1997,'','','[]','[]',0,0)");
                ok = execSql(q, rows);
                if (ok && !ambiguous) {
                    ok = execSql(q, QStringLiteral(
                        "INSERT INTO anime VALUES "
                        "(31964,'Boku no Hero Academia','My Hero Academia','boku no hero academia','my hero academia',"
                        "'TV',8,2016,'','','[]','[]',13),"
                        "(12031,'Kingdom','','kingdom','','TV',8,2012,'','','[]','[]',38),"
                        "(19,'Monster','','monster','','TV',8,2004,'','','[]','[]',74),"
                        "(44,'TV Only','','tv only','','TV',8,2004,'','','[]','[]',24)"));
                }
            }
            db.close();
        }
    }
    QSqlDatabase::removeDatabase(connection);
    return ok;
}

VaultIndex::FileRow fixtureRow(const QString& id, const QString& title, const QString& format = QStringLiteral("cbz"))
{
    VaultIndex::FileRow row;
    row.id = id;
    row.rootPath = QStringLiteral("D:/vault");
    row.subtreePath = QStringLiteral("D:/vault/") + title;
    row.groupKey = row.subtreePath;
    row.groupTitle = title;
    row.displayTitle = format == QLatin1String("cbz") ? QStringLiteral("Vol 1") : title;
    row.realName = row.displayTitle + QLatin1Char('.') + format;
    row.path = row.subtreePath + QLatin1Char('/') + row.realName;
    row.kind = VaultKit::kindName(VaultKit::kindForFile(row.path));
    row.size = 100;
    row.mtimeMs = 1;
    return row;
}

bool buildWalkingDeadComicsFixture(const QString& path)
{
    const QString connection = QStringLiteral("vault_identifier_comics_%1")
        .arg(QUuid::createUuid().toString(QUuid::WithoutBraces));
    bool ok = false;
    {
        auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        db.setDatabaseName(path);
        if (db.open()) {
            QSqlQuery q(db);
            ok = execSql(q, QStringLiteral("CREATE TABLE series ("
                "gcd_id INTEGER PRIMARY KEY, title TEXT, year INTEGER, year_ended INTEGER, publisher TEXT, cover TEXT)"))
                && execSql(q, QStringLiteral("CREATE TABLE series_stats (series_id INTEGER, downloads INTEGER)"))
                && execSql(q, QStringLiteral("INSERT INTO series VALUES "
                    "(15174,'The Walking Dead',2003,2019,'Image',''),"
                    "(40361,'The Walking Dead',1989,1989,'', ''),"
                    "(15337,'The Walking Dead',2004,2004,'', '')"));
        }
    }
    QSqlDatabase::removeDatabase(connection);
    return ok;
}

class FixtureReply final : public QNetworkReply
{
public:
    FixtureReply(const QNetworkRequest& request, int status, const QJsonObject& result, QObject* parent)
        : QNetworkReply(parent), m_body(QJsonDocument(result).toJson(QJsonDocument::Compact))
    {
        setRequest(request);
        setUrl(request.url());
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, status);
        open(QIODevice::ReadOnly | QIODevice::Unbuffered);
    }

    void complete()
    {
        if (isFinished()) return;
        setFinished(true);
        emit readyRead();
        emit finished();
    }
    void abort() override { complete(); }
    qint64 bytesAvailable() const override { return m_body.size() - m_offset + QNetworkReply::bytesAvailable(); }

protected:
    qint64 readData(char* data, qint64 max) override
    {
        const qint64 remaining = m_body.size() - m_offset;
        if (remaining == 0) return -1;
        const qint64 length = qMin(max, remaining);
        std::copy_n(m_body.constData() + m_offset, length, data);
        m_offset += length;
        return length;
    }

private:
    QByteArray m_body;
    qint64 m_offset = 0;
};

class DeferredMangaCatalogue final : public QNetworkAccessManager
{
public:
    QHash<QString, QPointer<FixtureReply>> pending;
    QSet<QString> requestedMedia;

protected:
    QNetworkReply* createRequest(Operation, const QNetworkRequest& request, QIODevice* data) override
    {
        const QString path = request.url().path();
        if (path == QLatin1String("/v1/catalogue/mal/matchByTitle")) {
            const auto args = QJsonDocument::fromJson(data->readAll()).object().value("args").toArray();
            requestedMedia.insert(args.at(2).toString());
            const QString title = args.at(0).toString();
            const QJsonObject candidate{{"mal_id", title == QLatin1String("kingdom") ? 16765 : 1},
                {"title", title}, {"type", "Manga"}, {"medium", "manga"}};
            const QJsonObject payload{{"apiVersion", 1}, {"method", "matchByTitle"},
                {"revision", QString(64, QLatin1Char('a'))}, {"result", QJsonArray{candidate}}};
            auto* reply = new FixtureReply(request, title == QLatin1String("error") ? 503 : 200, payload, this);
            pending.insert(title, reply);
            return reply;
        }
        const bool guest = path == QLatin1String("/v1/guest/session");
        auto* reply = new FixtureReply(request, guest ? 200 : 404,
            guest ? QJsonObject{{"token", "guest"}, {"expiresAt", "2099-01-01T00:00:00Z"}} : QJsonObject{}, this);
        QTimer::singleShot(0, reply, &FixtureReply::complete);
        return reply;
    }
};

} // namespace

class VaultIdentifierTest final : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase();
    void unambiguousMatchAdopts();
    void twoCandidatesStayUnidentified();
    void manualChosenCandidateWinsAndPreservesProgress();
    void incoherentGroupTitlesAreRefused();
    void coherentSeriesAllowsDifferentDisplayTitles();
    void absentDatabaseNoOpsHonestly();
    void autoPassIdentifiesOnlyCertainEligibleGroups();
    void unidentifyPreservesProgressAndFileId();
    void reshelveChangesKindWithoutChangingFileId();
    // ── browse-face execution plan, Slice 2: durable identityState ──
    void identityStateRecordsAdoptedAmbiguousNoneAndSuppressed();
    void laptop2MangaCandidatesExcludeTv_data();
    void laptop2MangaCandidatesExcludeTv();
    void cleanedWorkQueriesKeepEditionsSeparate();
    void walkingDeadRunAmbiguitySurvivesCleanup();
    void emptyCacheSettlesDespiteUnrelatedRequests();
    void capturedMatchCannotReplaceManualChoice();
    void lateProviderRepliesAttachOnlyToCurrentEligibleGroups();
    void corruptComicDoesNotVetoReadableSibling();
    // ── Vault ux uplift S16: the census's parsed year disambiguates remakes ──
    void duneRemakeYearAdoptsTheRightRow();
    void yearlessDuneStaysHonestlyAmbiguous();
    void numericTitleKeepsItsLeadingYearAndMatchesReleaseYear();
    void bookMatchRequiresActualEmbeddedTitleInsteadOfFilenameFallback();
    void conflictingBookTitlesOrUnprovenGroupMembersRefuseAutoMatch();
    void manualPdfMatchSurvivesAutoPassAndExplicitSuppressionSemantics();
    void manualFlatShowTypePersistsWithoutCatalogueAndRejectsUnknownType();
    void audioSiloRequiresCorroboratedWorkAndSettledCandidates();
    void bookRequiresVerifiedAppleBooksEvidence();
    void unsupportedAndUnverifiedIdentitiesStayIneligible();

private:
    QTemporaryDir m_dir;
    QString m_malPath;
    QString m_ambiguousMalPath;
    QString m_imdbDunePath;
};

void VaultIdentifierTest::initTestCase()
{
    QVERIFY(m_dir.isValid());
    m_malPath = m_dir.filePath(QStringLiteral("mal.sqlite"));
    m_ambiguousMalPath = m_dir.filePath(QStringLiteral("mal-ambiguous.sqlite"));
    QVERIFY(buildMalFixture(m_malPath, false));
    QVERIFY(buildMalFixture(m_ambiguousMalPath, true));
    m_imdbDunePath = m_dir.filePath(QStringLiteral("imdb-dune.sqlite"));
    QVERIFY(buildImdbDuneFixture(m_imdbDunePath));
}

// Vault ux uplift S16 — the cleaner's year find wins the catalog's own year filter. The group
// title is the ALREADY-CLEANED "Dune" (the raw folder "Dune (2021)" was stripped by
// cleanMediaFolderTitle; row.parsedYear = 2021 is the find it never exposed). Two catalogue
// Dunes exist (1984 + 2021); without the year both are candidates and the gate abstains.
void VaultIdentifierTest::duneRemakeYearAdoptsTheRightRow()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:dune-remake"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    row.parsedYear = 2021; // the census captured the year the cleaner stripped
    QVERIFY(index.publish({row}));
    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY2(match.adopted, "the year filter must narrow exactly the one Dune");
    QCOMPARE(match.source, QStringLiteral("IMDB"));
    QCOMPARE(match.sourceId, QStringLiteral("imdb:tt0000002")); // the 2021 Dune
    QCOMPARE(match.year, 2021);
    QCOMPARE(match.type, QStringLiteral("movie"));
    // Phase-4 G1: the adopted IMDb facts ride the match AND the group's rows (applyGroup).
    QCOMPARE(match.rating, 8.1);
    QCOMPARE(match.genres, QStringLiteral("Sci-Fi · Adventure"));

    // The persistence seam: applyGroup writes the facts onto every row of the group.
    QVERIFY(identifier.applyGroup(row.groupKey, match));
    const QList<VaultIndex::FileRow> adopted = index.rowsForGroup(row.groupKey);
    QCOMPARE(adopted.size(), 1);
    QCOMPARE(adopted.first().identityRating, 8.1);
    QCOMPARE(adopted.first().identityGenres, QStringLiteral("Sci-Fi · Adventure"));
    QCOMPARE(adopted.first().identityType, QStringLiteral("movie"));
    auto legacy = adopted.first();
    legacy.identityState.clear();
    legacy.identityType.clear();
    QVERIFY(identifier.hasCatalogueIdentity(legacy));
    legacy.identityId = QStringLiteral("imdb:tt99999999");
    QVERIFY(!identifier.hasCatalogueIdentity(legacy));

    // Un-identify clears them (no stale billboard on a filename-honest tile).
    QVERIFY(identifier.unidentifyGroup(row.groupKey));
    const QList<VaultIndex::FileRow> cleared = index.rowsForGroup(row.groupKey);
    QCOMPARE(cleared.first().identityRating, 0.0);
    QVERIFY(cleared.first().identityGenres.isEmpty());
    QVERIFY(cleared.first().identityType.isEmpty());
}

void VaultIdentifierTest::numericTitleKeepsItsLeadingYearAndMatchesReleaseYear()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("numeric-title.sqlite"))); QVERIFY(index.isOpen());
    ImdbCatalog imdb(m_imdbDunePath); QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    const QString raw = QStringLiteral("2001 A Space Odyssey (1968)");
    auto row = fixtureRow(QStringLiteral("vault:odyssey"), VaultKit::cleanMediaFolderTitle(raw), QStringLiteral("mkv"));
    row.parsedYear = VaultKit::parsedTitleYear(raw);
    QCOMPARE(row.groupTitle, QStringLiteral("2001 A Space Odyssey")); QCOMPARE(row.parsedYear, 1968);
    QVERIFY(index.upsert(row));
    auto match = identifier.matchGroup(row.groupKey);
    QVERIFY(match.adopted); QCOMPARE(match.sourceId, QStringLiteral("imdb:tt0062622")); QCOMPARE(match.year, 1968);
    // Older/unprocessed rows use the same qualified parser, without dropping the title's 2001.
    row.groupTitle = raw; row.parsedYear = 0; QVERIFY(index.upsert(row));
    match = identifier.matchGroup(row.groupKey);
    QVERIFY(match.adopted); QCOMPARE(match.sourceId, QStringLiteral("imdb:tt0062622")); QCOMPARE(match.year, 1968);
}

void VaultIdentifierTest::manualFlatShowTypePersistsWithoutCatalogueAndRejectsUnknownType()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("manual-type.sqlite"))); QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:flat"), QStringLiteral("Flat show"));
    row.kind = QStringLiteral("video"); row.progressed = true; QVERIFY(index.upsert(row));
    VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    VaultIdentifier::Match choice; choice.adopted = true; choice.source = QStringLiteral("IMDB");
    choice.sourceId = QStringLiteral("imdb:tt123"); choice.title = QStringLiteral("Flat show");
    choice.world = QStringLiteral("Theatre"); choice.type = QStringLiteral(" SERIES ");
    QVERIFY(identifier.identifyGroupWith(row.groupKey, choice));
    auto saved = index.rowsForGroup(row.groupKey).first(); QCOMPARE(saved.identityType, QStringLiteral("series"));
    QCOMPARE(saved.id, row.id); QVERIFY(saved.progressed); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    QVERIFY(identifier.unidentifyGroup(row.groupKey)); saved = index.rowsForGroup(row.groupKey).first();
    QVERIFY(saved.identityType.isEmpty()); QVERIFY(saved.identitySuppressed); QCOMPARE(saved.id, row.id); QVERIFY(saved.progressed);
    choice.type = QStringLiteral("mini"); QVERIFY(identifier.identifyGroupWith(row.groupKey, choice));
    QCOMPARE(index.rowsForGroup(row.groupKey).first().identityType, QStringLiteral("mini"));
    choice.type = QStringLiteral("episode"); QVERIFY(identifier.identifyGroupWith(row.groupKey, choice));
    QVERIFY(index.rowsForGroup(row.groupKey).first().identityType.isEmpty());
}

// The negative, the gate's own law: without a year the cleaned title "Dune" matches BOTH
// catalogue rows and the conservative gate stays honestly ambiguous (never a guess).
void VaultIdentifierTest::yearlessDuneStaysHonestlyAmbiguous()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:dune-plain"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    row.parsedYear = 0; // no year in the raw folder name
    QVERIFY(index.publish({row}));
    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY(!match.adopted);
    QCOMPARE(match.candidateCount, 2);
}

void VaultIdentifierTest::bookMatchRequiresActualEmbeddedTitleInsteadOfFilenameFallback()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite"))); QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:book"), QStringLiteral("Release filename"));
    row.kind = QStringLiteral("book"); row.metadataSource = QStringLiteral("EPUB");
    row.displayTitle = QStringLiteral("Release filename"); row.progressed = true;
    QVERIFY(index.publish({row})); VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    QVERIFY(!identifier.matchGroup(row.groupKey).adopted); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    row.embeddedTitle = QStringLiteral("Actual embedded title"); QVERIFY(index.upsert(row));
    const auto match = identifier.matchGroup(row.groupKey); QVERIFY(match.adopted);
    QCOMPARE(match.title, row.embeddedTitle); QCOMPARE(identifier.autoIdentifyExisting(), 1);
    const auto adopted = index.rowsForGroup(row.groupKey).first();
    QCOMPARE(adopted.identityTitle, row.embeddedTitle); QCOMPARE(adopted.id, row.id); QVERIFY(adopted.progressed);
}

void VaultIdentifierTest::conflictingBookTitlesOrUnprovenGroupMembersRefuseAutoMatch()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite"))); QVERIFY(index.isOpen());
    auto first = fixtureRow(QStringLiteral("vault:first"), QStringLiteral("Books"));
    first.kind = QStringLiteral("book"); first.metadataSource = QStringLiteral("EPUB"); first.embeddedTitle = QStringLiteral("First book");
    auto second = first; second.id = QStringLiteral("vault:second"); second.path += QStringLiteral(".second");
    second.embeddedTitle = QStringLiteral("Different book");
    QVERIFY(index.publish({first, second})); VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    second.embeddedTitle = QStringLiteral(" first book "); QVERIFY(index.upsert(second));
    QVERIFY(identifier.matchGroup(first.groupKey).adopted);
    second.metadataSource.clear(); QVERIFY(index.upsert(second));
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted);
    second.metadataSource = QStringLiteral("EPUB"); second.embeddedTitle.clear(); QVERIFY(index.upsert(second));
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted);
}

void VaultIdentifierTest::manualPdfMatchSurvivesAutoPassAndExplicitSuppressionSemantics()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite"))); QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:manual-book"), QStringLiteral("Books"));
    row.kind = QStringLiteral("book"); row.format = QStringLiteral("pdf"); row.realName = QStringLiteral("manual.pdf");
    row.path = row.subtreePath + QStringLiteral("/manual.pdf"); row.progressed = true; row.identitySuppressed = true;
    QVERIFY(index.publish({row})); VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    VaultIdentifier::Match chosen; chosen.adopted = true; chosen.source = QStringLiteral("EPUB");
    chosen.sourceId = QStringLiteral("book:manual"); chosen.title = QStringLiteral("Deliberate manual title"); chosen.world = QStringLiteral("Biblio");
    QVERIFY(identifier.identifyGroupWith(row.groupKey, chosen)); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    auto current = index.rowsForGroup(row.groupKey).first();
    QCOMPARE(current.id, row.id); QVERIFY(current.progressed); QVERIFY(!current.identitySuppressed);
    QCOMPARE(current.identityId, chosen.sourceId); QCOMPARE(current.identityTitle, chosen.title); QVERIFY(current.embeddedTitle.isEmpty());
    QVERIFY(identifier.unidentifyGroup(row.groupKey)); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    current = index.rowsForGroup(row.groupKey).first(); QVERIFY(current.identitySuppressed); QVERIFY(current.identityId.isEmpty());
    QCOMPARE(current.id, row.id); QVERIFY(current.progressed);
    QVERIFY(identifier.identifyGroupWith(row.groupKey, chosen));
    current = index.rowsForGroup(row.groupKey).first(); QVERIFY(!current.identitySuppressed);
    QCOMPARE(current.identityTitle, chosen.title); QCOMPARE(current.id, row.id); QVERIFY(current.progressed);
}

void VaultIdentifierTest::unambiguousMatchAdopts()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    const auto row = fixtureRow(QStringLiteral("vault:cowboy"), QStringLiteral("Cowboy Bebop"));
    QVERIFY(index.publish({row}));
    MalCatalog mal(m_malPath);
    QVERIFY(mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY(match.adopted);
    QCOMPARE(match.source, QStringLiteral("MAL"));
    QCOMPARE(match.sourceId, QStringLiteral("mal:3"));
    QCOMPARE(match.title, QStringLiteral("Cowboy Bebop"));
    QCOMPARE(match.synopsis, QStringLiteral("synopsis-3"));
}

void VaultIdentifierTest::twoCandidatesStayUnidentified()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    const auto row = fixtureRow(QStringLiteral("vault:matrix"), QStringLiteral("The Matrix"));
    QVERIFY(index.publish({row}));
    MalCatalog mal(m_ambiguousMalPath);
    QVERIFY(mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY(!match.adopted);
    QVERIFY(match.source.isEmpty());
}

void VaultIdentifierTest::manualChosenCandidateWinsAndPreservesProgress()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:manual"), QStringLiteral("The Matrix"));
    row.progressed = true;
    QVERIFY(index.publish({row}));

    MalCatalog mal(m_ambiguousMalPath);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    VaultIdentifier::Match chosen;
    chosen.adopted = true;
    chosen.source = QStringLiteral("MAL");
    chosen.sourceId = QStringLiteral("mal:2");
    chosen.title = QStringLiteral("Matrix (2003)");
    chosen.type = QStringLiteral("Manga");
    chosen.synopsis = QStringLiteral("chosen B");
    chosen.world = QStringLiteral("Tankoban");
    chosen.year = 2003;

    QVERIFY(identifier.identifyGroupWith(row.groupKey, chosen));
    const auto rows = index.rowsForGroup(row.groupKey);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.first().identityId, QStringLiteral("mal:2"));
    QCOMPARE(rows.first().identityTitle, QStringLiteral("Matrix (2003)"));
    QCOMPARE(rows.first().identitySynopsis, QStringLiteral("chosen B"));
    QCOMPARE(rows.first().progressed, true);
    QCOMPARE(rows.first().id, row.id);
}

void VaultIdentifierTest::incoherentGroupTitlesAreRefused()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());

    auto first = fixtureRow(QStringLiteral("vault:fused-1"), QStringLiteral("Cowboy Bebop"));
    auto second = fixtureRow(QStringLiteral("vault:fused-2"), QStringLiteral("The Matrix"));
    second.groupKey = first.groupKey;
    second.subtreePath = first.subtreePath;
    second.path = first.subtreePath + QStringLiteral("/The Matrix.mp4");
    second.displayTitle = QStringLiteral("The Matrix");
    QVERIFY(index.publish({first, second}));

    MalCatalog mal(m_malPath);
    QVERIFY(mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);

    const VaultIdentifier::Match match = identifier.matchGroup(first.groupKey);
    QVERIFY(!match.adopted);
}

void VaultIdentifierTest::coherentSeriesAllowsDifferentDisplayTitles()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());

    auto first = fixtureRow(QStringLiteral("vault:series-1"), QStringLiteral("Cowboy Bebop"));
    auto second = fixtureRow(QStringLiteral("vault:series-2"), QStringLiteral("Cowboy Bebop"));
    auto third = fixtureRow(QStringLiteral("vault:series-3"), QStringLiteral("Cowboy Bebop"));
    second.displayTitle = QStringLiteral("Vol 2");
    third.displayTitle = QStringLiteral("Chapter 45-53");
    QVERIFY(index.publish({first, second, third}));

    MalCatalog mal(m_malPath);
    QVERIFY(mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);

    const VaultIdentifier::Match match = identifier.matchGroup(first.groupKey);
    QVERIFY(match.adopted);
    QCOMPARE(match.title, QStringLiteral("Cowboy Bebop"));
}

void VaultIdentifierTest::absentDatabaseNoOpsHonestly()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    const auto row = fixtureRow(QStringLiteral("vault:missing"), QStringLiteral("Cowboy Bebop"));
    QVERIFY(index.publish({row}));
    MalCatalog mal(vaultDir.filePath(QStringLiteral("missing.sqlite")));
    QVERIFY(!mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY(!match.adopted);
    QVERIFY(match.title.isEmpty());
}

void VaultIdentifierTest::autoPassIdentifiesOnlyCertainEligibleGroups()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());

    auto certain = fixtureRow(QStringLiteral("vault:auto-certain"), QStringLiteral("Cowboy Bebop"));
    certain.progressed = true;
    auto ambiguous = fixtureRow(QStringLiteral("vault:auto-ambiguous"), QStringLiteral("The Matrix"));
    auto suppressed = fixtureRow(QStringLiteral("vault:auto-suppressed"), QStringLiteral("Cowboy Bebop"));
    suppressed.groupKey += QStringLiteral("/suppressed");
    suppressed.identitySuppressed = true;
    auto away = fixtureRow(QStringLiteral("vault:auto-away"), QStringLiteral("Cowboy Bebop"));
    away.groupKey += QStringLiteral("/away");
    away.away = true;
    auto errored = fixtureRow(QStringLiteral("vault:auto-error"), QStringLiteral("Cowboy Bebop"));
    errored.groupKey += QStringLiteral("/error");
    errored.errorState = QStringLiteral("corrupt");
    QVERIFY(index.publish({certain, ambiguous, suppressed, away, errored}));

    MalCatalog mal(m_malPath);
    QVERIFY(mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    QCOMPARE(identifier.autoIdentifyExisting(), 1);

    const auto certainRows = index.rowsForGroup(certain.groupKey);
    QCOMPARE(certainRows.size(), 1);
    QCOMPARE(certainRows.first().identitySource, QStringLiteral("MAL"));
    QCOMPARE(certainRows.first().id, certain.id);
    QCOMPARE(certainRows.first().progressed, true);
    QVERIFY(index.rowsForGroup(ambiguous.groupKey).first().identitySource.isEmpty());
    QVERIFY(index.rowsForGroup(suppressed.groupKey).first().identitySource.isEmpty());
    QVERIFY(index.rowsForGroup(away.groupKey).first().identitySource.isEmpty());
    QVERIFY(index.rowsForGroup(errored.groupKey).first().identitySource.isEmpty());
}

void VaultIdentifierTest::unidentifyPreservesProgressAndFileId()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:roundtrip"), QStringLiteral("Cowboy Bebop"));
    row.progressed = true;
    QVERIFY(index.publish({row}));
    MalCatalog mal(m_malPath);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    const auto match = identifier.matchGroup(row.groupKey);
    QVERIFY(match.adopted);
    QVERIFY(identifier.applyGroup(row.groupKey, match));
    QVERIFY(identifier.unidentifyGroup(row.groupKey));

    const auto rows = index.rowsForRoot(QStringLiteral("D:/vault"));
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.first().id, row.id);
    QCOMPARE(rows.first().progressed, true);
    QVERIFY(rows.first().identitySource.isEmpty());
    QCOMPARE(rows.first().displayTitle, QStringLiteral("Vol 1"));
}

void VaultIdentifierTest::reshelveChangesKindWithoutChangingFileId()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:reshelve"), QStringLiteral("Cowboy Bebop"));
    row.progressed = true;
    QVERIFY(index.publish({row}));
    MalCatalog mal(m_malPath);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);

    QVERIFY(identifier.reshelveGroup(row.groupKey, QStringLiteral("book")));
    const auto rows = index.rowsForRoot(QStringLiteral("D:/vault"));
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.first().id, row.id);
    QCOMPARE(rows.first().kind, QStringLiteral("book"));
    QCOMPARE(rows.first().progressed, true);
}

void VaultIdentifierTest::identityStateRecordsAdoptedAmbiguousNoneAndSuppressed()
{
    // Slice 2: matchGroup()'s candidateCount + VaultIdentifier::recordAmbiguous() make
    // "Vault isn't sure" a durable, projectable fact instead of it hiding inside "not
    // identified yet" — one-candidate adopts, two-candidate records ambiguous(2) and stays
    // unidentified, zero-candidate never writes anything (stays "none"), and Un-identify
    // records "suppressed". Pre-change baseline: ambiguous groups were indistinguishable from
    // unscanned ones in every projection — this proves the column now tells them apart.
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());

    auto adopted = fixtureRow(QStringLiteral("vault:state-adopted"), QStringLiteral("Cowboy Bebop"));

    auto ambiguous = fixtureRow(QStringLiteral("vault:state-ambiguous"), QStringLiteral("The Matrix"));
    ambiguous.groupKey += QStringLiteral("/ambiguous");
    ambiguous.subtreePath = ambiguous.groupKey;
    ambiguous.path = ambiguous.subtreePath + QStringLiteral("/Vol 1.cbz");

    auto none = fixtureRow(QStringLiteral("vault:state-none"),
                           QStringLiteral("Totally Unknown Franchise XYZ"));
    none.groupKey += QStringLiteral("/none");
    none.subtreePath = none.groupKey;
    none.path = none.subtreePath + QStringLiteral("/Vol 1.cbz");

    QVERIFY(index.publish({adopted, ambiguous, none}));

    // one candidate -> adopted, durably (identityState survives past the reversible Match).
    MalCatalog mal(m_malPath); // has exactly "Cowboy Bebop"; neither "The Matrix" nor the XYZ title
    QVERIFY(mal.ready());
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    const VaultIdentifier::Match adoptedMatch = identifier.matchGroup(adopted.groupKey);
    QVERIFY(adoptedMatch.adopted);
    QVERIFY(identifier.applyGroup(adopted.groupKey, adoptedMatch));
    QCOMPARE(index.rowsForGroup(adopted.groupKey).first().identityState, QStringLiteral("adopted"));

    // zero candidates -> "none": matchGroup reports it honestly and nothing is ever written.
    const VaultIdentifier::Match noneMatch = identifier.matchGroup(none.groupKey);
    QVERIFY(!noneMatch.adopted);
    QCOMPARE(noneMatch.candidateCount, 0);
    QVERIFY(!identifier.recordAmbiguous(none.groupKey, noneMatch.candidateCount));
    QVERIFY(index.rowsForGroup(none.groupKey).first().identityState.isEmpty());

    // two candidates -> ambiguous(2), recorded, NEVER adopted.
    MalCatalog ambiguousMal(m_ambiguousMalPath);
    QVERIFY(ambiguousMal.ready());
    VaultIdentifier ambiguousIdentifier(&index, nullptr, &ambiguousMal, nullptr);
    const VaultIdentifier::Match ambiguousMatch = ambiguousIdentifier.matchGroup(ambiguous.groupKey);
    QVERIFY(!ambiguousMatch.adopted);
    QCOMPARE(ambiguousMatch.candidateCount, 2);
    QVERIFY(ambiguousIdentifier.recordAmbiguous(ambiguous.groupKey, ambiguousMatch.candidateCount));
    const VaultIndex::FileRow ambiguousRow = index.rowsForGroup(ambiguous.groupKey).first();
    QCOMPARE(ambiguousRow.identityState, QStringLiteral("ambiguous"));
    QCOMPARE(ambiguousRow.identityCandidateCount, 2);
    QVERIFY(ambiguousRow.identityId.isEmpty()); // still filename-honest, never silently merged

    // suppression round-trip: Un-identify clears identityId but records "suppressed" (never
    // reverts to "ambiguous"/"none" — the user's explicit choice is itself the durable fact).
    QVERIFY(identifier.unidentifyGroup(adopted.groupKey));
    QCOMPARE(index.rowsForGroup(adopted.groupKey).first().identityState, QStringLiteral("suppressed"));
}

void VaultIdentifierTest::laptop2MangaCandidatesExcludeTv_data()
{
    QTest::addColumn<QString>("title");
    QTest::addColumn<QString>("expected");
    QTest::newRow("my-hero-academia") << QStringLiteral("My Hero Academia") << QStringLiteral("mal:75989");
    QTest::newRow("kingdom") << QStringLiteral("Kingdom") << QStringLiteral("mal:16765");
    QTest::newRow("monster") << QStringLiteral("Monster") << QStringLiteral("mal:1");
    QTest::newRow("tv-only") << QStringLiteral("TV Only") << QString();
}

void VaultIdentifierTest::laptop2MangaCandidatesExcludeTv()
{
    QFETCH(QString, title);
    QFETCH(QString, expected);
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    const auto row = fixtureRow(QStringLiteral("vault:manga-vs-tv"), title);
    QVERIFY(index.upsert(row));
    MalCatalog mal(m_malPath);
    QCOMPARE(mal.matchByTitle(title).size(), expected.isEmpty() ? 1 : 2);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    const auto match = identifier.matchGroup(row.groupKey);
    if (expected.isEmpty()) {
        QCOMPARE(match.queryOutcome, VaultIdentifier::QueryOutcome::Empty);
        QVERIFY(match.candidateIds.isEmpty());
        QVERIFY(!match.adopted);
    } else {
        QCOMPARE(match.queryOutcome, VaultIdentifier::QueryOutcome::Candidates);
        QCOMPARE(match.candidateIds, QStringList{expected});
        QVERIFY(match.adopted);
        QCOMPARE(match.sourceId, expected);
    }
}

void VaultIdentifierTest::cleanedWorkQueriesKeepEditionsSeparate()
{
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    auto color = fixtureRow(QStringLiteral("vault:color"), QStringLiteral("One Piece Color"));
    auto digital = fixtureRow(QStringLiteral("vault:digital"), QStringLiteral("One Piece Digital 1r0n"));
    color.progressed = true;
    color.coverRef = QStringLiteral("cover.png");
    QVERIFY(index.upsertMany({color, digital}));
    MalCatalog mal(m_malPath);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    for (const auto& row : {color, digital}) {
        const auto proposal = identifier.matchGroup(row.groupKey);
        QCOMPARE(proposal.queryOutcome, VaultIdentifier::QueryOutcome::Candidates);
        QCOMPARE(proposal.candidateIds, QStringList{QStringLiteral("mal:13")});
        QVERIFY(!proposal.adopted);
    }
    VaultIdentifier::Match choice;
    choice.adopted = true;
    choice.source = QStringLiteral("MAL");
    choice.sourceId = QStringLiteral("mal:13");
    choice.title = QStringLiteral("One Piece");
    choice.type = QStringLiteral("Manga");
    for (const auto& row : {color, digital}) {
        QVERIFY(identifier.identifyGroupWith(row.groupKey, choice));
        const auto persisted = index.rowsForGroup(row.groupKey);
        QCOMPARE(persisted.size(), 1);
        QCOMPARE(persisted.first().identityId, choice.sourceId);
        QCOMPARE(persisted.first().id, row.id);
        QCOMPARE(persisted.first().path, row.path);
        QCOMPARE(persisted.first().groupTitle, row.groupTitle);
        QCOMPARE(persisted.first().progressed, row.progressed);
        QCOMPARE(persisted.first().coverRef, row.coverRef);
    }
    QCOMPARE(index.groupsForKind(QStringLiteral("comic")).size(), 2);
}

void VaultIdentifierTest::walkingDeadRunAmbiguitySurvivesCleanup()
{
    QTemporaryDir dir;
    QVERIFY(buildWalkingDeadComicsFixture(dir.filePath(QStringLiteral("comics.sqlite"))));
    ComicsCatalog comics(dir.filePath(QStringLiteral("comics.sqlite")));
    QVERIFY(comics.ready());
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    auto row = fixtureRow(QStringLiteral("vault:walking-dead"), QStringLiteral("The Walking Dead Comics 1-134 Specials"));
    row.errorState = QStringLiteral("archive-unavailable");
    QVERIFY(index.upsert(row));
    VaultIdentifier identifier(&index, &comics, nullptr, nullptr);
    const auto match = identifier.matchGroup(row.groupKey);
    QCOMPARE(match.candidateIds, (QStringList{QStringLiteral("comics:15174"), QStringLiteral("comics:15337"),
                                              QStringLiteral("comics:40361")}));
    QCOMPARE(match.candidateCount, 3);
    QVERIFY(!match.adopted);
    QVERIFY(identifier.recordAmbiguous(row.groupKey, match.candidateCount));
    QVERIFY(!identifier.shouldAutoIdentify(index.rowsForGroup(row.groupKey)));
    QCOMPARE(index.rowsForGroup(row.groupKey).first().identityState, QStringLiteral("ambiguous"));
    QCOMPARE(index.rowsForGroup(row.groupKey).first().errorState, row.errorState);
}

void VaultIdentifierTest::emptyCacheSettlesDespiteUnrelatedRequests()
{
    QTemporaryDir dir;
    QNetworkAccessManager nam;
    ComicsCatalog comics(QString{});
    const QUrl endpoint(QStringLiteral("http://127.0.0.1:1"));
    const auto key = comics.remoteQueryKey(QStringLiteral("exactMatches"), {QStringLiteral("My Hero Academia")});
    const QString revision(64, QLatin1Char('a'));
    const QString cachePath = dir.filePath(QStringLiteral("comics-cache.json"));
    QFile cache(cachePath);
    QVERIFY(cache.open(QIODevice::WriteOnly));
    const QJsonObject entry{{"method", "exactMatches"}, {"revision", revision},
        {"fetchedAt", QDateTime::currentDateTimeUtc().toString(Qt::ISODate)}, {"result", QJsonArray{}}};
    const QJsonObject payload{{"apiVersion", 1}, {"dataset", "comics"}, {"endpoint", endpoint.toString()},
        {"revision", revision}, {"entries", QJsonObject{{key, entry}}}};
    QVERIFY(cache.write(QJsonDocument(payload).toJson()) > 0);
    cache.close();
    comics.configureRemote(&nam, endpoint, cachePath);
    comics.exactMatches(QStringLiteral("Unrelated Pending Request"));
    QVERIFY(comics.remoteWaiting());

    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    const auto row = fixtureRow(QStringLiteral("vault:local-mha"), QStringLiteral("My Hero Academia"));
    QVERIFY(index.upsert(row));
    MalCatalog mal(m_malPath);
    VaultIdentifier identifier(&index, &comics, &mal, nullptr);
    const auto match = identifier.matchGroup(row.groupKey);
    QCOMPARE(match.queryOutcome, VaultIdentifier::QueryOutcome::Candidates);
    QCOMPARE(match.sourceId, QStringLiteral("mal:75989"));
    QVERIFY(comics.remoteWaiting());

    // The same cache works without a network manager, but an uncached key stays unavailable.
    comics.configureRemote(nullptr, endpoint, cachePath);
    QCOMPARE(identifier.matchGroup(row.groupKey).sourceId, QStringLiteral("mal:75989"));
    const auto uncached = fixtureRow(QStringLiteral("vault:uncached-kingdom"), QStringLiteral("Kingdom"));
    QVERIFY(index.upsert(uncached));
    const auto unavailable = identifier.matchGroup(uncached.groupKey);
    QCOMPARE(unavailable.queryOutcome, VaultIdentifier::QueryOutcome::Unavailable);
    QVERIFY(!unavailable.adopted);
    QCOMPARE(index.rowsForGroup(uncached.groupKey).first().id, uncached.id);
}

void VaultIdentifierTest::capturedMatchCannotReplaceManualChoice()
{
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    auto row = fixtureRow(QStringLiteral("vault:late-id"), QStringLiteral("My Hero Academia"));
    row.progressed = true;
    QVERIFY(index.upsert(row));
    MalCatalog mal(m_malPath);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    const auto late = identifier.matchGroup(row.groupKey);
    QVERIFY(late.adopted);

    auto manual = late;
    manual.sourceId = QStringLiteral("mal:31964");
    manual.type = QStringLiteral("TV");
    QVERIFY(!identifier.identifyGroupWith(row.groupKey, manual));
    manual.source = QStringLiteral("COMICS");
    manual.sourceId = QStringLiteral("comics:5");
    manual.title = QStringLiteral("My chosen title");
    QVERIFY(identifier.identifyGroupWith(row.groupKey, manual));
    QVERIFY(!identifier.applyGroup(row.groupKey, late));
    QCOMPARE(index.rowsForGroup(row.groupKey).first().identityId, manual.sourceId);
    QCOMPARE(index.rowsForGroup(row.groupKey).first().id, row.id);
    QVERIFY(index.rowsForGroup(row.groupKey).first().progressed);

    QVERIFY(identifier.unidentifyGroup(row.groupKey));
    QVERIFY(!identifier.applyGroup(row.groupKey, late));
    QVERIFY(!identifier.matchGroup(row.groupKey).adopted);
    QVERIFY(identifier.applyGroup(row.groupKey, identifier.matchGroup(row.groupKey, true)));
}

void VaultIdentifierTest::lateProviderRepliesAttachOnlyToCurrentEligibleGroups()
{
    QTemporaryDir dir;
    DeferredMangaCatalogue network;
    MalCatalog mal(QString{});
    mal.configureRemote(&network, QUrl(QStringLiteral("http://127.0.0.1:1")));
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    const auto kingdom = fixtureRow(QStringLiteral("vault:kingdom"), QStringLiteral("Kingdom"));
    const auto monster = fixtureRow(QStringLiteral("vault:monster"), QStringLiteral("Monster"));
    const auto failure = fixtureRow(QStringLiteral("vault:error"), QStringLiteral("Error"));
    QVERIFY(index.upsertMany({kingdom, monster, failure}));
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    for (const auto& row : {kingdom, monster, failure}) {
        QCOMPARE(identifier.matchGroup(row.groupKey).queryOutcome, VaultIdentifier::QueryOutcome::Pending);
        QVERIFY(!identifier.shouldAutoIdentify(index.rowsForGroup(row.groupKey)));
        QCOMPARE(index.rowsForGroup(row.groupKey).first().id, row.id);
    }
    QTRY_COMPARE(network.pending.size(), 3);
    QCOMPARE(network.requestedMedia, QSet<QString>{QStringLiteral("manga")});

    VaultIdentifier::Match manual;
    manual.adopted = true;
    manual.source = QStringLiteral("COMICS");
    manual.sourceId = QStringLiteral("comics:7");
    manual.title = QStringLiteral("My Monster");
    QVERIFY(identifier.identifyGroupWith(monster.groupKey, manual));
    network.pending.value(QStringLiteral("monster"))->complete();
    network.pending.value(QStringLiteral("error"))->complete();
    network.pending.value(QStringLiteral("kingdom"))->complete();

    QTRY_COMPARE(index.rowsForGroup(kingdom.groupKey).first().identityId, QStringLiteral("mal:16765"));
    QCOMPARE(index.rowsForGroup(monster.groupKey).first().identityId, manual.sourceId);
    QCOMPARE(index.rowsForGroup(monster.groupKey).first().id, monster.id);
    QCOMPARE(identifier.matchGroup(failure.groupKey).queryOutcome, VaultIdentifier::QueryOutcome::Failed);
    QVERIFY(index.rowsForGroup(failure.groupKey).first().identityId.isEmpty());
}

void VaultIdentifierTest::corruptComicDoesNotVetoReadableSibling()
{
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    auto broken = fixtureRow(QStringLiteral("vault:bad-volume"), QStringLiteral("Monster"));
    broken.errorState = QStringLiteral("corrupt");
    auto readable = fixtureRow(QStringLiteral("vault:good-volume"), broken.groupTitle);
    readable.realName = QStringLiteral("Vol 2.cbz");
    readable.path = readable.subtreePath + QLatin1Char('/') + readable.realName;
    readable.errorState = QStringLiteral("cover-unreadable");
    QVERIFY(index.upsert(broken));
    MalCatalog mal(m_malPath);
    VaultIdentifier identifier(&index, nullptr, &mal, nullptr);
    const auto proposed = identifier.matchGroup(broken.groupKey);
    QCOMPARE(proposed.candidateIds, QStringList{QStringLiteral("mal:1")});
    QVERIFY(!proposed.adopted);

    QVERIFY(index.upsert(readable));
    const auto match = identifier.matchGroup(readable.groupKey);
    QVERIFY(match.adopted);
    QVERIFY(identifier.applyGroup(readable.groupKey, match));
    const auto rows = index.rowsForGroup(readable.groupKey);
    QCOMPARE(rows.size(), 2);
    for (const auto& row : rows) {
        QCOMPARE(row.identityId, QStringLiteral("mal:1"));
        QCOMPARE(row.errorState, row.id == broken.id ? broken.errorState : readable.errorState);
    }
}

void VaultIdentifierTest::audioSiloRequiresCorroboratedWorkAndSettledCandidates()
{
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    auto track = fixtureRow(QStringLiteral("vault:track-one"), QStringLiteral("The Hobbit"));
    track.path = track.subtreePath + QStringLiteral("/01.mp3");
    track.realName = QStringLiteral("01.mp3");
    track.kind = QStringLiteral("audio");
    track.groupKey = QStringLiteral("audiobook::fixture");
    track.author = QStringLiteral("J. R. R. Tolkien");
    QVERIFY(index.upsert(track));

    bool contenderPending = true;
    identifier.setAudiobookCatalogLookup([](const QString&, int) {
        return QVariantList{
            QVariantMap{{"id", "the-hobbit"}, {"title", "The Hobbit"}},
            QVariantMap{{"id", "another-hobbit"}, {"title", "The Hobbit"}}
        };
    }, [&contenderPending](const QString& id) {
        if (id == QLatin1String("another-hobbit") && contenderPending) return QVariantMap{};
        const auto author = id == QLatin1String("the-hobbit") ? "J. R. R. Tolkien" : "Other Author";
        return QVariantMap{{"id", id}, {"title", "The Hobbit"},
            {"authors", QVariantList{QVariantMap{{"name", author}}}},
            {"recordings", QVariantList{QVariantMap{{"id", "recording"}}}}};
    }, [&contenderPending](const QString& method, const QVariantList& args) {
        return contenderPending && method == QLatin1String("work") && args.first().toString() == QLatin1String("another-hobbit")
            ? QVariantMap{{"status", "pending"}, {"key", "other-work"}} : QVariantMap{};
    });

    QCOMPARE(identifier.matchGroup(track.groupKey).queryOutcome, VaultIdentifier::QueryOutcome::Pending);
    QVERIFY(!identifier.hasCatalogueIdentity(index.rowForId(track.id)));
    contenderPending = false;
    identifier.audiobookQueryChanged(QStringLiteral("other-work"));
    QTRY_VERIFY(identifier.hasCatalogueIdentity(index.rowForId(track.id)));
    QCOMPARE(index.rowForId(track.id).identityId, QStringLiteral("audiosilo:the-hobbit"));

    auto second = track;
    second.id = QStringLiteral("vault:track-two");
    second.realName = QStringLiteral("02.mp3");
    second.path = second.subtreePath + QLatin1Char('/') + second.realName;
    QVERIFY(index.upsert(second));
    QCOMPARE(identifier.autoIdentifyExisting(), 1);
    QCOMPARE(index.rowForId(second.id).identityId, QStringLiteral("audiosilo:the-hobbit"));
}

void VaultIdentifierTest::unsupportedAndUnverifiedIdentitiesStayIneligible()
{
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    auto archive = fixtureRow(QStringLiteral("vault:archive"), QStringLiteral("The Hobbit"));
    QVERIFY(index.upsert(archive));
    QVERIFY(!identifier.shouldAutoIdentify({archive}));
    QVERIFY(!identifier.matchGroup(archive.groupKey, true).adopted);
    auto ebook = archive;
    ebook.id = QStringLiteral("vault:ebook");
    ebook.path = QStringLiteral("D:/vault/The Hobbit.epub");
    ebook.groupKey = ebook.path;
    ebook.realName = QStringLiteral("The Hobbit.epub");
    ebook.kind = QStringLiteral("book");
    ebook.metadataSource = QStringLiteral("EPUB");
    ebook.embeddedTitle = QStringLiteral("The Hobbit");
    ebook.identityTitle = ebook.embeddedTitle;
    ebook.identitySource = QStringLiteral("EPUB");
    ebook.identityWorld = QStringLiteral("Biblio");
    ebook.identityId = QStringLiteral("epub:vault:ebook");
    ebook.identityState = QStringLiteral("adopted");
    QVERIFY(index.upsert(ebook));
    QVERIFY(!identifier.matchGroup(ebook.groupKey).adopted);
    QVERIFY(!identifier.hasCatalogueIdentity(ebook));

    auto loose = ebook;
    loose.id = QStringLiteral("vault:loose");
    loose.path = QStringLiteral("D:/vault/Gladiator.m4a");
    loose.groupKey = loose.path;
    loose.realName = QStringLiteral("Gladiator.m4a");
    loose.kind = QStringLiteral("audio");
    loose.identityId.clear();
    QVERIFY(index.upsert(loose));
    QVERIFY(!identifier.shouldAutoIdentify({loose}));
    QVERIFY(!identifier.hasCatalogueIdentity(loose));
}

void VaultIdentifierTest::bookRequiresVerifiedAppleBooksEvidence()
{
    QTemporaryDir dir;
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    auto ebook = fixtureRow(QStringLiteral("vault:book-provider"), QStringLiteral("The Hobbit"), QStringLiteral("epub"));
    ebook.embeddedTitle = QStringLiteral("The Hobbit");
    ebook.author = QStringLiteral("J. R. R. Tolkien");
    ebook.metadataSource = QStringLiteral("EPUB");
    QVERIFY(index.upsert(ebook));
    QObject provider;
    bool eligible = false;
    identifier.setBookCatalogLookup(&provider, [&eligible](const QString&, const QString&) {
        BiblioIdentityLookup result;
        result.status = BiblioIdentityLookup::Status::Available;
        const BiblioIdentitySource source{QStringLiteral("title"),
            eligible ? QStringLiteral("apple") : QStringLiteral("openlibrary"),
            eligible ? QStringLiteral("apple:1234") : QStringLiteral("OL123W"), {}};
        result.candidates.append({QStringLiteral("hobbit"), QStringLiteral("The Hobbit"),
            QStringLiteral("J. R. R. Tolkien"), {}, {source}});
        return result;
    });
    QVERIFY(!identifier.matchGroup(ebook.groupKey).adopted);
    eligible = true;
    const auto match = identifier.matchGroup(ebook.groupKey);
    QCOMPARE(match.sourceId, QStringLiteral("biblio:hobbit"));
    QVERIFY(identifier.applyGroup(ebook.groupKey, match));
    QVERIFY(identifier.hasCatalogueIdentity(index.rowForId(ebook.id)));
}

QTEST_MAIN(VaultIdentifierTest)
#include "tst_vault_identifier.moc"
