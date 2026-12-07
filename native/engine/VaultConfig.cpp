#include "VaultConfig.h"

#include "VaultStoreIo.h"
#include "VaultLocation.h"

#include <QDir>
#include <QJsonArray>
#include <QVariantMap>

VaultConfig::VaultConfig(QString vaultDir, QObject* parent)
    : QObject(parent), m_dir(std::move(vaultDir))
{
    load();
}

QString VaultConfig::norm(const QString& path)
{
    return VaultLocation::normalize(path);
}

void VaultConfig::load()
{
    m_doc = VaultStoreIo::load(m_dir, QStringLiteral("config.json"), &m_recovered);
    ensureShape();
}

void VaultConfig::ensureShape()
{
    if (!m_doc.contains(QStringLiteral("version")))
        m_doc.insert(QStringLiteral("version"), 1);
    if (!m_doc.value(QStringLiteral("roots")).isArray())
        m_doc.insert(QStringLiteral("roots"), QJsonArray());
    if (!m_doc.value(QStringLiteral("scanIgnore")).isArray())
        m_doc.insert(QStringLiteral("scanIgnore"), QJsonArray());
    if (!m_doc.value(QStringLiteral("hidden")).isArray())
        m_doc.insert(QStringLiteral("hidden"), QJsonArray());
    if (!m_doc.value(QStringLiteral("kinds")).isObject())
        m_doc.insert(QStringLiteral("kinds"), QJsonObject());
}

void VaultConfig::persist()
{
    VaultStoreIo::save(m_dir, QStringLiteral("config.json"), m_doc);
    ++m_revision;
    emit changed();
}

int VaultConfig::rootIndex(const QString& normPath) const
{
    const QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    for (int i = 0; i < roots.size(); ++i) {
        if (roots.at(i).toObject().value(QStringLiteral("path")).toString() == normPath)
            return i;
    }
    return -1;
}

QVariantList VaultConfig::roots() const
{
    QVariantList out;
    const QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    for (const auto& v : roots) {
        const QJsonObject o = v.toObject();
        QVariantMap m;
        m[QStringLiteral("path")] = o.value(QStringLiteral("path")).toString();
        m[QStringLiteral("displayPath")] = o.value(QStringLiteral("displayPath")).toString();
        m[QStringLiteral("volume")] = o.value(QStringLiteral("volume")).toString();
        m[QStringLiteral("confirmed")] = o.value(QStringLiteral("confirmed")).toBool();
        m[QStringLiteral("addedAtMs")] =
            o.value(QStringLiteral("addedAtMs")).toVariant().toLongLong();
        // Slice 18 synthetic/hidden markers — absent on a legacy config reads as false.
        m[QStringLiteral("synthetic")] = o.value(QStringLiteral("synthetic")).toBool(false);
        m[QStringLiteral("hidden")] = o.value(QStringLiteral("hidden")).toBool(false);
        out.append(m);
    }
    return out;
}

bool VaultConfig::hasRoot(const QString& path) const
{
    return rootIndex(norm(path)) >= 0;
}

bool VaultConfig::isRootConfirmed(const QString& path) const
{
    const int i = rootIndex(norm(path));
    if (i < 0)
        return false;
    const QJsonObject o = m_doc.value(QStringLiteral("roots")).toArray().at(i).toObject();
    // A hidden root (user removed it from the strip) is not live, regardless of
    // its trusted/confirmed flag — it must not count toward rootCount or publish.
    if (o.value(QStringLiteral("hidden")).toBool(false))
        return false;
    // A synthetic root is trusted by construction — no founding card to confirm.
    if (o.value(QStringLiteral("synthetic")).toBool(false))
        return true;
    return o.value(QStringLiteral("confirmed")).toBool();
}

VaultLocation::PersonalPaths VaultConfig::personalPaths() const
{
    VaultLocation::PersonalPaths paths;
    const auto stored = m_doc.value(QStringLiteral("personal")).toObject();
    for (const auto& value : stored.value(QStringLiteral("files")).toArray())
        if (value.isString() && QDir::isAbsolutePath(value.toString()))
            paths.files.insert(norm(value.toString()));
    for (const auto& value : stored.value(QStringLiteral("directories")).toArray())
        if (value.isString() && QDir::isAbsolutePath(value.toString()))
            paths.directories.insert(norm(value.toString()));
    return paths;
}

