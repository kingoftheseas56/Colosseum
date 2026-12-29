#pragma once

#include <QDate>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QVariantMap>

// Explicit catalogue lookups only. Person IDs come from the active cast gallery.
// The anime request contains a numeric title ID, never playback or face data.
class ScenePeople final : public QObject
{
    Q_OBJECT
public:
    explicit ScenePeople(QObject *parent = nullptr);
    ~ScenePeople() override;
    void profile(const QString &personId, const QVariantMap &metadata);
    void anime(const QString &mediaId, const QVariantMap &metadata);
    void cancel();

Q_SIGNALS:
    void profileReady(const QVariantMap &person);
    void animeReady(const QVariantList &rows);

private:
    friend class ScenePeopleTest;
    enum class Stage { TvPerson, TvWorks, Tmdb, Anime };
    void request(Stage stage, const QUrl &url, const QByteArray &body = {});
    void receive(Stage stage, const QByteArray &body);
    static QDate releaseDate(const QVariantMap &metadata);
    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_profileReply;
    QPointer<QNetworkReply> m_animeReply;
    QVariantMap m_person;
    QDate m_release;
    int m_personId = 0;
    int m_animeId = 0;
    bool m_mal = false;
};
