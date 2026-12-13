// tst_vault_stores — Slice 2. Proves the Vault's two stores:
//   VaultConfig   — user-intent round-trip, atomic-write recovery from the
//                   last-known-good .bak, and path normalization;
//   VaultIdentity — content-addressed id stability + path normalization, the
//                   proven same-file rename re-attachment, and the two-candidate
//                   ambiguity guard that refuses to silently merge.
// Pure QtCore, GUILESS. Atomic writes and real file renames use temporary directories.

#include "engine/VaultConfig.h"
#include "engine/VaultBookStateMigrator.h"
#include "engine/VaultIdentity.h"
#include "engine/VaultRecent.h"
#include "engine/VaultStoreIo.h"
#include "reader/BookStores.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QtTest>

class tst_vault_stores : public QObject
{
    Q_OBJECT

private:
    static void writeRaw(const QString& path, const QByteArray& bytes)
    {
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(bytes);
        f.close();
    }

private slots:
    // ── VaultConfig ──
    void config_round_trips_all_intent();
    void config_recovers_from_backup();
    void config_fresh_when_both_corrupt();
    void config_normalizes_paths();
    void config_preserves_android_content_uri();
    void config_personal_choices_persist_across_overlapping_sources();
    void config_first_import_waits_for_publication();

    // ── VaultConfig Slice 18 (synthetic + hidden downloads root) ──
    void config_synthetic_root_is_preconfirmed_and_idempotent();
    void config_remove_synthetic_root_hides_not_deletes();
    void config_legacy_json_loads_clean_without_new_fields();

    // ── VaultIdentity ──
    void id_is_stable_for_same_triple();
    void id_normalizes_path();
    void id_preserves_android_content_uri();
    void reconcile_rename_reattaches_progress();
    void unrelatedFileMustNotInheritMissingIdentity();
    void unchangedScanEstablishesMoveProofForLegacyEntry();
    void reconcile_two_candidate_ambiguity_does_not_migrate();
    void reconcile_two_old_one_new_ambiguity_does_not_migrate();
    void reconcile_persists_across_reload();
    void identity_changed_content_asks_and_remembers_same_media();
    void identity_changed_content_tolerance_boundary_is_material();
    void identity_copy_asks_and_remembers_separate_state();
    void verified_import_copy_respects_safety_checks_data();
    void verified_import_copy_respects_safety_checks();
    void reader2_book_state_migrates_with_identity_alias();
    void reader2_destination_collision_preserves_existing_state();

    // ── VaultRecent (Slice 9) ──
    void recent_records_dedups_caps_and_reloads();
    void recent_clear_wipes_shortcuts_not_progress();
};

void tst_vault_stores::config_round_trips_all_intent()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    {
        VaultConfig c(tmp.path());
        c.addRoot(QStringLiteral("D:/M"), 111);
        c.confirmRoot(QStringLiteral("D:/M"));
        c.setKind(QStringLiteral("D:/M/Berserk"), QStringLiteral("comic"));
        c.setScanIgnore(QStringList{QStringLiteral("sample"), QStringLiteral("extras")});
        c.setHidden(QStringLiteral("vault:abc"), true);
    }
    {
        VaultConfig c(tmp.path());
        QVERIFY(c.hasRoot(QStringLiteral("D:/M")));
        QVERIFY(c.isRootConfirmed(QStringLiteral("D:/M")));
        QCOMPARE(c.kindFor(QStringLiteral("D:/M/Berserk")), QStringLiteral("comic"));
        QCOMPARE(c.scanIgnore(),
                 QStringList({QStringLiteral("sample"), QStringLiteral("extras")}));
        QVERIFY(c.isHidden(QStringLiteral("vault:abc")));
        c.setHidden(QStringLiteral("vault:abc"), false);
        QVERIFY(!c.isHidden(QStringLiteral("vault:abc")));
    }
}

void tst_vault_stores::config_recovers_from_backup()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    {
        VaultConfig c(tmp.path());
        c.addRoot(QStringLiteral("D:/RootA")); // save -> config.json (no .bak yet)
        c.addRoot(QStringLiteral("D:/RootB")); // save -> rotates {A} to .bak; main={A,B}
    }
    // Corrupt the primary; the .bak still holds the good {A}-only snapshot.
    writeRaw(QDir(tmp.path()).filePath(QStringLiteral("config.json")),
             QByteArrayLiteral("{ this is not : valid json"));

    VaultConfig c(tmp.path());
    QVERIFY(c.recoveredFromBackup());
    QVERIFY(c.hasRoot(QStringLiteral("D:/RootA")));
    QVERIFY(!c.hasRoot(QStringLiteral("D:/RootB")));
}

