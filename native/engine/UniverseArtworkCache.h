
#pragma once

#include <QByteArray>
#include <QDateTime>
#include <QHash>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QUrl>
#include <functional>

class QNetworkAccessManager;
class QNetworkReply;

// The file layer for SourceContentStore: the content owner supplies an exact role
// key and the ordered catalogue/hosted candidates.
class UniverseArtworkCache final : public QObject
{
    Q_OBJECT
public:
    struct Candidate {
        QUrl url;
        QByteArray sha256;
        qint64 bytes = -1;
    };
    using Completion = std::function<void(const QUrl&)>;

    explicit UniverseArtworkCache(QObject* parent = nullptr);
    void configure(QNetworkAccessManager* network, const QString& directory);
    void resolve(const QList<Candidate>& candidates, Completion complete = {}, bool visible = true);
    QUrl cachedFile(const QList<Candidate>& candidates) const;

private:
    struct Work {
        QList<Candidate> candidates;
        QList<Completion> consumers;
        qsizetype next = 0;
        bool running = false, checkingDisk = true;
        bool visible = false;
    };

    QString baseName(const Candidate& candidate) const;
    QString existingFile(const Candidate& candidate) const;
    QUrl verifiedFile(const Candidate& candidate) const;
    void rememberFile(const QUrl& file);
    static QString requestKey(const QList<Candidate>& candidates);
    void drain();
    void nextCandidate(const QString& key);
    void fetchCandidate(const QString& key, const Candidate& candidate);
    void consume(QNetworkReply* reply, const QString& key, Candidate candidate);
    void settle(const QString& key, const QUrl& file);

    QPointer<QNetworkAccessManager> m_network;
    QString m_directory;
    QHash<QString, QDateTime> m_verifiedFiles;
    QHash<QString, Work> m_work;
    QList<QString> m_queue;
    qsizetype m_active = 0;
};
