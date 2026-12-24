#include "engine/CbzArchive.h"
#include "DownloadMediaPaths.h"

#include "third_party/miniz/miniz.h"

#include <QCollator>
#include <QCache>
#include <QDateTime>
#include <QDeadlineTimer>
#include <QLocale>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMutex>
#include <QProcess>
#include <QSet>
#include <QStandardPaths>
#include <QStringDecoder>
#include <QTemporaryFile>

#include <algorithm>
#include <cstdlib>
#include <limits>

namespace MangaTankoban {
namespace {

void setError(QString* error, const QString& value)
{
    if (error) *error = value;
}

// Paths handed to miniz MUST be UTF-8, not QFile::encodeName's local 8-bit:
// the vendored miniz on MSVC decodes every incoming path as UTF-8
// (mz_utf8z_to_widechar -> _wfopen_s/_wstat64). Feeding it ANSI bytes makes
// any non-ASCII character (e.g. U+00B4 in a scanner-named CBR) an invalid
// UTF-8 sequence: the decoded wide path is mangled, stat/open miss a file
// Qt's own UTF-16 APIs resolve fine, and the pack dies "file stat failed"
// while the pages sit intact on disk. Root-caused live on the Chew v1 pair
// (2026-08-07, Slice 7); regression-guarded by the pack-demux harness's
// accent scenario. ASCII paths are byte-identical either way — this changes
// nothing for them.
//
// Vendored-miniz trap (advisor-flagged, latent, not our code path): miniz's
// MZ_DELETE_FILE is plain ANSI remove() — only mz_zip_add_mem_to_archive_
// file_in_place() uses it, which this file never calls. If anyone ever
// adopts that convenience API, its delete leg breaks on accented names.
QByteArray nativePath(const QString& path)
{
    return QDir::toNativeSeparators(path).toUtf8();
}

bool imageNameAccepted(const QString& name)
{
    return CbzArchive::isAcceptedImageEntryName(name);
}

QString zipError(mz_zip_archive& zip)
{
    return QString::fromLatin1(mz_zip_get_error_string(mz_zip_get_last_error(&zip)));
}

// Qt's file engines also open Android content:// documents and Qt resources.
// Keep the authorized source open for this operation; no permanent copy is needed.
bool openReader(mz_zip_archive& zip, QIODevice& source)
{
    if ((!source.isOpen() && !source.open(QIODevice::ReadOnly)) || source.isSequential() || source.size() < 0) {
        mz_zip_set_last_error(&zip, MZ_ZIP_FILE_OPEN_FAILED);
        return false;
    }
    zip.m_pIO_opaque = &source;
    zip.m_pRead = [](void* opaque, mz_uint64 offset, void* buffer, size_t count) -> size_t {
        auto& file = *static_cast<QIODevice*>(opaque);
        if (offset > mz_uint64(std::numeric_limits<qint64>::max())
            || count > size_t(std::numeric_limits<qint64>::max())
            || !file.seek(qint64(offset)))
            return 0;
        const qint64 read = file.read(static_cast<char*>(buffer), qint64(count));
        return read > 0 ? size_t(read) : 0;
    };
    return mz_zip_reader_init(&zip, mz_uint64(source.size()), 0);
}

// A cheap "is this a real image" gate: sniff the leading magic bytes rather than
// fully decoding — the payload is trusted archive content, so this is enough to
// reject a corrupt/garbage/HTML-interstitial entry. Mirrors the equivalent check
// in MangaVolumeArchiveIngestor.cpp (looksDecodable), adapted to take bytes
// already in hand rather than reopening a path, since probe() samples entries it
// has already extracted to memory via readEntry().
bool sniffLooksDecodable(const QByteArray& h)
{
    if (h.size() < 3) return false;
    const auto u = [&](int i) { return static_cast<unsigned char>(h.at(i)); };
    if (h.size() >= 8 && u(0) == 0x89 && u(1) == 0x50 && u(2) == 0x4E && u(3) == 0x47
        && u(4) == 0x0D && u(5) == 0x0A && u(6) == 0x1A && u(7) == 0x0A)
        return true;                                        // PNG
    if (u(0) == 0xFF && u(1) == 0xD8 && u(2) == 0xFF) return true;   // JPEG
    if (h.startsWith("GIF8")) return true;                  // GIF
    if (h.startsWith("BM")) return true;                    // BMP
    if (h.size() >= 12 && h.startsWith("RIFF") && h.mid(8, 4) == "WEBP")
        return true;                                        // WebP
    return false;
}

// ZIP general-purpose bit flag 0 (per the spec): entry is encrypted.
constexpr mz_uint16 kZipEncryptedBit = 0x1;

// Upper bound on a single entry's declared uncompressed size. A stored comic page
// file is single-digit MB; this cap is far above any legitimate page and exists
// only to reject a hostile archive whose central-directory header claims a huge
// size purely to force an out-of-memory allocation on open (DoS). The check is on
// the DECLARED size (from the header), so the allocation never happens. Surfaced by
// the CBZ fuzz target (a crafted header claiming a multi-GB page OOM'd extraction).
constexpr mz_uint64 kMaxEntryUncompressedBytes = 256ull * 1024 * 1024;

} // namespace

bool CbzArchive::isAcceptedImageEntryName(const QString& name)
{
    static const QSet<QString> extensions{
        QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("png"),
        QStringLiteral("webp"), QStringLiteral("gif"), QStringLiteral("bmp"),
        QStringLiteral("avif")
    };
    const QString clean = QDir::fromNativeSeparators(name);
    if (clean.startsWith(QStringLiteral("__MACOSX/"), Qt::CaseInsensitive))
        return false;
    const QString leaf = QFileInfo(clean).fileName();
    return !leaf.startsWith(QLatin1Char('.'))
        && extensions.contains(QFileInfo(leaf).suffix().toLower());
}

QVector<CbzPageEntry> CbzArchive::imageEntries(const QString& archivePath, QString* error)
{
    QFile source(archivePath);
    return imageEntries(source, error);
}

QVector<CbzPageEntry> CbzArchive::imageEntries(QIODevice& source, QString* error)
{
    QVector<CbzPageEntry> result;
    mz_zip_archive zip{};
    if (!openReader(zip, source)) {
        setError(error, QStringLiteral("cannot open CBZ: %1").arg(zipError(zip)));
        return result;
    }

    const mz_uint count = mz_zip_reader_get_num_files(&zip);
    result.reserve(static_cast<int>(count));
    for (mz_uint i = 0; i < count; ++i) {
        mz_zip_archive_file_stat stat{};
        if (!mz_zip_reader_file_stat(&zip, i, &stat)
            || stat.m_is_directory
            || !stat.m_filename)
            continue;
        const QString name = QString::fromUtf8(stat.m_filename);
        if (!imageNameAccepted(name))
            continue;
        result.append(CbzPageEntry{name, stat.m_uncomp_size, stat.m_comp_size, stat.m_local_header_ofs,
                                   stat.m_is_supported && !stat.m_is_encrypted});
    }
    mz_zip_reader_end(&zip);

    QCollator collator;
    // Keep page order deterministic in headless Linux: numeric collation is
    // ineffective under the C locale used by CTest.
    collator.setLocale(QLocale(QLocale::English, QLocale::UnitedStates));
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(result.begin(), result.end(), [&collator](const CbzPageEntry& a,
                                                        const CbzPageEntry& b) {
        return collator.compare(a.name, b.name) < 0;
    });
    setError(error, QString());
    return result;
}

QByteArray CbzArchive::readEntry(const QString& archivePath,
                                 const QString& entryName,
                                 QString* error)
{
    QFile source(archivePath);
    return readEntry(source, entryName, error);
}

QByteArray CbzArchive::readEntry(QIODevice& source, const QString& entryName, QString* error)
{
    mz_zip_archive zip{};
    if (!openReader(zip, source)) {
        setError(error, QStringLiteral("cannot open CBZ: %1").arg(zipError(zip)));
        return {};
    }

    const QByteArray entry = entryName.toUtf8();
    const int index = mz_zip_reader_locate_file(&zip, entry.constData(), nullptr, 0);
    if (index < 0) {
        setError(error, QStringLiteral("CBZ entry not found: %1").arg(entryName));
        mz_zip_reader_end(&zip);
        return {};
    }

    // Reject an entry whose header DECLARES an implausibly large uncompressed size
    // before asking miniz to allocate it — a hostile archive could otherwise claim a
    // multi-gigabyte page and exhaust memory on open. Checked against the declared
    // size, so no large allocation occurs on the rejection path.
    mz_zip_archive_file_stat stat{};
    if (!mz_zip_reader_file_stat(&zip, static_cast<mz_uint>(index), &stat)) {
        setError(error, QStringLiteral("cannot stat CBZ entry %1: %2")
                            .arg(entryName, zipError(zip)));
        mz_zip_reader_end(&zip);
        return {};
    }
    if (stat.m_uncomp_size > kMaxEntryUncompressedBytes) {
        setError(error, QStringLiteral(
                            "CBZ entry %1 declares an implausible uncompressed size "
                            "(%2 bytes); refusing to extract")
                            .arg(entryName)
                            .arg(static_cast<qulonglong>(stat.m_uncomp_size)));
        mz_zip_reader_end(&zip);
        return {};
    }

    size_t size = 0;
    void* memory = mz_zip_reader_extract_to_heap(
        &zip, static_cast<mz_uint>(index), &size, 0);
    if (!memory) {
        setError(error, QStringLiteral("cannot extract CBZ entry %1: %2")
                            .arg(entryName, zipError(zip)));
        mz_zip_reader_end(&zip);
        return {};
    }
    const QByteArray bytes(static_cast<const char*>(memory), static_cast<qsizetype>(size));
    mz_free(memory);
    mz_zip_reader_end(&zip);
    setError(error, QString());
    return bytes;
}

bool CbzArchive::writeImagesAtomic(const QString& archivePath,
                                   const QString& sourceDir,
                                   const QStringList& orderedRelativeFiles,
                                   QString* error)
{
    if (orderedRelativeFiles.isEmpty()) {
        setError(error, QStringLiteral("cannot write an empty CBZ"));
        return false;
    }
    for (const QString& relative : orderedRelativeFiles) {
        if (!QFileInfo::exists(QDir(sourceDir).absoluteFilePath(relative))) {
            setError(error, QStringLiteral("source page missing: %1").arg(relative));
            return false;
        }
    }

    if (!QDir().mkpath(QFileInfo(archivePath).absolutePath())) {
        setError(error, QStringLiteral("cannot create CBZ parent directory"));
        return false;
    }
    QString partPath = archivePath + QStringLiteral(".part");
    if (DownloadMediaPaths::enabled() && DownloadMediaPaths::isWithin(DownloadMediaPaths::root(), archivePath)) {
        QTemporaryFile temporary(archivePath + QStringLiteral(".XXXXXX.part"));
        if (!temporary.open()) {
            setError(error, QStringLiteral("cannot reserve temporary CBZ path"));
            return false;
        }
        partPath = temporary.fileName();
        // Let the temporary file object release its Windows handle before miniz opens the path.
        temporary.setAutoRemove(false);
    } else {
        QFile::remove(partPath);
    }

    mz_zip_archive zip{};
    const QByteArray part = nativePath(partPath);
    if (!mz_zip_writer_init_file(&zip, part.constData(), 0)) {
        setError(error, QStringLiteral("cannot create CBZ: %1").arg(zipError(zip)));
        QFile::remove(partPath);
        return false;
    }

    bool ok = true;
    for (const QString& relative : orderedRelativeFiles) {
        const QByteArray entry = QDir::fromNativeSeparators(relative).toUtf8();
        const QByteArray source =
            nativePath(QDir(sourceDir).absoluteFilePath(relative));
        if (!mz_zip_writer_add_file(&zip, entry.constData(), source.constData(),
                                    nullptr, 0, MZ_NO_COMPRESSION)) {
            setError(error, QStringLiteral("cannot add %1 to CBZ: %2")
                                .arg(relative, zipError(zip)));
            ok = false;
            break;
        }
    }
    if (ok && !mz_zip_writer_finalize_archive(&zip)) {
        setError(error, QStringLiteral("cannot finalize CBZ: %1").arg(zipError(zip)));
        ok = false;
    }
    mz_zip_writer_end(&zip);

    if (!ok) {
        QFile::remove(partPath);
        return false;
    }

    QString validationError;
    const QVector<CbzPageEntry> reopened = imageEntries(partPath, &validationError);
    if (reopened.size() != orderedRelativeFiles.size()) {
        setError(error, validationError.isEmpty()
                            ? QStringLiteral("CBZ validation page count mismatch")
                            : validationError);
        QFile::remove(partPath);
        return false;
    }

    if (QFileInfo::exists(archivePath)) {
        setError(error, QStringLiteral("refusing to replace an existing CBZ"));
        QFile::remove(partPath);
        return false;
    }
    if (!QFile::rename(partPath, archivePath)) {
        setError(error, QStringLiteral("cannot atomically finalize CBZ"));
        QFile::remove(partPath);
        return false;
    }
    setError(error, QString());
    return true;
}

CbzProbeResult CbzArchive::probe(const QString& archivePath, QString* error)
{
    CbzProbeResult result;

    mz_zip_archive zip{};
    QFile source(archivePath);
    if (!openReader(zip, source)) {
        setError(error, QStringLiteral("cannot open CBZ: %1").arg(zipError(zip)));
        return result;
    }

    QSet<QString> seenLower;
    bool methodOrEncryptionRejected = false;
    bool duplicateRejected = false;

    const mz_uint count = mz_zip_reader_get_num_files(&zip);
    result.entries.reserve(static_cast<int>(count));
    for (mz_uint i = 0; i < count; ++i) {
        mz_zip_archive_file_stat stat{};
        if (!mz_zip_reader_file_stat(&zip, i, &stat)
            || stat.m_is_directory
            || !stat.m_filename)
            continue;
        const QString name = QString::fromUtf8(stat.m_filename);
        if (!imageNameAccepted(name))
            continue;
        if (stat.m_method != 0 && stat.m_method != MZ_DEFLATED)
            methodOrEncryptionRejected = true;
        if (stat.m_bit_flag & kZipEncryptedBit)
            methodOrEncryptionRejected = true;
        const QString lower = name.toLower();
        if (seenLower.contains(lower))
            duplicateRejected = true;
        seenLower.insert(lower);
        result.entries.append(CbzPageEntry{name, static_cast<quint64>(stat.m_uncomp_size)});
    }
    mz_zip_reader_end(&zip);

    QCollator collator;
    // Keep page order deterministic in headless Linux: numeric collation is
    // ineffective under the C locale used by CTest.
    collator.setLocale(QLocale(QLocale::English, QLocale::UnitedStates));
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(result.entries.begin(), result.entries.end(),
              [&collator](const CbzPageEntry& a, const CbzPageEntry& b) {
        return collator.compare(a.name, b.name) < 0;
    });

    if (result.entries.isEmpty()) {
        setError(error, QStringLiteral("CBZ contains no accepted image entries"));
        return result;
    }
    if (methodOrEncryptionRejected) {
        setError(error, QStringLiteral(
            "CBZ uses an unsupported compression method or is encrypted"));
        return result;
    }
    if (duplicateRejected) {
        setError(error, QStringLiteral(
            "CBZ has duplicate entry names — readEntry() would resolve them to the "
            "first match only"));
        return result;
    }

    // Sample first/middle/last rather than every page — a corrupt archive that
    // fails the method/encryption check above never reaches this point, and a
    // well-formed store/deflate zip is either consistently readable or not; a
    // spot check catches a truncated/garbage entry without paying to decode-sniff
    // every page of a 60-issue omnibus.
    QSet<int> sampleIdx{0, static_cast<int>(result.entries.size() / 2),
                        static_cast<int>(result.entries.size() - 1)};
    for (int idx : sampleIdx) {
        QString sampleError;
        const QByteArray bytes = readEntry(archivePath, result.entries.at(idx).name, &sampleError);
        if (bytes.isEmpty() || !sniffLooksDecodable(bytes)) {
            setError(error, QStringLiteral("CBZ entry does not look decodable: %1")
                                .arg(result.entries.at(idx).name));
            return result;
        }
    }

    setError(error, QString());
    result.nativelyReadable = true;
    return result;
}

namespace {

void setComicArchiveError(ComicArchive::Error* error, const QString& state, const QString& detail)
{
    if (error) *error = {state, detail};
}

QString rarReader()
{
#ifdef Q_OS_ANDROID
    return {};
#elif defined(Q_OS_WIN)
    const QString systemTar = qEnvironmentVariable("SystemRoot", QStringLiteral("C:/Windows"))
        + QStringLiteral("/System32/tar.exe");
    if (QFileInfo::exists(systemTar)) return systemTar;
#elif defined(Q_OS_MACOS)
    if (QFileInfo::exists(QStringLiteral("/usr/bin/tar"))) return QStringLiteral("/usr/bin/tar");
#endif
    return QStandardPaths::findExecutable(QStringLiteral("bsdtar"));
}

QString sevenZipReader()
{
#ifdef Q_OS_WIN
    const QString installed = QStringLiteral("C:/Program Files/7-Zip/7z.exe");
    return QFileInfo::exists(installed) ? installed : QString();
#elif !defined(Q_OS_ANDROID)
    const QString modern = QStandardPaths::findExecutable(QStringLiteral("7zz"));
    return modern.isEmpty() ? QStandardPaths::findExecutable(QStringLiteral("7z")) : modern;
#else
    return {};
#endif
}

QByteArray runRarReader(const QString& reader, const QStringList& arguments,
                        qsizetype outputLimit, ComicArchive::Error* error)
{
    if (reader.isEmpty()) {
        setComicArchiveError(error, QStringLiteral("archive-unavailable"),
                             QStringLiteral("No supported RAR reader is available on this device"));
        return {};
    }
    QProcess proc;
    auto environment = QProcessEnvironment::systemEnvironment();
    environment.remove(QStringLiteral("TAR_READER_OPTIONS"));
    environment.insert(QStringLiteral("LC_ALL"), QStringLiteral("C.UTF-8"));
    proc.setProcessEnvironment(environment);
    proc.setStandardInputFile(QProcess::nullDevice());
    proc.setProgram(reader);
    proc.setArguments(arguments);
    const QDeadlineTimer deadline(8000);
    proc.start();
    if (!proc.waitForStarted(1500)) {
        if (proc.state() != QProcess::NotRunning) {
            proc.kill();
            proc.waitForFinished(500);
            setComicArchiveError(error, QStringLiteral("archive-timeout"),
                                 QStringLiteral("The RAR reader did not start in time"));
        } else {
            setComicArchiveError(error, QStringLiteral("archive-unavailable"),
                                 QStringLiteral("The RAR reader could not start"));
        }
        return {};
    }
    QByteArray output;
    QByteArray diagnostic;
    bool tooLarge = false;
    for (;;) {
        output += proc.readAllStandardOutput();
        const QByteArray errors = proc.readAllStandardError();
        if (diagnostic.size() < 1024) diagnostic += errors.left(1024 - diagnostic.size());
        tooLarge = output.size() > outputLimit;
        if (tooLarge || proc.state() == QProcess::NotRunning || deadline.hasExpired()) break;
        proc.waitForReadyRead(qMin<qint64>(deadline.remainingTime(), 100));
    }
    const bool timedOut = proc.state() != QProcess::NotRunning;
    if (timedOut) {
        proc.kill();
        proc.waitForFinished(500);
    }
    if (tooLarge) {
        setComicArchiveError(error, QStringLiteral("archive-unreadable"),
                             QStringLiteral("RAR output exceeds the size limit"));
    } else if (timedOut) {
        setComicArchiveError(error, QStringLiteral("archive-timeout"),
                             QStringLiteral("Reading the RAR archive timed out"));
    } else if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
        const QString detail = QString::fromLocal8Bit(diagnostic).simplified();
        setComicArchiveError(error, QStringLiteral("archive-unreadable"),
                             detail.isEmpty() ? QStringLiteral("The RAR reader could not open the archive or page") : detail);
    } else {
        return output;
    }
    return {};
}

bool safePageName(const QString& name)
{
    if (name.isEmpty() || name.size() > 4096 || name.endsWith(QLatin1Char('/'))
        || QDir::isAbsolutePath(name) || name.contains(QLatin1Char('\\')) || name.contains(QLatin1Char(':'))
        || std::any_of(name.cbegin(), name.cend(), [](QChar c) { return !c.isPrint() && !c.isSurrogate(); }))
        return false;
    const auto parts = name.split(QLatin1Char('/'));
    return !parts.contains(QStringLiteral("..")) && !parts.contains(QStringLiteral("."))
        && !parts.contains(QString()) && CbzArchive::isAcceptedImageEntryName(name);
}

QString literalTarPattern(const QString& name)
{
    // bsdtar inclusion patterns are start-anchored. --no-recursion makes a
    // prefix match insufficient, and escapes disable the only glob operators.
    QString escaped;
    escaped.reserve(name.size());
    for (const QChar c : name) {
        if (c == QLatin1Char('[') || c == QLatin1Char('*') || c == QLatin1Char('?'))
            escaped += QLatin1Char('\\');
        escaped += c;
    }
    return escaped;
}

struct RarPageList {
    QVector<CbzPageEntry> entries;
    QString reader;
    bool sevenZip = false;
};

QStringList sevenZipPaths(const QString& listing)
{
    QStringList paths;
    QString path;
    bool regularFile = false;
    bool namedLink = false;
    const auto lines = listing.split(QLatin1Char('\n'));
    for (QString line : lines) {
        if (line.endsWith(QLatin1Char('\r'))) line.chop(1);
        if (line.isEmpty()) {
            if (regularFile && !namedLink) paths.append(QDir::fromNativeSeparators(path));
            path.clear();
            regularFile = namedLink = false;
        } else if (line.startsWith(QLatin1String("Path = "))) {
            path = line.mid(7);
        } else if (line == QLatin1String("Folder = -")) {
            regularFile = true;
        } else if (line.startsWith(QLatin1String("Symbolic Link = "))
                   || line.startsWith(QLatin1String("Hard Link = "))
                   || line.startsWith(QLatin1String("Copy Link = "))) {
            namedLink = namedLink || line.indexOf(QLatin1String(" = ")) + 3 < line.size();
        }
    }
    if (regularFile && !namedLink) paths.append(QDir::fromNativeSeparators(path));
    return paths;
}

RarPageList rarPageList(const QString& path, ComicArchive::Error* error)
{
    // A successfully listed archive can be launched on a worker and then
    // opened by the existing synchronous page-store contract without listing again.
    static QMutex cacheMutex;
    static QCache<QString, RarPageList> pagesByVersion(8192);
    const QFileInfo info(path);
    const QString key = info.absoluteFilePath() + QChar::Null + QString::number(info.size()) + QChar::Null
        + QString::number(info.lastModified().toMSecsSinceEpoch());
    {
        QMutexLocker locker(&cacheMutex);
        if (const auto* entries = pagesByVersion.object(key)) return *entries;
    }
    RarPageList result;
    result.reader = rarReader();
    const QString localPath = QDir::toNativeSeparators(info.absoluteFilePath());
    auto output = runRarReader(result.reader, {QStringLiteral("-tf"), localPath}, 2 * 1024 * 1024, error);
    // Windows bsdtar can reject Unicode names it cannot express in the
    // system code page. Retry via the known 7-Zip executable and its UTF-8 listing.
    if (output.isEmpty() && error->state != QLatin1String("archive-timeout")) {
        const QString fallback = sevenZipReader();
        if (!fallback.isEmpty()) {
            *error = {};
            result.reader = fallback;
            result.sevenZip = true;
            output = runRarReader(fallback, {QStringLiteral("l"), QStringLiteral("-slt"), QStringLiteral("-ba"),
                                             QStringLiteral("-sccUTF-8"), QStringLiteral("--"), localPath},
                                  2 * 1024 * 1024, error);
        }
    }
    if (output.isEmpty() && !error->state.isEmpty()) return {};
    QStringDecoder decoder(QStringDecoder::Utf8);
    const QString listing = decoder.decode(output);
    if (decoder.hasError()) {
        setComicArchiveError(error, QStringLiteral("archive-unreadable"),
                             QStringLiteral("The RAR reader returned an invalid page listing"));
        return {};
    }
    auto& entries = result.entries;
    QSet<QString> names;
    const auto lines = result.sevenZip ? sevenZipPaths(listing) : listing.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (QString name : lines) {
        if (name.endsWith(QLatin1Char('\r'))) name.chop(1);
        while (name.startsWith(QStringLiteral("./"))) name.remove(0, 2);
        if (!safePageName(name)) continue;
        if (names.contains(name)) {
            setComicArchiveError(error, QStringLiteral("archive-unreadable"),
                                 QStringLiteral("The RAR archive contains duplicate page names"));
            return {};
        }
        names.insert(name);
        entries.append({name, 0});
    }
    if (entries.isEmpty()) {
        setComicArchiveError(error, QStringLiteral("archive-unreadable"),
                             QStringLiteral("The RAR archive contains no supported image entries"));
        return {};
    }
    QCollator collator(QLocale(QLocale::English, QLocale::UnitedStates));
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(entries.begin(), entries.end(), [&collator](const auto& a, const auto& b) {
        const int comparison = collator.compare(a.name, b.name);
        return comparison == 0 ? a.name < b.name : comparison < 0;
    });
    {
        QMutexLocker locker(&cacheMutex);
        pagesByVersion.insert(key, new RarPageList(result), qMax<qsizetype>(1, entries.size()));
    }
    return result;
}

} // namespace