void tst_vault_stores::config_fresh_when_both_corrupt()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    writeRaw(QDir(tmp.path()).filePath(QStringLiteral("config.json")),
             QByteArrayLiteral("garbage"));
    writeRaw(QDir(tmp.path()).filePath(QStringLiteral("config.json.bak")),
             QByteArrayLiteral("also garbage"));

    VaultConfig c(tmp.path());
    QVERIFY(!c.recoveredFromBackup());
    QVERIFY(c.roots().isEmpty());
}

void tst_vault_stores::config_normalizes_paths()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultConfig c(tmp.path());
#ifdef Q_OS_WIN
    c.addRoot(QStringLiteral("D:\\Manga"));
    QVERIFY(c.hasRoot(QStringLiteral("D:/Manga"))); // native separators normalized on Windows
    QVERIFY(c.hasRoot(QStringLiteral("d:/manga"))); // case-insensitive on Windows
    c.setKind(QStringLiteral("D:\\Manga\\Berserk"), QStringLiteral("comic"));
    QCOMPARE(c.kindFor(QStringLiteral("D:/Manga/Berserk")), QStringLiteral("comic"));
#else
    const QString root = tmp.path() + QStringLiteral("/./Manga");
    const QString cleanRoot = QDir::cleanPath(root);
    c.addRoot(root);
    QVERIFY(c.hasRoot(cleanRoot));
    c.setKind(root + QStringLiteral("/./Berserk"), QStringLiteral("comic"));
    QCOMPARE(c.kindFor(cleanRoot + QStringLiteral("/Berserk")), QStringLiteral("comic"));
#endif
}

void tst_vault_stores::config_preserves_android_content_uri()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString uri = QStringLiteral(
        "content://com.android.externalstorage.documents/tree/primary%3AMovies");
    VaultConfig c(tmp.path());
    c.addRoot(uri, 42);
    QVERIFY(c.hasRoot(uri));
    QCOMPARE(c.roots().first().toMap().value(QStringLiteral("path")).toString(), uri);
}

void tst_vault_stores::config_personal_choices_persist_across_overlapping_sources()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = tmp.filePath("media");
    const QString selectedFile = root + "/sub/private.cbz";
    const QString privateFolder = root + "/private";
    const QString otherRoot = tmp.filePath("other");
    const QString otherFile = otherRoot + "/private.epub";
    {
        VaultConfig config(tmp.path());
        QVERIFY(config.applyFolderSelection(otherRoot, {{otherFile}, {}}));
        QVERIFY(config.applyFolderSelection(root, {{selectedFile, otherFile}, {privateFolder}}));
        QVERIFY(config.isRootConfirmed(root));
        config.removeRoot(root);
    }
    VaultConfig config(tmp.path());
    auto paths = config.personalPaths();
    QVERIFY(paths.excludes(selectedFile));
    QVERIFY(paths.excludes(privateFolder + "/nested/film.mkv"));
    QVERIFY(!paths.excludes(privateFolder + "-shared/film.mkv"));
    QVERIFY(paths.excludes(otherFile));
    // An overlapping source reads the same privacy policy and can restore its own file.
    QVERIFY(config.applyFolderSelection(root + "/sub", {}));
    QVERIFY(!config.personalPaths().excludes(selectedFile));
    QVERIFY(config.personalPaths().excludes(privateFolder + "/nested/film.mkv"));
    QVERIFY(config.personalPaths().excludes(otherFile));
}

void tst_vault_stores::config_first_import_waits_for_publication()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = tmp.filePath("media");
    {
        VaultConfig config(tmp.path());
        config.addSyntheticRoot(tmp.filePath("downloads"));
        const QString uri = QStringLiteral("content://provider/legacy");
        config.addRoot(uri);
        config.confirmRoot(uri);
        QVERIFY(!config.hasCompletedFolderImport());
        QVERIFY(config.applyFolderSelection(root, {}));
    }
    {
        VaultConfig config(tmp.path());
        QVERIFY(config.isRootConfirmed(root));
        QVERIFY(!config.hasCompletedFolderImport());
        QVERIFY(config.markFolderImportComplete());
    }
    QVERIFY(VaultConfig(tmp.path()).hasCompletedFolderImport());

    VaultConfig legacy(tmp.filePath("legacy"));
    legacy.addRoot(root);
    legacy.confirmRoot(root);
    QVERIFY(legacy.hasCompletedFolderImport());
}

