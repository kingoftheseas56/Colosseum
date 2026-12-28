#include "FeriaBrowserPolicy.h"
#include "FeriaRequestRules.h"
#include "FeriaHostList.h"

#include <QtWebEngineQuick/QQuickWebEngineProfile>
#include <QtWebEngineCore/QWebEngineCookieStore>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QCache>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QUuid>
#include <utility>
#include <QMap>
#include <QMutex>
#include <QReadWriteLock>
#include <QSharedPointer>
#include <atomic>

namespace {
// WebEngine settings belong to a view, which can already be preparing
// another document while the old one is still able to request resources.
// Key network decisions to the document that initiated the request.
struct ContentRule {
    bool blocked = false;
    QSet<QString> exceptions;

    bool needed() const { return blocked || !exceptions.isEmpty(); }
    bool excludes(const QWebEngineUrlRequestInfo &info) const {
        if (exceptions.isEmpty()) return blocked;
        if (info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeScript)
            return blocked != exceptions.contains(FeriaRequestRules::scriptOrigin(info.firstPartyUrl(), info.initiator()));
        // Images can be fetched speculatively in a cross-origin frame.
        // Retain both restrictions even when the view cancels them later.
        const auto top = FeriaRequestRules::siteOrigin(info.firstPartyUrl());
        if (blocked != exceptions.contains(top)) return true;
        const auto frame = FeriaRequestRules::siteOrigin(info.initiator());
        return !frame.isEmpty() && frame != top && blocked != exceptions.contains(frame);
    }
    void add(const QString &origin, const QVariant &value) {
        if (value.metaType().id() == QMetaType::Bool && value.toBool() != blocked)
            exceptions.insert(origin);
    }
};

// A single filter callback per profile. Chromium may read it on the IO
// thread while the UI changes a preference or tears down the last view.
struct CookieRules {
    QReadWriteLock lock;
    ContentRule rule;

    bool allows(const QWebEngineCookieStore::FilterRequest &request) {
        if (!request.thirdParty) return true;
        QReadLocker guard(&lock);
        if (rule.exceptions.isEmpty()) return !rule.blocked;
        const auto top = FeriaRequestRules::siteOrigin(request.firstPartyUrl);
        return rule.blocked == rule.exceptions.contains(top);
    }
};

class RequestFilter final : public QWebEngineUrlRequestInterceptor {
public:
    explicit RequestFilter(QQuickWebEngineProfile *owner)
        : QWebEngineUrlRequestInterceptor(owner) {
        setObjectName(QStringLiteral("feriaProfileRequestFilter"));
    }

