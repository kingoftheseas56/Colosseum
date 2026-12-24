#include "MusicTorrentMatcher.h"
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>
#include <QStringList>

namespace {
// Letters and digits only: releases disagree about every other character.
QString words(QString value)
{
    static const QRegularExpression quotes(QStringLiteral("['\u2018\u2019`]"));
    static const QRegularExpression other(QStringLiteral("[^\\p{L}\\p{N}\\p{M}]+"), QRegularExpression::UseUnicodePropertiesOption);
    const QString raw = value.normalized(QString::NormalizationForm_KC).toCaseFolded().simplified();
    value = raw;
    value.remove(quotes).replace(QLatin1Char('&'), QStringLiteral(" and ")).replace(other, QStringLiteral(" "));
    // "A.R. Rahman" is also written "AR Rahman".
    static const QRegularExpression initials(QStringLiteral("\\b(\\p{L}) (?=\\p{L}\\b)"), QRegularExpression::UseUnicodePropertiesOption);
    value = value.simplified().replace(initials, QStringLiteral("\\1"));
    return value.isEmpty() ? raw : value;      // a title made only of symbols
}
bool phrase(const QString& text, const QString& wanted)
{
    if (wanted.isEmpty()) return false;
    return (QLatin1Char(' ') + text + QLatin1Char(' ')).contains(QLatin1Char(' ') + wanted + QLatin1Char(' '));
}
// "Artist & Someone Else": without an album to go by, that is another version.
bool sharedCredit(const QString& text, const QString& artist)
{
    for (const char* joint : {"and", "x", "with", "vs"}) {
        const auto word = QString::fromLatin1(joint);
        if (phrase(text, artist + QLatin1Char(' ') + word) || phrase(text, word + QLatin1Char(' ') + artist)) return true;
    }
    return false;
}
// Words that mean a different recording, unless the wanted name has them too.
bool otherRecording(const QString& text, const QString& wanted)
{
    static const QSet<QString> marks = [] {
        QSet<QString> set;
        for (const char* mark : {"live", "instrumental", "instrumentals", "remix", "remixes", "remixed", "demo", "demos", "acoustic",
                                 "karaoke", "tribute", "cover", "covers", "unplugged", "concert", "tour", "session", "sessions",
                                 "outtakes", "bootleg", "symphonic", "orchestral", "slowed", "nightcore", "acapella", "acapellas"})
            set.insert(QString::fromLatin1(mark));
        return set;
    }();
    const auto known = wanted.split(QLatin1Char(' '));
    for (const auto& word : text.split(QLatin1Char(' ')))
        if (marks.contains(word) && !known.contains(word)) return true;
    return false;
}
}

