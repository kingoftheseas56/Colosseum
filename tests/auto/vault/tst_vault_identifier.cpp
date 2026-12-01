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
                    "('tt0012345','series','Cowboy Bebop','cowboy bebop',1998,1999,24,'[]',8.8,2000,26,'ja',1),"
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

class DeferredImdbCatalogue final : public QNetworkAccessManager
{
public:
    QHash<QString, QPointer<FixtureReply>> pending;

protected:
    QNetworkReply* createRequest(Operation, const QNetworkRequest& request, QIODevice* data) override
    {
        const QString path = request.url().path();
        if (path == QLatin1String("/v1/catalogue/imdb/matchByTitle")) {
            const auto args = QJsonDocument::fromJson(data->readAll()).object().value("args").toArray();
            const QString title = args.at(0).toString();
            const QJsonObject candidate{{"tt", title == QLatin1String("kingdom") ? "tt0016765" : "tt0000001"},
                {"title", title}, {"type", "movie"}};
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
    void archivesStayOutsideVaultMatching_data();
    void archivesStayOutsideVaultMatching();
    void archiveManualChoicePreservesExistingFiles();
    void comicsCatalogueDoesNotQualifyForVault();
    void emptyCacheSettlesDespiteUnrelatedRequests();
    void capturedMatchCannotReplaceManualChoice();
    void lateProviderRepliesAttachOnlyToCurrentEligibleGroups();
    // ── Vault ux uplift S16: the census's parsed year disambiguates remakes ──
    void duneRemakeYearAdoptsTheRightRow();
    void yearlessDuneStaysHonestlyAmbiguous();
    void numericTitleKeepsItsLeadingYearAndMatchesReleaseYear();
    void embeddedBookTitleIsNotCatalogueIdentity();
    void conflictingBookTitlesOrUnprovenGroupMembersRefuseAutoMatch();
    void manualPdfWithoutCatalogueKeepsSuppression();
    void manualShowRequiresActualCatalogueType();
    void audioSiloRequiresCorroboratedWorkAndSettledCandidates();
    void bookRequiresVerifiedAppleBooksEvidence();
    void unsupportedAndUnverifiedIdentitiesStayIneligible();

private:
    QTemporaryDir m_dir;
    QString m_malPath;
    QString m_imdbDunePath;
};

void VaultIdentifierTest::initTestCase()
{
    QVERIFY(m_dir.isValid());
    m_malPath = m_dir.filePath(QStringLiteral("mal.sqlite"));
    QVERIFY(buildMalFixture(m_malPath, false));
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

void VaultIdentifierTest::manualShowRequiresActualCatalogueType()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("manual-type.sqlite"))); QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:flat"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    row.progressed = true; QVERIFY(index.upsert(row));
    ImdbCatalog imdb(m_imdbDunePath);
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    VaultIdentifier offline(&index, nullptr, nullptr, nullptr);
    VaultIdentifier::Match choice; choice.adopted = true; choice.source = QStringLiteral("IMDB");
    choice.sourceId = QStringLiteral("imdb:tt0012345"); choice.title = QStringLiteral("Cowboy Bebop");
    choice.world = QStringLiteral("Theatre"); choice.type = QStringLiteral(" SERIES ");
    QVERIFY(!offline.identifyGroupWith(row.groupKey, choice));
    QVERIFY(identifier.identifyGroupWith(row.groupKey, choice));
    auto saved = index.rowsForGroup(row.groupKey).first(); QCOMPARE(saved.identityType, QStringLiteral("series"));
    QCOMPARE(saved.id, row.id); QVERIFY(saved.progressed); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    QVERIFY(identifier.unidentifyGroup(row.groupKey)); saved = index.rowsForGroup(row.groupKey).first();
    QVERIFY(saved.identityType.isEmpty()); QVERIFY(saved.identitySuppressed); QCOMPARE(saved.id, row.id); QVERIFY(saved.progressed);
    choice.type = QStringLiteral("mini"); QVERIFY(!identifier.identifyGroupWith(row.groupKey, choice));
    choice.type = QStringLiteral("episode"); QVERIFY(!identifier.identifyGroupWith(row.groupKey, choice));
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

void VaultIdentifierTest::embeddedBookTitleIsNotCatalogueIdentity()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite"))); QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:book"), QStringLiteral("Release filename"), QStringLiteral("epub"));
    row.metadataSource = QStringLiteral("EPUB");
    row.displayTitle = QStringLiteral("Release filename"); row.progressed = true;
    QVERIFY(index.publish({row})); VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    QVERIFY(!identifier.matchGroup(row.groupKey).adopted); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    row.embeddedTitle = QStringLiteral("Actual embedded title"); QVERIFY(index.upsert(row));
    const auto match = identifier.matchGroup(row.groupKey); QVERIFY(!match.adopted);
    QCOMPARE(identifier.autoIdentifyExisting(), 0);
    const auto stored = index.rowsForGroup(row.groupKey).first();
    QVERIFY(stored.identityTitle.isEmpty()); QCOMPARE(stored.id, row.id); QVERIFY(stored.progressed);
}

