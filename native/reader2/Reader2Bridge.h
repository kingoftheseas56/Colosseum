// Reader2Bridge.h
//
// Store methods delegate to a route-bound BookStores::ScopedStore. The explicit
// LegacyLocal route reads the old <AppDataLocation>/book_reader/ files without
// migration; account and local-only routes use their managed profile roots, and
// the sealed route has no readable or writable store.
//
// Slim on purpose: no audiobook/window-chrome methods here. Those stay on the
// old BookBridge until swap day (Task 16).
#pragma once
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QtGlobal>

#include "../reader/BookStores.h"

class QNetworkAccessManager;
class ProfilePaths;
class ProfileStoreRuntime;
class Reader2Bridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool personalStateSealed READ personalStateSealed NOTIFY personalStateChanged)
    Q_PROPERTY(quint64 personalStateGeneration READ personalStateGeneration NOTIFY personalStateChanged)
public:
    explicit Reader2Bridge(QObject* parent = nullptr);

    // ProfileStoreRuntime owns the account/local store lifecycle. This binding
    // keeps Reader2's private JSON route in the same transition window: the
    // about-to-change signal reaches QML while the old route still exists, then
    // storesChanged installs the new route after the old profile is destroyed.
    void bindProfileStoreRuntime(ProfileStoreRuntime* runtime);
    void useLegacyPersonalState();
    void useProfilePersonalState(const QString& profileRoot);
    void sealPersonalState();
    bool personalStateSealed() const;
    quint64 personalStateGeneration() const;
    QString personalStateRoot() const;
    bool personalStateGenerationIsCurrent(quint64 generation) const;
    // Canonical store key — SHA1[:20] of the path-normalized absolute path. MUST match
    // the old reader's BookBridge::progressKey byte-for-byte: progress.json AND
    // bookmarks.json AND annotations.json are all keyed by this fingerprint (the old
    // reader sets state.book.id = keyFor(path) before every save/read). QML derives
    // bookId through this so the fresh reader finds the old reader's records — the
    // zero-migration promise. Never key the stores by the raw path.
    Q_INVOKABLE QString bookKey(const QString& absPath) const;
    // QML-facing stores (delegate to BookStores — same files as old reader)
    Q_INVOKABLE QJsonObject progressGet(const QString& bookId);
    Q_INVOKABLE void progressSave(const QString& bookId, const QJsonObject& data);
    Q_INVOKABLE void progressSaveForGeneration(const QString& bookId,
                                               const QJsonObject& data,
                                               quint64 generation);
    Q_INVOKABLE QJsonObject settingsGet();
    Q_INVOKABLE void settingsSave(const QJsonObject& data);
    Q_INVOKABLE void settingsSaveForGeneration(const QJsonObject& data,
                                               quint64 generation);
    Q_INVOKABLE QJsonArray bookmarksGet(const QString& bookId);
    Q_INVOKABLE QJsonObject bookmarksSave(const QString& bookId, const QJsonObject& bm);
    Q_INVOKABLE QJsonObject bookmarksSaveForGeneration(const QString& bookId,
                                                       const QJsonObject& bm,
                                                       quint64 generation);
    Q_INVOKABLE void bookmarksDelete(const QString& bookId, const QString& id);
    Q_INVOKABLE void bookmarksDeleteForGeneration(const QString& bookId,
                                                  const QString& id,
                                                  quint64 generation);
    Q_INVOKABLE QJsonArray annotationsGet(const QString& bookId);
    Q_INVOKABLE QJsonObject annotationsSave(const QString& bookId, const QJsonObject& an);
    Q_INVOKABLE QJsonObject annotationsSaveForGeneration(const QString& bookId,
                                                         const QJsonObject& an,
                                                         quint64 generation);
    Q_INVOKABLE void annotationsDelete(const QString& bookId, const QString& id);
    Q_INVOKABLE void annotationsDeleteForGeneration(const QString& bookId,
                                                    const QString& id,
                                                    quint64 generation);
    // dictionary — Wiktionary REST, C++ side
    Q_INVOKABLE void dictLookup(const QString& word);
signals:
    void dictResult(const QString& word, const QString& json, bool ok);
    void personalStateAboutToChange();
    void personalStateChanged();
private:
    void sendDictRequest(const QString& word, const QString& query, int timeoutMs);
    void beginPersonalStateChange();
    void applyProfileStoreRoute(const ProfilePaths& paths);
    void finishPersonalStateChange();

    QNetworkAccessManager* m_nam;
    BookStores::ScopedStore m_personalStores;
    ProfileStoreRuntime* m_profileRuntime = nullptr;
    QMetaObject::Connection m_profileStoresAboutToChange;
    QMetaObject::Connection m_profileStoresChanged;
    quint64 m_personalStateGeneration = 0;
    // IPv4 pin for the Wiktionary host (house scar: Wikimedia publishes AAAA records and
    // Qt-on-Windows stalls ~21s on the dead IPv6 route). Resolved once, then reused; empty
    // string = resolution failed, fall back to the plain hostname. See dictLookup().
    QString m_wiktIpv4;
    bool m_wiktResolved = false;
};
