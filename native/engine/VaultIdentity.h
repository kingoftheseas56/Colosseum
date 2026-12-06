#pragma once
// VaultIdentity — the content-addressed file identity registry (Slice 2). Gives
// every local file a stable id so its progress survives rename/move/restart
// (spec §8). The id is `vault:` + SHA-1 of `normalizedPath::size::mtimeMs`
// (Groundworks contract, decision 2 of the plan), so a plain rename yields a NEW
// computed id — and reconcile() re-attaches it: a known id whose file has
// vanished, matched by an UNIQUE fresh file of the same (size, mtimeMs)
// signature, is aliased to the new file so progress follows. Ambiguous matches
// (two candidates) are left parked, never silently merged — the "same content,
// new location" ceremony is Slice 21.
//
// File-backed JSON at <vaultDir>/identity.json via VaultStoreIo. Progress keys
// to resolve(computeId(...)); the recorded path aliases are the Reader 2 bridge
// hook (Slice 16 pairs them with BookStores::keyFor to migrate book state).

#include <QHash>
#include <QList>
#include <QPair>
#include <QSet>
#include "VaultLocation.h"

#include <atomic>
#include <functional>
#include <optional>

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

class VaultIdentity : public QObject
{
    Q_OBJECT

public:
    explicit VaultIdentity(QString vaultDir, QObject* parent = nullptr);

    // Pure id helpers.
    static QString normalizePath(const QString& path); // cleanPath (+ toLower on Windows)
    static QString computeId(const QString& path, qint64 size, qint64 mtimeMs);
    // Directory timestamps change as pages are added. Folder progress follows
    // the path; regular-file copy and rename heuristics cannot prove a folder match.
    static QString pageFolderId(const QString& path) { return computeId(path, -1, 0); }

    // The id to key this file's progress with, registering it if new. At open
    // time an unknown file is fresh unless its computed id is already an alias
    // (a prior reconcile migrated it); rename detection itself is reconcile()'s.
    Q_INVOKABLE QString idForFile(const QString& path, qint64 size, qint64 mtimeMs);
    Q_INVOKABLE QString resolve(const QString& id) const; // alias -> canonical
    Q_INVOKABLE bool knows(const QString& id) const;

    // Batch reconcile against a fresh scan's file facts. Migrates unambiguous
    // renames/moves so progress follows; parks the ambiguous/vanished. Pure over
    // (facts, registry) — the Qt Test drives it directly, no disk churn.
    struct FileFacts {
        QString path;
        qint64 size = 0;
        qint64 mtimeMs = 0;
    };
    // Same observations and ambiguity policy as observeFile, with one persistence
    // notification for the bounded batch. Does not approve identity ceremonies.
    QList<QVariantMap> observeFiles(const QList<FileFacts>& files);
    struct ImportCopy {
        QString relationship;
        QString originalId;
        QString copyId;
        FileFacts original;
        FileFacts copy;
    };
    std::optional<ImportCopy> pendingImportCopy(const QString& relationship) const;
    static bool verifyImportCopy(const ImportCopy& pair, bool compareContents,
                                 const std::atomic_bool& cancelled);
    QStringList decideVerifiedImportCopies(const QList<ImportCopy>& copies, const QString& choice,
                                           const std::function<bool(const ImportCopy&)>& canShare);
    struct ReconcileResult {
        // each: [oldId, newComputedId, oldPath, newPath]
        QList<QStringList> migrated;
        // each: [type, relationship, oldId, newId, oldPath, newPath]
        // type is changed-content or likely-copy; the caller presents the ceremony.
        QList<QStringList> ceremonies;
        QStringList fresh;  // newly registered ids
        QStringList parked; // known ids whose file vanished without a unique match
    };
    void setPersonalPaths(const VaultLocation::PersonalPaths& paths) { m_personalPaths = paths; }
    ReconcileResult reconcile(const QList<FileFacts>& current);
    // This caller supplied complete, same-volume absence evidence for exactly
    // these old identities. Never consider other detached/offline roots.
    ReconcileResult reconcileVerifiedMoves(const QList<FileFacts>& current,
                                           const QSet<QString>& confirmedMissing);

    // Shared launch/Vault observation seam. The returned map always contains `id`; when
    // `prompt` is true it also carries `type`, `relationship`, `oldId`, `newId`, `oldPath`,
    // and `newPath`. A remembered choice resolves the candidate immediately.
    Q_INVOKABLE QVariantMap observeFile(const QString& path, qint64 size, qint64 mtimeMs);
    Q_INVOKABLE QVariantList pendingCeremonies() const;
    Q_INVOKABLE bool decideCeremony(const QString& relationship, const QString& choice);
    // File-backed import decisions additionally fence changed bytes since the prompt.
    Q_INVOKABLE bool decideFileCeremony(const QString& relationship, const QString& choice);

    // Path aliases recorded by migrations (the Reader 2 bridge hook).
    Q_INVOKABLE QVariantList pathAliases() const; // [{oldPath, newPath}]
    void relocateVerifiedDownloads(const QList<QPair<QString, QString>> &paths);

signals:
    void changed();

private:
    struct Entry {
        QString id;
        QString path;
        qint64 size = 0;
        qint64 mtimeMs = 0;
    };

    void load();
    void persist();
    ReconcileResult reconcile(const QList<FileFacts>& current, const QSet<QString>* confirmedMissing);
    static bool withinMtimeTolerance(qint64 a, qint64 b);
    static QString relationshipKey(const QString& type, const QString& oldId,
                                   const QString& path);
    QVariantMap ceremonyMap(const QStringList& fields) const;
    void rememberPending(const QStringList& fields);
    bool decideCeremony(const QString& relationship, const QString& choice, bool keepOriginalPath);

    QHash<QString, Entry> m_byId;    // canonical id -> current entry
    QHash<QString, QString> m_alias; // computed id -> canonical id
    VaultLocation::PersonalPaths m_personalPaths;
    QList<QStringList> m_pathAliases; // [oldPath, newPath]
    QHash<QString, QString> m_decisions; // relationship -> same-media/new-media/use-existing-state/separate-copy
    QHash<QString, QStringList> m_pending; // relationship -> [type, relationship, oldId, newId, oldPath, newPath]
    // Legacy/malformed snapshots may have registered unapproved candidates.
    bool m_recoverUnresolvedCandidates = false;
    bool m_deferPersist = false;
    bool m_persistPending = false;
    // Built once per observeFiles() batch so each file looks up its path and
    // size/mtime peers directly instead of rescanning every known entry.
    // Lists hold candidate ids only; callers recheck the live entry.
    struct BatchLookup {
        QHash<QString, QSet<QString>> byPath;
        QHash<QPair<qint64, qint64>, QSet<QString>> bySignature;
    };
    std::optional<BatchLookup> m_batch;
    void noteBatchEntry(const Entry& entry);
    QString m_dir;
};
