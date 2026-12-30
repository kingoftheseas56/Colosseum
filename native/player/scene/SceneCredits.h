#pragma once

#include <QCache>
#include <QElapsedTimer>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QVariantMap>

// Public title lookup only. No playback URL, frame, face features or position
// leave the device. Result rows are a candidate gallery, never screen matches.
class SceneCredits final : public QObject
{
    Q_OBJECT
public:
    explicit SceneCredits(QObject *parent = nullptr);
    explicit SceneCredits(QNetworkAccessManager &network, QObject *parent = nullptr);
    void load(const QString &mediaId, const QVariantMap &metadata);
    void cancel();

Q_SIGNALS:
    void finished(const QVariantList &rows, const QString &provider, const QUrl &link,
                  const QString &error);

private:
    enum class Stage { Show, Cast, Episode, Guests, FindMovie, Movie, Catalogue, Portrait };
    struct Gallery {
        int id;
        QVariantList rows;
        QElapsedTimer age;
    };
    const Gallery *cached(const QString &key);
    void remember(const QString &key, const QVariantList &rows);
    void episode();
    void movie();
    void nextPortrait();
    void publish(QVariantList rows);
    void request(Stage stage, const QUrl &url);
    void receive(Stage stage, const QByteArray &body);
    void fail(const QString &message);
    QNetworkAccessManager *m_network;
    QPointer<QNetworkReply> m_reply;
    QCache<QString, Gallery> &cache();
    QCache<QString, Gallery> m_injectedCache{64};
    QString m_key;
    QString m_root;
    int m_tvdb = 0;
    QVariantList m_regular;
    int m_portrait = 0;
    bool m_movie = false;
    int m_season = -1;
    int m_number = -1;
    int m_id = 0;
};
