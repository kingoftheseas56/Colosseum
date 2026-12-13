#include "VaultIdentity.h"

#include "VaultStoreIo.h"
#include "VaultLocation.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QSet>
#include <QVariantMap>

#include <utility>

#ifdef Q_OS_WIN
#include <QtCore/qt_windows.h>
#elif defined(Q_OS_UNIX)
#include <sys/stat.h>
#endif

// Size and modification time only locate candidates. Keep a file identifier
// with its volume and creation time to guard against recycled file numbers.
static QString fileKeyForMove(const QString &path)
{
#ifdef Q_OS_WIN
    const auto native = QDir::toNativeSeparators(path);
    HANDLE handle = CreateFileW(reinterpret_cast<LPCWSTR>(native.utf16()), FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (handle == INVALID_HANDLE_VALUE)
        return {};
    BY_HANDLE_FILE_INFORMATION info{};
    const bool ok = GetFileInformationByHandle(handle, &info);
    CloseHandle(handle);
    if (!ok || (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))
        || !info.dwVolumeSerialNumber || !(info.nFileIndexHigh || info.nFileIndexLow)
        || !(info.ftCreationTime.dwHighDateTime || info.ftCreationTime.dwLowDateTime))
        return {};
    return QStringLiteral("win:%1:%2:%3:%4:%5").arg(info.dwVolumeSerialNumber)
        .arg(info.nFileIndexHigh).arg(info.nFileIndexLow)
        .arg(info.ftCreationTime.dwHighDateTime).arg(info.ftCreationTime.dwLowDateTime);
#elif defined(Q_OS_UNIX)
    struct stat info{};
    if (::lstat(QFile::encodeName(path).constData(), &info) || !S_ISREG(info.st_mode) || !info.st_ino)
        return {};
    const auto birth = QFileInfo(path).birthTime();
    if (!birth.isValid())
        return {};
    return QStringLiteral("unix:%1:%2:%3").arg(quint64(info.st_dev)).arg(quint64(info.st_ino))
        .arg(birth.toMSecsSinceEpoch());
#else
    Q_UNUSED(path);
    return {};
#endif
}

VaultIdentity::VaultIdentity(QString vaultDir, QObject* parent)
    : QObject(parent), m_dir(std::move(vaultDir))
{
    load();
}

QString VaultIdentity::normalizePath(const QString& path)
{
    return VaultLocation::normalize(path);
}

QString VaultIdentity::computeId(const QString& path, qint64 size, qint64 mtimeMs)
{
    const QString basis = normalizePath(path) + QStringLiteral("::")
        + QString::number(size) + QStringLiteral("::") + QString::number(mtimeMs);
    const QByteArray digest =
        QCryptographicHash::hash(basis.toUtf8(), QCryptographicHash::Sha1).toHex();
    return QStringLiteral("vault:") + QString::fromLatin1(digest);
}

void VaultIdentity::load()
{
    const QJsonObject doc = VaultStoreIo::load(m_dir, QStringLiteral("identity.json"));
    m_recoverUnresolvedCandidates = doc.value("legacyAdmissionReview").toBool()
        || (!doc.isEmpty() && !doc.value("pendingCeremonies").isArray());

    for (const auto& v : doc.value(QStringLiteral("entries")).toArray()) {
        const QJsonObject o = v.toObject();
        Entry e;
        e.id = o.value(QStringLiteral("id")).toString();
        e.path = o.value(QStringLiteral("path")).toString();
        e.fileKey = o.value(QStringLiteral("fileKey")).toString();
        e.size = o.value(QStringLiteral("size")).toVariant().toLongLong();
        e.mtimeMs = o.value(QStringLiteral("mtimeMs")).toVariant().toLongLong();
        if (!e.id.isEmpty())
            m_byId.insert(e.id, e);
    }
    for (const auto& v : doc.value(QStringLiteral("aliases")).toArray()) {
        const QJsonObject o = v.toObject();
        const QString c = o.value(QStringLiteral("computed")).toString();
        const QString canon = o.value(QStringLiteral("canonical")).toString();
        if (!c.isEmpty() && !canon.isEmpty())
            m_alias.insert(c, canon);
    }
    for (const auto& v : doc.value(QStringLiteral("pathAliases")).toArray()) {
        const QJsonObject o = v.toObject();
        m_pathAliases.append({o.value(QStringLiteral("oldPath")).toString(),
                              o.value(QStringLiteral("newPath")).toString()});
    }
    for (const auto& v : doc.value(QStringLiteral("ceremonyDecisions")).toArray()) {
        const QJsonObject o = v.toObject();
        const QString relationship = o.value(QStringLiteral("relationship")).toString();
        const QString choice = o.value(QStringLiteral("choice")).toString();
        const bool valid = (relationship.startsWith("changed-content|")
                            && (choice == "same-media" || choice == "new-media"))
            || (relationship.startsWith("likely-copy|")
                            && (choice == "use-existing-state" || choice == "separate-copy"));
        if (valid) m_decisions.insert(relationship, choice);
    }
    // Registration is not consent: unresolved candidates must survive restart.
    for (const auto& value : doc.value(QStringLiteral("pendingCeremonies")).toArray()) {
        const auto o = value.toObject();
        const QString type = o.value("type").toString();
        const QString oldId = o.value("oldId").toString();
        const QString newId = o.value("newId").toString();
        const QString oldPath = o.value("oldPath").toString();
        const QString newPath = o.value("newPath").toString();
        const QString relationship = o.value("relationship").toString();
        if ((type != QLatin1String("changed-content") && type != QLatin1String("likely-copy"))
            || oldId == newId || !m_byId.contains(oldId) || !m_byId.contains(newId)
            || oldPath.isEmpty() || newPath.isEmpty()
            || relationship != relationshipKey(type, oldId, newPath)
            || normalizePath(m_byId.value(newId).path) != normalizePath(newPath)
            || normalizePath(m_byId.value(oldId).path) != normalizePath(oldPath)) {
            m_recoverUnresolvedCandidates = true;
            continue; // Cached admission below reconstructs malformed/legacy candidates.
        }
        if (!m_decisions.contains(relationship))
            rememberPending({type, relationship, oldId, newId, oldPath, newPath});
    }
}

