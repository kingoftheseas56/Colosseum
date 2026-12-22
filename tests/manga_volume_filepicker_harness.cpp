// Manga volume file-picker contract: from a torrent's REAL engine metadata
// (TorrentEngine::metadataReady element shape — index/name/size), isolate the
// single archive that IS the requested volume. Combined multi-volume archives
// can't be split, two equal candidates need another source, and directory-named
// volumes count only when they're the sole cover. unionPriorities merges the
// chosen file indices into a libtorrent priority vector (7 = max, 0 = skip).
#include "torrent/MangaVolumeFilePicker.h"

#include <QJsonArray>
#include <QJsonObject>
#include <QStringList>

#include <cstdlib>
#include <iostream>

using namespace MangaVolumeFilePicker;

namespace {
void require(bool condition, const char* message)
{
    if (!condition) {
        std::cerr << "FAIL: " << message << '\n';
        std::exit(1);
    }
}

// Build the engine's metadata QJsonArray element shape (index/name/size) from a
// bare list of file names, defaulting each to a plausible archive byte size.
QJsonArray files(const QStringList& names)
{
    QJsonArray arr;
    int index = 0;
    for (const QString& name : names) {
        QJsonObject f;
        f["index"] = index++;
        f["name"]  = name;
        f["size"]  = static_cast<qint64>(48 * 1024 * 1024);
        arr.append(f);
    }
    return arr;
}
} // namespace