// ── Slice 18: synthetic + hidden downloads root ──

void tst_vault_stores::config_synthetic_root_is_preconfirmed_and_idempotent()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = QStringLiteral("C:/Users/me/AppData/Local/Colosseum/Downloads");
    {
        VaultConfig c(tmp.path());
        QVERIFY(!c.hasRoot(root));
        c.addSyntheticRoot(root, 42);
        // Idempotent: a second add is a no-op (no duplicate row, same path).
        c.addSyntheticRoot(root, 99);

        QVERIFY(c.hasRoot(root));
        QVERIFY(c.isSyntheticRoot(root));
        // The synthetic root is trusted — no founding card, no confirmRoot step.
        QVERIFY(c.isRootConfirmed(root));
        QVERIFY(!c.isRootHidden(root));

        // The roots() map surfaces the new fields so QML + the library can route
        // a muted chip + a remove that hides instead of deletes.
        const QVariantList roots = c.roots();
        QCOMPARE(roots.size(), 1);
        const QVariantMap m = roots.at(0).toMap();
        QString expectedPath = QDir::cleanPath(root);
#ifdef Q_OS_WIN
        expectedPath = expectedPath.toLower();
#endif
        QCOMPARE(m.value(QStringLiteral("path")).toString(), expectedPath);
        QCOMPARE(m.value(QStringLiteral("synthetic")).toBool(), true);
        QCOMPARE(m.value(QStringLiteral("hidden")).toBool(), false);
        QCOMPARE(m.value(QStringLiteral("confirmed")).toBool(), true);
        QCOMPARE(m.value(QStringLiteral("addedAtMs")).toLongLong(), qint64(42));
    }
    // Survives a reload — the synthetic marker + trusted state persist to disk.
    VaultConfig c2(tmp.path());
    QVERIFY(c2.hasRoot(root));
    QVERIFY(c2.isSyntheticRoot(root));
    QVERIFY(c2.isRootConfirmed(root));
    QVERIFY(!c2.isRootHidden(root));
}

void tst_vault_stores::config_remove_synthetic_root_hides_not_deletes()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = QStringLiteral("D:/Media");
    {
        VaultConfig c(tmp.path());
        c.addSyntheticRoot(root);
        QCOMPARE(c.roots().size(), 1);

        // The chip's remove: a synthetic root HIDES, never deletes. The files +
        // transfer history on the Downloads lane must survive untouched.
        c.removeRoot(root);
        QCOMPARE(c.roots().size(), 1);              // row still present
        QVERIFY(c.hasRoot(root));                  // path still known
        QVERIFY(c.isRootHidden(root));             // ...but hidden
        QVERIFY(!c.isRootConfirmed(root));         // hidden roots don't count as live

        // Restoring is setRootHidden(false) — a true toggle, no re-add needed.
        c.setRootHidden(root, false);
        QVERIFY(!c.isRootHidden(root));
        QVERIFY(c.isRootConfirmed(root));
        QCOMPARE(c.roots().size(), 1);

        // removeRootCompletely is the one true delete — for tests / a future
        // "forget this root entirely" affordance. Never the chip remove path.
        c.removeRootCompletely(root);
        QCOMPARE(c.roots().size(), 0);
        QVERIFY(!c.hasRoot(root));
    }
}

void tst_vault_stores::config_legacy_json_loads_clean_without_new_fields()
{
    // A config.json written before Slice 18 has roots without `synthetic`/`hidden`
    // fields. Loading it must not throw, and the new accessors must read those
    // fields as their documented defaults (synthetic=false, hidden=false) so a
    // legacy user-root behaves exactly as before.
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QByteArray legacy = QByteArrayLiteral(
        "{ \"version\": 1, \"roots\": ["
        "  { \"path\": \"d:/legacy\", \"confirmed\": true, \"addedAtMs\": 7 }"
        "], \"scanIgnore\": [], \"hidden\": [], \"kinds\": {} }");
    writeRaw(QDir(tmp.path()).filePath(QStringLiteral("config.json")), legacy);

    VaultConfig c(tmp.path());
    const QString legacyRoot = QStringLiteral("d:/legacy");
    QVERIFY(c.hasRoot(legacyRoot));
    QVERIFY(!c.isSyntheticRoot(legacyRoot));   // default false
    QVERIFY(!c.isRootHidden(legacyRoot));      // default false
    QVERIFY(c.isRootConfirmed(legacyRoot));    // unchanged

    // And a synthetic root added on top coexists with the legacy user root.
    c.addSyntheticRoot(QStringLiteral("D:/Downloads"));
    QCOMPARE(c.roots().size(), 2);
}

