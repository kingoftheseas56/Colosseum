#pragma once

#include <QObject>
#include <QStandardPaths>
#include <QUrl>
#include <QVariantMap>
#include <QStringList>
#include <QSet>
#include <QRect>
#include <QMargins>
#include "FeriaBrowserRuntime.h"

// Shared by the Qt WebEngine browser host, including authentication popups.
class FeriaBrowserPolicy final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString storageRoot READ storageRoot NOTIFY storageRootChanged)
    Q_PROPERTY(QVariantMap hostListInfo READ hostListInfo NOTIFY hostListChanged)
    Q_PROPERTY(int runtimeProfileCount READ runtimeProfileCount NOTIFY runtimeProfileCountChanged)
    Q_PROPERTY(int runtimeViewCount READ runtimeViewCount NOTIFY runtimeViewCountChanged)
    // Engine instance lifecycle, outstanding work and the trusted command door.
    Q_PROPERTY(FeriaBrowserRuntime *runtime READ runtime CONSTANT)
public:
    explicit FeriaBrowserPolicy(QObject *parent = nullptr);
    FeriaBrowserRuntime *runtime() const { return m_runtime; }

    QString storageRoot() const
    {
        return m_storageRoot;
    }
    void setStorageRoot(const QString &path) {
        if (path == m_storageRoot) return;
        ++m_storageGeneration;
        m_storageRoot = path;
        m_hostList = {};
        m_pendingHosts = {};
        m_hostListLoaded = m_hostListInvalid = false;
        m_pendingReview.clear();
        ++m_hostRevision;
        emit storageRootChanged();
        emit hostListChanged();
    }

    // The runtime is the one tracker of live engine views and profiles; these
    // remain as the names existing callers use.
    int runtimeViewCount() const { return m_runtime->viewCount(); }
    Q_INVOKABLE QVariantMap engineVersions() const;
    Q_INVOKABLE QVariantMap rendererSample(QObject *view) const;
    Q_INVOKABLE QVariantMap downloadReview(const QString &name, const QString &mediaType, const QUrl &source) const;
    Q_INVOKABLE QVariantMap chooseDownloadTarget(QObject *view, const QString &directory,
                                                const QString &name, const QUrl &source,
                                                const QString &mediaType = {});
    Q_INVOKABLE QString availableDownloadName(const QString &directory, const QString &name,
                                              const QStringList &activePaths, bool explicitPath) const;
    Q_INVOKABLE bool canOpenDownload(const QString &path) const;
    Q_INVOKABLE bool openDownload(const QString &path, bool folder) const;
    Q_INVOKABLE QVariantMap openLocalDocument(QObject *surface, const QUrl &file) const;
    Q_INVOKABLE QObject *createPrintDocument(QObject *view, qint64 work, const QByteArray &pdf) const;
    Q_INVOKABLE QObject *createReaderVoice(QObject *view) const;
    Q_INVOKABLE QObject *capturePage(QObject *view, bool thumbnail = false) const;
    Q_INVOKABLE QObject *sharePage(QObject *view, const QString &target, const QString &selection) const;
    // This marker is supplied by our patched Qt constructor, not by a version
    // string. Stock 6.11.1 must retain its creation-view lifetime guard.
    Q_INVOKABLE bool independentAdoptionAvailable(QObject *view) const {
        if (!view || !m_runtime->hasView(view)) return false;
        const QVariant marker = view->property("_colosseumAdoptionInputRebound");
        return marker.metaType().id() == QMetaType::Bool && marker.toBool();
    }
    Q_INVOKABLE int runtimeViewsForProfile(QObject *profile) const {
        return m_runtime->viewsForProfile(profile);
    }
    Q_INVOKABLE void registerRuntimeView(QObject *view) { m_runtime->registerView(view); }
    int runtimeProfileCount() const { return m_runtime->profileCount(); }
    Q_INVOKABLE void registerRuntimeProfile(QObject *profile);
    Q_INVOKABLE void rememberOrigin(const QString &provider, const QUrl &url);
    Q_INVOKABLE QVariantMap sessionScope(const QString &provider) const;
    Q_INVOKABLE bool setThirdPartyCookieBlocking(QObject *profile, bool blocked, const QVariantMap &origins = {});
    Q_INVOKABLE bool configureRequestFilter(QObject *profile, bool enabled, const QStringList &extra,
                                             const QVariantMap &origins, bool securePages = false,
                                             bool noImages = false, bool noScripts = false);
    QVariantMap hostListInfo();
    Q_INVOKABLE QVariantMap reviewHostList(const QUrl &file);
    Q_INVOKABLE void discardHostListReview(const QString &token);
    Q_INVOKABLE bool applyHostList(const QString &token);
    Q_INVOKABLE bool removeHostList(const QString &revision);
    Q_INVOKABLE QVariantMap pageTransportCounts(QObject *profile) const;
    Q_INVOKABLE qulonglong blockedRequestCount(QObject *profile) const;
    Q_INVOKABLE QVariantMap blockedSiteRequests(QObject *view) const;
    Q_INVOKABLE void clearBlockedSites(QObject *profile) const;
    Q_INVOKABLE bool requestCookieDeletion(QObject *profile);
    Q_INVOKABLE QObject *reviewSiteCookies(QObject *view) const;
    Q_INVOKABLE QObject *reviewProfileCookies(QObject *view) const;
    Q_INVOKABLE QStringList spellDictionaries() const;
    Q_INVOKABLE int clearQtCookies(const QString &profilePath, const QStringList &domains);
    static bool cookieInScope(QString domain, const QStringList &domains) {
        while (domain.startsWith('.')) domain.remove(0, 1);
        domain = domain.toLower();
        if (domain.isEmpty()) return false;
        for (QString host : domains) {
            host = host.toLower();
            if (!host.isEmpty() && (domain == host || domain.endsWith('.' + host) || host.endsWith('.' + domain))) return true;
        }
        return false;
    }

    // All geometry is in Qt logical pixels, matching QScreen/QWindow APIs.
    Q_INVOKABLE QRect windowWorkArea(QObject *window = nullptr) const;
    Q_INVOKABLE bool windowAtPoint(QObject *window, const QPointF &global) const;
    Q_INVOKABLE QRect boundedWindowGeometry(const QRect &requested, QObject *window = nullptr) const;
    Q_INVOKABLE QRect clampWindowGeometry(const QRect &requested, const QRect &workArea,
                                          const QMargins &frameMargins) const;
    Q_INVOKABLE bool allowsNavigation(const QUrl &url) const { return allows(url); }
    Q_INVOKABLE bool canReloadAutomatically(const QUrl &url) const;
    Q_INVOKABLE QString linkPreview(const QUrl &url) const;
    Q_INVOKABLE QVariantMap documentResponse(const QVariant &loadingInfo) const;
    Q_INVOKABLE QUrl navigationUrl(const QString &text) const;
    Q_INVOKABLE QUrl omniboxUrl(const QString &text, const QString &searchEngine = QStringLiteral("duckduckgo"),
                                 const QVariantMap &shortcuts = {}) const;
    static bool allows(const QUrl &url)
    {
        if (!url.isValid())
            return false;
        const QString scheme = url.scheme().toLower();
        if (scheme == QStringLiteral("http") || scheme == QStringLiteral("https"))
            return !url.host().isEmpty();
        if (url.toString() == QStringLiteral("about:blank"))
            return true;
        if (scheme == QStringLiteral("blob")) {
            const QUrl origin(url.toString().mid(5));
            return (origin.scheme() == QStringLiteral("http")
                    || origin.scheme() == QStringLiteral("https"))
                && !origin.host().isEmpty();
        }
        return false;
    }
signals:
    void storageRootChanged();
    void hostListChanged();
    void runtimeProfileCountChanged();
    void runtimeViewCountChanged();
    void cookiesCleared(int request, bool success);
private:
    static bool localFileName(const QString &path);
    void loadHostList();
    QSet<QString> m_hostList;
    QSet<QString> m_pendingHosts;
    QString m_pendingReview;
    quint64 m_hostRevision = 1;
    bool m_hostListLoaded = false;
    bool m_hostListInvalid = false;
    bool m_choosingDownload = false;
    int m_cookieRequest = 0;
    quint64 m_storageGeneration = 0;
    FeriaBrowserRuntime *m_runtime = nullptr;
    QString m_storageRoot = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
        + QStringLiteral("/feria/browser");
};
