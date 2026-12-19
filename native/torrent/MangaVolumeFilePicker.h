#pragma once

// Metadata-aware manga volume file picker. Given the requested volume and a
// torrent's REAL engine metadata (the QJsonArray shape emitted by
// TorrentEngine::metadataReady / TorrentEngine::torrentFiles — each element an
// object with "index", "name", "size"), isolate the single archive that IS that
// volume. It refuses when the volume cannot be honestly isolated: no comic
// archive present, the target is absent, two candidates match equally, or the
// only match is an inseparable multi-volume combined archive.
//
// Self-contained by design (spec: do NOT couple to MangaNyaaSource). Since Arc
// 18 M1 the volume-coverage grammar itself lives in ONE shared owner,
// MangaVolumeIdentity, so search-time and runtime file identity can never
// drift apart; this picker keeps only the tiering/refusal policy on top of it.

#include <QJsonArray>
#include <QString>
#include <QVector>

namespace MangaVolumeFilePicker {

enum class PickFailure {
    None,           // a single archive was isolated
    NoArchive,      // no comic or zip/rar/7z archive at all
    TargetMissing,  // archives present, none covers the requested volume
    Ambiguous,      // two distinct archives each exactly match the target
    CombinedArchive // the only cover is an inclusive multi-volume range archive
};

struct MangaVolumePick {
    int index = -1;               // engine file index of the chosen archive, -1 on failure
    QString path;                 // its "name" (relative path) from the metadata
    qint64 size = 0;              // its "size" in bytes from the metadata
    PickFailure failure = PickFailure::None;
};

// Choose the single archive that isolates `target` from `files`. `files` is the
// engine metadata array (index/name/size element shape). On failure the returned
// pick has index == -1 and a non-None failure explaining why.
//
// Comic archives are tried first, then plain zip/rar/7z ones too. `releaseTitle`
// lets two weaker kinds of evidence count when no file is explicitly marked:
// a plain trailing number ("Kanzenban 10.cbz"), and the only archive of a
// release titled as exactly this volume.
MangaVolumePick pick(const QString& target, const QJsonArray& files,
                     const QString& releaseTitle = {});

// What the user may choose from after pick() failed: the equal matches of an
// ambiguous volume, or the archives that never say which volume they are. Files
// that clearly belong to another volume are left out. Empty = nothing to ask.
QVector<MangaVolumePick> choices(const QString& target, const QJsonArray& files);

// Shared with the indexer, so search and download accept the same files.
bool isComicArchive(const QString& name);  // cbz / cbr / cb7 / cbt
bool isPlainArchive(const QString& name);  // zip / rar / 7z

// Merge chosen file indices into a libtorrent file-priority vector of length
// `fileCount`: priority 7 (max) at each picked index, 0 (do-not-download)
// everywhere else. Out-of-range indices are ignored. This is a UNION so a
// torrent shared across several picked volumes downloads all of them.
QVector<int> unionPriorities(const QVector<int>& picks, int fileCount);

} // namespace MangaVolumeFilePicker