void tst_vault_stores::id_is_stable_for_same_triple()
{
    const QString a = VaultIdentity::computeId(QStringLiteral("D:/A/x.cbz"), 100, 5);
    const QString b = VaultIdentity::computeId(QStringLiteral("D:/A/x.cbz"), 100, 5);
    QCOMPARE(a, b);
    QVERIFY(a.startsWith(QStringLiteral("vault:")));
    QCOMPARE(a.length(), 6 + 40); // "vault:" + full SHA-1 hex
    // A different size or mtime is a different identity.
    QVERIFY(a != VaultIdentity::computeId(QStringLiteral("D:/A/x.cbz"), 101, 5));
    QVERIFY(a != VaultIdentity::computeId(QStringLiteral("D:/A/x.cbz"), 100, 6));
}

void tst_vault_stores::id_normalizes_path()
{
#ifdef Q_OS_WIN
    QCOMPARE(VaultIdentity::computeId(QStringLiteral("D:\\A\\x.cbz"), 100, 5),
             VaultIdentity::computeId(QStringLiteral("D:/A/x.cbz"), 100, 5));
    QCOMPARE(VaultIdentity::computeId(QStringLiteral("D:/A/x.cbz"), 100, 5),
             VaultIdentity::computeId(QStringLiteral("d:/a/X.CBZ"), 100, 5));
#else
    QCOMPARE(VaultIdentity::computeId(QStringLiteral("/vault/A/./x.cbz"), 100, 5),
             VaultIdentity::computeId(QStringLiteral("/vault/A/x.cbz"), 100, 5));
#endif
}

void tst_vault_stores::id_preserves_android_content_uri()
{
    const QString uri = QStringLiteral(
        "content://com.android.providers.media.documents/document/video%3A42");
    QCOMPARE(VaultIdentity::normalizePath(uri), uri);
    QCOMPARE(VaultIdentity::computeId(uri, 123, 456),
             VaultIdentity::computeId(uri, 123, 456));
}

void tst_vault_stores::reconcile_rename_reattaches_progress()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto a = tmp.filePath(QStringLiteral("a.cbz"));
    const auto b = tmp.filePath(QStringLiteral("b.cbz"));
    writeRaw(a, QByteArray(100, 'a'));
    const auto mtime = QFileInfo(a).lastModified().toMSecsSinceEpoch();
    VaultIdentity id(tmp.path());

    const auto r1 = id.reconcile({ {a, 100, mtime} });
    QCOMPARE(r1.fresh.size(), 1);
    const QString idA = VaultIdentity::computeId(a, 100, mtime);
    QVERIFY(id.knows(idA));

    // Rename a.cbz -> b.cbz (size + mtime preserved) — the unique-signature case.
    QVERIFY(QFile::rename(a, b));
    const auto r2 = id.reconcile({ {b, 100, mtime} });
    QCOMPARE(r2.migrated.size(), 1);
    const QString cidB = VaultIdentity::computeId(b, 100, mtime);
    QCOMPARE(r2.migrated.first().at(0), idA);  // oldId
    QCOMPARE(r2.migrated.first().at(1), cidB); // newComputedId
    QCOMPARE(id.resolve(cidB), idA);           // progress follows the rename
    QCOMPARE(id.idForFile(b, 100, mtime), idA);
    QCOMPARE(id.pathAliases().size(), 1);       // Reader 2 bridge record
}

