#pragma once

#include "TankorentSite.h"

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QString>

class QNetworkAccessManager;
class QNetworkReply;

// The resolve stage: fetches one result's detail page (the one the user
// picked) and reads the site file's resolve fields from it, chiefly the info
// hash. Same fence, politeness, size cap and timeout as a search.
class TankorentSiteResolver : public QObject
{
    Q_OBJECT

public:
    explicit TankorentSiteResolver(QNetworkAccessManager *nam, QObject *parent = nullptr);
    ~TankorentSiteResolver() override;

    // One page at a time; a new call cancels the one in flight.
    void resolve(const TankorentSite &site, const QString &detailsUrl);
    void cancel();

    // The detail page address for a row, or an invalid URL when the site has
    // no resolve stage or the address leaves the site's hosts.
    static QUrl requestUrl(const TankorentSite &site, const QString &detailsUrl);

signals:
    void resolved(const QString &detailsUrl, const QHash<QString, QString> &values);
    void failed(const QString &detailsUrl, const QString &reason);

private:
    void finish(QNetworkReply *reply);

    QPointer<QNetworkAccessManager> m_nam;
    QPointer<QNetworkReply> m_reply;
    TankorentSite m_site;
    QString m_detailsUrl;
    QByteArray m_body;
    bool m_tooLarge = false;
    int m_generation = 0;
};
