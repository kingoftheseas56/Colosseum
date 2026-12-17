#pragma once

#include "TankorentSite.h"
#include "TorrentIndexer.h"

#include <QPointer>
#include <QTimer>

class QNetworkAccessManager;
class QNetworkReply;

// Runs one Tankorent site file on the user's device. Same id, display name and
// health keys as the source it replaces, so settings, routing and existing
// transfers carry over. Mirrors are tried in order until one answers.
class TankorentSiteIndexer final : public TorrentIndexer
{
    Q_OBJECT

public:
    TankorentSiteIndexer(QNetworkAccessManager *nam, TankorentSite site, QObject *parent = nullptr);
    ~TankorentSiteIndexer() override;

    QString id() const override { return m_site.id; }
    QString displayName() const override { return m_site.name; }
    void search(const QString &query, int limit = 30, const QString &categoryId = {}) override;
    QString categoryFor(const QString &mediaType) const override { return m_site.categoryFor(mediaType); }

    IndexerHealth health() const override { return m_health; }
    QDateTime lastSuccess() const override { return m_lastSuccess; }
    QString lastError() const override { return m_lastError; }
    qint64 lastResponseMs() const override { return m_lastResponseMs; }

    void cancel();

    // The request the engine sends for one mirror (exposed for tests).
    struct Request { QString method; QUrl url; QByteArray body; };
    Request buildRequest(int mirror) const;

    // Milliseconds to wait before the next request to this site may go out;
    // reserves that slot. Shared by searches and detail-page fetches.
    static int reserveRequestSlot(const TankorentSite &site);

private:
    void tryMirror(int mirror);
    void onFinished(QNetworkReply *reply, int mirror);
    void fail(const QString &message, IndexerHealth health);

    QPointer<QNetworkAccessManager> m_nam;
    TankorentSite m_site;
    QHash<QString, QString> m_values;
    int m_limit = 30;
    QPointer<QNetworkReply> m_reply;
    QByteArray m_body;
    bool m_tooLarge = false;
    bool m_cancelled = false;
    QStringList m_mirrorErrors;
    IndexerHealth m_worstHealth = IndexerHealth::Unreachable;
};