void tst_vault_stores::unchangedScanEstablishesMoveProofForLegacyEntry()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto a = tmp.filePath("a.epub");
    const auto b = tmp.filePath("b.epub");
    writeRaw(a, "book");
    const auto mtime = QFileInfo(a).lastModified().toMSecsSinceEpoch();
    const QString oldId = VaultIdentity::computeId(a, 4, mtime);
    const QJsonObject entry{{"id", oldId}, {"path", a}, {"size", 4}, {"mtimeMs", mtime}};
    const QJsonObject legacy{{"version", 1}, {"entries", QJsonArray{entry}}};
    writeRaw(tmp.filePath("identity.json"), QJsonDocument(legacy).toJson());
    VaultIdentity(tmp.path()).reconcile({{a, 4, mtime}});
    QVERIFY(QFile::rename(a, b));
    VaultIdentity reloaded(tmp.path());
    QCOMPARE(reloaded.reconcile({{b, 4, mtime}}).migrated.size(), 1);
    QCOMPARE(reloaded.resolve(VaultIdentity::computeId(b, 4, mtime)), oldId);
}

void tst_vault_stores::unrelatedFileMustNotInheritMissingIdentity()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto a = tmp.filePath(QStringLiteral("a.cbz"));
    const auto b = tmp.filePath(QStringLiteral("b.cbz"));
    writeRaw(a, QByteArray(100, 'a'));
    writeRaw(b, QByteArray(100, 'b'));
    const auto when = QFileInfo(a).lastModified();
    QFile replacement(b);
    QVERIFY(replacement.open(QIODevice::ReadWrite));
    QVERIFY(replacement.setFileTime(when, QFileDevice::FileModificationTime));
    replacement.close();
    const auto mtime = when.toMSecsSinceEpoch();
    QCOMPARE(QFileInfo(b).lastModified().toMSecsSinceEpoch(), mtime);
    const auto oldId = VaultIdentity(tmp.path()).idForFile(a, 100, mtime);
    QVERIFY(QFile::remove(a));
    VaultIdentity reloaded(tmp.path());
    const auto result = reloaded.reconcileVerifiedMoves({{b, 100, mtime}}, {oldId});
    QVERIFY(result.migrated.isEmpty());
    QVERIFY(result.parked.contains(oldId));
    QVERIFY(reloaded.pathAliases().isEmpty());
    QVERIFY(reloaded.idForFile(b, 100, mtime) != oldId);
}

void tst_vault_stores::reconcile_two_candidate_ambiguity_does_not_migrate()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIdentity id(tmp.path());

    const QString idA = VaultIdentity::computeId(QStringLiteral("D:/lib/a.cbz"), 100, 5);
    id.reconcile({ {QStringLiteral("D:/lib/a.cbz"), 100, 5} }); // register A

    // A vanishes; TWO new files share A's (size, mtime) — genuinely ambiguous.
    const auto r = id.reconcile({ {QStringLiteral("D:/lib/b.cbz"), 100, 5},
                                  {QStringLiteral("D:/lib/c.cbz"), 100, 5} });
    QCOMPARE(r.migrated.size(), 0);          // never silently merged
    QVERIFY(r.parked.contains(idA));
    QCOMPARE(r.fresh.size(), 2);
    const QString cidB = VaultIdentity::computeId(QStringLiteral("D:/lib/b.cbz"), 100, 5);
    QVERIFY(id.resolve(cidB) != idA);
}

void tst_vault_stores::reconcile_two_old_one_new_ambiguity_does_not_migrate()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIdentity id(tmp.path());

    const QString oldA = QStringLiteral("D:/lib/a.cbz");
    const QString oldB = QStringLiteral("D:/lib/b.cbz");
    const QString idA = VaultIdentity::computeId(oldA, 100, 5);
    const QString idB = VaultIdentity::computeId(oldB, 100, 5);
    id.reconcile({{oldA, 100, 5}, {oldB, 100, 5}});

    const auto result = id.reconcile({{QStringLiteral("D:/lib/new.cbz"), 100, 5}});
    QCOMPARE(result.migrated.size(), 0);
    QVERIFY(result.parked.contains(idA));
    QVERIFY(result.parked.contains(idB));
    QCOMPARE(result.fresh.size(), 1);
    QVERIFY(id.resolve(VaultIdentity::computeId(QStringLiteral("D:/lib/new.cbz"), 100, 5))
            != idA);
    QVERIFY(id.resolve(VaultIdentity::computeId(QStringLiteral("D:/lib/new.cbz"), 100, 5))
            != idB);
}

