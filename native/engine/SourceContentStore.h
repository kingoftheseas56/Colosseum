#pragma once
#include "UniverseArtworkCache.h"
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QJsonObject>
#include <QSet>
#include <QUrl>
#include <QVariantMap>
class CatalogRemote;
class QNetworkAccessManager;

// Versioned presentation data. Remote data never executes QML or JavaScript.
// CatalogRemote owns transport and its existing bounded durable query cache.
class SourceContentStore final : public QObject {
    Q_OBJECT
    Q_PROPERTY(int generation READ generation NOTIFY generationChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(int artworkGeneration READ artworkGeneration NOTIFY artworkGenerationChanged)
public:
    explicit SourceContentStore(QObject* parent = nullptr);
    void configure(QNetworkAccessManager*, const QUrl& endpoint,
                   const QString& cachePath, const QString& starterPath);
    void configureArtwork(QNetworkAccessManager* network, const QUrl& origin,
                          const QString& cacheRoot, const QString& packagedIndex = {});
    Q_INVOKABLE QVariantMap document(const QString& key) const;
    Q_INVOKABLE QString assetUrl(const QString& relative);
    Q_INVOKABLE void warmUniverseArtwork(const QString& world);
    Q_INVOKABLE QString artworkUrl(const QString& source);
    Q_INVOKABLE QUrl artworkLocalFile(const QString& providerUrl) const;
    void resolveArtwork(const QString& key, UniverseArtworkCache::Completion complete);
    Q_INVOKABLE void refresh(const QString& key = QString());
    int generation() const { return m_generation; }
    int artworkGeneration() const { return m_artworkGeneration; }
    QString lastError() const { return m_error; }
signals:
    void generationChanged();
    void documentChanged(QString key);
    void lastErrorChanged();
    void artworkGenerationChanged();
private:
    bool install(const QJsonObject& bundle, bool commit = true);
    void synchronize();
    void setError(const QString&);
    bool installArtwork(const QByteArray& bytes);
    void requestArtworkIndex();
    void primeArtworkGroup(const QString& world);
    QString artworkKey(const QString& source) const;
    QList<UniverseArtworkCache::Candidate> artworkCandidates(const QString& key) const;
    CatalogRemote* m_remote;
    QUrl m_endpoint;
    QJsonObject m_manifest, m_documents;
    QHash<QString, QString> m_legacyArtworkKeys;
    QString m_error;
    int m_generation = 0;
    QPointer<QNetworkAccessManager> m_artworkNetwork;
    UniverseArtworkCache* m_artwork = nullptr;
    QUrl m_artworkOrigin;
    QString m_artworkIndexPath;
    QString m_artworkRevision;
    QJsonObject m_artworkAssets, m_externalArtwork, m_artworkGroups;
    QSet<QString> m_openArtworkGroups;
    int m_artworkGeneration = 0;
    bool m_artworkRequested = false;
    bool m_usePackagedArtwork = false;
    QElapsedTimer m_artworkAttempt;
};