void VaultIdentity::persist()
{
    if (m_deferPersist) { m_persistPending = true; return; }
    QJsonObject doc;
    doc.insert(QStringLiteral("version"), 1);
    // Preserve legacy review across unrelated writes until every candidate has
    // an explicit relationship decision; no admission is inferred from load.
    if (m_recoverUnresolvedCandidates) doc.insert(QStringLiteral("legacyAdmissionReview"), true);

    QJsonArray entries;
    for (const Entry& e : m_byId) {
        QJsonObject o;
        o.insert(QStringLiteral("id"), e.id);
        o.insert(QStringLiteral("path"), e.path);
        o.insert(QStringLiteral("size"), e.size);
        o.insert(QStringLiteral("mtimeMs"), e.mtimeMs);
        if (!e.fileKey.isEmpty()) o.insert(QStringLiteral("fileKey"), e.fileKey);
        entries.append(o);
    }
    doc.insert(QStringLiteral("entries"), entries);

    QJsonArray aliases;
    for (auto it = m_alias.constBegin(); it != m_alias.constEnd(); ++it) {
        QJsonObject o;
        o.insert(QStringLiteral("computed"), it.key());
        o.insert(QStringLiteral("canonical"), it.value());
        aliases.append(o);
    }
    doc.insert(QStringLiteral("aliases"), aliases);

    QJsonArray pathAliases;
    for (const QStringList& pa : m_pathAliases) {
        if (pa.size() != 2)
            continue;
        QJsonObject o;
        o.insert(QStringLiteral("oldPath"), pa.at(0));
        o.insert(QStringLiteral("newPath"), pa.at(1));
        pathAliases.append(o);
    }
    doc.insert(QStringLiteral("pathAliases"), pathAliases);

    QJsonArray ceremonyDecisions;
    for (auto it = m_decisions.constBegin(); it != m_decisions.constEnd(); ++it) {
        QJsonObject o;
        o.insert(QStringLiteral("relationship"), it.key());
        o.insert(QStringLiteral("choice"), it.value());
        ceremonyDecisions.append(o);
    }
    doc.insert(QStringLiteral("ceremonyDecisions"), ceremonyDecisions);

    QJsonArray pendingCeremonies;
    for (const auto& fields : m_pending)
        pendingCeremonies.append(QJsonObject::fromVariantMap(ceremonyMap(fields)));
    doc.insert(QStringLiteral("pendingCeremonies"), pendingCeremonies);

    VaultStoreIo::save(m_dir, QStringLiteral("identity.json"), doc);
    emit changed();
}

bool VaultIdentity::withinMtimeTolerance(qint64 a, qint64 b)
{
    constexpr qint64 kToleranceMs = 2000;
    return qAbs(a - b) <= kToleranceMs;
}

QString VaultIdentity::relationshipKey(const QString& type, const QString& oldId,
                                       const QString& path)
{
    return type + QLatin1Char('|') + oldId + QLatin1Char('|') + normalizePath(path);
}

QVariantMap VaultIdentity::ceremonyMap(const QStringList& fields) const
{
    QVariantMap out;
    if (fields.size() < 6)
        return out;
    out.insert(QStringLiteral("prompt"), true);
    out.insert(QStringLiteral("type"), fields.at(0));
    out.insert(QStringLiteral("relationship"), fields.at(1));
    out.insert(QStringLiteral("oldId"), fields.at(2));
    out.insert(QStringLiteral("newId"), fields.at(3));
    out.insert(QStringLiteral("oldPath"), fields.at(4));
    out.insert(QStringLiteral("newPath"), fields.at(5));
    return out;
}

void VaultIdentity::rememberPending(const QStringList& fields)
{
    if (fields.size() >= 6)
        m_pending.insert(fields.at(1), fields);
}

QString VaultIdentity::resolve(const QString& id) const
{
    return m_alias.value(id, id);
}

bool VaultIdentity::knows(const QString& id) const
{
    return m_byId.contains(id) || m_alias.contains(id);
}