void tst_vault_stores::reconcile_persists_across_reload()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto a = tmp.filePath(QStringLiteral("a.cbz"));
    const auto b = tmp.filePath(QStringLiteral("b.cbz"));
    writeRaw(a, QByteArray(100, 'a'));
    const auto mtime = QFileInfo(a).lastModified().toMSecsSinceEpoch();
    const QString idA = VaultIdentity::computeId(a, 100, mtime);
    const QString cidB = VaultIdentity::computeId(b, 100, mtime);
    {
        VaultIdentity id(tmp.path());
        id.reconcile({ {a, 100, mtime} });
        QVERIFY(QFile::rename(a, b));
        id.reconcile({ {b, 100, mtime} }); // migrate
    }
    {
        VaultIdentity id(tmp.path()); // reload from identity.json
        QCOMPARE(id.resolve(cidB), idA); // alias survived the round-trip
        QVERIFY(id.knows(idA));
    }
}

void tst_vault_stores::identity_changed_content_asks_and_remembers_same_media()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIdentity id(tmp.path());
    const QString path = QStringLiteral("D:/lib/known.cbz");
    const QString oldId = VaultIdentity::computeId(path, 100, 1000);
    id.reconcile({{path, 100, 1000}});

    const auto changed = id.reconcile({{path, 101, 5000}});
    QCOMPARE(changed.ceremonies.size(), 1);
    QCOMPARE(changed.ceremonies.first().at(0), QStringLiteral("changed-content"));
    const QString relationship = changed.ceremonies.first().at(1);
    const QString newId = VaultIdentity::computeId(path, 101, 5000);
    QVERIFY(id.decideCeremony(relationship, QStringLiteral("same-media")));
    QCOMPARE(id.resolve(newId), oldId);

    // The remembered relationship carries the same media identity through another material
    // replacement without raising a second prompt.
    const auto remembered = id.reconcile({{path, 102, 9000}});
    QCOMPARE(remembered.ceremonies.size(), 0);
    QCOMPARE(id.resolve(VaultIdentity::computeId(path, 102, 9000)), oldId);
}

void tst_vault_stores::identity_changed_content_tolerance_boundary_is_material()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIdentity id(tmp.path());
    const QString path = QStringLiteral("D:/lib/tolerant.cbz");
    id.reconcile({{path, 100, 1000}});

    const auto within = id.reconcile({{path, 100, 2500}});
    QCOMPARE(within.ceremonies.size(), 0);
    const auto beyond = id.reconcile({{path, 100, 4501}});
    QCOMPARE(beyond.ceremonies.size(), 1);
    QCOMPARE(beyond.ceremonies.first().at(0), QStringLiteral("changed-content"));
}

void tst_vault_stores::identity_copy_asks_and_remembers_separate_state()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIdentity id(tmp.path());
    const QString oldPath = QStringLiteral("D:/lib/original.cbz");
    const QString copyPath = QStringLiteral("D:/other/copy.cbz");
    const QString oldId = VaultIdentity::computeId(oldPath, 100, 5);
    const QString copyId = VaultIdentity::computeId(copyPath, 100, 5);
    id.reconcile({{oldPath, 100, 5}});

    const auto copy = id.reconcile({{oldPath, 100, 5}, {copyPath, 100, 5}});
    QCOMPARE(copy.ceremonies.size(), 1);
    QCOMPARE(copy.ceremonies.first().at(0), QStringLiteral("likely-copy"));
    const QString relationship = copy.ceremonies.first().at(1);
    QVERIFY(id.decideCeremony(relationship, QStringLiteral("separate-copy")));
    QVERIFY(id.resolve(copyId) != oldId);

    const auto remembered = id.reconcile({{oldPath, 100, 5}, {copyPath, 100, 5}});
    QCOMPARE(remembered.ceremonies.size(), 0);
    {
        VaultIdentity reloaded(tmp.path());
        const auto afterReload = reloaded.reconcile({{oldPath, 100, 5}, {copyPath, 100, 5}});
        QCOMPARE(afterReload.ceremonies.size(), 0);
    }
}

void tst_vault_stores::verified_import_copy_respects_safety_checks_data()
{
    QTest::addColumn<QByteArray>("copyBytes");
    QTest::addColumn<bool>("share");
    QTest::addColumn<bool>("canShare");
    QTest::addColumn<bool>("cancelled");
    QTest::addColumn<bool>("modified");
    QTest::addColumn<bool>("applied");

    QTest::newRow("identical") << QByteArray("book") << true << true << false << false << true;
    QTest::newRow("same-size-unrelated") << QByteArray("news") << true << true << false << false << false;
    QTest::newRow("saved-progress") << QByteArray("book") << true << false << false << false << false;
    QTest::newRow("cancelled") << QByteArray("book") << true << true << true << false << false;
    QTest::newRow("changed-after-verification") << QByteArray("book") << true << true << false << true << false;
    QTest::newRow("keep-separate") << QByteArray("news") << false << false << false << false << true;
}

