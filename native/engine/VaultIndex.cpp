#include "VaultIndex.h"

#include "VaultInterpretation.h"
#include "VaultKit.h" // CancellationToken

#include <QFutureWatcher>
#include <QHash>
#include <QMutex>
#include <QMutexLocker>
#include <QPromise>
#include <QSet>
#include <QSqlError>
#include <QSqlQuery>
#include <QThreadPool>
#include <QUrl>
#include <QVariant>
#include <QVariantMap>

namespace {
// Vault schema v5 adds identityState/identityCandidateCount (browse-face execution plan Slice 2:
// a durable "Vault isn't sure" fact). A DB stamped higher than this was created by a newer owner
// and is refused rather than downgraded.
inline constexpr int kVaultSchemaVersion = 8; // v8: factual embedded book title and adopted video type

bool execSchemaSql(QSqlDatabase& db, const QString& sql)
{
    QSqlQuery q(db);
    return q.exec(sql);
}

int readUserVersion(QSqlDatabase& db, bool* ok)
{
    QSqlQuery q(db);
    if (!q.exec(QStringLiteral("PRAGMA user_version")) || !q.next()) {
        *ok = false;
        return -1;
    }
    *ok = true;
    return q.value(0).toInt();
}

QSet<QString> tableColumns(QSqlDatabase& db, bool* ok)
{
    QSet<QString> out;
    QSqlQuery q(db);
    if (!q.exec(QStringLiteral("PRAGMA table_info(files)"))) {
        *ok = false;
        return out;
    }
    while (q.next())
        out.insert(q.value(1).toString());
    *ok = true;
    return out;
}

// Durable enrichment facts from the current index, keyed by id, with the identity tuple they were
// derived from. publish() carries them forward only when (size,mtimeMs) still match.
struct DurableFacts
{
    qint64 size = 0;
    qint64 mtimeMs = 0;
    bool progressed = false;
    QString verdict;
    QString detail;
    QString errorState;
    QString errorDetail;
    QString displayTitle;
    QString author;
    QString format;
    QString coverRef;
    QString synopsis;
    QString metadataSource;
    QString embeddedTitle;
    QString groupKey, subtreePath, groupTitle, subfolder, sortKey;
    QString identityType;
    QString identityId;
    QString identityTitle;
    QString identitySource;
    QString identitySynopsis;
    QString identityCoverUrl;
    QString identityWorld;
    int identityYear = 0;
    bool identitySuppressed = false;
    QString identityState;
    int identityCandidateCount = 0;
    double identityRating = 0;
    QString identityGenres;
    int pages = -1;
    double durationSec = -1;
};

bool loadDurableFacts(QSqlDatabase& db, QHash<QString, DurableFacts>* out,
                      const QStringList& ids = {})
{
    out->clear();
    QSqlQuery q(db);
    QString sql = QStringLiteral(
            "SELECT id, size, mtimeMs, progressed, admissionVerdict, admissionDetail, "
            "       errorState, errorDetail, displayTitle, author, format, coverRef, "
            "       synopsis, metadataSource, identityId, identityTitle, identitySource, "
            "       identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed, embeddedTitle, identityType, "
            "       identityState, identityCandidateCount, identityRating, identityGenres, pages, durationSec, "
            "       groupKey, subtreePath, groupTitle, subfolder, sortKey "
            "FROM files "
            "WHERE (progressed <> 0 OR admissionVerdict <> '' OR errorState <> '' "
            "   OR coverRef <> '' OR author <> '' OR synopsis <> '' OR metadataSource <> '' "
            "   OR identityId <> '' OR identityTitle <> '' OR identitySource <> '' OR identitySuppressed <> 0 OR embeddedTitle <> '' OR identityType <> '' "
            "   OR identityState <> '' OR identityCandidateCount <> 0 OR identityRating <> 0 OR identityGenres <> '' OR pages >= 0 OR durationSec >= 0)");
    if (!ids.isEmpty()) {
        const QStringList placeholders(ids.size(), QStringLiteral("?"));
        sql += QStringLiteral(" AND id IN (") + placeholders.join(QLatin1Char(',')) + QLatin1Char(')');
    }
    if (!q.prepare(sql)) return false;
    for (const QString& id : ids)
        q.addBindValue(id);
    if (!q.exec()) return false;

    while (q.next()) {
        DurableFacts a;
        a.size = q.value(1).toLongLong();
        a.mtimeMs = q.value(2).toLongLong();
        a.progressed = q.value(3).toBool();
        a.verdict = q.value(4).toString();
        a.detail = q.value(5).toString();
        a.errorState = q.value(6).toString();
        a.errorDetail = q.value(7).toString();
        a.displayTitle = q.value(8).toString();
        a.author = q.value(9).toString();
        a.format = q.value(10).toString();
        a.coverRef = q.value(11).toString();
        a.synopsis = q.value(12).toString();
        a.metadataSource = q.value(13).toString();
        a.identityId = q.value(14).toString();
        a.identityTitle = q.value(15).toString();
        a.identitySource = q.value(16).toString();
        a.identitySynopsis = q.value(17).toString();
        a.identityCoverUrl = q.value(18).toString();
        a.identityWorld = q.value(19).toString();
        a.identityYear = q.value(20).toInt();
        a.identitySuppressed = q.value(21).toBool();
        a.embeddedTitle = q.value(22).toString();
        a.identityType = q.value(23).toString();
        a.identityState = q.value(24).toString();
        a.identityCandidateCount = q.value(25).toInt();
        a.identityRating = q.value(26).toDouble();
        a.identityGenres = q.value(27).toString();
        a.pages = q.value(28).toInt();
        a.durationSec = q.value(29).toDouble();
        a.groupKey = q.value(30).toString();
        a.subtreePath = q.value(31).toString();
        a.groupTitle = q.value(32).toString();
        a.subfolder = q.value(33).toString();
        a.sortKey = q.value(34).toString();
        out->insert(q.value(0).toString(), a);
    }
    return true;
}
// A rejected admission verdict is not forever: the probe can fail because a drive was dropping out.
// The first rescan of each app session lets a rejected row be probed again (its verdict is left
// empty, which is what the enricher probes); later rescans in the same session carry the verdict, so
// a genuinely corrupt file is probed once per session, not on every rescan.
bool claimRejectedReprobe(const QString& id)
{
    static QMutex mutex;
    static QSet<QString> claimed;
    QMutexLocker lock(&mutex);
    if (claimed.contains(id)) return false;
    claimed.insert(id);
    return true;
}

void carryUnchangedFacts(VaultIndex::FileRow& row, const QHash<QString, DurableFacts>& durable)
{
    const auto it = durable.constFind(row.id);
    if (it == durable.constEnd() || it->size != row.size || it->mtimeMs != row.mtimeMs)
        return;
    const DurableFacts& prior = it.value();
    if (row.kind == QLatin1String("audio") && VaultInterpretation::hasAudioTagGroup(prior.groupKey)) {
        row.groupKey = prior.groupKey;
        row.subtreePath = prior.subtreePath;
        row.groupTitle = prior.groupTitle;
        row.subfolder = prior.subfolder;
        row.sortKey = prior.sortKey;
    }
    if (row.pages < 0) row.pages = prior.pages;
    if (row.durationSec < 0) row.durationSec = prior.durationSec;
    if (!row.progressed) {
        row.progressed = prior.progressed;
    }
    const bool reprobe = row.admissionVerdict.isEmpty() && prior.verdict.startsWith(QLatin1String("Rejected"))
        && claimRejectedReprobe(row.id);
    if (row.admissionVerdict.isEmpty() && !reprobe) {
        row.admissionVerdict = prior.verdict;
        row.admissionDetail = prior.detail;
    }
    if (row.errorState.isEmpty() && !(reprobe && prior.errorState == QLatin1String("rejected"))) {
        row.errorState = prior.errorState;
        row.errorDetail = prior.errorDetail;
    }
    if (row.coverRef.isEmpty() && row.metadataSource.isEmpty())
        row.coverRef = prior.coverRef;
    if (row.embeddedTitle.isEmpty() && row.metadataSource.isEmpty())
        row.embeddedTitle = prior.embeddedTitle;
    if (row.metadataSource.isEmpty() && !prior.metadataSource.isEmpty()) {
        row.displayTitle = prior.displayTitle;
        row.author = prior.author;
        row.format = prior.format;
        row.coverRef = prior.coverRef;
        row.synopsis = prior.synopsis;
        row.metadataSource = prior.metadataSource;
    }
    if (row.author.isEmpty() && row.metadataSource.isEmpty())
        row.author = prior.author;
    if (row.synopsis.isEmpty() && row.metadataSource.isEmpty())
        row.synopsis = prior.synopsis;
    // A downloaded identity can fill an unmatched row. An exact-file manual
    // match wins, and same-identity rescans retain existing catalogue facts.
    const bool keepPriorMatch = row.identityState == QLatin1String("adopted")
        && (prior.identityState == QLatin1String("manual") || prior.identityId == row.identityId);
    if (!row.identitySuppressed && prior.identitySuppressed) {
        row.identityId.clear();
        row.identityTitle.clear();
        row.identityType.clear();
        row.identitySource.clear();
        row.identitySynopsis.clear();
        row.identityCoverUrl.clear();
        row.identityWorld.clear();
        row.identityYear = 0;
        row.identityRating = 0;
        row.identityGenres.clear();
        row.identityState = prior.identityState;
        row.identityCandidateCount = prior.identityCandidateCount;
        row.identitySuppressed = true;
    } else if (!row.identitySuppressed && (row.identitySource.isEmpty() || keepPriorMatch)
               && !prior.identitySuppressed && !prior.identitySource.isEmpty()) {
        row.identityId = prior.identityId;
        row.identityTitle = prior.identityTitle;
        row.identityType = prior.identityType;
        row.identitySource = prior.identitySource;
        row.identitySynopsis = prior.identitySynopsis;
        row.identityCoverUrl = prior.identityCoverUrl;
        row.identityWorld = prior.identityWorld;
        row.identityYear = prior.identityYear;
        row.identityRating = prior.identityRating;
        row.identityGenres = prior.identityGenres;
        if (keepPriorMatch && !prior.identityState.isEmpty()) {
            row.identityState = prior.identityState;
            row.identityCandidateCount = prior.identityCandidateCount;
        }
    }
    if (row.identityState.isEmpty() && row.identitySource == prior.identitySource) {
        row.identityState = prior.identityState;
        row.identityCandidateCount = prior.identityCandidateCount;
    }
}

} // namespace