QString VaultIdentity::idForFile(const QString& path, qint64 size, qint64 mtimeMs)
{
    return observeFile(path, size, mtimeMs).value(QStringLiteral("id")).toString();
}

QList<QVariantMap> VaultIdentity::observeFiles(const QList<FileFacts>& files)
{
    const bool alreadyDeferred = m_deferPersist;
    m_deferPersist = true;
    const bool ownsBatch = !m_batch.has_value() && files.size() > 1;
    if (ownsBatch) {
        m_batch.emplace();
        for (const Entry& e : std::as_const(m_byId)) noteBatchEntry(e);
    }
    QList<QVariantMap> results;
    results.reserve(files.size());
    for (const auto& file : files)
        results.append(observeFile(file.path, file.size, file.mtimeMs));
    if (ownsBatch) m_batch.reset();
    m_deferPersist = alreadyDeferred;
    if (!alreadyDeferred && m_persistPending) {
        m_persistPending = false;
        persist();
    }
    return results;
}

void VaultIdentity::noteBatchEntry(const Entry& entry)
{
    if (!m_batch) return;
    m_batch->byPath[normalizePath(entry.path)].insert(entry.id);
    m_batch->bySignature[{entry.size, entry.mtimeMs}].insert(entry.id);
}

QVariantMap VaultIdentity::observeFile(const QString& path, qint64 size, qint64 mtimeMs)
{
    const QString cid = computeId(path, size, mtimeMs);
    QVariantMap out;
    out.insert(QStringLiteral("id"), cid);
    // Explicit local playback still needs its stable progress id.
    if (m_personalPaths.excludes(path))
        return out;
    for (const auto& fields : m_pending) {
        if (fields.size() >= 6 && !m_personalPaths.excludes(fields.at(4))
            && !m_personalPaths.excludes(fields.at(5)) && (fields.at(3) == resolve(cid)
                || normalizePath(fields.at(5)) == normalizePath(path))) {
            const auto prompt = ceremonyMap(fields);
            for (auto it = prompt.constBegin(); it != prompt.constEnd(); ++it) out.insert(it.key(), it.value());
            return out;
        }
    }
    if (m_alias.contains(cid)) {
        const QString canonical = m_alias.value(cid);
        if (m_recoverUnresolvedCandidates && m_byId.contains(canonical)) {
            const auto candidate = m_byId.value(canonical);
            // A legacy rename alias can still point at an unapproved candidate.
            // Only block when conflicting registry facts demonstrate ambiguity;
            // a plain unique rename remains admitted.
            QSet<QString> visitedPaths{normalizePath(path)};
            QStringList pendingPaths{normalizePath(path)};
            QList<QStringList> provenance;
            while (!pendingPaths.isEmpty()) {
                const QString destination = pendingPaths.takeLast();
                for (const auto& pa : m_pathAliases) {
                    if (pa.size() != 2 || m_personalPaths.excludes(pa.at(0))
                        || m_personalPaths.excludes(pa.at(1)) || normalizePath(pa.at(1)) != destination) continue;
                    provenance.append(pa);
                    const QString predecessor = normalizePath(pa.at(0));
                    if (!visitedPaths.contains(predecessor)) {
                        visitedPaths.insert(predecessor);
                        pendingPaths.append(predecessor);
                    }
                }
            }
            for (const auto& pa : provenance) {
                for (const auto& other : m_byId) {
                    if (other.id==canonical || m_personalPaths.excludes(other.path)) continue;
                    const bool changed = (normalizePath(other.path)==normalizePath(pa.at(0))
                        || normalizePath(other.path)==normalizePath(path))
                        && (other.size!=candidate.size || !withinMtimeTolerance(other.mtimeMs,candidate.mtimeMs));
                    const bool copy = normalizePath(other.path)!=normalizePath(path)
                        && other.size==candidate.size && other.mtimeMs==candidate.mtimeMs;
                    if (!changed && !copy) continue;
                    const QString type=changed ? QStringLiteral("changed-content") : QStringLiteral("likely-copy");
                    const QString before=m_decisions.value(relationshipKey(type,other.id,pa.at(0)));
                    const QString after=m_decisions.value(relationshipKey(type,other.id,path));
                    const QString reverse=m_decisions.value(relationshipKey(type,canonical,other.path));
                    const auto approved=[changed](const QString &choice) {
                        return changed ? choice=="same-media" || choice=="new-media"
                            : choice=="use-existing-state" || choice=="separate-copy";
                    };
                    bool hasApproval = approved(before) || approved(after) || approved(reverse);
                    for (const auto& prior : provenance)
                        hasApproval = hasApproval || approved(m_decisions.value(relationshipKey(type, other.id, prior.at(0))));
                    if (hasApproval) continue;
                    out[QStringLiteral("id")]=QString();
                    out[QStringLiteral("error")]=QStringLiteral("This older library has ambiguous moved-file identities. Import is blocked to protect existing progress. Restore a known-good library backup before retrying.");
                    return out;
                }
            }
        }
        out[QStringLiteral("id")] = canonical;
        return out;
    }
    if (m_byId.contains(cid)) {
        // Older registries saved the candidate entry but dropped its pending
        // ceremony. A known computed ID alone cannot approve such a candidate.
        // Also reconstruct conservatively when a pending row was malformed.
        // Only entries sharing this path or this size/mtime can be "changed" or a "copy";
        // inside a batch, take just those instead of sorting every known id per file.
        QStringList ids;
        if (m_recoverUnresolvedCandidates) {
            if (m_batch) {
                QSet<QString> nearby = m_batch->byPath.value(normalizePath(path));
                nearby.unite(m_batch->bySignature.value({size, mtimeMs}));
                ids = QStringList(nearby.cbegin(), nearby.cend());
            } else {
                ids = m_byId.keys();
            }
        }
        ids.sort();
        for (const auto& otherId : ids) {
            if (otherId == cid) continue;
            const auto other = m_byId.value(otherId);
            if (m_personalPaths.excludes(other.path)) continue;
            bool unapprovedCandidate = false;
            for (const auto& pending : m_pending)
                if (pending.size() >= 6 && pending.at(3) == otherId) { unapprovedCandidate = true; break; }
            if (unapprovedCandidate) continue;
            const bool changed = normalizePath(other.path) == normalizePath(path)
                && (other.size != size || !withinMtimeTolerance(other.mtimeMs, mtimeMs));
            const bool copy = normalizePath(other.path) != normalizePath(path)
                && other.size == size && other.mtimeMs == mtimeMs && QFileInfo(other.path).exists();
            if (!changed && !copy) continue;
            const QString type = changed ? QStringLiteral("changed-content") : QStringLiteral("likely-copy");
            const QString relationship = relationshipKey(type, otherId, path);
            const QString forward = m_decisions.value(relationship);
            const QString reverse = m_decisions.value(relationshipKey(type, cid, other.path));
            const auto approved = [changed](const QString& choice) {
                return changed ? choice == QLatin1String("new-media") || choice == QLatin1String("same-media")
                    : choice == QLatin1String("separate-copy") || choice == QLatin1String("use-existing-state");
            };
            if (approved(forward) || approved(reverse)) continue;
            if (copy) {
                // Old storage has no provenance telling which equal-signature
                // copy was accepted first. Never invent a merge direction.
                out[QStringLiteral("id")] = QString();
                out[QStringLiteral("error")] = QStringLiteral("This older library has ambiguous copy identities. Import is blocked to protect existing progress. Restore a known-good library backup before retrying.");
                return out;
            }
            const QStringList fields{type, relationship, otherId, cid, other.path, path};
            rememberPending(fields); persist();
            const auto prompt = ceremonyMap(fields);
            for (auto it = prompt.constBegin(); it != prompt.constEnd(); ++it) out.insert(it.key(), it.value());
            return out;
        }
        m_byId[cid].path = path;
        noteBatchEntry(m_byId.value(cid));
        return out;
    }

    const QString normalized = normalizePath(path);
    Entry pathEntry;
    bool hasPathEntry = false;
    const auto matchesPath = [&](const Entry& e) {
        if (normalizePath(e.path) != normalized || e.id == cid) return false;
        pathEntry = e;
        hasPathEntry = true;
        return true;
    };
    if (m_batch) {
        for (const QString& id : m_batch->byPath.value(normalized)) {
            const auto it = m_byId.constFind(id);
            if (it != m_byId.cend() && matchesPath(*it)) break;
        }
    } else {
        for (const Entry& e : std::as_const(m_byId))
            if (matchesPath(e)) break;
    }
    auto registerFresh = [&]() {
        m_byId.insert(cid, Entry{cid, path, size, mtimeMs, fileKeyForMove(path)});
        noteBatchEntry(m_byId.value(cid));
    };
    if (hasPathEntry) {
        if (pathEntry.size == size && withinMtimeTolerance(pathEntry.mtimeMs, mtimeMs)) {
            m_alias.insert(cid, pathEntry.id);
            m_byId[pathEntry.id].path = path;
            m_byId[pathEntry.id].size = size;
            m_byId[pathEntry.id].mtimeMs = mtimeMs;
            m_byId[pathEntry.id].fileKey = fileKeyForMove(path);
            noteBatchEntry(m_byId.value(pathEntry.id));
            persist();
            out[QStringLiteral("id")] = pathEntry.id;
            return out;
        }
        const QString relationship = relationshipKey(QStringLiteral("changed-content"),
                                                      pathEntry.id, path);
        const QString choice = m_decisions.value(relationship);
        if (choice == QLatin1String("same-media")) {
            m_alias.insert(cid, pathEntry.id);
            m_byId[pathEntry.id].size = size;
            m_byId[pathEntry.id].mtimeMs = mtimeMs;
            m_byId[pathEntry.id].fileKey = fileKeyForMove(path);
            noteBatchEntry(m_byId.value(pathEntry.id));
            persist();
            out[QStringLiteral("id")] = pathEntry.id;
            return out;
        }
        registerFresh();
        const QStringList fields{QStringLiteral("changed-content"), relationship,
                                 pathEntry.id, cid, pathEntry.path, path};
        if (choice.isEmpty()) {
            rememberPending(fields);
            const QVariantMap prompt = ceremonyMap(fields);
            for (auto it = prompt.constBegin(); it != prompt.constEnd(); ++it)
                out.insert(it.key(), it.value());
        }
        persist();
        return out;
    }

    Entry copyEntry;
    int copyMatches = 0;
    const auto countCopy = [&](const Entry& e) {
        if (e.size != size || e.mtimeMs != mtimeMs || e.id == cid) return;
        if (m_personalPaths.excludes(e.path) || normalizePath(e.path) == normalized) return;
        if (QFileInfo(e.path).exists()) {
            copyEntry = e;
            ++copyMatches;
        }
    };
    if (m_batch) {
        for (const QString& id : m_batch->bySignature.value({size, mtimeMs})) {
            const auto it = m_byId.constFind(id);
            if (it != m_byId.cend()) countCopy(*it);
        }
    } else {
        for (const Entry& e : std::as_const(m_byId)) countCopy(e);
    }
    if (copyMatches == 1) {
        const QString relationship = relationshipKey(QStringLiteral("likely-copy"),
                                                      copyEntry.id, path);
        const QString choice = m_decisions.value(relationship);
        if (choice == QLatin1String("use-existing-state")) {
            m_alias.insert(cid, copyEntry.id);
            persist();
            out[QStringLiteral("id")] = copyEntry.id;
            return out;
        }
        registerFresh();
        const QStringList fields{QStringLiteral("likely-copy"), relationship,
                                 copyEntry.id, cid, copyEntry.path, path};
        if (choice.isEmpty()) {
            rememberPending(fields);
            out.insert(QStringLiteral("newImportCopy"), true);
            const QVariantMap prompt = ceremonyMap(fields);
            for (auto it = prompt.constBegin(); it != prompt.constEnd(); ++it)
                out.insert(it.key(), it.value());
        }
        persist();
        return out;
    }

    registerFresh();
    persist();
    return out;
}

