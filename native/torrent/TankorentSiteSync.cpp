#include "TankorentSiteSync.h"

#include "TankorentSite.h"

#include <QDebug>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QSet>

namespace {
constexpr int kMaxPayloadBytes = 2 * 1024 * 1024;
constexpr int kMaxSites = 200;
}

TankorentSiteSync::TankorentSiteSync(QNetworkAccessManager *nam, QString sitesDir, QObject *parent)
    : QObject(parent), m_nam(nam), m_dir(std::move(sitesDir))
{
}

QUrl TankorentSiteSync::sitesUrlFor(const QUrl &manifestUrl)
{
    if (manifestUrl.scheme() != QLatin1String("https") || manifestUrl.host().isEmpty())
        return {};
    QUrl url = manifestUrl;
    QString path = url.path();
    const int slash = path.lastIndexOf(QLatin1Char('/'));
    path = (slash >= 0 ? path.left(slash) : QString()) + QStringLiteral("/v1/sites");
    url.setPath(path);
    url.setQuery(QString());
    url.setFragment(QString());
    return url;
}

int TankorentSiteSync::install(const QByteArray &payload, const QString &dir, QString *error)
{
    auto fail = [error](const QString &message) {
        if (error) *error = message;
        return -1;
    };
    const QJsonDocument doc = QJsonDocument::fromJson(payload);
    const QJsonArray sites = doc.object().value(QStringLiteral("sites")).toArray();
    if (!doc.isObject() || sites.isEmpty() || sites.size() > kMaxSites)
        return fail(QStringLiteral("site list is missing or malformed"));

    // Validate everything before touching the folder.
    QHash<QString, QByteArray> files;
    for (const QJsonValue &value : sites) {
        const QByteArray json = QJsonDocument(value.toObject()).toJson(QJsonDocument::Indented);
        TankorentSite site;
        QString why;
        if (!TankorentSite::fromJson(json, site, &why))
            continue;                        // a newer or broken file is skipped, not fatal
        files.insert(site.id, json);
    }
    if (files.isEmpty())
        return fail(QStringLiteral("no usable site files"));

    QDir d(dir);
    if (!d.mkpath(QStringLiteral(".")))
        return fail(QStringLiteral("cannot create %1").arg(dir));
    for (auto it = files.cbegin(); it != files.cend(); ++it) {
        QSaveFile out(d.filePath(it.key() + QStringLiteral(".json")));
        if (!out.open(QIODevice::WriteOnly) || out.write(it.value()) != it.value().size() || !out.commit())
            return fail(QStringLiteral("cannot write %1").arg(it.key()));
    }
    // Files the add-on no longer lists are removed.
    for (const QString &name : d.entryList({QStringLiteral("*.json")}, QDir::Files))
        if (!files.contains(name.chopped(5)))
            d.remove(name);
    return files.size();
}

void TankorentSiteSync::sync(const QUrl &manifestUrl, bool force)
{
    const QUrl url = sitesUrlFor(manifestUrl);
    if (!m_nam || !url.isValid() || m_reply || (!force && url == m_lastSynced))
        return;
    QNetworkRequest request(url);
    request.setRawHeader("Accept", "application/json");
    request.setRawHeader("User-Agent", "Colosseum-Tankorent/1");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setTransferTimeout(20000);
    QNetworkReply *reply = m_nam->get(request);
    m_reply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply, url] {
        reply->deleteLater();
        if (m_reply == reply)
            m_reply.clear();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = reply->read(kMaxPayloadBytes + 1);
        if (reply->error() != QNetworkReply::NoError || status != 200 || body.size() > kMaxPayloadBytes) {
            const QString why = QStringLiteral("Tankorent site files could not be fetched (%1)")
                                    .arg(status ? QString::number(status) : reply->errorString());
            qWarning().noquote() << "[tankorent]" << why;
            emit syncFailed(why);
            return;
        }
        QString error;
        const int count = install(body, m_dir, &error);
        if (count < 0) {
            qWarning().noquote() << "[tankorent] site files rejected:" << error;
            emit syncFailed(error);
            return;
        }
        m_lastSynced = url;
        qInfo().noquote() << "[tankorent]" << count << "site files installed in" << m_dir;
        emit synced(count);
    });
}

void TankorentSiteSync::clear()
{
    if (m_reply) {
        m_reply->abort();
        m_reply.clear();
    }
    m_lastSynced.clear();
    QDir d(m_dir);
    if (!d.exists())
        return;
    for (const QString &name : d.entryList({QStringLiteral("*.json")}, QDir::Files))
        d.remove(name);
}
