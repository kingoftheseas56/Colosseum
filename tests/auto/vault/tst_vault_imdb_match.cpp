#include <QtTest>

#include "engine/ImdbCatalog.h"

#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>

namespace {

bool execSql(QSqlQuery& query, const QString& sql)
{
    query.prepare(sql);
    return query.exec();
}

bool buildFixture(const QString& path, bool withNormalizedColumn)
{
    const QString connection = QStringLiteral("vault_imdb_fixture_writer");
    {
        QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        db.setDatabaseName(path);
        if (!db.open())
            return false;
        QSqlQuery q(db);
        const QString normColumn = withNormalizedColumn
            ? QStringLiteral("norm_title TEXT NOT NULL, ")
            : QString();
        if (!execSql(q, QStringLiteral(
                "CREATE TABLE title ("
                "tt TEXT PRIMARY KEY, type TEXT, title TEXT, %1"
                "year INTEGER, endYear INTEGER, runtimeMin INTEGER, genres TEXT, "
                "rating REAL, votes INTEGER, episodes INTEGER, origLang TEXT, isAnime INTEGER)"
                ).arg(normColumn)))
            return false;

        const QString insertSql = withNormalizedColumn
            ? QStringLiteral(
                "INSERT INTO title VALUES "
                "('tt0000001','movie','The Matrix','matrix',1999,0,136,'[\"Action\",\"Sci-Fi\"]',8.7,9000,0,'en',0),"
                "('tt0000002','movie','Matrix','matrix',2003,0,120,'[\"Action\"]',7.1,4000,0,'en',0),"
                "('tt0000003','series','Cowboy Bebop','cowboy bebop',1998,1999,24,'[\"Animation\"]',8.9,12000,26,'ja',1),"
                "('tt0988824','series','Naruto: Shippuden','naruto shippuden',2007,2017,24,'[]',8.7,9000,500,'ja',1),"
                "('tt0988982','movie','Naruto Shippûden: The Movie','naruto shipp den the movie',2007,0,94,'[]',7,2000,0,'ja',1),"
                "('tt1160524','movie','Naruto Shippuden: The Movie - Bonds','naruto shippuden the movie bonds',2008,0,93,'[]',7,2000,0,'ja',1),"
                "('tt1999167','movie','Naruto Shippuden the Movie: Blood Prison','naruto shippuden the movie blood prison',2011,0,108,'[]',7,2000,0,'ja',1),"
                "('tt2290828','movie','Road to Ninja: Naruto the Movie','road to ninja naruto the movie',2012,0,109,'[]',7,4000,0,'ja',1),"
                "('tt0760437','series','Ben 10','ben 10',2005,2008,22,'[]',7,4000,49,'en',0),"
                "('tt6148376','series','Ben 10','ben 10',2016,2021,11,'[]',3,2000,169,'en',0)"
              )
            : QStringLiteral(
                "INSERT INTO title VALUES "
                "('tt0000099','movie','The Matrix',1999,0,136,'[]',8.7,9000,0,'en',0)"
              );
        if (!execSql(q, insertSql))
            return false;
        if (withNormalizedColumn
            && (!execSql(q, QStringLiteral("CREATE TABLE title_alias (tt TEXT, norm_title TEXT, title TEXT)"))
                || !execSql(q, QStringLiteral(
                    "INSERT INTO title_alias VALUES "
                    "('tt0988824','naruto hurricane chronicles','Naruto Hurricane Chronicles'),"
                    "('tt0760437','ben 10','Ben 10'),('tt6148376','ben 10','Ben 10')"))))
            return false;
        db.close();
    }
    QSqlDatabase::removeDatabase(connection);
    return true;
}

QString idAt(const QVariantList& rows, int index)
{
    return rows.at(index).toMap().value(QStringLiteral("tt")).toString();
}

} // namespace

