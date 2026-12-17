#include "TankorentSiteResolver.h"

#include "TankorentSiteIndexer.h"

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QTimer>

namespace {
constexpr int kMaxResponseBytes = 4 * 1024 * 1024;
constexpr int kTransferTimeoutMs = 20000;
}

TankorentSiteResolver::TankorentSiteResolver(QNetworkAccessManager *nam, QObject *parent)
    : QObject(parent), m_nam(nam)
{
}

TankorentSiteResolver::~TankorentSiteResolver()
{
    cancel();
}

QUrl TankorentSiteResolver::requestUrl(const TankorentSite &site, const QString &detailsUrl)
{
    if (!site.resolve.present || detailsUrl.isEmpty())
        return {};
    const QString filled = TankorentSiteParse::fillTemplate(
        site.resolve.path, {{QStringLiteral("detailsUrl"), detailsUrl}}, false);
    QUrl url(filled);
    if (url.isRelative() && !site.mirrors.isEmpty())
        url = QUrl(site.mirrors.first()).resolved(url);
    if (!url.isValid() || !site.hostAllowed(url) || !url.userInfo().isEmpty())
        return {};
    return url;
}

void TankorentSiteResolver::cancel()
{
    ++m_generation;
    if (m_reply) {
        QNetworkReply *reply = m_reply;
        m_reply.clear();
        disconnect(reply, nullptr, this, nullptr);
        reply->abort();
        reply->deleteLater();
    }
}

void TankorentSiteResolver::resolve(const TankorentSite &site, const QString &detailsUrl)
{
    cancel();
    const QUrl url = requestUrl(site, detailsUrl);
    if (!m_nam || !url.isValid()) {
        const QString reason = m_nam ? QStringLiteral("detail page is outside the site's hosts")
                                     : QStringLiteral("network unavailable");
        QTimer::singleShot(0, this, [this, detailsUrl, reason] { emit failed(detailsUrl, reason); });
        return;
    }
    m_site = site;
    m_detailsUrl = detailsUrl;
    const int generation = m_generation;
    QTimer::singleShot(TankorentSiteIndexer::reserveRequestSlot(site), this, [this, url, generation] {
        if (generation != m_generation || !m_nam)
            return;
        QNetworkRequest request(url);
        request.setRawHeader("User-Agent",
                             "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                             "(KHTML, like Gecko) Chrome/130.0 Safari/537.36");
        request.setRawHeader("Accept", "text/html,application/json;q=0.9,*/*;q=0.5");
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                             QNetworkRequest::SameOriginRedirectPolicy);
        request.setTransferTimeout(kTransferTimeoutMs);
        m_body.clear();
        m_tooLarge = false;
        QNetworkReply *reply = m_nam->get(request);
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
        connect(reply, &QNetworkReply::finished, this, [this, reply] { finish(reply); });
    });
}

void TankorentSiteResolver::finish(QNetworkReply *reply)
{
    if (m_reply != reply)
        return;
    if (!m_tooLarge)
        m_body.append(reply->readAll());
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QUrl finalUrl = reply->url();
    const bool netOk = reply->error() == QNetworkReply::NoError;
    disconnect(reply, nullptr, this, nullptr);
    reply->deleteLater();
    m_reply.clear();

    const QString details = m_detailsUrl;
    if (m_tooLarge)
        return emit failed(details, QStringLiteral("detail page too large"));
    if (!netOk || status < 200 || status >= 300)
        return emit failed(details, QStringLiteral("%1 detail page unreachable (HTTP %2)")
                                        .arg(m_site.name).arg(status));
    if (!m_site.hostAllowed(finalUrl))
        return emit failed(details, QStringLiteral("detail page left the site's hosts"));
    QString error;
    const QHash<QString, QString> values = TankorentSiteParse::resolveDetail(m_site, m_body, finalUrl, &error);
    m_body.clear();
    if (values.isEmpty())
        return emit failed(details, error.isEmpty() ? QStringLiteral("detail page unreadable") : error);
    emit resolved(details, values);
}