QVariantList VaultIdentity::pendingCeremonies() const
{
    QVariantList out;
    for (const QStringList& fields : m_pending) {
        if (fields.size() >= 6 && !m_personalPaths.excludes(fields.at(4))
            && !m_personalPaths.excludes(fields.at(5)))
            out.append(ceremonyMap(fields));
    }
    return out;
}

bool VaultIdentity::decideFileCeremony(const QString& relationship, const QString& choice)
{
    const auto fields = m_pending.value(relationship);
    if (fields.size() < 6 || m_personalPaths.excludes(fields.at(4))
        || m_personalPaths.excludes(fields.at(5))) return false;
    const QFileInfo current(fields.at(5));
    if (!current.exists() || !current.isFile()) return false;
    const auto currentId = computeId(fields.at(5), current.size(), current.lastModified().toMSecsSinceEpoch());
    const auto candidate = m_byId.value(fields.at(3));
    if (resolve(currentId) != fields.at(3) || candidate.size != current.size()
        || candidate.mtimeMs != current.lastModified().toMSecsSinceEpoch()) {
        // The user saw a different candidate. Discard only its unapproved
        // registration, then let the same owner observe the current facts.
        m_pending.remove(relationship);
        if (!m_alias.contains(fields.at(3))) m_byId.remove(fields.at(3));
        for (auto alias = m_alias.begin(); alias != m_alias.end(); ) {
            if (alias.value() == fields.at(3)) alias = m_alias.erase(alias);
            else ++alias;
        }
        observeFile(fields.at(5), current.size(), current.lastModified().toMSecsSinceEpoch());
        persist();
        return false;
    }
    return decideCeremony(relationship, choice);
}

