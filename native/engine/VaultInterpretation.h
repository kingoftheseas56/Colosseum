#pragma once

#include "VaultIndex.h"

#include <QHash>

namespace VaultInterpretation {

struct ReadingUnits {
    QString title;
    QString volume;
    QString chapter;
    QString chapterEnd;
    QString issue;
    QString issueEnd;
    QString looseIssueQualifier;
    QString part;
    bool special = false;
    bool inferredIssue = false;
};

ReadingUnits readingUnits(const QString& fileName);

struct ChapterFolder {
    QString seriesPath;
    QString seriesTitle;
    QString chapter;
    QString chapterEnd;
};

inline constexpr QLatin1StringView chapterFolderFormat("image-folder");
ChapterFolder mangaChapterFolder(const QString& path);

inline constexpr QLatin1StringView mangaVolumePrefix("manga::volumes::");
struct VolumeArchive {
    QString seriesPath;
    QString seriesTitle;
    QString number;
};
VolumeArchive mangaVolumeArchive(const QString& path);

// The census supplies already listed siblings. The parser does no media I/O
// and only changes the derived grouping, preserving canonical file identity.
void applyGroups(QList<VaultIndex::FileRow>& rows,
                 const VaultKit::CancellationToken* cancel = nullptr,
                 const QSet<QString>& preserveComicPaths = {});

bool refreshIndexedComicGroups(VaultIndex& index, const QVariantMap& kindOverrides,
                               const QSet<QString>& syntheticRoots);

bool isAudiobook(const VaultIndex::FileRow& row);
QVariantMap audiobookWorkEvidence(const VaultIndex::FileRow& row);
bool refreshIndexedAudiobookGroups(VaultIndex& index, const QSet<QString>& syntheticRoots);

inline constexpr QLatin1StringView taggedAudiobookPrefix("audiobook::tags::");
inline bool hasAudioTagGroup(const QString& groupKey)
{
    return groupKey.startsWith(QLatin1String("audio::")) || groupKey.startsWith(taggedAudiobookPrefix);
}

struct AudioTags {
    QString title;
    QString album;
    QString albumArtist;
    QString artist;
    QString narrator;
    QString genre;
    QString date;
    QString language;
    QString edition;
    QString track;
    QString disc;
};

// A later enrichment pass can supply tags for only the files it read. A
// single file, failed read, or missing tag must not hide a discovered item.
void applyAudioTags(QList<VaultIndex::FileRow>& rows,
                    const QHash<QString, AudioTags>& tags);

} // namespace VaultInterpretation