bool VaultConfig::applyFolderSelection(const QString& root, const VaultLocation::PersonalPaths& selection,
                                       const QVariantMap& displayLocation)
{
    const QString path = norm(root);
    if (!QDir::isAbsolutePath(path) || VaultLocation::isContentUri(path) || isSyntheticRoot(path))
        return false;

    const auto previous = personalPaths();
    auto next = previous;
    auto replaceWithinRoot = [&](QSet<QString>& paths, const QSet<QString>& choices) {
        for (auto it = paths.begin(); it != paths.end();) {
            if (*it != path && VaultLocation::containsPath(path, *it))
                it = paths.erase(it);
            else
                ++it;
        }
        for (const QString& choice : choices) {
            const QString normalized = norm(choice);
            if (normalized != path && VaultLocation::containsPath(path, normalized))
                paths.insert(normalized);
        }
    };
    replaceWithinRoot(next.files, selection.files);
    replaceWithinRoot(next.directories, selection.directories);

    QJsonObject document = m_doc;
    document.insert(QStringLiteral("firstFolderIndexed"), hasCompletedFolderImport());
    QJsonArray roots = document.value(QStringLiteral("roots")).toArray();
    const int i = rootIndex(path);
    QJsonObject entry = i < 0 ? QJsonObject{} : roots.at(i).toObject();
    entry.insert(QStringLiteral("path"), path);
    entry.insert(QStringLiteral("confirmed"), true);
    const auto display = displayLocation.value(QStringLiteral("nativePath")).toString();
    if (norm(display) == path) {
        entry.insert(QStringLiteral("displayPath"), display);
        entry.insert(QStringLiteral("volume"), displayLocation.value(QStringLiteral("volume")).toString());
    }
    if (i < 0) {
        entry.insert(QStringLiteral("addedAtMs"), 0);
        roots.append(entry);
    } else {
        roots.replace(i, entry);
    }
    auto pathArray = [](const QSet<QString>& paths) {
        QStringList sorted = paths.values();
        sorted.sort();
        return QJsonArray::fromStringList(sorted);
    };
    document.insert(QStringLiteral("roots"), roots);
    document.insert(QStringLiteral("personal"), QJsonObject{
        {QStringLiteral("files"), pathArray(next.files)},
        {QStringLiteral("directories"), pathArray(next.directories)}});
    if (!VaultStoreIo::save(m_dir, QStringLiteral("config.json"), document))
        return false;
    m_doc = std::move(document);
    ++m_revision;
    if (next != previous)
        emit personalPathsChanged();
    emit changed();
    return true;
}

bool VaultConfig::hasCompletedFolderImport() const
{
    const auto value = m_doc.value(QStringLiteral("firstFolderIndexed"));
    if (value.isBool())
        return value.toBool();

    // Existing profiles did not record completion separately from confirmation.
    const auto roots = m_doc.value(QStringLiteral("roots")).toArray();
    for (const auto& value : roots) {
        const auto entry = value.toObject();
        const auto path = entry.value(QStringLiteral("path")).toString();
        if (entry.value(QStringLiteral("confirmed")).toBool()
            && !entry.value(QStringLiteral("synthetic")).toBool()
            && !VaultLocation::isContentUri(path) && QDir::isAbsolutePath(path))
            return true;
    }
    return false;
}

bool VaultConfig::markFolderImportComplete()
{
    if (hasCompletedFolderImport())
        return true;
    QJsonObject document = m_doc;
    document.insert(QStringLiteral("firstFolderIndexed"), true);
    if (!VaultStoreIo::save(m_dir, QStringLiteral("config.json"), document))
        return false;
    m_doc = std::move(document);
    ++m_revision;
    emit changed();
    return true;
}

void VaultConfig::addRoot(const QString& path, qint64 addedAtMs)
{
    const QString n = norm(path);
    if (rootIndex(n) >= 0)
        return;
    QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    QJsonObject o;
    o.insert(QStringLiteral("path"), n);
    o.insert(QStringLiteral("confirmed"), false);
    o.insert(QStringLiteral("addedAtMs"), addedAtMs);
    roots.append(o);
    m_doc.insert(QStringLiteral("roots"), roots);
    persist();
}