void tst_vault_stores::verified_import_copy_respects_safety_checks()
{
    QFETCH(QByteArray, copyBytes);
    QFETCH(bool, share);
    QFETCH(bool, canShare);
    QFETCH(bool, cancelled);
    QFETCH(bool, modified);
    QFETCH(bool, applied);

    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const auto modifiedAt = QDateTime::fromMSecsSinceEpoch(1700000000000LL);
    const auto seed = [&](const QString& path, const QByteArray& contents) {
        QFile file(path);
        return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size()
            && file.flush() && file.setFileTime(modifiedAt, QFileDevice::FileModificationTime);
    };

    const auto originalPath = dir.filePath(QStringLiteral("original.epub"));
    const auto copyPath = dir.filePath(QStringLiteral("copy.epub"));
    QVERIFY(seed(originalPath, QByteArray("book")));
    QVERIFY(seed(copyPath, copyBytes));

    VaultIdentity registry(dir.path());
    const auto originalId = registry.idForFile(originalPath, 4, modifiedAt.toMSecsSinceEpoch());
    const auto first = registry.observeFiles({{copyPath, 4, modifiedAt.toMSecsSinceEpoch()}}).first();
    QVERIFY(first.value(QStringLiteral("newImportCopy")).toBool());
    const auto relationship = first.value(QStringLiteral("relationship")).toString();
    const auto pending = registry.pendingImportCopy(relationship);
    QVERIFY(pending.has_value());
    const auto again = registry.observeFile(copyPath, 4, modifiedAt.toMSecsSinceEpoch());
    QVERIFY(!again.value(QStringLiteral("newImportCopy")).toBool());

    const std::atomic_bool cancellation(cancelled);
    QList<VaultIdentity::ImportCopy> verified;
    if (VaultIdentity::verifyImportCopy(*pending, share, cancellation))
        verified.append(*pending);
    if (modified)
        QVERIFY(seed(copyPath, QByteArray("changed")));
    const auto choice = share ? QStringLiteral("use-existing-state") : QStringLiteral("separate-copy");
    const auto resolved = registry.decideVerifiedImportCopies(verified, choice,
                                                               [canShare](const auto&) { return canShare; });
    QCOMPARE(resolved.contains(relationship), applied);
    QCOMPARE(registry.pendingImportCopy(relationship).has_value(), !applied);

    VaultIdentity reopened(dir.path());
    QCOMPARE(reopened.resolve(pending->copyId), applied && share ? originalId : pending->copyId);
}

void tst_vault_stores::reader2_book_state_migrates_with_identity_alias()
{
    QStandardPaths::setTestModeEnabled(true);
    const QString storeDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                              + QStringLiteral("/book_reader");
    QDir(storeDir).removeRecursively();

    const QString oldPath = QStringLiteral("D:/books/old.epub");
    const QString newPath = QStringLiteral("D:/books/new.epub");
    const QString oldKey = BookStores::keyFor(oldPath);
    const QJsonObject progress{{QStringLiteral("page"), 17}};
    const QJsonArray bookmarks{QJsonObject{{QStringLiteral("id"), QStringLiteral("bm-1")}}};
    const QJsonArray annotations{QJsonObject{{QStringLiteral("id"), QStringLiteral("an-1")}}};
    BookStores::writeStore(QStringLiteral("progress.json"), QJsonObject{{oldKey, progress}});
    BookStores::writeStore(QStringLiteral("bookmarks.json"), QJsonObject{{oldKey, bookmarks}});
    BookStores::writeStore(QStringLiteral("annotations.json"), QJsonObject{{oldKey, annotations}});

    QVERIFY(VaultBookStateMigrator::migrate(oldPath, newPath));
    const QString newKey = BookStores::keyFor(newPath);
    QCOMPARE(BookStores::get(QStringLiteral("progress.json"), newKey).value(QStringLiteral("page")),
             QJsonValue(17));
    QCOMPARE(BookStores::listGet(QStringLiteral("bookmarks.json"), newKey).size(), 1);
    QCOMPARE(BookStores::listGet(QStringLiteral("annotations.json"), newKey).size(), 1);
    QVERIFY(!VaultBookStateMigrator::migrate(oldPath, newPath)); // idempotent, collision-safe

    QDir(storeDir).removeRecursively();
}