int main()
{
    // ── Pinned contract ──────────────────────────────────────────────────────
    require(pick("2", files({"Series v01.cbz", "Series v02.cbz", "Series v03.cbz"})).index == 1,
            "target file selected from pack");
    require(pick("2", files({"Series Volumes 1-3.cbz"})).index == -1,
            "inseparable combined archive rejected");
    require(pick("2", files({"Series v02.cbz", "Series Volume 02.cbr"})).index == -1,
            "equal exact candidates require another source");
    require(unionPriorities({0, 2}, 4) == QVector<int>({7, 0, 7, 0}),
            "shared torrent priorities are a union");

    // ── PickFailure reasons ──────────────────────────────────────────────────
    require(pick("2", files({"cover.jpg", "notes.txt"})).failure == PickFailure::NoArchive,
            "no comic archive present → NoArchive");
    require(pick("2", files({"Series v05.cbz"})).failure == PickFailure::TargetMissing,
            "archive present but target volume absent → TargetMissing");
    require(pick("10", files({"[Tuxedo Time - Pocket Sized] Dragon Ball Kanzenban 10.cbz"})).index == 0,
            "Kanzenban edition number identifies the requested archive");
    require(pick("10", files({"[Tuxedo Time] Dragon Ball Kanzenban 10.cbz"})).index == 0,
            "the full-size Kanzenban archive also matches");
    require(pick("10", files({"[Tuxedo Time] Dragon Ball Kanzenban 11.cbz"})).failure
                == PickFailure::TargetMissing,
            "a different Kanzenban volume is rejected");
    require(pick("10", files({"Dragon Ball Kanzenban 10a.cbz", "Dragon Ball 10.cbz"})).failure
                == PickFailure::TargetMissing,
            "partial labels and bare numbers are not exact volume evidence");
    require(pick("10", files({"Dragon Ball Kanzenban 10-12.cbz"})).failure
                == PickFailure::CombinedArchive,
            "combined Kanzenban volumes cannot be downloaded as one volume");
    require(pick("2", files({"Series Volumes 1-3.cbz"})).failure == PickFailure::CombinedArchive,
            "single inclusive-range archive → CombinedArchive");
    require(pick("2", files({"Series v02.cbz", "Series Volume 02.cbr"})).failure == PickFailure::Ambiguous,
            "two distinct exact matches → Ambiguous");

    // ── Happy paths ──────────────────────────────────────────────────────────
    {
        const MangaVolumePick p =
            pick("2", files({"Series v01.cbz", "Series v02.cbz", "Series v03.cbz"}));
        require(p.failure == PickFailure::None, "clean pick reports no failure");
        require(p.path == QStringLiteral("Series v02.cbz"), "pick carries the chosen path");
        require(p.size == static_cast<qint64>(48 * 1024 * 1024), "pick carries the chosen size");
    }
    {
        // Directory-only coverage: the volume number lives in the parent dir,
        // not the file name. Picked because it is the sole cover of vol 2.
        const MangaVolumePick p = pick("2", files({"Series Vol 2/001.cbz"}));
        require(p.index == 0, "directory-only volume picked when sole cover");
        require(p.failure == PickFailure::None, "directory-only sole cover reports no failure");
    }
    // A file-name volume must outrank directory-only evidence when both are present.
    require(pick("2", files({"Series Vol 3/Series v02.cbz"})).index == 0,
            "file-name volume outranks its parent directory label");

    // ── unionPriorities shapes ───────────────────────────────────────────────
    require(unionPriorities({}, 3) == QVector<int>({0, 0, 0}),
            "empty picks download nothing");
    require(unionPriorities({1}, 3) == QVector<int>({0, 7, 0}),
            "single pick sets exactly one max priority");

    // ── Arc 18 M1: string-safe identity through the shared grammar ──────────
    // The old picker converted the target with toInt(), so a canonical "10.5"
    // volume could never be isolated even when the file named it exactly.
    require(pick("10.5", files({"Series v10.cbz", "Series Vol 10.5.cbz"})).index == 1,
            "fractional volume isolated by exact filename");
    require(pick("1.5", files({"Series v1.5.cbz"})).index == 0,
            "fractional single-file pick");
    require(pick("10.50", files({"Series v10.5.cbz"})).index == 0,
            "zero-padded fractional target matches by value");
    require(pick("10.5", files({"Series v10.5.cbz", "Series Volume 10.5.cbr"})).failure
                == PickFailure::Ambiguous,
            "two equal fractional candidates stay ambiguous");
    // Named volumes: exact textual evidence only, fail closed otherwise.
    require(pick("Special", files({"Series Volume Special.cbz"})).index == 0,
            "named volume isolated by exact filename");
    require(pick("Special", files({"Series v02.cbz"})).failure == PickFailure::TargetMissing,
            "named target absent -> TargetMissing, never coerced to a number");
    // Fractional target inside an integer range is still a combined blob.
    require(pick("2.5", files({"Series Volumes 1-3.cbz"})).failure
                == PickFailure::CombinedArchive,
            "fractional target vs combined archive -> CombinedArchive");

    // ── Real releases that failed on 2026-12-15 and 2026-08-12 ──────────────
    require(pick("1", files({"v01.zip", "v02.zip", "v23.zip"}), "Dorohedoro v01-23 [digital]").index == 0,
            "Dorohedoro: zip volumes are accepted");
    require(pick("10", files({"[Tuxedo Time - Pocket Sized] Dragon Ball Kanzenban 10.cbz"}),
                 "[Tuxedo Time - Pocket Sized] Dragon Ball V10 - SoM Kanzenban English").index == 0,
            "Dragon Ball: a plain trailing number is accepted when the title agrees");
    require(pick("1", files({"Ghost in the Shell (1995) (null-DCP).cbz"}),
                 "Ghost in the Shell v01 (1995) (null-DCP) (Uncensored)").index == 0,
            "Ghost in the Shell: the only archive of a single-volume release");

    // ── Plain archives ──────────────────────────────────────────────────────
    require(pick("2", files({"S v02.rar"})).index == 0 && pick("2", files({"S v02.7z"})).index == 0,
            "rar and 7z accepted");
    require(pick("2", files({"S v02.zip", "S v02.cbz"})).index == 1,
            "a comic archive beats the same volume as a zip");
    require(pick("2", files({"S v01.cbz", "S v02.zip"})).index == 1, "mixed pack still finds the zip");

    // ── Plain numbers never guess ───────────────────────────────────────────
    require(pick("2", files({"S 01.cbz", "S 02.cbz", "S 03 (Digital).cbz"}), "S v01-03").index == 1,
            "plainly numbered pack");
    require(pick("2", files({"S 01.cbz", "S 02.cbz"})).index == -1, "no title, no plain number");
    require(pick("2", files({"S 001.cbz", "S 002.cbz", "S 040.cbz"}), "S v01-05").index == -1,
            "numbers past the title's volumes are chapters");
    require(pick("2", files({"S Chapter 2.cbz"}), "S v02").index == -1, "a chapter is not the volume");
    require(pick("2", files({"S 02 (a).cbz", "S 02 (b).cbz"}), "S v01-03").failure == PickFailure::Ambiguous,
            "two equal plain numbers stay ambiguous");
    require(pick("3", files({"S 01-03.cbz"}), "S v01-03").index == -1, "a plain span is not its last volume");
    require(pick("10", files({"Dragon Ball 11.cbz"}), "Dragon Ball v10").index == -1,
            "a single file naming another number is refused");
    require(pick("1", files({"Mob Psycho 100.cbz"}), "Mob Psycho 100 v01").index == 0,
            "a number that belongs to the series name is fine");
    require(pick("2", files({"S v05.cbz"}), "S v02").index == -1, "an explicit other volume always wins");

    // ── What the user is asked ──────────────────────────────────────────────
    require(choices("2", files({"S v02.cbz", "S Volume 02.cbr", "S v03.cbz"})).size() == 2,
            "a tie offers only the equal files");
    require(choices("2", files({"Part A.cbz", "S v05.cbz", "cover.jpg"})).size() == 1,
            "only files that don't name another volume are offered");
    require(choices("2", files({"S v05.cbz"})).isEmpty(), "clearly other volumes are never offered");

    std::cout << "MANGA_VOLUME_FILEPICKER_OK\n";
    return 0;
}
