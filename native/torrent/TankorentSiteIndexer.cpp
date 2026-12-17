#include "TankorentSiteIndexer.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>

namespace {
constexpr int kMaxResponseBytes = 4 * 1024 * 1024;
constexpr int kTransferTimeoutMs = 20000;
constexpr int kMaxQueryLength = 512;

// Last request time per site, shared by every indexer instance, so a site's
// politeness gap holds across overlapping searches.
QHash<QString, qint64> &lastRequestMs()
{
    static QHash<QString, qint64> map;
    return map;
}
} // namespace

TankorentSiteIndexer::TankorentSiteIndexer(QNetworkAccessManager *nam, TankorentSite site,
                                           QObject *parent)
    : TorrentIndexer(parent), m_nam(nam), m_site(std::move(site))
{
    loadPersistedHealth();
}

int TankorentSiteIndexer::reserveRequestSlot(const TankorentSite &site)
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const qint64 last = lastRequestMs().value(site.id, 0);
    const qint64 wait = qMax<qint64>(0, last + site.minIntervalMs - now);
    lastRequestMs().insert(site.id, now + wait);
    return static_cast<int>(wait);
}

TankorentSiteIndexer::~TankorentSiteIndexer()
{
    cancel();
}

TankorentSiteIndexer::Request TankorentSiteIndexer::buildRequest(int mirror) const
{
    Request r;
    r.method = m_site.method;
    const QString base = m_site.mirrors.value(mirror);
    const QString path = TankorentSiteParse::fillTemplate(m_site.path, m_values, true);
    r.url = path.startsWith(QLatin1String("https://"))
        ? QUrl(path)
        : QUrl(base + (path.startsWith(QLatin1Char('/')) ? path : QLatin1Char('/') + path));
    if (r.method == QLatin1String("POST") && !m_site.body.isUndefined() && !m_site.body.isNull()) {
        const QJsonValue body = TankorentSiteParse::fillBody(m_site.body, m_values);
        r.body = body.isObject() ? QJsonDocument(body.toObject()).toJson(QJsonDocument::Compact)
                                 : QJsonDocument(body.toArray()).toJson(QJsonDocument::Compact);
    }
    return r;
}

void TankorentSiteIndexer::search(const QString &query, int limit, const QString &categoryId)
{
    m_cancelled = false;
    if (!m_nam || m_reply || query.trimmed().isEmpty() || query.size() > kMaxQueryLength) {
        QTimer::singleShot(0, this, [this] {
            if (!m_cancelled)
                emit searchError(QStringLiteral("Tankorent search could not start"));
        });
        return;
    }
    m_limit = qBound(1, limit, 300);
    m_values = m_site.switchDefaults;
    m_values.insert(QStringLiteral("query"),
                    m_site.lowercaseQuery ? query.trimmed().toLower() : query.trimmed());
    // A site whose search needs a category gets its own "any" value.
    m_values.insert(QStringLiteral("category"),
                    categoryId.isEmpty() ? m_site.searchCategories.value(QStringLiteral("any")) : categoryId);
    m_values.insert(QStringLiteral("limit"), QString::number(m_limit));
    m_values.insert(QStringLiteral("page"), QStringLiteral("1"));
    m_mirrorErrors.clear();
    m_worstHealth = IndexerHealth::Unreachable;

    // Politeness: wait out the site's minimum gap before the first request.
    QTimer::singleShot(reserveRequestSlot(m_site), this, [this] {
        if (!m_cancelled)
            tryMirror(0);
    });
}

void TankorentSiteIndexer::tryMirror(int mirror)
{
    if (mirror >= m_site.mirrors.size()) {
        fail(QStringLiteral("%1: %2").arg(m_site.name, m_mirrorErrors.join(QStringLiteral("; "))),
             m_worstHealth);
        return;
    }
    const Request r = buildRequest(mirror);
    if (!m_site.hostAllowed(r.url)) {
        m_mirrorErrors.append(QStringLiteral("host fence refused %1").arg(r.url.host()));
        tryMirror(mirror + 1);
        return;
    }

    QNetworkRequest request(r.url);
    request.setRawHeader("User-Agent",
                         "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                         "(KHTML, like Gecko) Chrome/130.0 Safari/537.36");
    request.setRawHeader("Accept", "*/*");
    for (auto it = m_site.headers.cbegin(); it != m_site.headers.cend(); ++it)
        request.setRawHeader(it.key().toUtf8(), it.value().toUtf8());
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         QNetworkRequest::SameOriginRedirectPolicy);
    request.setTransferTimeout(kTransferTimeoutMs);

    m_body.clear();
    m_tooLarge = false;
    startRequestTimer();
    QNetworkReply *reply;
    if (r.method == QLatin1String("POST")) {
        request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        reply = m_nam->post(request, r.body);
    } else {
        reply = m_nam->get(request);
    }
    m_reply = reply;
    connect(reply, &QIODevice::readyRead, this, [this, reply] {
        if (m_reply != reply || m_tooLarge)
            return;
        m_body.append(reply->readAll());
        if (m_body.size() > kMaxResponseBytes) {
            m_tooLarge = true;
            reply->abort();
        }
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, mirror] { onFinished(reply, mirror); });
}

void TankorentSiteIndexer::onFinished(QNetworkReply *reply, int mirror)
{
    if (m_reply != reply || m_cancelled)
        return;
    if (!m_tooLarge)
        m_body.append(reply->readAll());
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QUrl finalUrl = reply->url();
    const QNetworkReply::NetworkError netError = reply->error();
    const QString netErrorText = reply->errorString();
    disconnect(reply, nullptr, this, nullptr);
    reply->deleteLater();
    m_reply.clear();

    auto nextMirror = [&](const QString &why, IndexerHealth health) {
        m_mirrorErrors.append(QStringLiteral("%1 %2").arg(finalUrl.host(), why));
        if (health == IndexerHealth::RateLimited || health == IndexerHealth::CloudflareBlocked)
            m_worstHealth = health;
        tryMirror(mirror + 1);
    };

    if (m_tooLarge)
        return nextMirror(QStringLiteral("response too large"), IndexerHealth::Unreachable);
    if (status == 429)
        return nextMirror(QStringLiteral("rate_limited (HTTP 429)"), IndexerHealth::RateLimited);
    if (status == 403 || status == 401)
        return nextMirror(QStringLiteral("blocked (HTTP %1)").arg(status), IndexerHealth::CloudflareBlocked);
    if (netError != QNetworkReply::NoError || status < 200 || status >= 300)
        return nextMirror(QStringLiteral("unreachable (%1)").arg(status ? QString::number(status) : netErrorText),
                          IndexerHealth::Unreachable);

    QString parseError;
    QList<TorrentResult> results = TankorentSiteParse::rows(m_site, m_body, finalUrl, &parseError);
    m_body.clear();
    if (!parseError.isEmpty() && results.isEmpty())
        return nextMirror(parseError, IndexerHealth::Unreachable);
    TankorentSiteParse::keepRequestedCategory(m_site, results, m_values.value(QStringLiteral("category")));
    if (results.size() > m_limit)
        results = results.mid(0, m_limit);

    markSuccess();
    emit searchFinished(results);
}

void TankorentSiteIndexer::fail(const QString &message, IndexerHealth health)
{
    markError(nullptr);
    m_health = health;
    m_lastError = message.left(512);
    savePersistedHealth();
    emit searchError(m_lastError);
}

void TankorentSiteIndexer::cancel()
{
    m_cancelled = true;
    if (QNetworkReply *reply = m_reply.data()) {
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
    m_reply.clear();
    m_body.clear();
}