bool ComicArchive::isRar(const QString& archivePath)
{
    QFile file(archivePath);
    if (!file.open(QIODevice::ReadOnly)) return false;
    const QByteArray signature = file.read(8);
    return signature.startsWith(QByteArrayLiteral("Rar!\x1a\x07\x00"))
        || signature == QByteArrayLiteral("Rar!\x1a\x07\x01\x00");
}

QVector<CbzPageEntry> ComicArchive::imageEntries(const QString& archivePath, Error* error)
{
    Error unused;
    if (!error) error = &unused;
    *error = {};
    const QFileInfo source(archivePath);
    if (source.isDir() && !source.isSymLink() && !source.isJunction()) {
        const auto files = QDir(archivePath).entryInfoList(QDir::Files | QDir::NoSymLinks | QDir::Readable);
        QVector<CbzPageEntry> pages;
        for (const auto& file : files) {
            if (imageNameAccepted(file.fileName()) && file.size() > 0
                && quint64(file.size()) <= kMaxEntryUncompressedBytes)
                pages.append({file.fileName(), quint64(file.size())});
        }
        QCollator collator(QLocale(QLocale::English, QLocale::UnitedStates));
        collator.setNumericMode(true);
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        std::sort(pages.begin(), pages.end(), [&collator](const auto& a, const auto& b) {
            const int order = collator.compare(a.name, b.name);
            return order != 0 ? order < 0 : a.name < b.name;
        });
        if (pages.isEmpty())
            setComicArchiveError(error, QStringLiteral("corrupt"), QStringLiteral("The folder has no readable pages"));
        return pages;
    }
    if (isRar(archivePath)) {
        if (QFileInfo(archivePath).isAbsolute()) return rarPageList(archivePath, error).entries;
        setComicArchiveError(error, QStringLiteral("archive-unavailable"),
                             QStringLiteral("RAR pages require a local filesystem path"));
        return {};
    }
    QString detail;
    const auto entries = CbzArchive::imageEntries(archivePath, &detail);
    if (entries.isEmpty()) {
        const bool cbr = QFileInfo(archivePath).suffix().compare(QLatin1String("cbr"), Qt::CaseInsensitive) == 0;
        setComicArchiveError(error, cbr ? QStringLiteral("archive-unreadable") : QStringLiteral("corrupt"),
                             cbr ? QStringLiteral("No readable RAR or ZIP comic archive was found")
                                 : detail.isEmpty() ? QStringLiteral("The comic archive has no readable pages") : detail);
    }
    return entries;
}

