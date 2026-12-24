#pragma once
#include <QList>
#include <QString>

struct MusicTorrentTrack {
    QString artist, album, title;
    int trackNumber = 0, discNumber = 0;
    qint64 durationMs = 0;
    int releaseYear = 0;
};

// The title must be the same song. Release naming may differ (formats, years, editions,
// uploaders); a live, remix, demo or other different recording never matches.
struct MusicTorrentFile {
    int index = -1;
    QString path, artist, album, title;
    int trackNumber = 0, discNumber = 0;
    qint64 durationMs = 0;
};

struct MusicTorrentMatch {
    int index = -1;
    QString path, error;
};

class MusicTorrentMatcher {
public:
    static MusicTorrentMatch pick(const MusicTorrentTrack& track,
                                  const QList<MusicTorrentFile>& files, const QString& releaseName = {});
    static QString plainTitle(QString title);   // without guest credits and remaster notes
    static bool sameTitle(const QString& a, const QString& b);
    static bool names(const QString& text, const QString& artist);
    static bool releaseOf(QString folder, const QString& artist, const QString& album);
};