    bool configure(bool blockTrackers, const QStringList &extra, const QVariantMap &options,
                   bool securePages, bool noImages, bool noScripts, const QSet<QString> &imported) {
        QSet<QString> exceptions;
        FeriaRequestRules::AllowedHostRules allowed;
        ContentRule images{noImages, {}}, scripts{noScripts, {}};
        for (auto it = options.cbegin(); it != options.cend(); ++it) {
            const auto site = it.value().toMap();
            if (site.value("allowTrackers").toBool()) exceptions.insert(it.key());
            const auto text = site.value("allowedHostRules").toString();
            if (blockTrackers && FeriaRequestRules::validAllowedHostRules(text)) {
                const auto names = text.split(' ');
                allowed.insert(it.key(), QSet<QString>(names.cbegin(), names.cend()));
            }
            images.add(it.key(), site.value("noImages"));
            scripts.add(it.key(), site.value("noScripts"));
        }
        auto rules = blockTrackers ? FeriaRequestRules::rules(extra) : QSet<QString>{};
        QWriteLocker lock(&m_lock);
        m_securePages = securePages;
        m_images = std::move(images);
        m_scripts = std::move(scripts);
        if (rules != m_blocked || m_imported != imported) {
            m_blocked = std::move(rules);
            m_imported = imported;
            clearSites();
        }
        m_exceptions = std::move(exceptions);
        m_allowed = std::move(allowed);
        return blockTrackers || securePages || m_images.needed() || m_scripts.needed();
    }
    void interceptRequest(QWebEngineUrlRequestInfo &info) override {
        // Qt calls on the network path. No I/O, stored requests, request
        // bodies, or callbacks into the GUI. Keep only aggregate counters.
        using Request = QWebEngineUrlRequestInfo;
        QReadLocker lock(&m_lock);
        if (info.resourceType() == Request::ResourceTypeMainFrame
            || info.resourceType() == Request::ResourceTypeNavigationPreloadMainFrame) {
            if (m_securePages && info.requestUrl().scheme() == "http") {
                const bool plainVisit = !info.isDownload()
                    && info.navigationType() != Request::NavigationTypeFormSubmitted
                    && info.navigationType() != Request::NavigationTypeRedirect;
                const auto url = FeriaRequestRules::securePage(info.requestUrl(), info.requestMethod(), plainVisit);
                if (url.isEmpty()) {
                    info.block(true);
                    m_refused.fetch_add(1, std::memory_order_relaxed);
                } else if (url != info.requestUrl()) {
                    info.redirect(url);
                    m_upgraded.fetch_add(1, std::memory_order_relaxed);
                }
            }
            return;
        }
        if (info.isDownload()) return;
        const auto type = info.resourceType();
        if ((type == Request::ResourceTypeImage && m_images.excludes(info))
            || (type == Request::ResourceTypeScript && m_scripts.excludes(info))) {
            info.block(true);
            return;
        }
        if (m_blocked.isEmpty()) return;
        FeriaRequestRules::Match hit;
        if (!FeriaRequestRules::matches(m_blocked, m_exceptions, info.firstPartyUrl(),
                                        info.requestUrl(), &hit, m_imported, m_allowed)) return;
        info.block(true);
        m_total.fetch_add(1, std::memory_order_relaxed);
        // Count the configured rule, never the requested URL or subdomain.
        QMutexLocker stats(&m_stats);
        auto *counts = m_sites.object(hit.origin);
        if (!counts) {
            counts = new RuleCounts;
            m_sites.insert(hit.origin, counts);
        }
        // A large imported list must not turn the per-site details into a
        // second copy of the list. Merge the tail and keep the total exact.
        if (counts->size() >= 128 && !counts->contains(hit.rule))
            ++(*counts)[QString()];
        else
            ++(*counts)[hit.rule];
    }
    QVariantMap forSite(const QString &origin) {
        QReadLocker lock(&m_lock);
        RuleCounts copy;
        {
            QMutexLocker stats(&m_stats);
            if (const auto *counts = m_sites.object(origin)) copy = *counts;
        }
        qulonglong count = 0;
        QVariantList rules;
        for (auto it = copy.cbegin(); it != copy.cend(); ++it) {
            count += it.value();
            rules.append(QVariantMap{{"rule", it.key()}, {"blocked", it.value()},
                                     {"imported", m_imported.contains(it.key()) && !m_blocked.contains(it.key())}});
        }
        return {{"count", count}, {"rules", rules}};
    }
    void clearSites() {
        QMutexLocker stats(&m_stats);
        m_sites.clear();
    }
    qulonglong total() const { return m_total.load(std::memory_order_relaxed); }
    QVariantMap transport() const {
        return {{"upgraded", m_upgraded.load(std::memory_order_relaxed)},
                {"refused", m_refused.load(std::memory_order_relaxed)}};
    }
    bool attached = false;
    QSharedPointer<CookieRules> cookies;
private:
    bool m_securePages = false;
    ContentRule m_images;
    ContentRule m_scripts;
    QReadWriteLock m_lock;
    QSet<QString> m_blocked;
    QSet<QString> m_imported;
    QSet<QString> m_exceptions;
    FeriaRequestRules::AllowedHostRules m_allowed;
    using RuleCounts = QMap<QString, qulonglong>;
    QMutex m_stats;
    QCache<QString, RuleCounts> m_sites{64};
    std::atomic<qulonglong> m_total{0};
    std::atomic<qulonglong> m_upgraded{0};
    std::atomic<qulonglong> m_refused{0};
};

RequestFilter *profileFilter(QQuickWebEngineProfile *profile)
{
    return dynamic_cast<RequestFilter *>(profile->findChild<QWebEngineUrlRequestInterceptor *>(
        QStringLiteral("feriaProfileRequestFilter"), Qt::FindDirectChildrenOnly));
}
}

