#include "FeriaBrowserPolicy.h"
#include "FeriaRequestRules.h"

#include <QtWebEngineQuick/QQuickWebEngineProfile>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QReadWriteLock>
#include <atomic>

namespace {
class RequestFilter final : public QWebEngineUrlRequestInterceptor {
public:
    explicit RequestFilter(QQuickWebEngineProfile *owner)
        : QWebEngineUrlRequestInterceptor(owner) {
        setObjectName(QStringLiteral("feriaProfileRequestFilter"));
    }

    void configure(const QStringList &extra, const QVariantMap &options) {
        QSet<QString> exceptions;
        for (auto it = options.cbegin(); it != options.cend(); ++it)
            if (it.value().toMap().value("allowTrackers").toBool()) exceptions.insert(it.key());
        QWriteLocker lock(&m_lock);
        m_blocked = FeriaRequestRules::rules(extra);
        m_exceptions = std::move(exceptions);
    }
    void interceptRequest(QWebEngineUrlRequestInfo &info) override {
        // Never intercept a top-level visit. Do no I/O and retain no requests,
        // page identities, addresses, request bodies or per-site activity.
        if (info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeMainFrame
            || info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeNavigationPreloadMainFrame
            || info.isDownload()) return;
        QReadLocker lock(&m_lock);
        if (!FeriaRequestRules::matches(m_blocked, m_exceptions, info.firstPartyUrl(), info.requestUrl())) return;
        info.block(true);
        m_total.fetch_add(1, std::memory_order_relaxed);
    }
    qulonglong total() const { return m_total.load(std::memory_order_relaxed); }
    bool attached = false;
private:
    QReadWriteLock m_lock;
    QSet<QString> m_blocked;
    QSet<QString> m_exceptions;
    std::atomic<qulonglong> m_total{0};
};

RequestFilter *profileFilter(QQuickWebEngineProfile *profile)
{
    return dynamic_cast<RequestFilter *>(profile->findChild<QWebEngineUrlRequestInterceptor *>(
        QStringLiteral("feriaProfileRequestFilter"), Qt::FindDirectChildrenOnly));
}
}

bool FeriaBrowserPolicy::configureRequestFilter(QObject *object, bool enabled, const QStringList &extra,
                                                 const QVariantMap &origins)
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile) || !FeriaRequestRules::valid(extra)) return false;
    auto *filter = profileFilter(profile);
    if (!filter && !enabled) return true;
    if (!filter) filter = new RequestFilter(profile);
    filter->configure(extra, enabled ? origins : QVariantMap{});
    if (filter->attached != enabled) {
        profile->setUrlRequestInterceptor(enabled ? filter : nullptr);
        filter->attached = enabled;
    }
    return true;
}

qulonglong FeriaBrowserPolicy::blockedRequestCount(QObject *object) const
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile)) return 0;
    const auto *filter = profileFilter(profile);
    return filter ? filter->total() : 0;
}