void VaultIdentifierTest::conflictingBookTitlesOrUnprovenGroupMembersRefuseAutoMatch()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite"))); QVERIFY(index.isOpen());
    auto first = fixtureRow(QStringLiteral("vault:first"), QStringLiteral("Books"), QStringLiteral("epub"));
    first.metadataSource = QStringLiteral("EPUB"); first.embeddedTitle = QStringLiteral("First book");
    auto second = first; second.id = QStringLiteral("vault:second"); second.path = first.subtreePath + QStringLiteral("/second.epub");
    second.embeddedTitle = QStringLiteral("Different book");
    QVERIFY(index.publish({first, second})); VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    second.embeddedTitle = QStringLiteral(" first book "); QVERIFY(index.upsert(second));
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted);
    second.metadataSource.clear(); QVERIFY(index.upsert(second));
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted);
    second.metadataSource = QStringLiteral("EPUB"); second.embeddedTitle.clear(); QVERIFY(index.upsert(second));
    QVERIFY(!identifier.matchGroup(first.groupKey).adopted);
}

void VaultIdentifierTest::manualPdfWithoutCatalogueKeepsSuppression()
{
    QTemporaryDir tmp; VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite"))); QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:manual-book"), QStringLiteral("Books"));
    row.kind = QStringLiteral("book"); row.format = QStringLiteral("pdf"); row.realName = QStringLiteral("manual.pdf");
    row.path = row.subtreePath + QStringLiteral("/manual.pdf"); row.progressed = true; row.identitySuppressed = true;
    QVERIFY(index.publish({row})); VaultIdentifier identifier(&index, nullptr, nullptr, nullptr);
    VaultIdentifier::Match chosen; chosen.adopted = true; chosen.source = QStringLiteral("EPUB");
    chosen.sourceId = QStringLiteral("book:manual"); chosen.title = QStringLiteral("Deliberate manual title"); chosen.world = QStringLiteral("Biblio");
    QVERIFY(!identifier.identifyGroupWith(row.groupKey, chosen)); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    auto current = index.rowsForGroup(row.groupKey).first();
    QCOMPARE(current.id, row.id); QVERIFY(current.progressed); QVERIFY(current.identitySuppressed);
    QVERIFY(current.identityId.isEmpty()); QVERIFY(current.identityTitle.isEmpty()); QVERIFY(current.embeddedTitle.isEmpty());
    QVERIFY(identifier.unidentifyGroup(row.groupKey)); QCOMPARE(identifier.autoIdentifyExisting(), 0);
    current = index.rowsForGroup(row.groupKey).first(); QVERIFY(current.identitySuppressed); QVERIFY(current.identityId.isEmpty());
    QCOMPARE(current.id, row.id); QVERIFY(current.progressed);
    QVERIFY(!identifier.identifyGroupWith(row.groupKey, chosen));
    current = index.rowsForGroup(row.groupKey).first(); QVERIFY(current.identitySuppressed);
    QVERIFY(current.identityTitle.isEmpty()); QCOMPARE(current.id, row.id); QVERIFY(current.progressed);
}