class VaultImdbMatchTest final : public QObject {
    Q_OBJECT

private slots:
    void initTestCase();
    void normalizedPunctuationMatches();
    void prefixSearchRanksCandidates();
    void twoCandidatesStayAmbiguous();
    void yearNarrowsAmbiguity();
    void synopsisIsHonestAndFactsArePresent();
    void legacySchemaDoesNotMatch();
    void missingDatabaseIsSafe();
    void manualVideoSuggestionsUseFullTitleAndSubtitle();
    void manualVideoSuggestionsRetainDistinctBen10Identities();
    void manualVideoSuggestionsUseExistingRemoteReads();

private:
    QTemporaryDir m_dir;
    QString m_dbPath;
};

void VaultImdbMatchTest::initTestCase()
{
    QVERIFY(m_dir.isValid());
    m_dbPath = m_dir.filePath(QStringLiteral("imdb.sqlite"));
    QVERIFY(buildFixture(m_dbPath, true));
}

void VaultImdbMatchTest::normalizedPunctuationMatches()
{
    ImdbCatalog catalog(m_dbPath);
    QVERIFY(catalog.ready());
    const QVariantList rows = catalog.matchByTitle(QStringLiteral("Cowboy.Bebop"));
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0000003"));
    QCOMPARE(rows.at(0).toMap().value(QStringLiteral("isAnime")).toBool(), true);
}

void VaultImdbMatchTest::prefixSearchRanksCandidates()
{
    ImdbCatalog catalog(m_dbPath);
    QVERIFY(catalog.ready());
    const QVariantList rows = catalog.search(QStringLiteral("matrix"), 10);
    QCOMPARE(rows.size(), 2);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0000002"));
    QCOMPARE(idAt(rows, 1), QStringLiteral("tt0000001"));
}

void VaultImdbMatchTest::twoCandidatesStayAmbiguous()
{
    ImdbCatalog catalog(m_dbPath);
    const QVariantList rows = catalog.matchByTitle(QStringLiteral("The Matrix"));
    QCOMPARE(rows.size(), 2);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0000002"));
    QCOMPARE(idAt(rows, 1), QStringLiteral("tt0000001"));
}

void VaultImdbMatchTest::yearNarrowsAmbiguity()
{
    ImdbCatalog catalog(m_dbPath);
    const QVariantList rows = catalog.matchByTitle(QStringLiteral("The.Matrix"), 1999);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0000001"));
    QCOMPARE(rows.at(0).toMap().value(QStringLiteral("rating")).toDouble(), 8.7);
}

void VaultImdbMatchTest::synopsisIsHonestAndFactsArePresent()
{
    ImdbCatalog catalog(m_dbPath);
    const QVariantMap row = catalog.matchByTitle(QStringLiteral("The Matrix"), 1999)
                                .at(0).toMap();
    QVERIFY(row.contains(QStringLiteral("synopsis")));
    QVERIFY(row.value(QStringLiteral("synopsis")).toString().isEmpty());
    QCOMPARE(row.value(QStringLiteral("votes")).toInt(), 9000);
    QCOMPARE(row.value(QStringLiteral("type")).toString(), QStringLiteral("movie"));
}

void VaultImdbMatchTest::legacySchemaDoesNotMatch()
{
    const QString legacyPath = m_dir.filePath(QStringLiteral("legacy.sqlite"));
    QVERIFY(buildFixture(legacyPath, false));
    ImdbCatalog catalog(legacyPath);
    QVERIFY(catalog.ready());
    QVERIFY(catalog.matchByTitle(QStringLiteral("The Matrix")).isEmpty());
}

void VaultImdbMatchTest::missingDatabaseIsSafe()
{
    ImdbCatalog catalog(m_dir.filePath(QStringLiteral("missing.sqlite")));
    QVERIFY(!catalog.ready());
    QVERIFY(catalog.matchByTitle(QStringLiteral("The Matrix")).isEmpty());
}