std::optional<VaultIdentity::ImportCopy> VaultIdentity::pendingImportCopy(const QString& relationship) const
{
    const auto fields = m_pending.value(relationship);
    if (fields.size() < 6 || fields.at(0) != QLatin1String("likely-copy")
        || m_personalPaths.excludes(fields.at(4)) || m_personalPaths.excludes(fields.at(5)))
        return std::nullopt;

    const auto original = m_byId.constFind(fields.at(2));
    const auto copy = m_byId.constFind(fields.at(3));
    if (original == m_byId.cend() || copy == m_byId.cend() || original == copy
        || m_alias.contains(copy->id)
        || normalizePath(original->path) != normalizePath(fields.at(4))
        || normalizePath(copy->path) != normalizePath(fields.at(5)))
        return std::nullopt;
    return ImportCopy{relationship, original->id, copy->id,
                      {original->path, original->size, original->mtimeMs},
                      {copy->path, copy->size, copy->mtimeMs}};
}

namespace {
bool matchesImportFacts(const VaultIdentity::FileFacts& facts)
{
    const QFileInfo info(facts.path);
    return !VaultLocation::isContentUri(facts.path) && info.isFile() && info.isReadable()
        && info.size() == facts.size && info.lastModified().toMSecsSinceEpoch() == facts.mtimeMs;
}

bool sameImportFacts(const VaultIdentity::FileFacts& a, const VaultIdentity::FileFacts& b)
{
    return a.path == b.path && a.size == b.size && a.mtimeMs == b.mtimeMs;
}
}