void tst_vault_stores::reader2_destination_collision_preserves_existing_state()
{
    QStandardPaths::setTestModeEnabled(true);
    const QString storeDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                              + QStringLiteral("/book_reader");
    QDir(storeDir).removeRecursively();

    const QString oldPath = QStringLiteral("D:/books/old.epub");
    const QString newPath = QStringLiteral("D:/books/new.epub");
    const QString oldKey = BookStores::keyFor(oldPath);
    const QString newKey = BookStores::keyFor(newPath);
    BookStores::writeStore(QStringLiteral("progress.json"),
                           QJsonObject{{oldKey, QJsonObject{{QStringLiteral("page"), 17}}},
                                       {newKey, QJsonObject{{QStringLiteral("page"), 99}}}});
    QVERIFY(!VaultBookStateMigrator::migrate(oldPath, newPath));
    QCOMPARE(BookStores::get(QStringLiteral("progress.json"), newKey)
                 .value(QStringLiteral("page")),
             QJsonValue(99));
    QDir(storeDir).removeRecursively();
}

void tst_vault_stores::recent_records_dedups_caps_and_reloads()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());

    // a real file for the availability check; a made-up path stays unavailable
    const QString real = QDir(tmp.path()).filePath(QStringLiteral("here.cbz"));
    writeRaw(real, QByteArrayLiteral("x"));
    const QString gone = QStringLiteral("D:/nope/missing.cbz");

    {
        VaultRecent r(tmp.path());
        r.record(gone, QStringLiteral("Missing"), QStringLiteral("comic"), QStringLiteral("vault:1"));
        r.record(real, QStringLiteral("Here"), QStringLiteral("comic"), QStringLiteral("vault:2"));
        QCOMPARE(r.count(), 2);

        const QVariantList items = r.items();
        QCOMPARE(items.size(), 2);
        QCOMPARE(items.at(0).toMap().value(QStringLiteral("path")).toString(), real); // most-recent-first
        QVERIFY(items.at(0).toMap().value(QStringLiteral("available")).toBool());     // exists on disk
        QVERIFY(!items.at(1).toMap().value(QStringLiteral("available")).toBool());    // dead path shows state

        // dedup: re-recording the missing one moves it to the front, count stays 2
        r.record(gone, QStringLiteral("Missing"), QStringLiteral("comic"), QStringLiteral("vault:1"));
        QCOMPARE(r.count(), 2);
        QCOMPARE(r.items().at(0).toMap().value(QStringLiteral("path")).toString(), gone);

        // cap at kMax
        for (int i = 0; i < VaultRecent::kMax + 5; ++i)
            r.record(QStringLiteral("D:/f/%1.cbz").arg(i), QStringLiteral("f"),
                     QStringLiteral("comic"), QStringLiteral("vault:f%1").arg(i));
        QCOMPARE(r.count(), VaultRecent::kMax);
    }
    // survives restart (round-trip through open-recent.json)
    VaultRecent r2(tmp.path());
    QCOMPARE(r2.count(), VaultRecent::kMax);
}

void tst_vault_stores::recent_clear_wipes_shortcuts_not_progress()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());

    // a stand-in for the SEPARATE progress store that lives beside the recent store
    const QString progress = QDir(tmp.path()).filePath(QStringLiteral("progress.json"));
    const QByteArray progressBytes = QByteArrayLiteral("{\"vault:2\":{\"page\":7}}");
    writeRaw(progress, progressBytes);

    VaultRecent r(tmp.path());
    r.record(QStringLiteral("D:/a.cbz"), QStringLiteral("A"), QStringLiteral("comic"), QStringLiteral("vault:2"));
    r.record(QStringLiteral("D:/b.mp4"), QStringLiteral("B"), QStringLiteral("video"), QStringLiteral("vault:3"));
    QCOMPARE(r.count(), 2);

    r.clear();
    QCOMPARE(r.count(), 0);          // shortcuts wiped
    QVERIFY(r.items().isEmpty());

    // reading progress is a SEPARATE store — Clear must never touch it
    QVERIFY(QFileInfo::exists(progress));
    QFile pf(progress);
    QVERIFY(pf.open(QIODevice::ReadOnly));
    QCOMPARE(pf.readAll(), progressBytes);
}

QTEST_GUILESS_MAIN(tst_vault_stores)
#include "tst_vault_stores.moc"