void VaultImdbMatchTest::manualVideoSuggestionsUseFullTitleAndSubtitle()
{
    ImdbCatalog catalog(m_dbPath);
    const auto suggest = [&](const QString& query, const QVariantMap& evidence) {
        return catalog.vaultIdentitySuggestions(query, evidence).value(QStringLiteral("rows")).toList();
    };
    const QVariantMap show{{QStringLiteral("type"), QStringLiteral("series")}};
    const QVariantMap film{{QStringLiteral("type"), QStringLiteral("movie")}};
    QVariantList rows = suggest(QStringLiteral("Naruto Shippuuden"), show);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0988824"));

    rows = suggest(QStringLiteral("Naruto Shippuuden Movie 1"), film);
    QVERIFY(!rows.isEmpty());
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0988982"));
    rows = suggest(QStringLiteral("Naruto Shippuuden Movie 2 - Bonds"), film);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt1160524"));
    rows = suggest(QStringLiteral("Naruto Shippuuden Movie 6 - Road to Ninja"), film);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt2290828"));
    rows = suggest(QStringLiteral("Naruto Shippuuden Movie 5 - Blood Prison"), film);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt1999167"));
    QVERIFY(suggest(QStringLiteral("Naruto Shippuuden Movie 6 - Lost Collector Edition"), film).isEmpty());

    QVariantMap wrongYear = film;
    wrongYear.insert(QStringLiteral("year"), 2011);
    QVERIFY(suggest(QStringLiteral("Naruto Shippuuden Movie 6 - Road to Ninja"), wrongYear).isEmpty());

    QVariantMap episode = show;
    episode.insert(QStringLiteral("folderTitle"), QStringLiteral("Naruto Hurricane Chronicles"));
    rows = suggest(QStringLiteral("S01E01 - Homecoming"), episode);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt0988824"));
}

void VaultImdbMatchTest::manualVideoSuggestionsRetainDistinctBen10Identities()
{
    ImdbCatalog catalog(m_dbPath);
    const auto result = catalog.vaultIdentitySuggestions(QStringLiteral("Ben 10"),
        {{QStringLiteral("type"), QStringLiteral("series")}});
    const QVariantList rows = result.value(QStringLiteral("rows")).toList();
    QCOMPARE(rows.size(), 2);
    const QSet<QString> ids{idAt(rows, 0), idAt(rows, 1)};
    const QSet<QString> expected{QStringLiteral("tt0760437"), QStringLiteral("tt6148376")};
    QCOMPARE(ids, expected);
    const auto narrowed = catalog.vaultIdentitySuggestions(QStringLiteral("Ben 10"),
        {{QStringLiteral("type"), QStringLiteral("series")}, {QStringLiteral("year"), 2016}});
    QCOMPARE(narrowed.value(QStringLiteral("rows")).toList().size(), 1);
    QCOMPARE(idAt(narrowed.value(QStringLiteral("rows")).toList(), 0), QStringLiteral("tt6148376"));
}

void VaultImdbMatchTest::manualVideoSuggestionsUseExistingRemoteReads()
{
    ImdbCatalog catalog(QString{});
    QStringList queries;
    catalog.setRemoteReaderForTest([&](const QString& method, const QVariantList& args) -> QVariant {
        queries.append(method + QLatin1Char(':') + args.first().toString());
        if (method == QLatin1String("search") && args.first() == QStringLiteral("road to ninja"))
            return QVariantList{QVariantMap{{QStringLiteral("tt"), QStringLiteral("tt2290828")},
                {QStringLiteral("type"), QStringLiteral("movie")}, {QStringLiteral("year"), 2012},
                {QStringLiteral("title"), QStringLiteral("Road to Ninja: Naruto the Movie")}}};
        return QVariantList{};
    });
    const auto result = catalog.vaultIdentitySuggestions(
        QStringLiteral("Naruto Shippuuden Movie 6 - Road to Ninja"),
        {{QStringLiteral("type"), QStringLiteral("movie")}});
    const auto rows = result.value(QStringLiteral("rows")).toList();
    QCOMPARE(rows.size(), 1);
    QCOMPARE(idAt(rows, 0), QStringLiteral("tt2290828"));
    QCOMPARE(queries.size(), 3);
    QVERIFY(queries.first().startsWith(QLatin1String("matchByTitle:")));
    QVERIFY(queries.contains(QStringLiteral("search:road to ninja")));
}

QTEST_MAIN(VaultImdbMatchTest)
#include "tst_vault_imdb_match.moc"
