#pragma once

#include <QCache>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QTimer>
#include <QVariantMap>

// Explicit discovery only. An album linked to the title says nothing about
// which recording (if any) can be heard at the current playback position.
class SceneSoundtrack final : public QObject
{
    Q_OBJECT
public:
    explicit SceneSoundtrack(QObject *parent = nullptr);
    ~SceneSoundtrack() override;
    void lookup(const QString &mediaId, const QVariantMap &metadata);
    void cancel();

Q_SIGNALS:
    void finished(const QVariantMap &album);

private:
    friend class SceneSoundtrackTest;
    void request();
    void receive(const QJsonObject &payload);
    void unavailable();
    void complete(QVariantMap album, bool cache);
    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_reply;
    QTimer m_timer;
    QCache<QString, QVariantMap> m_cache{120};
    QString m_resource;
    QString m_group;
    QString m_linkedTitle;
    QString m_search;
};