VaultIndex::VaultIndex(const QString& dbPath, QObject* parent)
    : QObject(parent)
{
    m_conn = QStringLiteral("vaultindex_%1")
                 .arg(reinterpret_cast<quintptr>(this), 0, 16);
    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), m_conn);
    m_db.setDatabaseName(dbPath);
    if (m_db.open() && !ensureSchema())
        m_db.close(); // a newer-owned or unreadable schema fails closed — isOpen() stays false
    if (m_db.isOpen()) {
        // The shelves make thousands of small reads. The default journal mode checks the
        // disk for a leftover journal before every one of them.
        QSqlQuery pragma(m_db);
        pragma.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
        pragma.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
    }
}

VaultIndex::~VaultIndex()
{
    const QString conn = m_conn;
    if (m_db.isOpen())
        m_db.close();
    m_db = QSqlDatabase(); // drop our handle before removing the connection
    QSqlDatabase::removeDatabase(conn);
}

bool VaultIndex::isOpen() const
{
    return m_db.isOpen() && !m_preparingPersonalPaths;
}

bool VaultIndex::ensureSchema()
{
    if (!m_db.isOpen())
        return false;

    bool versionOk = false;
    const int version = readUserVersion(m_db, &versionOk);
    if (!versionOk || version < 0 || version > kVaultSchemaVersion)
        return false; // never downgrade a DB created by a newer owner

    if (!m_db.transaction())
        return false;

    auto rollback = [this]() {
        m_db.rollback();
        return false;
    };

    // Fresh DBs get the v1 admission + v2 resilience + v3 metadata + v4 identity columns inline; legacy DBs (below) get them
    // via ALTER. The original column set/order is preserved so existing queries keep working.
    if (!execSchemaSql(m_db, QStringLiteral(
            "CREATE TABLE IF NOT EXISTS files ("
            " id TEXT PRIMARY KEY,"
            " rootPath TEXT, subtreePath TEXT, groupKey TEXT, groupTitle TEXT,"
            " kind TEXT, path TEXT, displayTitle TEXT, realName TEXT, subfolder TEXT,"
            " sortKey TEXT, size INTEGER, mtimeMs INTEGER,"
            " pages INTEGER, durationSec REAL, author TEXT, format TEXT,"
            " progressed INTEGER DEFAULT 0, coverRef TEXT,"
            " away INTEGER NOT NULL DEFAULT 0,"
            " errorState TEXT NOT NULL DEFAULT '',"
            " errorDetail TEXT NOT NULL DEFAULT '',"
            " admissionVerdict TEXT NOT NULL DEFAULT '',"
            " admissionDetail TEXT NOT NULL DEFAULT '',"
            " synopsis TEXT NOT NULL DEFAULT '',"
            " metadataSource TEXT NOT NULL DEFAULT '',"
            " identityId TEXT NOT NULL DEFAULT '',"
            " identityTitle TEXT NOT NULL DEFAULT '',"
            " identitySource TEXT NOT NULL DEFAULT '',"
            " identitySynopsis TEXT NOT NULL DEFAULT '',"
            " identityCoverUrl TEXT NOT NULL DEFAULT '',"
            " identityWorld TEXT NOT NULL DEFAULT '',"
            " identityYear INTEGER NOT NULL DEFAULT 0,"
            " identitySuppressed INTEGER NOT NULL DEFAULT 0,"
            " identityState TEXT NOT NULL DEFAULT '',"
            " identityCandidateCount INTEGER NOT NULL DEFAULT 0)")))
        return rollback();

    bool columnsOk = false;
    const QSet<QString> columns = tableColumns(m_db, &columnsOk);
    if (!columnsOk)
        return rollback();

    // A v0 DB predates admission; v1 has admission but predates resilience; v2 has everything.
    // Add missing columns monotonically, never dropping or rewriting user rows.
    if (version == 0 && !columns.contains(QStringLiteral("admissionVerdict"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN admissionVerdict TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (version == 0 && !columns.contains(QStringLiteral("admissionDetail"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN admissionDetail TEXT NOT NULL DEFAULT ''")))
        return rollback();

    const QSet<QString> afterAdmission = tableColumns(m_db, &columnsOk);
    if (!columnsOk)
        return rollback();
    if (!afterAdmission.contains(QStringLiteral("away"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN away INTEGER NOT NULL DEFAULT 0")))
        return rollback();
    if (!afterAdmission.contains(QStringLiteral("errorState"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN errorState TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterAdmission.contains(QStringLiteral("errorDetail"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN errorDetail TEXT NOT NULL DEFAULT ''")))
        return rollback();

    const QSet<QString> afterResilience = tableColumns(m_db, &columnsOk);
    if (!columnsOk)
        return rollback();
    if (!afterResilience.contains(QStringLiteral("synopsis"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN synopsis TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterResilience.contains(QStringLiteral("metadataSource"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN metadataSource TEXT NOT NULL DEFAULT ''")))
        return rollback();

    const QSet<QString> afterMetadata = tableColumns(m_db, &columnsOk);
    if (!columnsOk)
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityId"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityId TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityTitle"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityTitle TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identitySource"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identitySource TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identitySynopsis"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identitySynopsis TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityCoverUrl"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityCoverUrl TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityWorld"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityWorld TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityYear"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityYear INTEGER NOT NULL DEFAULT 0")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identitySuppressed"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identitySuppressed INTEGER NOT NULL DEFAULT 0")))
        return rollback();

    // v4 -> v5: identityState/identityCandidateCount (browse-face execution plan Slice 2).
    if (!afterMetadata.contains(QStringLiteral("identityState"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityState TEXT NOT NULL DEFAULT ''")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityCandidateCount"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityCandidateCount INTEGER NOT NULL DEFAULT 0")))
        return rollback();

    // v5 -> v6: parsedYear (vault ux uplift S16 — the census's own year find, carried so the
    // identifier can match a remade title against the catalogue's year filter).
    if (!afterMetadata.contains(QStringLiteral("parsedYear"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN parsedYear INTEGER NOT NULL DEFAULT 0")))
        return rollback();

    // v6 -> v7: identityRating/identityGenres (phase-4 G1 ruling, 2026-08-25 — the adopted
    // IMDb identity's rating + genres, identity facts surfaced on the detail sheet).
    if (!afterMetadata.contains(QStringLiteral("identityRating"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityRating REAL NOT NULL DEFAULT 0")))
        return rollback();
    if (!afterMetadata.contains(QStringLiteral("identityGenres"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityGenres TEXT NOT NULL DEFAULT ''")))
        return rollback();

    // v7 -> v8: actual embedded title evidence. Legacy EPUB provenance must not
    // manufacture a title from the older display/filename fallback.
    if (!afterMetadata.contains(QStringLiteral("embeddedTitle"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN embeddedTitle TEXT NOT NULL DEFAULT ''")))
        return rollback();

    if (!afterMetadata.contains(QStringLiteral("identityType"))
        && !execSchemaSql(m_db, QStringLiteral(
            "ALTER TABLE files ADD COLUMN identityType TEXT NOT NULL DEFAULT ''")))
        return rollback();

    const QSet<QString> finalColumns = tableColumns(m_db, &columnsOk);
    if (!columnsOk
        || !finalColumns.contains(QStringLiteral("admissionVerdict"))
        || !finalColumns.contains(QStringLiteral("admissionDetail"))
        || !finalColumns.contains(QStringLiteral("away"))
        || !finalColumns.contains(QStringLiteral("errorState"))
        || !finalColumns.contains(QStringLiteral("errorDetail"))
        || !finalColumns.contains(QStringLiteral("synopsis"))
        || !finalColumns.contains(QStringLiteral("metadataSource"))
        || !finalColumns.contains(QStringLiteral("identityId"))
        || !finalColumns.contains(QStringLiteral("identityTitle"))
        || !finalColumns.contains(QStringLiteral("identitySource"))
        || !finalColumns.contains(QStringLiteral("identitySynopsis"))
        || !finalColumns.contains(QStringLiteral("identityCoverUrl"))
        || !finalColumns.contains(QStringLiteral("identityWorld"))
        || !finalColumns.contains(QStringLiteral("identityYear"))
        || !finalColumns.contains(QStringLiteral("identitySuppressed"))
        || !finalColumns.contains(QStringLiteral("identityState"))
        || !finalColumns.contains(QStringLiteral("identityCandidateCount"))
        || !finalColumns.contains(QStringLiteral("parsedYear"))
        || !finalColumns.contains(QStringLiteral("identityRating"))
        || !finalColumns.contains(QStringLiteral("identityGenres"))
        || !finalColumns.contains(QStringLiteral("embeddedTitle"))
        || !finalColumns.contains(QStringLiteral("identityType")))
        return rollback();

    if (!execSchemaSql(m_db, QStringLiteral(
            "CREATE INDEX IF NOT EXISTS idx_files_kind ON files(kind)")))
        return rollback();
    if (!execSchemaSql(m_db, QStringLiteral(
            "CREATE INDEX IF NOT EXISTS idx_files_subtree ON files(subtreePath)")))
        return rollback();

    if (!execSchemaSql(m_db, QStringLiteral(
            "CREATE INDEX IF NOT EXISTS idx_files_group_sort ON files(groupKey, sortKey)")))
        return rollback();

    if (!execSchemaSql(m_db, QStringLiteral(
            "CREATE TABLE IF NOT EXISTS scanVolumes (rootPath TEXT PRIMARY KEY, volume TEXT NOT NULL)"))
        || !execSchemaSql(m_db, QStringLiteral(
            "CREATE TABLE IF NOT EXISTS scanUnverifiedAdditions (rootPath TEXT NOT NULL, "
            "id TEXT NOT NULL, PRIMARY KEY(rootPath,id))")))
        return rollback();

    QSqlQuery stamp(m_db);
    if (!stamp.exec(QStringLiteral("PRAGMA user_version = %1").arg(kVaultSchemaVersion)))
        return rollback();

    return m_db.commit();
}

QString VaultIndex::naturalSortKey(const QString& s)
{
    // Zero-pad each run of digits to a fixed width so a plain lexicographic
    // compare orders numerically; lowercase everything else for case-insensitive
    // order. Width 12 covers realistic volume/episode/byte counts.
    static const int kWidth = 12;
    QString out;
    out.reserve(s.size() + 16);
    int i = 0;
    const int n = s.size();
    while (i < n) {
        if (s.at(i).isDigit()) {
            int j = i;
            while (j < n && s.at(j).isDigit())
                ++j;
            const int len = j - i;
            if (len < kWidth)
                out += QString(kWidth - len, QLatin1Char('0'));
            out += s.mid(i, len);
            i = j;
        } else {
            out += s.at(i).toLower();
            ++i;
        }
    }
    return out;
}

bool VaultIndex::insertRow(const FileRow& row)
{
    QSqlQuery q(m_db);
    return prepareRowInsert(q) && insertRow(q, row);
}

bool VaultIndex::prepareRowInsert(QSqlQuery& q)
{
    return q.prepare(QStringLiteral(
        "INSERT OR REPLACE INTO files ("
        "id, rootPath, subtreePath, groupKey, groupTitle, kind, path, "
        "displayTitle, realName, subfolder, sortKey, size, mtimeMs, pages, "
        "durationSec, author, format, progressed, coverRef, away, errorState, errorDetail, "
        "admissionVerdict, admissionDetail, synopsis, metadataSource, identityId, identityTitle, "
        "identitySource, identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed, "
        "identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        ") VALUES ("
        ":id, :rootPath, :subtreePath, :groupKey, :groupTitle, :kind, :path, "
        ":displayTitle, :realName, :subfolder, :sortKey, :size, :mtimeMs, :pages, "
        ":durationSec, :author, :format, :progressed, :coverRef, :away, :errorState, :errorDetail, "
        ":admissionVerdict, :admissionDetail, :synopsis, :metadataSource, :identityId, :identityTitle, "
        ":identitySource, :identitySynopsis, :identityCoverUrl, :identityWorld, :identityYear, :identitySuppressed, "
        ":identityState, :identityCandidateCount, :parsedYear, :identityRating, :identityGenres, :embeddedTitle, :identityType)"));
}

bool VaultIndex::insertRow(QSqlQuery& q, const FileRow& row)
{
    if (m_personalPaths.excludes(row.path))
        return true;

    q.bindValue(QStringLiteral(":id"), row.id);
    q.bindValue(QStringLiteral(":rootPath"), row.rootPath);
    q.bindValue(QStringLiteral(":subtreePath"), row.subtreePath);
    q.bindValue(QStringLiteral(":groupKey"), row.groupKey);
    q.bindValue(QStringLiteral(":groupTitle"), row.groupTitle);
    q.bindValue(QStringLiteral(":kind"), row.kind);
    q.bindValue(QStringLiteral(":path"), row.path);
    q.bindValue(QStringLiteral(":displayTitle"), row.displayTitle);
    q.bindValue(QStringLiteral(":realName"), row.realName);
    q.bindValue(QStringLiteral(":subfolder"), row.subfolder);
    q.bindValue(QStringLiteral(":sortKey"),
                row.sortKey.isEmpty() ? naturalSortKey(row.realName) : row.sortKey);
    q.bindValue(QStringLiteral(":size"), row.size);
    q.bindValue(QStringLiteral(":mtimeMs"), row.mtimeMs);
    q.bindValue(QStringLiteral(":pages"), row.pages);
    q.bindValue(QStringLiteral(":durationSec"), row.durationSec);
    q.bindValue(QStringLiteral(":author"), row.author);
    q.bindValue(QStringLiteral(":format"), row.format);
    q.bindValue(QStringLiteral(":synopsis"), row.synopsis);
    q.bindValue(QStringLiteral(":metadataSource"), row.metadataSource);
    q.bindValue(QStringLiteral(":embeddedTitle"), row.embeddedTitle);
    q.bindValue(QStringLiteral(":identityType"), row.identityType);
    q.bindValue(QStringLiteral(":identityId"), row.identityId);
    q.bindValue(QStringLiteral(":identityTitle"), row.identityTitle);
    q.bindValue(QStringLiteral(":identitySource"), row.identitySource);
    q.bindValue(QStringLiteral(":identitySynopsis"), row.identitySynopsis);
    q.bindValue(QStringLiteral(":identityCoverUrl"), row.identityCoverUrl);
    q.bindValue(QStringLiteral(":identityWorld"), row.identityWorld);
    q.bindValue(QStringLiteral(":identityYear"), row.identityYear);
    q.bindValue(QStringLiteral(":identitySuppressed"), row.identitySuppressed ? 1 : 0);
    q.bindValue(QStringLiteral(":identityState"), row.identityState);
    q.bindValue(QStringLiteral(":identityCandidateCount"), row.identityCandidateCount);
    q.bindValue(QStringLiteral(":parsedYear"), row.parsedYear);
    q.bindValue(QStringLiteral(":identityRating"), row.identityRating);
    q.bindValue(QStringLiteral(":identityGenres"), row.identityGenres);
    q.bindValue(QStringLiteral(":progressed"), row.progressed ? 1 : 0);
    const bool privateCover = row.kind == QLatin1String("video")
        && !m_personalPaths.isEmpty() && !row.coverRef.isEmpty()
        && m_personalPaths.excludes(QUrl(row.coverRef).toLocalFile());
    q.bindValue(QStringLiteral(":coverRef"), privateCover ? QString() : row.coverRef);
    q.bindValue(QStringLiteral(":away"), row.away ? 1 : 0);
    q.bindValue(QStringLiteral(":errorState"), row.errorState);
    q.bindValue(QStringLiteral(":errorDetail"),
                row.errorState.isEmpty() ? QString() : row.errorDetail);
    q.bindValue(QStringLiteral(":admissionVerdict"), row.admissionVerdict);
    // Detail is meaningless without a verdict — never persist a dangling reason.
    q.bindValue(QStringLiteral(":admissionDetail"),
                row.admissionVerdict.isEmpty() ? QString() : row.admissionDetail);
    return q.exec();
}

bool VaultIndex::publish(const QList<FileRow>& rows,
                         const VaultKit::CancellationToken* cancel)
{
    if (!isOpen() || !m_db.transaction())
        return false;

    auto rollback = [this]() {
        m_db.rollback(); // previous contents restored
        return false;
    };

    // Snapshot durable admission/error facts BEFORE the destructive wipe, so an unchanged file
    // keeps its honest verdict after a rescan and the next enrichment pass does not re-probe it.
    QHash<QString, DurableFacts> durable;
    if (!loadDurableFacts(m_db, &durable))
        return rollback();

    if (cancel && cancel->isCancelled())
        return rollback();

    QSqlQuery clear(m_db);
    if (!clear.exec(QStringLiteral("DELETE FROM files")))
        return rollback();

    QSqlQuery insert(m_db);
    if (!rows.isEmpty() && !prepareRowInsert(insert))
        return rollback();
    for (const FileRow& source : rows) {
        if (cancel && cancel->isCancelled())
            return rollback();

        FileRow row = source;

        carryUnchangedFacts(row, durable);

        if (!insertRow(insert, row))
            return rollback();
    }

    insert.finish();
    if (!m_db.commit())
        return rollback();

    ++m_revision;
    emit changed();
    return true;
}

bool VaultIndex::setPersonalPaths(const VaultLocation::PersonalPaths& paths)
{
    if (m_requestedPersonalPaths == paths && (!m_preparingPersonalPaths || m_personalCheckRunning))
        return m_db.isOpen();
    m_requestedPersonalPaths = paths;
    m_personalPaths = paths;
    const quint64 generation = ++m_personalCheckGeneration;
    m_personalCheckRunning = false;
    m_preparingPersonalPaths = !paths.isEmpty();
    auto notify = [this](bool ok) {
        ++m_revision;
        emit changed();
        return ok;
    };
    if (!m_db.isOpen())
        return notify(false);
    if (paths.isEmpty())
        return notify(true);

    // Older rows can reach the same bytes through a link. Keep the index unavailable
    // while the disk lookups run off-thread, and reject writes from older revisions.
    struct RowPaths {
        QString id;
        QString path;
        QString coverRef;
    };
    using PathsById = QList<QPair<QString, QString>>;
    struct CheckedPaths {
        PathsById removedFiles;
        PathsById clearedCovers;
    };
    QSqlQuery existing(m_db);
    if (!existing.exec(QStringLiteral(
            "SELECT id, path, CASE WHEN kind = 'video' THEN coverRef END FROM files")))
        return notify(false);
    QList<RowPaths> rows;
    while (existing.next())
        rows.append({existing.value(0).toString(), existing.value(1).toString(),
                     existing.value(2).toString()});
    if (existing.lastError().isValid())
        return notify(false);
    existing.finish();
    if (rows.isEmpty()) {
        m_preparingPersonalPaths = false;
        return notify(true);
    }

    auto* watcher = new QFutureWatcher<CheckedPaths>(this);
    connect(watcher, &QFutureWatcher<CheckedPaths>::finished, this, [this, watcher, generation] {
        watcher->deleteLater();
        if (generation != m_personalCheckGeneration)
            return;
        m_personalCheckRunning = false;
        const auto checked = watcher->result();
        const bool changedRows = !checked.removedFiles.isEmpty() || !checked.clearedCovers.isEmpty();
        bool ok = !changedRows || m_db.transaction();
        if (ok && changedRows) {
            const auto updateRows = [this](const QString& statement, const PathsById& rows) {
                if (rows.isEmpty())
                    return true;
                QSqlQuery query(m_db);
                if (!query.prepare(statement))
                    return false;
                for (const auto& row : rows) {
                    query.bindValue(0, row.first);
                    if (!query.exec())
                        return false;
                    query.finish();
                }
                return true;
            };
            ok = updateRows(QStringLiteral("DELETE FROM files WHERE id = ?"), checked.removedFiles)
                && updateRows(QStringLiteral("UPDATE files SET coverRef = '' WHERE id = ?"), checked.clearedCovers)
                && m_db.commit();
            if (!ok)
                m_db.rollback();
        }
        if (ok) {
            for (const auto* paths : {&checked.removedFiles, &checked.clearedCovers}) {
                for (const auto& row : *paths) {
                    if (!m_personalPaths.excludes(row.second))
                        m_personalPaths.files.insert(VaultLocation::normalize(row.second));
                }
            }
            m_preparingPersonalPaths = false;
            ++m_revision;
            emit changed();
        }
        emit personalPathsPrepared(ok);
    });
    QPromise<CheckedPaths> promise;
    promise.start();
    watcher->setFuture(promise.future());
    m_personalCheckRunning = true;
    QThreadPool::globalInstance()->start(
        [rows = std::move(rows), paths, promise = std::move(promise)]() mutable {
            CheckedPaths checked;
            for (const auto& row : rows) {
                if (paths.excludesPhysical(row.path)) {
                    checked.removedFiles.append({row.id, row.path});
                    continue;
                }
                const QString localCover = QUrl(row.coverRef).toLocalFile();
                if (paths.excludesPhysical(localCover))
                    checked.clearedCovers.append({row.id, localCover});
            }
            promise.addResult(std::move(checked));
            promise.finish();
        });
    return notify(true);
}

bool VaultIndex::upsert(const FileRow& row)
{
    if (!isOpen())
        return false;
    if (!insertRow(row))
        return false;
    ++m_revision;
    emit changed();
    return true;
}

bool VaultIndex::upsertMany(const QList<FileRow>& rows)
{
    if (!upsertManyQuietly(rows))
        return false;
    if (!rows.isEmpty())
        emit changed(); // one repaint for the whole batch
    return true;
}

bool VaultIndex::upsertManyQuietly(const QList<FileRow>& rows)
{
    if (!isOpen())
        return false;
    if (rows.isEmpty())
        return true;
    if (!m_db.transaction())
        return false;
    for (const FileRow& row : rows) {
        if (!insertRow(row)) {
            m_db.rollback();
            return false;
        }
    }
    if (!m_db.commit()) {
        m_db.rollback();
        return false;
    }
    ++m_revision;
    return true;
}

QList<VaultIndex::ScanLocation> VaultIndex::scanLocations() const
{
    QList<ScanLocation> out;
    if (!isOpen()) return out;
    QSqlQuery query(m_db);
    if (!query.exec(QStringLiteral(
            "SELECT id,path,rootPath,size,mtimeMs,groupKey,groupTitle,kind,metadataSource,"
            "sortKey,subtreePath,subfolder,parsedYear,away,"
            "EXISTS(SELECT 1 FROM scanUnverifiedAdditions added "
            "WHERE added.rootPath = files.rootPath AND added.id = files.id) FROM files")))
        return out;
    while (query.next())
        out.append({query.value(0).toString(), query.value(1).toString(),
                    query.value(2).toString(), query.value(3).toLongLong(),
                    query.value(4).toLongLong(), query.value(5).toString(),
                    query.value(6).toString(), query.value(7).toString(),
                    query.value(8).toString(), query.value(9).toString(),
                    query.value(10).toString(), query.value(11).toString(),
                    query.value(12).toInt(), query.value(13).toBool(), query.value(14).toBool()});
    return out;
}

bool VaultIndex::commitScanRows(const QList<FileRow>& rows, const QList<ScanLocation>& replaced,
                               const QString& unverifiedRoot)
{
    if (!isOpen()) return false;
    if (rows.isEmpty()) return true;

    QStringList ids;
    ids.reserve(rows.size());
    for (const FileRow& row : rows)
        ids.append(row.id);
    QHash<QString, DurableFacts> durable;
    if (!loadDurableFacts(m_db, &durable, ids))
        return false;

    QList<FileRow> merged = rows;
    for (FileRow& row : merged)
        carryUnchangedFacts(row, durable);
    if (replaced.isEmpty() && unverifiedRoot.isEmpty())
        return upsertMany(merged);

    // A present replacement at the same path is positive evidence. Replace its
    // old file-index row atomically, while VaultIdentity keeps the previous ID.
    if (!m_db.transaction()) return false;
    QSqlQuery remove(m_db);
    remove.prepare(QStringLiteral("DELETE FROM files WHERE id = ? AND path = ? AND rootPath = ?"));
    for (const auto& old : replaced) {
        remove.bindValue(0, old.id);
        remove.bindValue(1, old.path);
        remove.bindValue(2, old.rootPath);
        if (!remove.exec()) {
            m_db.rollback();
            return false;
        }
        remove.finish();
    }
    QSqlQuery record(m_db);
    if (!unverifiedRoot.isEmpty() && !record.prepare(QStringLiteral(
            "INSERT OR IGNORE INTO scanUnverifiedAdditions(rootPath,id) VALUES (?, ?)"))) {
        m_db.rollback();
        return false;
    }
    for (const FileRow& row : merged) {
        if (!insertRow(row)) {
            m_db.rollback();
            return false;
        }
        if (unverifiedRoot.isEmpty()) continue;
        record.bindValue(0, unverifiedRoot);
        record.bindValue(1, row.id);
        if (!record.exec()) {
            record.finish();
            m_db.rollback();
            return false;
        }
        record.finish();
    }
    if (!m_db.commit()) {
        m_db.rollback();
        return false;
    }
    ++m_revision;
    emit changed();
    return true;
}

bool VaultIndex::updateScanLocations(const QList<ScanLocation>& locations, bool detach)
{
    if (!isOpen()) return false;
    if (locations.isEmpty()) return true;
    if (!m_db.transaction()) return false;
    QSqlQuery query(m_db);
    const QString prefix = detach ? QStringLiteral("DELETE FROM files")
        : QStringLiteral("UPDATE files SET away = 1");
    const bool prepared = query.prepare(prefix + QStringLiteral(
        " WHERE id = ? AND path = ? AND rootPath = ? AND size = ? AND mtimeMs = ?")
        + (detach ? QString() : QStringLiteral(" AND away = 0")));
    if (!prepared) {
        m_db.rollback();
        return false;
    }
    bool changedRows = false;
    for (const ScanLocation& location : locations) {
        query.bindValue(0, location.id);
        query.bindValue(1, location.path);
        query.bindValue(2, location.rootPath);
        query.bindValue(3, location.size);
        query.bindValue(4, location.mtimeMs);
        if (!query.exec()) {
            query.finish();
            m_db.rollback();
            return false;
        }
        changedRows = changedRows || query.numRowsAffected() > 0;
        query.finish();
    }
    if (!m_db.commit()) {
        m_db.rollback();
        return false;
    }
    if (changedRows) {
        ++m_revision;
        emit changed();
    }
    return true;
}

bool VaultIndex::bindScanVolume(const QString& rootPath, const QString& volume,
                                bool allowFirstBind, bool* trusted)
{
    if (trusted) *trusted = false;
    if (!isOpen()) return false;
    QSqlQuery query(m_db);
    if (!query.prepare(QStringLiteral("SELECT volume FROM scanVolumes WHERE rootPath = ?")))
        return false;
    query.addBindValue(rootPath);
    if (!query.exec()) return false;
    if (query.next()) {
        const bool matches = !volume.isEmpty() && query.value(0).toString() == volume;
        if (trusted) *trusted = matches;
        return matches;
    }
    query.finish();
    if (!allowFirstBind || volume.isEmpty()) return true;
    if (!query.prepare(QStringLiteral("INSERT INTO scanVolumes(rootPath, volume) VALUES (?, ?)")))
        return false;
    query.addBindValue(rootPath);
    query.addBindValue(volume);
    const bool registered = query.exec();
    if (trusted) *trusted = registered;
    return registered;
}

bool VaultIndex::forgetScanVolume(const QString& rootPath)
{
    if (!isOpen() || !m_db.transaction()) return false;
    QSqlQuery query(m_db);
    for (const QString& statement : {QStringLiteral("DELETE FROM scanVolumes WHERE rootPath = ?"),
                                    QStringLiteral("DELETE FROM scanUnverifiedAdditions WHERE rootPath = ?")}) {
        if (!query.prepare(statement)) {
            m_db.rollback();
            return false;
        }
        query.addBindValue(rootPath);
        if (!query.exec()) {
            m_db.rollback();
            return false;
        }
        query.finish();
    }
    if (!m_db.commit()) {
        m_db.rollback();
        return false;
    }
    return true;
}

bool VaultIndex::upsertManyIfRevision(const QList<FileRow>& rows, quint64 expectedRevision)
{
    if (expectedRevision != m_revision)
        return false;
    return upsertMany(rows);
}

bool VaultIndex::reconcileRoot(const QString& rootPath, const QSet<QString>& currentIds,
                               const QList<FileRow>& arrivals, int* removedCount, bool retainMissing)
{
    if (removedCount)
        *removedCount = 0;
    if (!isOpen() || !m_db.transaction())
        return false;

    auto rollback = [this]() {
        m_db.rollback();
        return false;
    };

    QHash<QString, DurableFacts> durable;
    if (!loadDurableFacts(m_db, &durable))
        return rollback();

    QSqlQuery existing(m_db);
    existing.prepare(QStringLiteral("SELECT id,path,away FROM files WHERE rootPath = ?"));
    existing.addBindValue(rootPath);
    if (!existing.exec())
        return rollback();

    QSet<QString> arrivalPaths;
    for (const FileRow& row : arrivals)
        arrivalPaths.insert(VaultLocation::normalize(row.path));
    QStringList obsolete, replaced;
    while (existing.next()) {
        const QString id = existing.value(0).toString();
        if (currentIds.contains(id)) continue;
        if (!retainMissing || arrivalPaths.contains(VaultLocation::normalize(existing.value(1).toString())))
            replaced.append(id);
        else if (!existing.value(2).toBool())
            obsolete.append(id);
    }
    existing.finish();

    auto update = [&](const QStringList& ids, const QString& statement) {
        if (ids.isEmpty()) return true;
        QSqlQuery query(m_db);
        if (!query.prepare(statement)) return false;
        for (const QString& id : ids) {
            query.bindValue(0, id);
            query.bindValue(1, rootPath);
            if (!query.exec()) return false;
            query.finish();
        }
        return true;
    };
    if (!update(replaced, QStringLiteral("DELETE FROM files WHERE id = ? AND rootPath = ?"))
        || !update(obsolete, QStringLiteral("UPDATE files SET away = 1 WHERE id = ? AND rootPath = ?")))
        return rollback();

    for (FileRow row : arrivals) {
        carryUnchangedFacts(row, durable);
        if (!insertRow(row))
            return rollback();
    }

    if (!m_db.commit())
        return false;

    if (removedCount)
        *removedCount = obsolete.size() + replaced.size();
    if (!obsolete.isEmpty() || !replaced.isEmpty() || !arrivals.isEmpty()) {
        ++m_revision;
        emit changed();
    }
    return true;
}

QList<VaultIndex::FileRow> VaultIndex::rowsForKind(const QString& kind) const
{
    QList<FileRow> out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, rootPath, subtreePath, groupKey, groupTitle, kind, path,"
        "       displayTitle, realName, subfolder, sortKey, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        " FROM files WHERE kind = ? ORDER BY subtreePath, sortKey"));
    q.addBindValue(kind);
    if (q.exec()) {
        while (q.next()) {
            FileRow r;
            r.id = q.value(0).toString();
            r.rootPath = q.value(1).toString();
            r.subtreePath = q.value(2).toString();
            r.groupKey = q.value(3).toString();
            r.groupTitle = q.value(4).toString();
            r.kind = q.value(5).toString();
            r.path = q.value(6).toString();
            r.displayTitle = q.value(7).toString();
            r.realName = q.value(8).toString();
            r.subfolder = q.value(9).toString();
            r.sortKey = q.value(10).toString();
            r.size = q.value(11).toLongLong();
            r.mtimeMs = q.value(12).toLongLong();
            r.pages = q.value(13).toInt();
            r.durationSec = q.value(14).toDouble();
            r.author = q.value(15).toString();
            r.format = q.value(16).toString();
            r.progressed = q.value(17).toInt() != 0;
            r.coverRef = q.value(18).toString();
            r.away = q.value(19).toInt() != 0;
            r.errorState = q.value(20).toString();
            r.errorDetail = q.value(21).toString();
            r.admissionVerdict = q.value(22).toString();
            r.admissionDetail = q.value(23).toString();
            r.synopsis = q.value(24).toString();
            r.metadataSource = q.value(25).toString();
            r.identityId = q.value(26).toString();
            r.identityTitle = q.value(27).toString();
            r.identitySource = q.value(28).toString();
            r.identitySynopsis = q.value(29).toString();
            r.identityCoverUrl = q.value(30).toString();
            r.identityWorld = q.value(31).toString();
            r.identityYear = q.value(32).toInt();
            r.identitySuppressed = q.value(33).toInt() != 0;
            r.identityState = q.value(34).toString();
            r.identityCandidateCount = q.value(35).toInt();
        r.parsedYear = q.value(36).toInt();
        r.identityRating = q.value(37).toDouble();
        r.identityGenres = q.value(38).toString();
        r.embeddedTitle = q.value(39).toString();
        r.identityType = q.value(40).toString();
            out.append(r);
        }
    }
    return out;
}

QStringList VaultIndex::videoPathsBeside(const QString& rootPath, const QString& path) const
{
    QStringList out;
    const QString folder = path.left(path.lastIndexOf(QLatin1Char('/')) + 1);
    if (!isOpen() || folder.isEmpty())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT path FROM files WHERE rootPath = ? AND kind = 'video'"
                             " AND substr(path, 1, ?) = ?"));
    q.addBindValue(rootPath);
    q.addBindValue(folder.size());
    q.addBindValue(folder);
    if (q.exec())
        while (q.next())
            out.append(q.value(0).toString());
    return out;
}

QList<VaultIndex::FileRow> VaultIndex::rowsForRoot(const QString& rootPath) const
{
    QList<FileRow> out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, rootPath, subtreePath, groupKey, groupTitle, kind, path,"
        "       displayTitle, realName, subfolder, sortKey, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        " FROM files WHERE rootPath = ? ORDER BY subtreePath, sortKey"));
    q.addBindValue(rootPath);
    if (!q.exec())
        return out;
    while (q.next()) {
        FileRow r;
        r.id = q.value(0).toString();
        r.rootPath = q.value(1).toString();
        r.subtreePath = q.value(2).toString();
        r.groupKey = q.value(3).toString();
        r.groupTitle = q.value(4).toString();
        r.kind = q.value(5).toString();
        r.path = q.value(6).toString();
        r.displayTitle = q.value(7).toString();
        r.realName = q.value(8).toString();
        r.subfolder = q.value(9).toString();
        r.sortKey = q.value(10).toString();
        r.size = q.value(11).toLongLong();
        r.mtimeMs = q.value(12).toLongLong();
        r.pages = q.value(13).toInt();
        r.durationSec = q.value(14).toDouble();
        r.author = q.value(15).toString();
        r.format = q.value(16).toString();
        r.progressed = q.value(17).toInt() != 0;
        r.coverRef = q.value(18).toString();
        r.away = q.value(19).toInt() != 0;
        r.errorState = q.value(20).toString();
        r.errorDetail = q.value(21).toString();
        r.admissionVerdict = q.value(22).toString();
        r.admissionDetail = q.value(23).toString();
        r.synopsis = q.value(24).toString();
        r.metadataSource = q.value(25).toString();
        r.identityId = q.value(26).toString();
        r.identityTitle = q.value(27).toString();
        r.identitySource = q.value(28).toString();
        r.identitySynopsis = q.value(29).toString();
        r.identityCoverUrl = q.value(30).toString();
        r.identityWorld = q.value(31).toString();
        r.identityYear = q.value(32).toInt();
        r.identitySuppressed = q.value(33).toInt() != 0;
        r.identityState = q.value(34).toString();
        r.identityCandidateCount = q.value(35).toInt();
        r.parsedYear = q.value(36).toInt();
        r.identityRating = q.value(37).toDouble();
        r.identityGenres = q.value(38).toString();
        r.embeddedTitle = q.value(39).toString();
        r.identityType = q.value(40).toString();
        out.append(r);
    }
    return out;
}

QList<VaultIndex::FileRow> VaultIndex::rowsForGroup(const QString& groupKey, int limit) const
{
    QList<FileRow> out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, rootPath, subtreePath, groupKey, groupTitle, kind, path,"
        "       displayTitle, realName, subfolder, sortKey, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        " FROM files WHERE groupKey = ? ORDER BY sortKey LIMIT ?"));
    q.addBindValue(groupKey);
    q.addBindValue(limit);
    if (!q.exec())
        return out;
    while (q.next()) {
        FileRow r;
        r.id = q.value(0).toString();
        r.rootPath = q.value(1).toString();
        r.subtreePath = q.value(2).toString();
        r.groupKey = q.value(3).toString();
        r.groupTitle = q.value(4).toString();
        r.kind = q.value(5).toString();
        r.path = q.value(6).toString();
        r.displayTitle = q.value(7).toString();
        r.realName = q.value(8).toString();
        r.subfolder = q.value(9).toString();
        r.sortKey = q.value(10).toString();
        r.size = q.value(11).toLongLong();
        r.mtimeMs = q.value(12).toLongLong();
        r.pages = q.value(13).toInt();
        r.durationSec = q.value(14).toDouble();
        r.author = q.value(15).toString();
        r.format = q.value(16).toString();
        r.progressed = q.value(17).toInt() != 0;
        r.coverRef = q.value(18).toString();
        r.away = q.value(19).toInt() != 0;
        r.errorState = q.value(20).toString();
        r.errorDetail = q.value(21).toString();
        r.admissionVerdict = q.value(22).toString();
        r.admissionDetail = q.value(23).toString();
        r.synopsis = q.value(24).toString();
        r.metadataSource = q.value(25).toString();
        r.identityId = q.value(26).toString();
        r.identityTitle = q.value(27).toString();
        r.identitySource = q.value(28).toString();
        r.identitySynopsis = q.value(29).toString();
        r.identityCoverUrl = q.value(30).toString();
        r.identityWorld = q.value(31).toString();
        r.identityYear = q.value(32).toInt();
        r.identitySuppressed = q.value(33).toInt() != 0;
        r.identityState = q.value(34).toString();
        r.identityCandidateCount = q.value(35).toInt();
        r.parsedYear = q.value(36).toInt();
        r.identityRating = q.value(37).toDouble();
        r.identityGenres = q.value(38).toString();
        r.embeddedTitle = q.value(39).toString();
        r.identityType = q.value(40).toString();
        out.append(r);
    }
    return out;
}

QList<VaultIndex::FileRow> VaultIndex::rowsForPath(const QString& path) const
{
    return rowsForFile(path, false);
}

VaultIndex::FileRow VaultIndex::rowForId(const QString& id) const
{
    return rowsForFile(id, true).value(0);
}

QList<VaultIndex::FileRow> VaultIndex::rowsForFile(const QString& value, bool byId) const
{
    QList<FileRow> out;
    if (value.isEmpty() || !isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, rootPath, subtreePath, groupKey, groupTitle, kind, path,"
        "       displayTitle, realName, subfolder, sortKey, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        " FROM files") + (byId ? QStringLiteral(" WHERE id = ?")
                               : QStringLiteral(" WHERE path = ? ORDER BY sortKey")));
    q.addBindValue(value);
    if (!q.exec())
        return out;
    while (q.next()) {
        FileRow r;
        r.id = q.value(0).toString();
        r.rootPath = q.value(1).toString();
        r.subtreePath = q.value(2).toString();
        r.groupKey = q.value(3).toString();
        r.groupTitle = q.value(4).toString();
        r.kind = q.value(5).toString();
        r.path = q.value(6).toString();
        r.displayTitle = q.value(7).toString();
        r.realName = q.value(8).toString();
        r.subfolder = q.value(9).toString();
        r.sortKey = q.value(10).toString();
        r.size = q.value(11).toLongLong();
        r.mtimeMs = q.value(12).toLongLong();
        r.pages = q.value(13).toInt();
        r.durationSec = q.value(14).toDouble();
        r.author = q.value(15).toString();
        r.format = q.value(16).toString();
        r.progressed = q.value(17).toInt() != 0;
        r.coverRef = q.value(18).toString();
        r.away = q.value(19).toInt() != 0;
        r.errorState = q.value(20).toString();
        r.errorDetail = q.value(21).toString();
        r.admissionVerdict = q.value(22).toString();
        r.admissionDetail = q.value(23).toString();
        r.synopsis = q.value(24).toString();
        r.metadataSource = q.value(25).toString();
        r.identityId = q.value(26).toString();
        r.identityTitle = q.value(27).toString();
        r.identitySource = q.value(28).toString();
        r.identitySynopsis = q.value(29).toString();
        r.identityCoverUrl = q.value(30).toString();
        r.identityWorld = q.value(31).toString();
        r.identityYear = q.value(32).toInt();
        r.identitySuppressed = q.value(33).toInt() != 0;
        r.identityState = q.value(34).toString();
        r.identityCandidateCount = q.value(35).toInt();
        r.parsedYear = q.value(36).toInt();
        r.identityRating = q.value(37).toDouble();
        r.identityGenres = q.value(38).toString();
        r.embeddedTitle = q.value(39).toString();
        r.identityType = q.value(40).toString();
        out.append(r);
    }
    return out;
}

QList<VaultIndex::FileRow> VaultIndex::rowsMatching(const QString& needle, int limit) const
{
    QList<FileRow> out;
    const QString trimmed = needle.trimmed();
    if (trimmed.isEmpty() || limit <= 0 || !isOpen())
        return out;
    // Escape the needle's own wildcards so a literal "100%" or "S_E" never widens the match,
    // then wrap in %…% for the substring search. ESCAPE '\' names the escape char.
    QString escaped;
    escaped.reserve(trimmed.size());
    for (const QChar c : trimmed) {
        if (c == QLatin1Char('%') || c == QLatin1Char('_') || c == QLatin1Char('\\'))
            escaped += QLatin1Char('\\');
        escaped += c;
    }
    const QString pattern = QLatin1Char('%') + escaped + QLatin1Char('%');
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, rootPath, subtreePath, groupKey, groupTitle, kind, path,"
        "       displayTitle, realName, subfolder, sortKey, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        " FROM files WHERE displayTitle LIKE ? ESCAPE '\\'"
        "    OR identityTitle  LIKE ? ESCAPE '\\'"
        "    OR realName       LIKE ? ESCAPE '\\'"
        " ORDER BY mtimeMs DESC LIMIT ?"));
    q.addBindValue(pattern);
    q.addBindValue(pattern);
    q.addBindValue(pattern);
    q.addBindValue(limit);
    if (q.exec()) {
        while (q.next()) {
            FileRow r;
            r.id = q.value(0).toString();
            r.rootPath = q.value(1).toString();
            r.subtreePath = q.value(2).toString();
            r.groupKey = q.value(3).toString();
            r.groupTitle = q.value(4).toString();
            r.kind = q.value(5).toString();
            r.path = q.value(6).toString();
            r.displayTitle = q.value(7).toString();
            r.realName = q.value(8).toString();
            r.subfolder = q.value(9).toString();
            r.sortKey = q.value(10).toString();
            r.size = q.value(11).toLongLong();
            r.mtimeMs = q.value(12).toLongLong();
            r.pages = q.value(13).toInt();
            r.durationSec = q.value(14).toDouble();
            r.author = q.value(15).toString();
            r.format = q.value(16).toString();
            r.progressed = q.value(17).toInt() != 0;
            r.coverRef = q.value(18).toString();
            r.away = q.value(19).toInt() != 0;
            r.errorState = q.value(20).toString();
            r.errorDetail = q.value(21).toString();
            r.admissionVerdict = q.value(22).toString();
            r.admissionDetail = q.value(23).toString();
            r.synopsis = q.value(24).toString();
            r.metadataSource = q.value(25).toString();
            r.identityId = q.value(26).toString();
            r.identityTitle = q.value(27).toString();
            r.identitySource = q.value(28).toString();
            r.identitySynopsis = q.value(29).toString();
            r.identityCoverUrl = q.value(30).toString();
            r.identityWorld = q.value(31).toString();
            r.identityYear = q.value(32).toInt();
            r.identitySuppressed = q.value(33).toInt() != 0;
            r.identityState = q.value(34).toString();
            r.identityCandidateCount = q.value(35).toInt();
        r.parsedYear = q.value(36).toInt();
        r.identityRating = q.value(37).toDouble();
        r.identityGenres = q.value(38).toString();
        r.embeddedTitle = q.value(39).toString();
        r.identityType = q.value(40).toString();
            out.append(r);
        }
    }
    return out;
}

QList<VaultIndex::FileRow> VaultIndex::rowsForIdentity(const QString& identityId) const
{
    QList<FileRow> out;
    if (identityId.isEmpty() || !isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, rootPath, subtreePath, groupKey, groupTitle, kind, path,"
        "       displayTitle, realName, subfolder, sortKey, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, parsedYear, identityRating, identityGenres, embeddedTitle, identityType"
        " FROM files WHERE identityId = ? AND identitySuppressed = 0 ORDER BY groupKey, sortKey"));
    q.addBindValue(identityId);
    if (!q.exec())
        return out;
    while (q.next()) {
        FileRow r;
        r.id = q.value(0).toString();
        r.rootPath = q.value(1).toString();
        r.subtreePath = q.value(2).toString();
        r.groupKey = q.value(3).toString();
        r.groupTitle = q.value(4).toString();
        r.kind = q.value(5).toString();
        r.path = q.value(6).toString();
        r.displayTitle = q.value(7).toString();
        r.realName = q.value(8).toString();
        r.subfolder = q.value(9).toString();
        r.sortKey = q.value(10).toString();
        r.size = q.value(11).toLongLong();
        r.mtimeMs = q.value(12).toLongLong();
        r.pages = q.value(13).toInt();
        r.durationSec = q.value(14).toDouble();
        r.author = q.value(15).toString();
        r.format = q.value(16).toString();
        r.progressed = q.value(17).toInt() != 0;
        r.coverRef = q.value(18).toString();
        r.away = q.value(19).toInt() != 0;
        r.errorState = q.value(20).toString();
        r.errorDetail = q.value(21).toString();
        r.admissionVerdict = q.value(22).toString();
        r.admissionDetail = q.value(23).toString();
        r.synopsis = q.value(24).toString();
        r.metadataSource = q.value(25).toString();
        r.identityId = q.value(26).toString();
        r.identityTitle = q.value(27).toString();
        r.identitySource = q.value(28).toString();
        r.identitySynopsis = q.value(29).toString();
        r.identityCoverUrl = q.value(30).toString();
        r.identityWorld = q.value(31).toString();
        r.identityYear = q.value(32).toInt();
        r.identitySuppressed = q.value(33).toInt() != 0;
        r.identityState = q.value(34).toString();
        r.identityCandidateCount = q.value(35).toInt();
        r.parsedYear = q.value(36).toInt();
        r.identityRating = q.value(37).toDouble();
        r.identityGenres = q.value(38).toString();
        r.embeddedTitle = q.value(39).toString();
        r.identityType = q.value(40).toString();
        out.append(r);
    }
    return out;
}

bool VaultIndex::markRootAway(const QString& rootPath, bool away)
{
    if (!isOpen())
        return false;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("UPDATE files SET away = ? WHERE rootPath = ? AND away <> ?"));
    q.addBindValue(away ? 1 : 0);
    q.addBindValue(rootPath);
    q.addBindValue(away ? 1 : 0);
    if (!q.exec() || q.numRowsAffected() <= 0)
        return false;
    ++m_revision;
    emit changed();
    return true;
}

int VaultIndex::itemCount() const
{
    if (!isOpen())
        return 0;
    QSqlQuery q(m_db);
    if (q.exec(QStringLiteral("SELECT COUNT(*) FROM files")) && q.next())
        return q.value(0).toInt();
    return 0;
}

int VaultIndex::itemCountForKind(const QString& kind) const
{
    if (!isOpen())
        return 0;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT COUNT(*) FROM files WHERE kind = ?"));
    q.addBindValue(kind);
    if (q.exec() && q.next())
        return q.value(0).toInt();
    return 0;
}

QStringList VaultIndex::kinds() const
{
    QStringList out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    if (q.exec(QStringLiteral("SELECT DISTINCT kind FROM files ORDER BY kind")))
        while (q.next())
            out.append(q.value(0).toString());
    return out;
}

// The first shelf pass needs ordering and identity keys only. Resolve metadata
// and artwork for a few keys per frame, never for the whole index on open.
QVariantList VaultIndex::shelfKeys() const
{
    QVariantList keys;
    if (!isOpen()) return keys;
    QSqlQuery query(m_db);
    query.setForwardOnly(true);
    // Shelves fill in this order: recognised films and shows, books and comics, then loose
    // clips, then audio, whose albums can outnumber everything else.
    if (!query.exec(QStringLiteral(
        "SELECT kind,groupKey FROM files WHERE kind IN ('video','book','audio','comic')"
        " GROUP BY kind,groupKey ORDER BY CASE kind WHEN 'video' THEN"
        " CASE WHEN MAX(identityId <> '' AND NOT identitySuppressed) THEN 0 ELSE 3 END"
        " WHEN 'book' THEN 1 WHEN 'comic' THEN 2 ELSE 4 END, groupTitle COLLATE NOCASE, groupKey"))) return keys;
    while (query.next())
        keys.append(QVariantMap{{"kind", query.value(0)}, {"key", query.value(1)}});
    return keys;
}

QStringList VaultIndex::videoIds() const
{
    QStringList ids;
    if (!isOpen()) return ids;
    QSqlQuery query(m_db);
    query.setForwardOnly(true);
    if (query.exec(QStringLiteral("SELECT id FROM files WHERE kind = 'video'")))
        while (query.next()) ids.append(query.value(0).toString());
    return ids;
}

QList<VaultIndex::FileRow> VaultIndex::rootStatusRows(const QString& rootPath) const
{
    QList<FileRow> rows;
    if (!isOpen()) return rows;
    QSqlQuery query(m_db);
    query.setForwardOnly(true);
    query.prepare(QStringLiteral("SELECT id,groupKey,kind,path,away,errorState,errorDetail"
                                 " FROM files WHERE rootPath = ? ORDER BY subtreePath,sortKey"));
    query.addBindValue(rootPath);
    if (!query.exec()) return rows;
    while (query.next()) {
        FileRow r;
        r.id = query.value(0).toString();
        r.groupKey = query.value(1).toString();
        r.kind = query.value(2).toString();
        r.path = query.value(3).toString();
        r.away = query.value(4).toBool();
        r.errorState = query.value(5).toString();
        r.errorDetail = query.value(6).toString();
        rows.append(std::move(r));
    }
    return rows;
}

QVariantList VaultIndex::groupsForKind(const QString& kind) const
{
    return groupsForShelf(kind, {});
}

QVariantList VaultIndex::groupsForShelf(const QString& kind, const QString& key) const
{
    QVariantList out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    // A representative cover for the shelf tile: the first enriched file (lowest sortKey
    // with a coverRef) in the group — comics carry a CBZ cover entry; books/video have none
    // yet (their art is a later slice), so coverPath/coverEntry come back empty for them.
    q.prepare(QStringLiteral(
        "SELECT groupKey, subtreePath, groupTitle, kind, COUNT(*) AS n,"
        " SUM(CASE WHEN away <> 0 THEN 1 ELSE 0 END) AS awayCount,"
        " SUM(CASE WHEN errorState <> '' OR"
        "   (kind = 'video' AND admissionVerdict <> '' AND admissionVerdict <> 'Admitted')"
        "   THEN 1 ELSE 0 END) AS errorCount,"
        " (SELECT f2.path FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.coverRef <> '' ORDER BY f2.sortKey LIMIT 1) AS coverPath,"
        " (SELECT f2.coverRef FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.coverRef <> '' ORDER BY f2.sortKey LIMIT 1) AS coverEntry,"
        " (SELECT f2.identityId FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identityId,"
        " (SELECT f2.identityTitle FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identityTitle,"
        " (SELECT f2.identitySource FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identitySource,"
        " (SELECT f2.identitySynopsis FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identitySynopsis,"
        " (SELECT f2.identityCoverUrl FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identityCoverUrl,"
        " (SELECT f2.identityWorld FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identityWorld,"
        " (SELECT f2.identityYear FROM files f2 WHERE f2.groupKey = files.groupKey"
        "   AND f2.identitySource <> '' AND f2.identitySuppressed = 0 ORDER BY f2.sortKey LIMIT 1) AS identityYear"
        " FROM files %1 WHERE kind = ? %2 GROUP BY groupKey ORDER BY groupTitle COLLATE NOCASE")
        // Without statistics SQLite otherwise scans every file of the same
        // medium once per title. The exact-group paths have a much narrower index.
        .arg(key.isEmpty() ? QString() : QStringLiteral("INDEXED BY idx_files_group_sort"),
             key.isEmpty() ? QString() : QStringLiteral("AND groupKey = ?")));
    q.addBindValue(kind);
    if (!key.isEmpty()) q.addBindValue(key);
    if (q.exec()) {
        while (q.next()) {
            QVariantMap m;
            m[QStringLiteral("groupKey")] = q.value(0).toString();
            m[QStringLiteral("subtreePath")] = q.value(1).toString();
            m[QStringLiteral("groupTitle")] = q.value(2).toString();
            m[QStringLiteral("kind")] = q.value(3).toString();
            m[QStringLiteral("count")] = q.value(4).toInt();
            m[QStringLiteral("awayCount")] = q.value(5).toInt();
            m[QStringLiteral("errorCount")] = q.value(6).toInt();
            m[QStringLiteral("coverPath")] = q.value(7).toString();
            m[QStringLiteral("coverEntry")] = q.value(8).toString();
            m[QStringLiteral("identityId")] = q.value(9).toString();
            m[QStringLiteral("identityTitle")] = q.value(10).toString();
            m[QStringLiteral("identitySource")] = q.value(11).toString();
            m[QStringLiteral("identitySynopsis")] = q.value(12).toString();
            m[QStringLiteral("identityCoverUrl")] = q.value(13).toString();
            m[QStringLiteral("identityWorld")] = q.value(14).toString();
            m[QStringLiteral("identityYear")] = q.value(15).toInt();
            out.append(m);
        }
    }
    return out;
}

QVariantList VaultIndex::filesForGroup(const QString& kind, const QString& groupKey) const
{
    return projectFiles(groupKey, kind, true);
}

QVariantList VaultIndex::filesInSubtree(const QString& subtreePath) const
{
    return projectFiles(subtreePath, {}, false);
}

QVariantList VaultIndex::projectFiles(const QString& key, const QString& kind, bool exactGroup) const
{
    QVariantList out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT id, path, displayTitle, realName, subfolder, kind, size, mtimeMs,"
        "       pages, durationSec, author, format, progressed, coverRef, away,"
        "       errorState, errorDetail, admissionVerdict, admissionDetail"
        "       , synopsis, metadataSource, identityId, identityTitle, identitySource,"
        " identitySynopsis, identityCoverUrl, identityWorld, identityYear, identitySuppressed,"
        " identityState, identityCandidateCount, embeddedTitle, identityType, identityRating, identityGenres"
        " FROM files %1 ORDER BY %2 COLLATE NOCASE, sortKey").arg(
            exactGroup ? QStringLiteral("INDEXED BY idx_files_group_sort WHERE groupKey = ? AND kind = ?")
                       : QStringLiteral("WHERE subtreePath = ?"),
            // A physical folder lists loose files first. Only a logical album
            // or manga series can span folders in a single track/chapter order.
            exactGroup && (kind == QLatin1String("audio") || kind == QLatin1String("comic"))
                ? QStringLiteral("''") : QStringLiteral("subfolder")));
    q.addBindValue(key);
    if (exactGroup) q.addBindValue(kind);
    if (q.exec()) {
        while (q.next()) {
            QVariantMap m;
            m[QStringLiteral("id")] = q.value(0).toString();
            m[QStringLiteral("path")] = q.value(1).toString();
            m[QStringLiteral("displayTitle")] = q.value(2).toString();
            m[QStringLiteral("realName")] = q.value(3).toString();
            m[QStringLiteral("subfolder")] = q.value(4).toString();
            m[QStringLiteral("kind")] = q.value(5).toString();
            m[QStringLiteral("size")] = q.value(6).toLongLong();
            m[QStringLiteral("mtimeMs")] = q.value(7).toLongLong();
            m[QStringLiteral("pages")] = q.value(8).toInt();
            m[QStringLiteral("durationSec")] = q.value(9).toDouble();
            m[QStringLiteral("author")] = q.value(10).toString();
            m[QStringLiteral("format")] = q.value(11).toString();
            m[QStringLiteral("progressed")] = q.value(12).toInt() != 0;
            m[QStringLiteral("coverRef")] = q.value(13).toString();
            m[QStringLiteral("away")] = q.value(14).toInt() != 0;
            m[QStringLiteral("errorState")] = q.value(15).toString();
            m[QStringLiteral("errorDetail")] = q.value(16).toString();
            m[QStringLiteral("admissionVerdict")] = q.value(17).toString();
            m[QStringLiteral("admissionDetail")] = q.value(18).toString();
            m[QStringLiteral("synopsis")] = q.value(19).toString();
            m[QStringLiteral("metadataSource")] = q.value(20).toString();
            m[QStringLiteral("identityId")] = q.value(21).toString();
            m[QStringLiteral("identityTitle")] = q.value(22).toString();
            m[QStringLiteral("identitySource")] = q.value(23).toString();
            m[QStringLiteral("identitySynopsis")] = q.value(24).toString();
            m[QStringLiteral("identityCoverUrl")] = q.value(25).toString();
            m[QStringLiteral("identityWorld")] = q.value(26).toString();
            m[QStringLiteral("identityYear")] = q.value(27).toInt();
            m[QStringLiteral("identitySuppressed")] = q.value(28).toInt() != 0;
            m[QStringLiteral("identityState")] = q.value(29).toString();
            m[QStringLiteral("identityCandidateCount")] = q.value(30).toInt();
            m[QStringLiteral("embeddedTitle")] = q.value(31).toString();
            m[QStringLiteral("identityType")] = q.value(32).toString();
            m[QStringLiteral("identityRating")] = q.value(33).toDouble();
            m[QStringLiteral("identityGenres")] = q.value(34).toString();
            out.append(m);
        }
    }
    return out;
}

QVariantList VaultIndex::recentGroups(int limit) const
{
    QVariantList out;
    if (limit <= 0 || !isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT groupKey, subtreePath, groupTitle, kind, MAX(mtimeMs) AS newest"
        " FROM files GROUP BY groupKey ORDER BY newest DESC LIMIT ?"));
    q.addBindValue(limit);
    if (q.exec()) {
        while (q.next()) {
            QVariantMap m;
            m[QStringLiteral("groupKey")] = q.value(0).toString();
            m[QStringLiteral("subtreePath")] = q.value(1).toString();
            m[QStringLiteral("groupTitle")] = q.value(2).toString();
            m[QStringLiteral("kind")] = q.value(3).toString();
            m[QStringLiteral("mtimeMs")] = q.value(4).toLongLong();
            out.append(m);
        }
    }
    return out;
}

bool VaultIndex::subtreeFacts(const QString& subtreePath,
                              qint64* newestMtimeMs, qint64* totalSizeBytes) const
{
    if (newestMtimeMs)
        *newestMtimeMs = 0;
    if (totalSizeBytes)
        *totalSizeBytes = 0;
    if (!isOpen() || subtreePath.isEmpty())
        return false;
    // Prefix-bound on the separator so "Movies" never matches "Movies 2/…". The exact-match
    // arm covers a group's own rows when the caller hands a group path (harmless when it is
    // a pure ancestor — nothing is stored under an ancestor's own key).
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT COUNT(*), MAX(mtimeMs), SUM(size) FROM files"
        " WHERE subtreePath = ? OR subtreePath LIKE ? || '/%'"));
    q.addBindValue(subtreePath);
    q.addBindValue(subtreePath);
    if (!q.exec() || !q.next())
        return false;
    const bool any = q.value(0).toLongLong() > 0;
    if (newestMtimeMs)
        *newestMtimeMs = q.value(1).toLongLong();
    if (totalSizeBytes)
        *totalSizeBytes = q.value(2).toLongLong();
    return any;
}

QSet<QString> VaultIndex::fileIdsInRoot(const QString& rootPath) const
{
    QSet<QString> out;
    if (!isOpen())
        return out;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT id FROM files WHERE rootPath = ?"));
    q.addBindValue(rootPath);
    if (q.exec()) {
        while (q.next())
            out.insert(q.value(0).toString());
    }
    return out;
}

QString VaultIndex::dominantKindForSubtree(const QString& subtreePath) const
{
    if (!isOpen())
        return {};
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral(
        "SELECT kind FROM files WHERE subtreePath = ?"
        " GROUP BY kind ORDER BY COUNT(*) DESC, kind LIMIT 1"));
    q.addBindValue(subtreePath);
    if (q.exec() && q.next())
        return q.value(0).toString();
    return QString();
}

QVariantMap VaultIndex::admissionById() const
{
    QVariantMap out;
    if (!isOpen())
        return out;

    // Video-only, verdict-bearing rows: unprobed ("" verdict) and non-video rows are omitted, so
    // QML's Vault Continue gate never sees an ambiguous or irrelevant entry.
    QSqlQuery q(m_db);
    if (!q.exec(QStringLiteral(
            "SELECT id, admissionVerdict "
            "FROM files "
            "WHERE kind = 'video' AND admissionVerdict <> ''")))
        return out;

    while (q.next())
        out.insert(q.value(0).toString(), q.value(1).toString());

    return out;
}
