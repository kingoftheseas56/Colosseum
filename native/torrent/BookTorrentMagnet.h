#pragma once
// Pure helpers for the engine-direct book torrent transport (Phase 2). No Qt
// GUI, no engine, no network — unit-tested by book_torrent_magnet_harness.
#include "BookTorrentFilePicker.h"   // ManifestFile
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QString>
#include <QStringList>
#include <QUrl>
#include <QUrlQuery>
#include <QVector>

namespace BookTorrentMagnet {

// Bare-infoHash magnet + the default public trackers (bare-DHT metadata is slow;
// the Phase-1 harness proved these three resolve well-seeded torrents fast).
// A source's own trackers go along: they often know peers the public ones do not.
inline QString buildMagnet(const QString& infoHash, const QStringList& sourceTrackers = {})
{
    static const QStringList kTrackers = {
        QStringLiteral("udp://tracker.opentrackr.org:1337/announce"),
        QStringLiteral("udp://open.demonii.com:1337/announce"),
        QStringLiteral("udp://tracker.torrent.eu.org:451/announce"),
        QStringLiteral("udp://open.stealth.si:80/announce"),
    };
    QStringList trackers = kTrackers;
    for (const QString& raw : sourceTrackers) {
        if (trackers.size() >= 24) break;
        const QString tracker = raw.trimmed();
        const QUrl url(tracker, QUrl::StrictMode);
        static const QStringList schemes{QStringLiteral("udp"), QStringLiteral("http"), QStringLiteral("https")};
        if (tracker.size() <= 512 && url.isValid() && !url.host().isEmpty() && url.userInfo().isEmpty()
            && schemes.contains(url.scheme().toLower()) && !trackers.contains(tracker))
            trackers.append(tracker);
    }
    QString m = QStringLiteral("magnet:?xt=urn:btih:") + infoHash.trimmed().toLower();
    for (const QString& tr : std::as_const(trackers))
        m += QStringLiteral("&tr=") + QString::fromUtf8(QUrl::toPercentEncoding(tr));
    return m;
}

inline QStringList trackersOf(const QString& magnet)
{
    return QUrlQuery(QUrl(magnet)).allQueryItemValues(QStringLiteral("tr"), QUrl::FullyDecoded);
}

// Engine metadataReady files (index/name/size) → the picker's ManifestFile list.
inline QList<ManifestFile> filesToManifest(const QJsonArray& files)
{
    QList<ManifestFile> mfs;
    for (const QJsonValue& v : files) {
        const QJsonObject o = v.toObject();
        mfs.push_back({ o.value(QStringLiteral("index")).toInt(),
                        o.value(QStringLiteral("name")).toString(),
                        static_cast<qint64>(o.value(QStringLiteral("size")).toDouble()) });
    }
    return mfs;
}

// Priority vector: picked file = 4 (libtorrent default), every other file = 0 (skip).
inline QVector<int> pickToPriorities(int pickedIdx, int fileCount)
{
    QVector<int> prio(fileCount, 0);
    if (pickedIdx >= 0 && pickedIdx < fileCount) prio[pickedIdx] = 4;
    return prio;
}

} // namespace BookTorrentMagnet
