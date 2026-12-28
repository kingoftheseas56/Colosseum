#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <QUrl>

class QNetworkAccessManager;
class QNetworkReply;

// Keeps the installed Tankorent site files in step with the Tankorent add-on.
// Installing (or starting with) Tankorent downloads its site files from the
// add-on's /v1/sites; removing or disabling Tankorent deletes them, so search
// falls back to nothing on-device. A failed download keeps the files already
// installed.
class TankorentSiteSync : public QObject
{
    Q_OBJECT

public:
    TankorentSiteSync(QNetworkAccessManager *nam, QString sitesDir, QObject *parent = nullptr);

    // manifestUrl is Tankorent's transport URL (.../manifest.json). Fetches at
    // most once per manifest URL per session unless force is set.
    void sync(const QUrl &manifestUrl, bool force = false);
    bool syncing() const { return !m_reply.isNull(); }
    void clear();

    static QUrl sitesUrlFor(const QUrl &manifestUrl);

    // Validate a /v1/sites payload and write its site files into dir, replacing
    // what was there. Returns the number written, or -1 (dir untouched).
    static int install(const QByteArray &payload, const QString &dir, QString *error = nullptr);

signals:
    void synced(int siteCount);
    void syncFailed(const QString &error);

private:
    QPointer<QNetworkAccessManager> m_nam;
    QString m_dir;
    QUrl m_lastSynced;
    QPointer<QNetworkReply> m_reply;
};