QByteArray ComicArchive::readEntryHead(const QString& archivePath, const QString& entryName, qsizetype limit)
{
    if (limit <= 0 || QFileInfo(archivePath).isDir() || isRar(archivePath)) return {};
    mz_zip_archive zip{};
    QFile source(archivePath);
    if (!openReader(zip, source)) return {};
    QByteArray head;
    if (auto* page = mz_zip_reader_extract_file_iter_new(&zip, entryName.toUtf8().constData(), 0)) {
        head.resize(limit);
        head.truncate(qsizetype(mz_zip_reader_extract_iter_read(page, head.data(), size_t(limit))));
        mz_zip_reader_extract_iter_free(page);
    }
    mz_zip_reader_end(&zip);
    return head;
}

QByteArray ComicArchive::readEntry(const QString& archivePath, const QString& entryName, Error* error)
{
    Error unused;
    if (!error) error = &unused;
    *error = {};
    const QFileInfo source(archivePath);
    if (source.isDir()) {
        if (!source.isSymLink() && !source.isJunction() && imageNameAccepted(entryName)
            && !entryName.contains(QLatin1Char('/')) && !entryName.contains(QLatin1Char('\\'))
            && !entryName.contains(QLatin1Char(':'))) {
            const QFileInfo page(QDir(archivePath).filePath(entryName));
            if (page.isFile() && !page.isSymLink() && !page.isHidden()) {
                QFile file(page.absoluteFilePath());
                if (file.open(QIODevice::ReadOnly) && file.size() > 0
                    && quint64(file.size()) <= kMaxEntryUncompressedBytes) {
                    const auto bytes = file.read(kMaxEntryUncompressedBytes + 1);
                    if (quint64(bytes.size()) <= kMaxEntryUncompressedBytes && !bytes.isEmpty())
                        return bytes;
                }
            }
        }
        setComicArchiveError(error, QStringLiteral("corrupt"), QStringLiteral("The folder page could not be read"));
        return {};
    }
    if (!isRar(archivePath)) {
        QString detail;
        const auto bytes = CbzArchive::readEntry(archivePath, entryName, &detail);
        if (bytes.isEmpty()) setComicArchiveError(error, QStringLiteral("corrupt"), detail);
        return bytes;
    }
    if (!QFileInfo(archivePath).isAbsolute()) {
        setComicArchiveError(error, QStringLiteral("archive-unavailable"),
                             QStringLiteral("RAR pages require a local filesystem path"));
        return {};
    }
    const auto listing = rarPageList(archivePath, error);
    const auto& entries = listing.entries;
    if (entries.isEmpty()) return {};
    if (std::none_of(entries.cbegin(), entries.cend(), [&entryName](const auto& entry) {
            return entry.name == entryName;
        })) {
        setComicArchiveError(error, QStringLiteral("archive-unreadable"),
                             QStringLiteral("The requested RAR page was not listed"));
        return {};
    }
    const QString localPath = QDir::toNativeSeparators(archivePath);
    const QStringList arguments = listing.sevenZip
        ? QStringList{QStringLiteral("x"), QStringLiteral("-so"), QStringLiteral("-spd"), QStringLiteral("-bd"),
                      QStringLiteral("-sccUTF-8"), QStringLiteral("--"), localPath, entryName}
        : QStringList{QStringLiteral("-xOf"), localPath, QStringLiteral("--no-recursion"),
                      QStringLiteral("--fast-read"), QStringLiteral("--"), literalTarPattern(entryName)};
    return runRarReader(listing.reader, arguments, 64 * 1024 * 1024, error);
}

} // namespace MangaTankoban