void VaultConfig::confirmRoot(const QString& path)
{
    const int i = rootIndex(norm(path));
    if (i < 0)
        return;
    QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    QJsonObject o = roots.at(i).toObject();
    o.insert(QStringLiteral("confirmed"), true);
    roots.replace(i, o);
    m_doc.insert(QStringLiteral("roots"), roots);
    persist();
}

void VaultConfig::removeRoot(const QString& path)
{
    const QString n = norm(path);
    const int i = rootIndex(n);
    if (i < 0)
        return;
    QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    const QJsonObject o = roots.at(i).toObject();
    // A synthetic root owns real files on the Downloads lane — removing it from
    // the Vault HIDES it (a config flag), never deletes the files or transfer
    // history. A user root is truly deleted (unchanged legacy behavior).
    if (o.value(QStringLiteral("synthetic")).toBool(false)) {
        QJsonObject no = o;
        no.insert(QStringLiteral("hidden"), true);
        roots.replace(i, no);
        m_doc.insert(QStringLiteral("roots"), roots);
        persist();
        return;
    }
    roots.removeAt(i);
    m_doc.insert(QStringLiteral("roots"), roots);
    persist();
}

void VaultConfig::addSyntheticRoot(const QString& path, qint64 addedAtMs)
{
    const QString n = norm(path);
    if (rootIndex(n) >= 0)
        return;
    QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    QJsonObject o;
    o.insert(QStringLiteral("path"), n);
    o.insert(QStringLiteral("confirmed"), true);   // trusted — no founding card
    o.insert(QStringLiteral("addedAtMs"), addedAtMs);
    o.insert(QStringLiteral("synthetic"), true);
    o.insert(QStringLiteral("hidden"), false);
    roots.append(o);
    m_doc.insert(QStringLiteral("roots"), roots);
    persist();
}

bool VaultConfig::isSyntheticRoot(const QString& path) const
{
    const int i = rootIndex(norm(path));
    if (i < 0)
        return false;
    return m_doc.value(QStringLiteral("roots")).toArray().at(i).toObject()
        .value(QStringLiteral("synthetic")).toBool(false);
}

bool VaultConfig::isRootHidden(const QString& path) const
{
    const int i = rootIndex(norm(path));
    if (i < 0)
        return false;
    return m_doc.value(QStringLiteral("roots")).toArray().at(i).toObject()
        .value(QStringLiteral("hidden")).toBool(false);
}

void VaultConfig::setRootHidden(const QString& path, bool hidden)
{
    const int i = rootIndex(norm(path));
    if (i < 0)
        return;
    QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    QJsonObject o = roots.at(i).toObject();
    if (o.value(QStringLiteral("hidden")).toBool(false) == hidden)
        return;
    o.insert(QStringLiteral("hidden"), hidden);
    roots.replace(i, o);
    m_doc.insert(QStringLiteral("roots"), roots);
    persist();
}

void VaultConfig::removeRootCompletely(const QString& path)
{
    const int i = rootIndex(norm(path));
    if (i < 0)
        return;
    QJsonArray roots = m_doc.value(QStringLiteral("roots")).toArray();
    roots.removeAt(i);
    m_doc.insert(QStringLiteral("roots"), roots);
    persist();
}

void VaultConfig::setKind(const QString& subtreePath, const QString& kind)
{
    QJsonObject kinds = m_doc.value(QStringLiteral("kinds")).toObject();
    kinds.insert(norm(subtreePath), kind);
    m_doc.insert(QStringLiteral("kinds"), kinds);
    persist();
}

QString VaultConfig::kindFor(const QString& subtreePath) const
{
    return m_doc.value(QStringLiteral("kinds")).toObject()
        .value(norm(subtreePath)).toString();
}

QVariantMap VaultConfig::kindOverrides() const
{
    // Keys are already normalized (setKind stores norm(subtreePath)); the census
    // normalizes its subtree the same way before lookup.
    auto overrides = m_doc.value(QStringLiteral("kinds")).toObject().toVariantMap();
    const auto manga = m_doc.value(QStringLiteral("mangaSeries")).toObject();
    for (auto it = manga.constBegin(); it != manga.constEnd(); ++it)
        if (it.key().startsWith(QLatin1String("manga::")) && it.value().toBool())
            overrides.insert(it.key(), QStringLiteral("manga"));
    return overrides;
}

