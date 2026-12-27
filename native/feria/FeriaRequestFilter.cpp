#include "FeriaBrowserPolicy.h"
#include "FeriaRequestRules.h"

#include <QtWebEngineQuick/QQuickWebEngineProfile>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QCache>
#include <QMap>
#include <QMutex>
#include <QReadWriteLock>
#include <atomic>

namespace {
class RequestFilter final : public QWebEngineUrlRequestInterceptor {
public:
    explicit RequestFilter(QQuickWebEngineProfile *owner)
        : QWebEngineUrlRequestInterceptor(owner) {
        setObjectName(QStringLiteral("feriaProfileRequestFilter"));
    }

    void configure(bool blockTrackers, const QStringList &extra, const QVariantMap &options, bool securePages) {
        QSet<QString> exceptions;
        for (auto it = options.cbegin(); it != options.cend(); ++it)
            if (it.value().toMap().value("allowTrackers").toBool()) exceptions.insert(it.key());
        auto rules = blockTrackers ? FeriaRequestRules::rules(extra) : QSet<QString>{};
        QWriteLocker lock(&m_lock);
        m_securePages = securePages;
        if (rules != m_blocked) {
            m_blocked = std::move(rules);
            clearSites();
        }
        m_exceptions = std::move(exceptions);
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
        if (m_blocked.isEmpty() || info.isDownload()) return;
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
private:
    bool m_securePages = false;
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

bool FeriaBrowserPolicy::configureRequestFilter(QObject *object, bool enabled, const QStringList &extra,
                                                 const QVariantMap &origins, bool securePages)
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile) || !FeriaRequestRules::valid(extra)) return false;
    auto *filter = profileFilter(profile);
    const bool attach = enabled || securePages;
    if (!filter && !attach) return true;
    if (!filter) filter = new RequestFilter(profile);
    filter->configure(enabled, extra, enabled ? origins : QVariantMap{}, securePages);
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