// Guest credits and remasters are the same song.
QString MusicTorrentMatcher::plainTitle(QString title)
{
    static const QRegularExpression bracketed(QStringLiteral("\\s*[(\\[]\\s*(?:feat|ft|featuring|with)\\b[^)\\]]*[)\\]]"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression plain(QStringLiteral("\\s(?:feat|ft|featuring)\\b\\.?\\s[^(\\[]*"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression remaster(QStringLiteral("\\s*(?:[(\\[]\\s*(?:\\d{4}\\s+)?(?:digital(?:ly)?\\s+)?remaster(?:ed)?(?:\\s+\\d{4})?(?:\\s+version)?\\s*[)\\]]|\\s-\\s(?:\\d{4}\\s+)?remaster(?:ed)?(?:\\s+\\d{4})?(?:\\s+version)?\\s*$)"), QRegularExpression::CaseInsensitiveOption);
    return title.remove(bracketed).remove(plain).remove(remaster);
}

bool MusicTorrentMatcher::sameTitle(const QString& a, const QString& b)
{
    return words(plainTitle(a)) == words(plainTitle(b));
}

bool MusicTorrentMatcher::names(const QString& text, const QString& artist)
{
    return phrase(words(text), words(artist));
}

// "Artist - Album (Deluxe) [FLAC] uploader" is a release of Album; "Artist - Album Two" is not.
bool MusicTorrentMatcher::releaseOf(QString folder, const QString& artist, const QString& album)
{
    if (words(album).isEmpty()) return false;
    static const QRegularExpression lead(QStringLiteral("^\\s*[(\\[]?(?:19|20)\\d{2}[)\\]]?\\s*[-_. ]*\\s*(?=\\S)"));
    static const QRegularExpression bracket(QStringLiteral("[(\\[{]"));
    static const QSet<QString> harmless = [] {
        QSet<QString> set;
        for (const char* word : {"flac", "alac", "mp3", "aac", "m4a", "ogg", "opus", "wav", "web", "cd", "vinyl", "lp", "kbps", "bit", "khz", "hz",
                                 "v0", "v2", "cbr", "vbr", "lossless", "hi", "res", "album", "ost", "deluxe", "expanded", "edition", "anniversary",
                                 "remaster", "remastered", "special", "limited", "collectors", "collector", "bonus", "tracks", "japanese", "japan",
                                 "original", "version", "explicit", "clean", "complete", "th", "st", "nd", "rd", "proper", "master", "and", "the"})
            set.insert(QString::fromLatin1(word));
        return set;
    }();
    static const QRegularExpression number(QStringLiteral("^\\d+(?:th|st|nd|rd|bit|khz|kbps|k|cd)?$"));
    const QString wantedArtist = words(artist), wantedAlbum = words(album);
    QStringList readings{folder};
    if (auto dated = folder; dated.remove(lead) != folder && !dated.isEmpty()) readings.append(dated);
    for (int i = 0; i < readings.size() && i < 4; ++i) {
        // Try the name as it stands, then without a leading artist and year.
        const QString text = readings.at(i);
        for (int end = 1; end < text.size(); ++end) {
            if (words(text.left(end)) != wantedArtist || wantedArtist.isEmpty()) continue;
            if (text.at(end).isLetterOrNumber()) continue;
            QString rest = text.mid(end);
            static const QRegularExpression joint(QStringLiteral("^[\\s\\-_.\u2013\u2014:,]+"));
            rest.remove(joint);
            if (!rest.isEmpty() && !readings.contains(rest)) readings.append(rest);
            auto dated = rest; dated.remove(lead);
            if (!dated.isEmpty() && !readings.contains(dated)) readings.append(dated);
            break;
        }
    }
    for (const QString& text : std::as_const(readings)) {
        if (words(text) == wantedAlbum) return true;
        for (int end = 1; end <= text.size(); ++end) {
            if (words(text.left(end)) != wantedAlbum || (end < text.size() && text.at(end).isLetterOrNumber())) continue;
            const QString rest = text.mid(end);
            if (otherRecording(words(rest), wantedAlbum)) return false;
            // Before the first bracket every word must be harmless; from there on it is formats and uploaders.
            const auto open = rest.indexOf(bracket);
            for (const auto& word : words(open < 0 ? rest : rest.left(open)).split(QLatin1Char(' '), Qt::SkipEmptyParts))
                if (word.at(0).isLetterOrNumber() && !harmless.contains(word) && !number.match(word).hasMatch()) return false;
            return true;
        }
    }
    return false;
}

MusicTorrentMatch MusicTorrentMatcher::pick(const MusicTorrentTrack& track,
                                           const QList<MusicTorrentFile>& files, const QString& releaseName)
{
    if (words(track.artist).isEmpty() || words(track.title).isEmpty())
        return {-1, {}, QStringLiteral("missing-identity")};
    static const QSet<QString> lossless = {QStringLiteral("flac"), QStringLiteral("wav"), QStringLiteral("aiff"), QStringLiteral("alac")};
    static const QSet<QString> lossy = {QStringLiteral("mp3"), QStringLiteral("m4a"), QStringLiteral("aac"), QStringLiteral("ogg"), QStringLiteral("opus")};
    bool hasCue = false;
    int audioCount = 0;
    for (const auto& file : files) {
        const QString suffix = QFileInfo(file.path).suffix().toLower();
        hasCue |= suffix == QStringLiteral("cue");
        if (file.index >= 0 && (lossless.contains(suffix) || lossy.contains(suffix))) ++audioCount;
    }
    // Single-file album images need CUE offsets. A sidecar beside separately
    // numbered songs is harmless, but never treat an image as the first song.
    if (hasCue && audioCount <= 1) return {-1, {}, QStringLiteral("unsupported-cue")};
    const QString everything = words(track.album + QLatin1Char(' ') + track.title);
    if (otherRecording(words(releaseName), everything) && audioCount < 60) return {-1, {}, QStringLiteral("other-recording")};
    MusicTorrentMatch best{-1, {}, QStringLiteral("no-exact-match")};
    int bestRank = 0;
    bool tied = false;
    for (const auto& file : files) {
        const QString suffix = QFileInfo(file.path).suffix().toLower();
        if (file.index < 0 || (!lossless.contains(suffix) && !lossy.contains(suffix))) continue;
        QString path = file.path;
        path.replace(QLatin1Char('\\'), QLatin1Char('/'));
        const QStringList parts = path.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        QString title = QFileInfo(path).completeBaseName();
        int number = file.trackNumber, disc = file.discNumber;
        bool numbered = false;
        if (!sameTitle(title, track.title)) {  // a song may itself begin with a number
            static const QRegularExpression prefix(QStringLiteral("^(?:(\\d{1,2})[-.])?(\\d{1,3})(?:[ ._-]+)(.+)$"));
            const auto lead = prefix.match(title);
            if (lead.hasMatch()) {
                numbered = true;
                const int stated = lead.captured(2).toInt();
                if (number > 0 && number != stated) continue;
                number = stated;
                if (!lead.captured(1).isEmpty()) disc = lead.captured(1).toInt();
                title = lead.captured(3);
            }
            // "Artist - Title" and "Title - Artist"
            const QString marker = QStringLiteral(" - ");
            if (!sameTitle(title, track.title)) {
                const auto first = title.indexOf(marker), last = title.lastIndexOf(marker);
                if (first > 0 && names(title.left(first), track.artist)) title = title.mid(first + marker.size());
                else if (last > 0 && words(title.mid(last + marker.size())) == words(track.artist)) title.truncate(last);
            }
        }
        if (hasCue && !numbered && number <= 0) continue;
        if (!file.title.isEmpty() && !sameTitle(file.title, track.title)) continue;
        const bool tagged = !file.title.isEmpty() && !file.artist.isEmpty() && (track.album.isEmpty() || !file.album.isEmpty());
        int albumPos = int(parts.size()) - 2;
        if (!sameTitle(title, track.title) && !(tagged && albumPos < 0)) continue;
        if (albumPos >= 0) {
            static const QRegularExpression discFolder(QStringLiteral("^(?:cd|disc|disk)[ ._-]*(\\d{1,2})\\b"), QRegularExpression::CaseInsensitiveOption);
            const auto folder = discFolder.match(parts.at(albumPos));
            if (folder.hasMatch()) {
                const int pathDisc = folder.captured(1).toInt();
                if (pathDisc <= 0 || (disc > 0 && disc != pathDisc)) continue;
                disc = pathDisc;
                --albumPos;
            }
        }
        if (!file.artist.isEmpty() && !names(file.artist, track.artist)) continue;
        if (!file.album.isEmpty() && !track.album.isEmpty() && !releaseOf(file.album, track.artist, track.album)) continue;
        if (!(tagged && albumPos < 0)) {
            // A single is on many releases: any by the artist will do, unless it is a different recording.
            if (track.album.isEmpty() ? otherRecording(words(path), everything) || sharedCredit(words(path), words(track.artist)) || sharedCredit(words(releaseName), words(track.artist))
                                      : albumPos < 0 || !releaseOf(parts.at(albumPos), track.artist, track.album)) continue;
            if (!names(path, track.artist) && !names(releaseName, track.artist)) continue;
        }
        if (track.trackNumber > 0 && number > 0 && track.trackNumber != number) continue;
        if (track.discNumber > 0 && disc > 0 && track.discNumber != disc) continue;
        if (track.durationMs > 0 && file.durationMs > 0 && qAbs(track.durationMs-file.durationMs) > 2000) continue;
        const int rank = lossless.contains(suffix) ? 2 : 1;
        if (rank == bestRank) tied = true;
        if (rank <= bestRank) continue;
        best = {file.index, file.path, {}};
        bestRank = rank;
        tied = false;
    }
    if (tied) return {-1, {}, QStringLiteral("ambiguous-match")};
    return best;
}