// Keep large lists out of the frequently rewritten account JSON and out
// of QML. An installation stores only validated hostnames under this
// account's browser root. It never reads the original file again.
void FeriaBrowserPolicy::loadHostList()
{
    if (m_hostListLoaded) return;
    m_hostListLoaded = true;
    if (m_storageRoot.isEmpty()) return;
    const auto path = QDir(m_storageRoot).filePath("blocked-hosts.txt");
    const QFileInfo info(path);
    if (!info.exists() && !info.isSymLink()) return;
    QFile file(path);
    m_hostListInvalid = true;
    if (!localFileName(path) || info.isSymLink() || !info.isFile()
        || info.size() > FeriaHostList::maxBytes || !file.open(QIODevice::ReadOnly)) return;
    auto parsed = FeriaHostList::parse(file.read(FeriaHostList::maxBytes + 1));
    if (file.error() != QFileDevice::NoError || parsed.hosts.isEmpty() || parsed.skipped) return;
    m_hostList = std::move(parsed.hosts);
    m_hostListInvalid = false;
}

QVariantMap FeriaBrowserPolicy::hostListInfo()
{
    loadHostList();
    return {{"count", int(m_hostList.size())}, {"invalid", m_hostListInvalid},
            {"revision", QString::number(m_hostRevision)}};
}

QVariantMap FeriaBrowserPolicy::reviewHostList(const QUrl &url)
{
    const QVariantMap unavailable{{"error", tr("Choose a readable, local text file.")}};
    const QVariantMap tooLarge{{"error", tr("Use a list up to 4 MB with at most 100,000 unique domains.")}};
    if (m_storageRoot.isEmpty() || !url.isLocalFile() || !url.authority().isEmpty()
        || url.hasQuery() || url.hasFragment()) return unavailable;
    const auto path = url.toLocalFile();
    if (!localFileName(path)) return unavailable;
    const QFileInfo input(path);
    QFile file(path);
    if (!input.isFile() || input.isSymLink() || !file.open(QIODevice::ReadOnly)) return unavailable;
    if (file.size() > FeriaHostList::maxBytes) return tooLarge;
    auto parsed = FeriaHostList::parse(file.read(FeriaHostList::maxBytes + 1));
    if (file.error() != QFileDevice::NoError) return unavailable;
    if (parsed.tooLarge) return tooLarge;
    if (parsed.hosts.isEmpty())
        return {{"error", tr("No domains found. Choose a UTF-8 domain list or HOSTS file.")}};
    m_pendingHosts = std::move(parsed.hosts);
    m_pendingReview = QUuid::createUuid().toString(QUuid::WithoutBraces);
    return {{"token", m_pendingReview}, {"count", int(m_pendingHosts.size())}, {"skipped", parsed.skipped},
            {"duplicates", parsed.duplicates}, {"examples", parsed.examples.join(", ")}};
}

void FeriaBrowserPolicy::discardHostListReview(const QString &token)
{
    if (token != m_pendingReview) return;
    m_pendingReview.clear();
    m_pendingHosts = {};
}

bool FeriaBrowserPolicy::applyHostList(const QString &token)
{
    if (m_storageRoot.isEmpty() || token.isEmpty() || token != m_pendingReview || m_pendingHosts.isEmpty())
        return false;
    const auto path = QDir(m_storageRoot).filePath("blocked-hosts.txt");
    if (!localFileName(path) || QFileInfo(path).isSymLink() || !QDir().mkpath(m_storageRoot)) return false;
    QByteArray bytes;
    for (const auto &host : std::as_const(m_pendingHosts)) {
        if (!bytes.isEmpty()) bytes.append('\n');
        bytes.append(host.toLatin1());
    }
    QSaveFile file(path);
    if (bytes.size() > FeriaHostList::maxBytes || !file.open(QIODevice::WriteOnly)
        || file.write(bytes) != bytes.size() || !file.commit()) return false;
    m_hostList = std::move(m_pendingHosts);
    m_hostListLoaded = true;
    m_hostListInvalid = false;
    m_pendingReview.clear();
    ++m_hostRevision;
    emit hostListChanged();
    return true;
}

