#pragma once

#include <QJsonObject>
#include <QObject>
#include <QUrl>
#include <functional>

class QNetworkAccessManager;

class VinylResolverAddon final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString address READ address CONSTANT)
    Q_PROPERTY(QString version READ version NOTIFY changed)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    static QUrl manifestUrl();
    static QByteArray publicKey();
    static bool supported();

    VinylResolverAddon(QNetworkAccessManager *network, QString directory,
                       QUrl feed, QByteArray key, QObject *parent = nullptr);

    QString address() const { return m_feed.toString(); }
    QString version() const;
    QString archivePath() const;
    bool updateAvailable() const { return m_updateAvailable; }
    bool busy() const { return m_busy; }
    QString error() const { return m_error; }
    void startAutoUpdates();
    Q_INVOKABLE void checkForUpdate();
    Q_INVOKABLE void install();
    Q_INVOKABLE bool uninstall();

signals:
    void changed();
    void installationFinished(bool success, const QString &error);

private:
    QJsonObject verifiedManifest(const QJsonObject &manifest) const;
    QString packagePath(const QJsonObject &manifest) const;
    bool packageMatches(const QJsonObject &manifest, const QByteArray &data) const;
    bool fileMatches(const QJsonObject &manifest) const;
    void load();
    bool save(const QJsonObject &current, const QJsonObject &previous) const;
    void prune() const;
    void refresh(bool installing, bool installedOnly = false);
    void get(const QUrl &url, qint64 limit, std::function<void(QByteArray)> done);
    void finish(bool installing, const QString &error = {});

    QNetworkAccessManager *m_network;
    QString m_directory;
    QUrl m_feed;
    QByteArray m_key;
    QJsonObject m_current;
    QJsonObject m_previous;
    bool m_updateAvailable = false;
    bool m_busy = false;
    QString m_error;
};
