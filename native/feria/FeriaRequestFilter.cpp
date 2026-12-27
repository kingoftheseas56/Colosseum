#include "FeriaBrowserPolicy.h"
#include "FeriaRequestRules.h"

#include <QtWebEngineQuick/QQuickWebEngineProfile>
#include <QtWebEngineCore/QWebEngineCookieStore>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QCache>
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
        const auto top = FeriaRequestRules::siteOrigin(info.firstPartyUrl());
        if (blocked != exceptions.contains(top)) return true;
        // A typed URL can become firstPartyUrl while Chromium still sends
        // requests for the previous document. Honor the initiating frame
        // as well. The asset host itself is not a page preference.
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
                   bool securePages, bool noImages, bool noScripts) {
        QSet<QString> exceptions;
        ContentRule images{noImages, {}}, scripts{noScripts, {}};
        for (auto it = options.cbegin(); it != options.cend(); ++it) {
            const auto site = it.value().toMap();
            if (site.value("allowTrackers").toBool()) exceptions.insert(it.key());
            images.add(it.key(), site.value("noImages"));
            scripts.add(it.key(), site.value("noScripts"));
        }
        auto rules = blockTrackers ? FeriaRequestRules::rules(extra) : QSet<QString>{};
        QWriteLocker lock(&m_lock);
        m_securePages = securePages;
        m_images = std::move(images);
        m_scripts = std::move(scripts);
        if (rules != m_blocked) {
            m_blocked = std::move(rules);
            clearSites();
        }
        m_exceptions = std::move(exceptions);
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
        if (!FeriaRequestRules::matches(m_blocked, m_exceptions, info.firstPartyUrl(), info.requestUrl(), &hit)) return;
        info.block(true);
        m_total.fetch_add(1, std::memory_order_relaxed);
        // Count the configured rule, never the requested URL or subdomain.
        QMutexLocker stats(&m_stats);
        auto *counts = m_sites.object(hit.origin);
        if (!counts) {
            counts = new RuleCounts;
            m_sites.insert(hit.origin, counts);
        }
        ++(*counts)[hit.rule];
    }
    QVariantMap forSite(const QString &origin) {
        RuleCounts copy;
        {
            QMutexLocker stats(&m_stats);
            if (const auto *counts = m_sites.object(origin)) copy = *counts;
        }
        qulonglong count = 0;
        QVariantList rules;
        for (auto it = copy.cbegin(); it != copy.cend(); ++it) {
            count += it.value();
            rules.append(QVariantMap{{"rule", it.key()}, {"blocked", it.value()}});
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
    QSet<QString> m_exceptions;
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
    const bool attach = filter->configure(enabled, extra, origins, securePages, noImages, noScripts);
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