bool VaultConfig::isMangaSeriesApproved(const QString& key) const
{
    return m_doc.value(QStringLiteral("mangaSeries")).toObject().value(key).toBool();
}

bool VaultConfig::approveMangaSeries(const QStringList& series)
{
    auto approved = m_doc.value(QStringLiteral("mangaSeries")).toObject();
    for (const auto& key : series)
        if (key.startsWith(QLatin1String("manga::")))
            approved.insert(key, true);
    auto updated = m_doc;
    updated.insert(QStringLiteral("mangaSeries"), approved);
    if (!VaultStoreIo::save(m_dir, QStringLiteral("config.json"), updated))
        return false;
    m_doc = std::move(updated);
    ++m_revision;
    emit changed();
    return true;
}

QString VaultConfig::extrasParent(const QString& fileId) const
{
    return m_doc.value(QStringLiteral("extrasParents")).toObject().value(fileId).toString();
}

static QString declinedKey() { return QStringLiteral("extrasDeclined"); }

bool VaultConfig::extrasDeclined(const QString& fileId) const
{
    return m_doc.value(declinedKey()).toObject().value(fileId).toBool();
}

bool VaultConfig::declineExtras(const QStringList& fileIds)
{
    if (fileIds.isEmpty()) return false;
    auto next = m_doc;
    auto parents = next.value(QStringLiteral("extrasParents")).toObject();
    auto declined = next.value(declinedKey()).toObject();
    for (const auto& id : fileIds) {
        if (id.isEmpty()) return false;
        parents.remove(id);
        declined.insert(id, true);
    }
    next.insert(QStringLiteral("extrasParents"), parents);
    next.insert(declinedKey(), declined);
    if (!VaultStoreIo::save(m_dir, QStringLiteral("config.json"), next)) return false;
    m_doc = next;
    ++m_revision;
    emit changed();
    return true;
}

bool VaultConfig::setExtrasParent(const QStringList& fileIds, const QString& parentIdentityId)
{
    if (fileIds.isEmpty()) return false;
    auto next = m_doc;
    auto parents = next.value(QStringLiteral("extrasParents")).toObject();
    auto declined = next.value(declinedKey()).toObject();
    for (const auto& id : fileIds) {
        if (id.isEmpty()) return false;
        if (parentIdentityId.isEmpty()) parents.remove(id);
        else {
            parents.insert(id, parentIdentityId);
            declined.remove(id); // an explicit attach overrides an earlier decline
        }
    }
    next.insert(QStringLiteral("extrasParents"), parents);
    if (declined.isEmpty()) next.remove(declinedKey());
    else next.insert(declinedKey(), declined);
    if (!VaultStoreIo::save(m_dir, QStringLiteral("config.json"), next)) return false;
    m_doc = next;
    ++m_revision;
    emit changed();
    return true;
}

QStringList VaultConfig::scanIgnore() const
{
    QStringList out;
    const QJsonArray a = m_doc.value(QStringLiteral("scanIgnore")).toArray();
    for (const auto& v : a)
        out.append(v.toString());
    return out;
}

void VaultConfig::setScanIgnore(const QStringList& needles)
{
    QJsonArray a;
    for (const QString& n : needles)
        a.append(n);
    m_doc.insert(QStringLiteral("scanIgnore"), a);
    persist();
}

bool VaultConfig::isHidden(const QString& fileId) const
{
    const QJsonArray a = m_doc.value(QStringLiteral("hidden")).toArray();
    for (const auto& v : a)
        if (v.toString() == fileId)
            return true;
    return false;
}

void VaultConfig::setHidden(const QString& fileId, bool hidden)
{
    QJsonArray a = m_doc.value(QStringLiteral("hidden")).toArray();
    for (int i = 0; i < a.size(); ++i) {
        if (a.at(i).toString() == fileId) {
            if (!hidden) {
                a.removeAt(i);
                m_doc.insert(QStringLiteral("hidden"), a);
                // An explicit unhide is also a refusal of automatic junk filing.
                auto declined = m_doc.value(declinedKey()).toObject();
                declined.insert(fileId, true);
                m_doc.insert(declinedKey(), declined);
                persist();
            }
            return;
        }
    }
    if (hidden) {
        a.append(fileId);
        m_doc.insert(QStringLiteral("hidden"), a);
        persist();
    }
}