bool VaultIdentity::verifyImportCopy(const ImportCopy& pair, bool compareContents,
                                     const std::atomic_bool& cancelled)
{
    if (cancelled.load() || !matchesImportFacts(pair.original) || !matchesImportFacts(pair.copy))
        return false;
    if (!compareContents)
        return true;
    if (pair.original.size <= 0 || pair.original.size != pair.copy.size
        || QFileInfo(pair.original.path).suffix().compare(QFileInfo(pair.copy.path).suffix(),
                                                         Qt::CaseInsensitive) != 0)
        return false;

    QFile original(pair.original.path), copy(pair.copy.path);
    if (!original.open(QIODevice::ReadOnly) || !copy.open(QIODevice::ReadOnly))
        return false;
    constexpr qint64 chunkSize = 1024 * 1024;
    qint64 remaining = pair.original.size;
    while (remaining > 0 && !cancelled.load()) {
        const qint64 length = qMin(remaining, chunkSize);
        const QByteArray bytes = original.read(length);
        const QByteArray copyBytes = copy.read(length);
        if (bytes.size() != length || bytes != copyBytes)
            return false;
        remaining -= length;
    }
    return !cancelled.load() && remaining == 0
        && matchesImportFacts(pair.original) && matchesImportFacts(pair.copy);
}

QStringList VaultIdentity::decideVerifiedImportCopies(
    const QList<ImportCopy>& copies, const QString& choice,
    const std::function<bool(const ImportCopy&)>& canShare)
{
    if (choice != QLatin1String("separate-copy") && choice != QLatin1String("use-existing-state"))
        return {};
    const bool sharing = choice == QLatin1String("use-existing-state");
    const bool alreadyDeferred = m_deferPersist;
    m_deferPersist = true;
    QStringList applied;
    for (const auto& pair : copies) {
        const auto pending = pendingImportCopy(pair.relationship);
        if (!pending || pending->originalId != pair.originalId || pending->copyId != pair.copyId
            || !sameImportFacts(pending->original, pair.original)
            || !sameImportFacts(pending->copy, pair.copy)
            || !matchesImportFacts(pair.original) || !matchesImportFacts(pair.copy))
            continue;
        if (sharing && (m_alias.values().contains(pair.copyId) || !canShare || !canShare(pair)))
            continue;
        if (decideCeremony(pair.relationship, choice, true))
            applied.append(pair.relationship);
    }
    m_deferPersist = alreadyDeferred;
    if (!alreadyDeferred && m_persistPending) {
        m_persistPending = false;
        persist();
    }
    return applied;
}

bool VaultIdentity::decideCeremony(const QString& relationship, const QString& choice)
{
    return decideCeremony(relationship, choice, false);
}

bool VaultIdentity::decideCeremony(const QString& relationship, const QString& choice, bool keepOriginalPath)
{
    const auto it = m_pending.constFind(relationship);
    if (it == m_pending.constEnd() || it->size() < 6
        || m_personalPaths.excludes(it->at(4)) || m_personalPaths.excludes(it->at(5)))
        return false;
    const QString type = it->at(0);
    const bool valid = (type == QLatin1String("changed-content")
                            && (choice == QLatin1String("same-media")
                                || choice == QLatin1String("new-media")))
                       || (type == QLatin1String("likely-copy")
                            && (choice == QLatin1String("use-existing-state")
                                || choice == QLatin1String("separate-copy")));
    if (!valid)
        return false;

    m_decisions.insert(relationship, choice);
    if (choice == QLatin1String("same-media")
        || choice == QLatin1String("use-existing-state")) {
        const QString oldId = it->at(2);
        const QString newId = it->at(3);
        qint64 candidateSize = 0;
        qint64 candidateMtime = 0;
        if (m_byId.contains(newId)) {
            candidateSize = m_byId.value(newId).size;
            candidateMtime = m_byId.value(newId).mtimeMs;
        }
        for (auto alias = m_alias.begin(); alias != m_alias.end(); ++alias)
            if (alias.value() == newId) alias.value() = oldId;
        m_alias.insert(newId, oldId);
        if (m_byId.contains(newId) && newId != oldId)
            m_byId.remove(newId);
        if (!keepOriginalPath && m_byId.contains(oldId)) {
            m_byId[oldId].path = it->at(5);
            m_byId[oldId].fileKey = fileKeyForMove(it->at(5));
            if (candidateSize > 0 || candidateMtime > 0) {
                m_byId[oldId].size = candidateSize;
                m_byId[oldId].mtimeMs = candidateMtime;
            }
        }
    }
    m_pending.remove(relationship);
    persist();
    return true;
}

VaultIdentity::ReconcileResult VaultIdentity::reconcile(const QList<FileFacts>& current)
{
    return reconcile(current, nullptr);
}

VaultIdentity::ReconcileResult VaultIdentity::reconcileVerifiedMoves(
    const QList<FileFacts>& current, const QSet<QString>& confirmedMissing)
{
    return reconcile(current, &confirmedMissing);
}