bool FeriaBrowserPolicy::removeHostList(const QString &revision)
{
    if (m_storageRoot.isEmpty() || revision != QString::number(m_hostRevision)
        || (m_hostList.isEmpty() && !m_hostListInvalid)) return false;
    const auto path = QDir(m_storageRoot).filePath("blocked-hosts.txt");
    const QFileInfo info(path);
    if (!localFileName(path) || info.isSymLink() || (info.exists() && !QFile::remove(path))) return false;
    m_hostList = {};
    m_hostListInvalid = false;
    discardHostListReview(m_pendingReview);
    ++m_hostRevision;
    emit hostListChanged();
    return true;
}

bool FeriaBrowserPolicy::setThirdPartyCookieBlocking(QObject *object, bool blocked, const QVariantMap &origins)
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile)) return false;
    ContentRule next{blocked, {}};
    for (auto it = origins.cbegin(); it != origins.cend(); ++it) {
        const auto value = it.value().toMap().value("blockThirdPartyCookies");
        if (value.isValid() && !it.key().isEmpty() && it.key() == FeriaRequestRules::siteOrigin(QUrl(it.key())))
            next.add(it.key(), value);
    }
    auto *filter = profileFilter(profile);
    if ((!filter || !filter->cookies) && !next.needed()) return true;
    if (!filter) filter = new RequestFilter(profile);
    if (!filter->cookies) {
        auto *store = profile->cookieStore();
        if (!store) return false;
        auto state = QSharedPointer<CookieRules>::create();
        state->rule = std::move(next);
        store->setCookieFilter([state](const QWebEngineCookieStore::FilterRequest &request) {
            return state->allows(request);
        });
        filter->cookies = state;
    } else {
        QWriteLocker guard(&filter->cookies->lock);
        filter->cookies->rule = std::move(next);
    }
    return true;
}

bool FeriaBrowserPolicy::configureRequestFilter(QObject *object, bool enabled, const QStringList &extra,
                                                 const QVariantMap &origins, bool securePages,
                                                 bool noImages, bool noScripts)
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile) || !FeriaRequestRules::valid(extra)) return false;
    auto *filter = profileFilter(profile);
    if (!filter && !enabled && !securePages && !noImages && !noScripts && origins.isEmpty()) return true;
    if (!filter) filter = new RequestFilter(profile);
    QSet<QString> listRules;
    if (enabled) {
        loadHostList();
        listRules = FeriaRequestRules::trackerBaseline();
        listRules.unite(m_hostList);
    }
    const bool attach = filter->configure(enabled, extra, origins, securePages, noImages, noScripts,
                                          listRules);
    if (filter->attached != attach) {
        profile->setUrlRequestInterceptor(attach ? filter : nullptr);
        filter->attached = attach;
    }
    return true;
}

QVariantMap FeriaBrowserPolicy::pageTransportCounts(QObject *object) const
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile)) return {};
    const auto *filter = profileFilter(profile);
    return filter ? filter->transport() : QVariantMap{};
}

qulonglong FeriaBrowserPolicy::blockedRequestCount(QObject *object) const
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile)) return 0;
    const auto *filter = profileFilter(profile);
    return filter ? filter->total() : 0;
}

QVariantMap FeriaBrowserPolicy::blockedSiteRequests(QObject *view) const
{
    if (!view || !m_runtime->hasView(view) || !view->property("visible").toBool()
        || view->property("closingSession").toBool() || view->property("rendererLost").toBool()) return {};
    auto *profile = view->property("profile").value<QQuickWebEngineProfile *>();
    if (!profile || !m_runtime->hasProfile(profile)) return {};
    const auto origin = FeriaRequestRules::siteOrigin(view->property("url").toUrl());
    if (origin.isEmpty() || origin != view->property("siteOrigin").toString()) return {};
    auto *filter = profileFilter(profile);
    return filter && filter->attached ? filter->forSite(origin) : QVariantMap{};
}

void FeriaBrowserPolicy::clearBlockedSites(QObject *object) const
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile)) return;
    if (auto *filter = profileFilter(profile)) filter->clearSites();
}