void VaultIdentifierTest::unambiguousMatchAdopts()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    const auto row = fixtureRow(QStringLiteral("vault:cowboy"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    QVERIFY(index.publish({row}));
    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY(match.adopted);
    QCOMPARE(match.source, QStringLiteral("IMDB"));
    QCOMPARE(match.sourceId, QStringLiteral("imdb:tt0012345"));
    QCOMPARE(match.title, QStringLiteral("Cowboy Bebop"));
}

void VaultIdentifierTest::twoCandidatesStayUnidentified()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    const auto row = fixtureRow(QStringLiteral("vault:ambiguous"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    QVERIFY(index.publish({row}));
    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

    const VaultIdentifier::Match match = identifier.matchGroup(row.groupKey);
    QVERIFY(!match.adopted);
    QCOMPARE(match.candidateCount, 2);
    QVERIFY(match.source.isEmpty());
}

void VaultIdentifierTest::manualChosenCandidateWinsAndPreservesProgress()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    auto row = fixtureRow(QStringLiteral("vault:manual"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    row.progressed = true;
    QVERIFY(index.publish({row}));

    ImdbCatalog imdb(m_imdbDunePath);
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    VaultIdentifier::Match chosen;
    chosen.adopted = true;
    chosen.source = QStringLiteral("IMDB");
    chosen.sourceId = QStringLiteral("imdb:tt0000002");
    chosen.title = QStringLiteral("Dune");
    chosen.type = QStringLiteral("movie");
    chosen.synopsis = QStringLiteral("chosen B");
    chosen.world = QStringLiteral("Theatre");
    chosen.year = 2021;

    QVERIFY(identifier.identifyGroupWith(row.groupKey, chosen));
    const auto rows = index.rowsForGroup(row.groupKey);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.first().identityId, chosen.sourceId);
    QCOMPARE(rows.first().identityTitle, chosen.title);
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

    auto first = fixtureRow(QStringLiteral("vault:fused-1"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    auto second = fixtureRow(QStringLiteral("vault:fused-2"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    second.groupKey = first.groupKey;
    second.subtreePath = first.subtreePath;
    second.path = first.subtreePath + QLatin1Char('/') + second.realName;
    QVERIFY(index.publish({first, second}));

    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

    const VaultIdentifier::Match match = identifier.matchGroup(first.groupKey);
    QVERIFY(!match.adopted);
}

void VaultIdentifierTest::coherentSeriesAllowsDifferentDisplayTitles()
{
    QTemporaryDir vaultDir;
    QVERIFY(vaultDir.isValid());
    VaultIndex index(vaultDir.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());

    auto first = fixtureRow(QStringLiteral("vault:series-1"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    first.realName = QStringLiteral("Cowboy Bebop S01E01.mkv");
    first.path = first.subtreePath + QLatin1Char('/') + first.realName;
    auto second = first;
    second.id = QStringLiteral("vault:series-2");
    second.realName = QStringLiteral("Cowboy Bebop S01E02.mkv");
    second.path = second.subtreePath + QLatin1Char('/') + second.realName;
    second.displayTitle = QStringLiteral("Stray Dog Strut");
    auto third = second;
    third.id = QStringLiteral("vault:series-3");
    third.realName = QStringLiteral("Cowboy Bebop S01E03.mkv");
    third.path = third.subtreePath + QLatin1Char('/') + third.realName;
    third.displayTitle = QStringLiteral("Honky Tonk Women");
    QVERIFY(index.publish({first, second, third}));

    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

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
    const auto row = fixtureRow(QStringLiteral("vault:missing"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    QVERIFY(index.publish({row}));
    ImdbCatalog imdb(vaultDir.filePath(QStringLiteral("missing.sqlite")));
    QVERIFY(!imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);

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

    auto certain = fixtureRow(QStringLiteral("vault:auto-certain"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    certain.progressed = true;
    auto ambiguous = fixtureRow(QStringLiteral("vault:auto-ambiguous"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    auto suppressed = fixtureRow(QStringLiteral("vault:auto-suppressed"), QStringLiteral("Dune"), QStringLiteral("mp4"));
    suppressed.groupKey = suppressed.path;
    suppressed.parsedYear = 2021;
    suppressed.identitySuppressed = true;
    auto away = fixtureRow(QStringLiteral("vault:auto-away"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mp4"));
    away.groupKey = away.path;
    away.away = true;
    auto errored = fixtureRow(QStringLiteral("vault:auto-error"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mov"));
    errored.groupKey = errored.path;
    errored.errorState = QStringLiteral("corrupt");
    QVERIFY(index.publish({certain, ambiguous, suppressed, away, errored}));

    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    QCOMPARE(identifier.autoIdentifyExisting(), 1);

    const auto certainRows = index.rowsForGroup(certain.groupKey);
    QCOMPARE(certainRows.size(), 1);
    QCOMPARE(certainRows.first().identitySource, QStringLiteral("IMDB"));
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
    auto row = fixtureRow(QStringLiteral("vault:roundtrip"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    row.progressed = true;
    QVERIFY(index.publish({row}));
    ImdbCatalog imdb(m_imdbDunePath);
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    const auto match = identifier.matchGroup(row.groupKey);
    QVERIFY(match.adopted);
    QVERIFY(identifier.applyGroup(row.groupKey, match));
    QVERIFY(identifier.unidentifyGroup(row.groupKey));

    const auto rows = index.rowsForRoot(QStringLiteral("D:/vault"));
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.first().id, row.id);
    QCOMPARE(rows.first().progressed, true);
    QVERIFY(rows.first().identitySource.isEmpty());
    QCOMPARE(rows.first().displayTitle, row.displayTitle);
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

    auto adopted = fixtureRow(QStringLiteral("vault:state-adopted"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    auto ambiguous = fixtureRow(QStringLiteral("vault:state-ambiguous"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    auto none = fixtureRow(QStringLiteral("vault:state-none"),
                           QStringLiteral("Totally Unknown Franchise XYZ"), QStringLiteral("mkv"));

    QVERIFY(index.publish({adopted, ambiguous, none}));

    // one candidate -> adopted, durably (identityState survives past the reversible Match).
    ImdbCatalog imdb(m_imdbDunePath);
    QVERIFY(imdb.ready());
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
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
    const VaultIdentifier::Match ambiguousMatch = identifier.matchGroup(ambiguous.groupKey);
    QVERIFY(!ambiguousMatch.adopted);
    QCOMPARE(ambiguousMatch.candidateCount, 2);
    QVERIFY(identifier.recordAmbiguous(ambiguous.groupKey, ambiguousMatch.candidateCount));
    const VaultIndex::FileRow ambiguousRow = index.rowsForGroup(ambiguous.groupKey).first();
    QCOMPARE(ambiguousRow.identityState, QStringLiteral("ambiguous"));
    QCOMPARE(ambiguousRow.identityCandidateCount, 2);
    QVERIFY(ambiguousRow.identityId.isEmpty()); // still filename-honest, never silently merged

    // suppression round-trip: Un-identify clears identityId but records "suppressed" (never
    // reverts to "ambiguous"/"none" — the user's explicit choice is itself the durable fact).
    QVERIFY(identifier.unidentifyGroup(adopted.groupKey));
    QCOMPARE(index.rowsForGroup(adopted.groupKey).first().identityState, QStringLiteral("suppressed"));
}

void VaultIdentifierTest::archivesStayOutsideVaultMatching_data()
{
    QTest::addColumn<QString>("title");
    QTest::addColumn<QString>("expected");
    QTest::newRow("my-hero-academia") << QStringLiteral("My Hero Academia") << QStringLiteral("mal:75989");
    QTest::newRow("kingdom") << QStringLiteral("Kingdom") << QStringLiteral("mal:16765");
    QTest::newRow("monster") << QStringLiteral("Monster") << QStringLiteral("mal:1");
    QTest::newRow("tv-only") << QStringLiteral("TV Only") << QString();
}

void VaultIdentifierTest::archivesStayOutsideVaultMatching()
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
    QCOMPARE(match.queryOutcome, VaultIdentifier::QueryOutcome::Unavailable);
    QVERIFY(match.candidateIds.isEmpty());
    QVERIFY(!match.adopted);
    QVERIFY(!identifier.shouldAutoIdentify({row}));
}

void VaultIdentifierTest::archiveManualChoicePreservesExistingFiles()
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
        QCOMPARE(proposal.queryOutcome, VaultIdentifier::QueryOutcome::Unavailable);
        QVERIFY(proposal.candidateIds.isEmpty());
        QVERIFY(!proposal.adopted);
    }
    VaultIdentifier::Match choice;
    choice.adopted = true;
    choice.source = QStringLiteral("MAL");
    choice.sourceId = QStringLiteral("mal:13");
    choice.title = QStringLiteral("One Piece");
    choice.type = QStringLiteral("Manga");
    for (const auto& row : {color, digital}) {
        QVERIFY(!identifier.identifyGroupWith(row.groupKey, choice));
        const auto persisted = index.rowsForGroup(row.groupKey);
        QCOMPARE(persisted.size(), 1);
        QVERIFY(persisted.first().identityId.isEmpty());
        QCOMPARE(persisted.first().id, row.id);
        QCOMPARE(persisted.first().path, row.path);
        QCOMPARE(persisted.first().groupTitle, row.groupTitle);
        QCOMPARE(persisted.first().progressed, row.progressed);
        QCOMPARE(persisted.first().coverRef, row.coverRef);
    }
    QCOMPARE(index.groupsForKind(QStringLiteral("comic")).size(), 2);
}

void VaultIdentifierTest::comicsCatalogueDoesNotQualifyForVault()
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
    QCOMPARE(comics.exactMatches(QStringLiteral("The Walking Dead")).size(), 3);
    QVERIFY(match.candidateIds.isEmpty());
    QCOMPARE(match.candidateCount, 0);
    QVERIFY(!match.adopted);
    QVERIFY(!identifier.recordAmbiguous(row.groupKey, match.candidateCount));
    QVERIFY(!identifier.shouldAutoIdentify(index.rowsForGroup(row.groupKey)));
    QVERIFY(index.rowsForGroup(row.groupKey).first().identityState.isEmpty());
    QCOMPARE(index.rowsForGroup(row.groupKey).first().errorState, row.errorState);
}

void VaultIdentifierTest::emptyCacheSettlesDespiteUnrelatedRequests()
{
    QTemporaryDir dir;
    DeferredImdbCatalogue nam;
    ImdbCatalog imdb(QString{});
    const QUrl endpoint(QStringLiteral("http://127.0.0.1:1"));
    const auto key = imdb.remoteQueryKey(QStringLiteral("matchByTitle"), {QStringLiteral("cowboy bebop"), 0});
    const QString revision(64, QLatin1Char('a'));
    const QString cachePath = dir.filePath(QStringLiteral("imdb-cache.json"));
    QFile cache(cachePath);
    QVERIFY(cache.open(QIODevice::WriteOnly));
    const QJsonObject entry{{"method", "matchByTitle"}, {"revision", revision},
        {"fetchedAt", QDateTime::currentDateTimeUtc().toString(Qt::ISODate)}, {"result", QJsonArray{}}};
    const QJsonObject payload{{"apiVersion", 1}, {"dataset", "imdb"}, {"endpoint", endpoint.toString()},
        {"revision", revision}, {"entries", QJsonObject{{key, entry}}}};
    QVERIFY(cache.write(QJsonDocument(payload).toJson()) > 0);
    cache.close();
    imdb.configureRemote(&nam, endpoint, cachePath);
    imdb.matchByTitle(QStringLiteral("Unrelated Pending Request"));
    QVERIFY(imdb.remoteWaiting());

    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    const auto row = fixtureRow(QStringLiteral("vault:local-cowboy"), QStringLiteral("Cowboy Bebop"), QStringLiteral("mkv"));
    QVERIFY(index.upsert(row));
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    const auto match = identifier.matchGroup(row.groupKey);
    QCOMPARE(match.queryOutcome, VaultIdentifier::QueryOutcome::Empty);
    QVERIFY(!match.adopted);
    QVERIFY(imdb.remoteWaiting());

    // The same cache works without a network manager, but an uncached key stays unavailable.
    imdb.configureRemote(nullptr, endpoint, cachePath);
    QCOMPARE(identifier.matchGroup(row.groupKey).queryOutcome, VaultIdentifier::QueryOutcome::Empty);
    const auto uncached = fixtureRow(QStringLiteral("vault:uncached-kingdom"), QStringLiteral("Kingdom"), QStringLiteral("mkv"));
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
    auto row = fixtureRow(QStringLiteral("vault:late-id"), QStringLiteral("Dune"), QStringLiteral("mkv"));
    row.parsedYear = 1984;
    row.progressed = true;
    QVERIFY(index.upsert(row));
    ImdbCatalog imdb(m_imdbDunePath);
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    const auto late = identifier.matchGroup(row.groupKey);
    QVERIFY(late.adopted);

    auto manual = late;
    manual.sourceId = QStringLiteral("imdb:tt0000002");
    manual.type = QStringLiteral("series");
    QVERIFY(!identifier.identifyGroupWith(row.groupKey, manual));
    manual.type = QStringLiteral("movie");
    manual.year = 2021;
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
    DeferredImdbCatalogue network;
    ImdbCatalog imdb(QString{});
    imdb.configureRemote(&network, QUrl(QStringLiteral("http://127.0.0.1:1")));
    VaultIndex index(dir.filePath(QStringLiteral("index.sqlite")));
    const auto kingdom = fixtureRow(QStringLiteral("vault:kingdom"), QStringLiteral("Kingdom"), QStringLiteral("mkv"));
    const auto monster = fixtureRow(QStringLiteral("vault:monster"), QStringLiteral("Monster"), QStringLiteral("mkv"));
    const auto failure = fixtureRow(QStringLiteral("vault:error"), QStringLiteral("Error"), QStringLiteral("mkv"));
    QVERIFY(index.upsertMany({kingdom, monster, failure}));
    VaultIdentifier identifier(&index, nullptr, nullptr, &imdb);
    for (const auto& row : {kingdom, monster, failure}) {
        QCOMPARE(identifier.matchGroup(row.groupKey).queryOutcome, VaultIdentifier::QueryOutcome::Pending);
        QVERIFY(!identifier.shouldAutoIdentify(index.rowsForGroup(row.groupKey)));
        QCOMPARE(index.rowsForGroup(row.groupKey).first().id, row.id);
    }
    QTRY_COMPARE(network.pending.size(), 3);
    QVERIFY(identifier.unidentifyGroup(monster.groupKey));
    network.pending.value(QStringLiteral("monster"))->complete();
    network.pending.value(QStringLiteral("error"))->complete();
    network.pending.value(QStringLiteral("kingdom"))->complete();

    QTRY_COMPARE(index.rowsForGroup(kingdom.groupKey).first().identityId, QStringLiteral("imdb:tt0016765"));
    QVERIFY(index.rowsForGroup(monster.groupKey).first().identityId.isEmpty());
    QVERIFY(index.rowsForGroup(monster.groupKey).first().identitySuppressed);
    QCOMPARE(index.rowsForGroup(monster.groupKey).first().id, monster.id);
    QCOMPARE(identifier.matchGroup(failure.groupKey).queryOutcome, VaultIdentifier::QueryOutcome::Failed);
    QVERIFY(index.rowsForGroup(failure.groupKey).first().identityId.isEmpty());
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