VaultIdentity::ReconcileResult VaultIdentity::reconcile(
    const QList<FileFacts>& current, const QSet<QString>* confirmedMissing)
{
    ReconcileResult result;

    // Compute ids for the current scan; note which canonical entries are present
    // (either directly by id or via an existing alias).
    struct Item { QString cid; FileFacts f; };
    QList<Item> items;
    QSet<QString> canonicalsPresent;
    for (const FileFacts& f : current) {
        if (m_personalPaths.excludes(f.path)) continue;
        const QString cid = computeId(f.path, f.size, f.mtimeMs);
        items.append({cid, f});
        if (m_byId.contains(cid))
            canonicalsPresent.insert(cid);
        else if (m_alias.contains(cid))
            canonicalsPresent.insert(m_alias.value(cid));
    }

    // Fresh = current files whose id is neither a known canonical nor a known alias.
    QList<Item> fresh;
    for (const Item& it : items) {
        auto known = m_byId.find(m_alias.value(it.cid, it.cid));
        if (known == m_byId.end()) {
            fresh.append(it);
            continue;
        }
        if (known->id == it.cid)
            known->path = it.f.path;
        // An unchanged scan after upgrade can establish proof for later moves.
        // A copy sharing state via an explicit alias must not supply that proof.
        if (known->fileKey.isEmpty() && known->size == it.f.size && known->mtimeMs == it.f.mtimeMs
            && normalizePath(known->path) == normalizePath(it.f.path))
            known->fileKey = fileKeyForMove(it.f.path);
    }

    // Missing = registered canonical entries not present in this scan.
    QList<Entry> missing;
    for (const Entry& e : m_byId) {
        if ((!confirmedMissing || confirmedMissing->contains(e.id))
            && !canonicalsPresent.contains(e.id) && !m_personalPaths.excludes(e.path))
            missing.append(e);
    }

    // Narrow by metadata first, then require matching filesystem identity.
    auto signature = [](qint64 size, qint64 mtimeMs) {
        return QString::number(size) + QLatin1Char(':') + QString::number(mtimeMs);
    };
    QHash<QString, QList<int>> freshBySignature;
    for (int i = 0; i < fresh.size(); ++i)
        freshBySignature[signature(fresh.at(i).f.size, fresh.at(i).f.mtimeMs)].append(i);

    QHash<QString, QList<int>> missingBySignature;
    for (int i = 0; i < missing.size(); ++i)
        missingBySignature[signature(missing.at(i).size, missing.at(i).mtimeMs)].append(i);

    // Compare a fresh path only to its registered location. Forgotten roots
    // remain in the registry for progress continuity, even after a new source replaces them.
    QHash<QString, QString> firstIdByPath;
    QList<QString> presentIds;
    if (!fresh.isEmpty()) {
        firstIdByPath.reserve(m_byId.size());
        presentIds.reserve(canonicalsPresent.size());
        for (const Entry& entry : std::as_const(m_byId)) {
            const QString path = normalizePath(entry.path);
            if (!firstIdByPath.contains(path))
                firstIdByPath.insert(path, entry.id);
            if (canonicalsPresent.contains(entry.id))
                presentIds.append(entry.id);
        }
    }

    QSet<int> migratedFresh;
    // A known path whose facts changed materially is not a rename. Likewise, a fresh path
    // with an identical signature while its old canonical remains present is only a likely copy.
    // Both relationships are explicit ceremonies; an unambiguous rename below remains silent.
    for (int i = 0; i < fresh.size(); ++i) {
        const Item& candidate = fresh.at(i);
        const QString normalized = normalizePath(candidate.f.path);
        const auto knownPath = firstIdByPath.constFind(normalized);
        if (knownPath != firstIdByPath.cend()) {
            const Entry pathEntry = m_byId.value(knownPath.value());
            const QString relationship = relationshipKey(QStringLiteral("changed-content"),
                                                          pathEntry.id, candidate.f.path);
            const QString choice = m_decisions.value(relationship);
            if (pathEntry.size == candidate.f.size
                && withinMtimeTolerance(pathEntry.mtimeMs, candidate.f.mtimeMs)) {
                m_alias.insert(candidate.cid, pathEntry.id);
                m_byId[pathEntry.id].path = candidate.f.path;
                m_byId[pathEntry.id].size = candidate.f.size;
                m_byId[pathEntry.id].mtimeMs = candidate.f.mtimeMs;
                m_byId[pathEntry.id].fileKey = fileKeyForMove(candidate.f.path);
                migratedFresh.insert(i);
            } else if (choice == QLatin1String("same-media")) {
                m_alias.insert(candidate.cid, pathEntry.id);
                m_byId[pathEntry.id].path = candidate.f.path;
                m_byId[pathEntry.id].size = candidate.f.size;
                m_byId[pathEntry.id].mtimeMs = candidate.f.mtimeMs;
                m_byId[pathEntry.id].fileKey = fileKeyForMove(candidate.f.path);
                migratedFresh.insert(i);
            } else if (choice.isEmpty()) {
                const QStringList fields{QStringLiteral("changed-content"), relationship,
                                         pathEntry.id, candidate.cid, pathEntry.path,
                                         candidate.f.path};
                result.ceremonies.append(fields);
                rememberPending(fields);
            }
            continue;
        }

        Entry copyEntry;
        int copyMatches = 0;
        for (const QString& id : std::as_const(presentIds)) {
            const Entry& entry = *m_byId.constFind(id);
            if (entry.size != candidate.f.size || entry.mtimeMs != candidate.f.mtimeMs
                || m_personalPaths.excludes(entry.path) || normalizePath(entry.path) == normalized)
                continue;
            copyEntry = entry;
            ++copyMatches;
        }
        if (copyMatches != 1)
            continue;
        const QString relationship = relationshipKey(QStringLiteral("likely-copy"),
                                                      copyEntry.id, candidate.f.path);
        const QString choice = m_decisions.value(relationship);
        if (choice == QLatin1String("use-existing-state")) {
            m_alias.insert(candidate.cid, copyEntry.id);
            migratedFresh.insert(i);
        } else if (choice.isEmpty()) {
            const QStringList fields{QStringLiteral("likely-copy"), relationship,
                                     copyEntry.id, candidate.cid, copyEntry.path,
                                     candidate.f.path};
            result.ceremonies.append(fields);
            rememberPending(fields);
        }
    }

    for (auto it = missingBySignature.constBegin(); it != missingBySignature.constEnd(); ++it) {
        const QList<int>& oldIndexes = it.value();
        const QList<int> newIndexes = freshBySignature.value(it.key());
        if (oldIndexes.size() == 1 && newIndexes.size() == 1) {
            const Entry& oldEntry = missing.at(oldIndexes.first());
            const Item& candidate = fresh.at(newIndexes.first());
            // Legacy records without proof stay parked. Never inherit history
            // from a coincidental match, or supersede an explicit decision.
            if (oldEntry.fileKey.isEmpty() || migratedFresh.contains(newIndexes.first())
                || firstIdByPath.contains(normalizePath(candidate.f.path))
                || oldEntry.fileKey != fileKeyForMove(candidate.f.path)) {
                result.parked.append(oldEntry.id);
                continue;
            }
            m_alias.insert(candidate.cid, oldEntry.id);
            m_pathAliases.append({oldEntry.path, candidate.f.path});
            m_byId[oldEntry.id].path = candidate.f.path; // move the canonical entry's location
            // Moving a registered candidate does not approve its pending identity.
            const auto pendingBeforeMove = m_pending;
            for (auto pending = pendingBeforeMove.constBegin(); pending != pendingBeforeMove.constEnd(); ++pending) {
                auto fields = pending.value();
                if (fields.size() < 6) continue;
                if (fields.at(3) == oldEntry.id) {
                    m_pending.remove(pending.key());
                    fields[5] = candidate.f.path;
                    fields[1] = relationshipKey(fields.at(0), fields.at(2), fields.at(5));
                    rememberPending(fields);
                } else if (fields.at(2) == oldEntry.id) {
                    fields[4] = candidate.f.path;
                    rememberPending(fields);
                }
            }
            result.migrated.append({oldEntry.id, candidate.cid, oldEntry.path, candidate.f.path});
            migratedFresh.insert(newIndexes.first());
        } else {
            for (const int oldIndex : oldIndexes)
                result.parked.append(missing.at(oldIndex).id);
        }
    }

    // Register whatever remains fresh.
    for (int i = 0; i < fresh.size(); ++i) {
        if (migratedFresh.contains(i))
            continue;
        const Item& it = fresh.at(i);
        Entry e{it.cid, it.f.path, it.f.size, it.f.mtimeMs, fileKeyForMove(it.f.path)};
        m_byId.insert(it.cid, e);
        result.fresh.append(it.cid);
    }

    persist();
    return result;
}

