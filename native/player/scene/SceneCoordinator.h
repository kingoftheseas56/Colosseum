#pragma once

#include "SceneAudio.h"
#include "SceneCredits.h"
#include "SceneFacts.h"
#include "SceneIdentity.h"
#include "ScenePeople.h"
#include "SceneSoundtrack.h"
#include "SceneVisual.h"

#include <QElapsedTimer>
#include <QPointer>
#include <QTimer>

class MpvItem;
class VinylLocalSource;

// Lifetime is the open Theatre popover. All timestamps are in media time.
// Open loads public credits. Video frame sampling requires explicit identification.
class SceneCoordinator : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap knowledge READ knowledge NOTIFY changed)
    Q_PROPERTY(QVariantMap visual READ visual NOTIFY changed)
    Q_PROPERTY(QVariantList credits READ credits NOTIFY changed)
    Q_PROPERTY(QVariantMap music READ music NOTIFY changed)
    Q_PROPERTY(QVariantMap album READ album NOTIFY changed)
    Q_PROPERTY(QVariantMap person READ person NOTIFY changed)
    Q_PROPERTY(bool anime READ anime NOTIFY changed)
    Q_PROPERTY(QString catalogueId READ catalogueId NOTIFY changed)
    Q_PROPERTY(QString provider READ provider NOTIFY changed)
    Q_PROPERTY(QUrl providerUrl READ providerUrl NOTIFY changed)

public:
    explicit SceneCoordinator(QObject *parent = nullptr);
    ~SceneCoordinator() override;
    QVariantMap knowledge() const { return m_knowledge; }
    QVariantMap visual() const { return m_visual; }
    QVariantList credits() const { return m_gallery; }
    QVariantMap music() const { return m_music; }
    QVariantMap album() const { return m_album; }
    QVariantMap person() const { return m_person; }
    bool anime() const { return m_title.animated; }
    QString catalogueId() const { return m_title.id; }
    QString provider() const { return m_provider; }
    QUrl providerUrl() const { return m_providerUrl; }

    Q_INVOKABLE void begin(QObject *player, const QString &mediaId, const QVariantMap &metadata,
                           const QString &trustedStreamUrl, QObject *vinylSource,
                           const QString &profileId = {});
    Q_INVOKABLE void updateMetadata(const QVariantMap &metadata);
    Q_INVOKABLE void identifyCast();
    Q_INVOKABLE void showPerson(const QString &id);
    Q_INVOKABLE void discoverAlbum();
    Q_INVOKABLE void identifyMusic(const QString &albumQuery);
    Q_INVOKABLE void compareFiles(const QList<QUrl> &files);
    Q_INVOKABLE QVariantMap vinylTarget() const;
    Q_INVOKABLE void stop();

Q_SIGNALS:
    void changed();
    void ended();

private:
    void tick();
    void seek();
    void invalidate();
    void refreshFacts();
    void resetTitle();
    void loadCredits();
    void clearMusic();
    void publish(QVariantMap &current, const QVariantMap &value);
    void sample(qint64 position);
    void match();
    void nextReference();
    void received(const QString &lane, int request, const QVariant &data, const QString &error);
    qint64 position() const;

    QPointer<MpvItem> m_player;
    QPointer<VinylLocalSource> m_vinyl;
    QTimer m_clock;
    QElapsedTimer m_sampleClock;
    QMetaObject::Connection m_frame;
    SceneAudio m_audio;
    SceneVisual m_faces;
    SceneCredits m_credits;
    SceneFacts m_facts;
    ScenePeople m_people;
    SceneSoundtrack m_soundtrack;
    SceneIdentity::Title m_title;
    QVariantMap m_album, m_person;
    QString m_mediaId, m_source, m_provider, m_profileCache;
    QUrl m_providerUrl;
    QVariantMap m_metadata, m_knowledge, m_visual, m_music;
    QVariantList m_gallery, m_references;
    QHash<QString, QVariantMap> m_destinations;
    quint64 m_factId = 0, m_castId = 0, m_songId = 0;
    qint64 m_previous = -1, m_lastSample = -1, m_facePosition = -1, m_songPosition = -1;
    int m_request = -1, m_candidate = -1;
    bool m_trusted = false;
    bool m_matching = false;
};
