#include "TankorentSiteBridge.h"

#include "TankorentSiteIndexer.h"
#include "TankorentSiteResolver.h"

#include <QJSEngine>
#include <QNetworkAccessManager>
#include <QQmlEngine>
#include <QTimer>

TankorentSiteBridge::TankorentSiteBridge(QNetworkAccessManager *nam, QString sitesDir, QObject *parent)
    : QObject(parent), m_nam(nam), m_dir(std::move(sitesDir))
{
}

std::optional<TankorentSite> TankorentSiteBridge::site(const QString &siteId) const
{
    // Site files are a few KB; reading them per request keeps add-on updates
    // and removal effective at once without another cache to invalidate.
    const auto sites = TankorentSiteCatalog::load(m_dir);
    const auto it = sites.constFind(siteId);
    if (it == sites.cend() || !it->engineSupports())
        return std::nullopt;
    return *it;
}

bool TankorentSiteBridge::available(const QString &siteId) const
{
    return site(siteId).has_value();
}

int TankorentSiteBridge::start(QObject *worker, const QJSValue &done)
{
    const int request = ++m_next;
    m_pending.insert(request, {worker, done, qjsEngine(this)});
    return request;
}

int TankorentSiteBridge::failNow(const QJSValue &done, const QVariant &empty, const QString &error)
{
    // Always asynchronous, like a real request, so callers see one order.
    const int request = start(nullptr, done);
    QTimer::singleShot(0, this, [this, request, empty, error] { finish(request, empty, error); });
    return request;
}

void TankorentSiteBridge::finish(int request, const QVariant &value, const QString &error)
{
    const auto pending = m_pending.take(request);
    if (pending.worker)
        pending.worker->deleteLater();
    if (!pending.done.isCallable())
        return;
    QJSValue first = pending.engine ? pending.engine->toScriptValue(value) : QJSValue();
    QJSValue result = pending.done.call({first, QJSValue(error)});
    if (result.isError())
        qWarning("[tankorent] site callback failed: %s", qPrintable(result.toString()));
}

int TankorentSiteBridge::search(const QString &siteId, const QString &query, const QString &world,
                                const QJSValue &done)
{
    const auto found = site(siteId);
    if (!found || !m_nam)
        return failNow(done, QVariantList(), QStringLiteral("not-installed"));
    auto *indexer = new TankorentSiteIndexer(m_nam, *found, this);
    const int request = start(indexer, done);
    connect(indexer, &TorrentIndexer::searchFinished, this, [this, request](const QList<TorrentResult> &results) {
        QVariantList rows;
        rows.reserve(results.size());
        for (const auto &r : results) {
            QVariantMap facts;
            for (auto it = r.facts.cbegin(); it != r.facts.cend(); ++it)
                facts.insert(it.key(), it.value());
            rows.append(QVariantMap{
                {QStringLiteral("facts"), facts},
                {QStringLiteral("title"), r.title},
                {QStringLiteral("detailsUrl"), r.detailsUrl},
                {QStringLiteral("infoHash"), r.infoHash},
                {QStringLiteral("magnet"), r.magnetUri},
                {QStringLiteral("sizeBytes"), r.sizeBytes},
                {QStringLiteral("seeders"), r.seeders},
                {QStringLiteral("leechers"), r.leechers},
                {QStringLiteral("category"), r.category},
                {QStringLiteral("published"), r.publishDate.isValid()
                     ? r.publishDate.toString(Qt::ISODate) : QString()}});
        }
        finish(request, rows, {});
    });
    connect(indexer, &TorrentIndexer::searchError, this, [this, request](const QString &error) {
        finish(request, QVariantList(), error.isEmpty() ? QStringLiteral("unavailable") : error);
    });
    indexer->search(query, 30, found->categoryFor(world));
    return request;
}

int TankorentSiteBridge::resolve(const QString &siteId, const QString &detailsUrl, const QJSValue &done)
{
    const auto found = site(siteId);
    if (!found || !m_nam)
        return failNow(done, QVariantMap(), QStringLiteral("not-installed"));
    if (!TankorentSiteResolver::requestUrl(*found, detailsUrl).isValid())
        return failNow(done, QVariantMap(), QStringLiteral("invalid-detail"));
    auto *resolver = new TankorentSiteResolver(m_nam, this);
    const int request = start(resolver, done);
    connect(resolver, &TankorentSiteResolver::resolved, this,
            [this, request](const QString &, const QHash<QString, QString> &values) {
        QVariantMap facts;
        for (auto it = values.cbegin(); it != values.cend(); ++it)
            facts.insert(it.key(), it.value());
        finish(request, facts, {});
    });
    connect(resolver, &TankorentSiteResolver::failed, this, [this, request](const QString &, const QString &reason) {
        finish(request, QVariantMap(), reason.isEmpty() ? QStringLiteral("unavailable") : reason);
    });
    resolver->resolve(*found, detailsUrl);
    return request;
}

void TankorentSiteBridge::cancel(int request)
{
    const auto pending = m_pending.take(request);
    if (pending.worker)
        pending.worker->deleteLater();   // deleting aborts its request; no callback
}
