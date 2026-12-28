#pragma once

#include "TankorentSite.h"

#include <QHash>
#include <QJSValue>
#include <QObject>
#include <QPointer>
#include <QString>

#include <optional>

class QJSEngine;
class QNetworkAccessManager;
class TankorentSiteSync;

// Lets screens run an installed Tankorent site file: a search, or the resolve
// stage for one picked result. Exposed to QML as TankorentSites. Everything
// site-specific stays in the site file; this only runs it.
//
//   search(siteId, query, world, done)  done(rows, error)
//   resolve(siteId, detailsUrl, done)   done(facts, error)
//
// Both return a request number for cancel(). A cancelled request never calls
// back. error is empty on success; rows/facts are empty on failure.
class TankorentSiteBridge : public QObject
{
    Q_OBJECT

public:
    TankorentSiteBridge(QNetworkAccessManager *nam, QString sitesDir, QObject *parent = nullptr,
                        TankorentSiteSync *sync = nullptr);

    Q_INVOKABLE bool available(const QString &siteId) const;
    Q_INVOKABLE int search(const QString &siteId, const QString &query, const QString &world,
                           const QJSValue &done);
    Q_INVOKABLE int resolve(const QString &siteId, const QString &detailsUrl, const QJSValue &done);
    Q_INVOKABLE void cancel(int request);

private:
    struct Pending {
        QPointer<QObject> worker;
        QJSValue done;
        QPointer<QJSEngine> engine;
    };

    std::optional<TankorentSite> site(const QString &siteId) const;
    void startSearch(int request, const QString &siteId, const QString &query, const QString &world);
    int start(QObject *worker, const QJSValue &done);
    void finish(int request, const QVariant &value, const QString &error);
    int failNow(const QJSValue &done, const QVariant &empty, const QString &error);

    QPointer<QNetworkAccessManager> m_nam;
    QPointer<TankorentSiteSync> m_sync;
    QString m_dir;
    int m_next = 0;
    QHash<int, Pending> m_pending;
};