QVariantList VaultIdentity::pathAliases() const
{
    QVariantList out;
    for (const QStringList& pa : m_pathAliases) {
        if (pa.size() != 2 || m_personalPaths.excludes(pa.at(0)) || m_personalPaths.excludes(pa.at(1)))
            continue;
        QVariantMap m;
        m[QStringLiteral("oldPath")] = pa.at(0);
        m[QStringLiteral("newPath")] = pa.at(1);
        out.append(m);
    }
    return out;
}

void VaultIdentity::relocateVerifiedDownloads(const QList<QPair<QString, QString>> &paths)
{
    QHash<QString, QString> idsByPath;
    for (auto it = m_byId.cbegin(); it != m_byId.cend(); ++it)
        idsByPath.insert(normalizePath(it->path), it.key());
    bool changed = false;
    for (const auto &path : paths) {
        const QString id = idsByPath.value(normalizePath(path.first));
        auto entry = m_byId.find(id);
        if (entry == m_byId.end())
            continue;
        const QFileInfo destination(path.second);
        if (!destination.isFile() || destination.isSymLink() || destination.size() != entry->size)
            continue;
        const qint64 mtime = destination.lastModified().toMSecsSinceEpoch();
        const QString computed = computeId(path.second, destination.size(), mtime);
        // The mover has already matched the entire file. It can make the path
        // handoff explicit even when scan-based size/mtime matching is ambiguous.
        if (computed != id)
            m_alias.insert(computed, id);
        m_pathAliases.append({entry->path, path.second});
        entry->path = path.second;
        entry->fileKey = fileKeyForMove(path.second);
        entry->mtimeMs = mtime;
        changed = true;
    }
    if (changed) {
        persist();
        emit this->changed();
    }
}
