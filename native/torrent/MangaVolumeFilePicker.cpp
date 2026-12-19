#include "MangaVolumeFilePicker.h"

#include "torrent/MangaVolumeIdentity.h" // the ONE shared volume-identity grammar (Arc 18 M1)

#include <QFileInfo>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSet>

namespace MangaVolumeFilePicker {
namespace {

// Runtime candidate: coverage parsed by the shared grammar, with the evidence
// source the tiers below rank on (Filename outranks Directory).
struct Candidate {
    int index = -1;
    QString path;
    qint64 size = 0;
    MangaVolumeIdentity::VolumeCoverage cover;
};

// Resolve a file's volume coverage through the shared path grammar: the base
// FILE NAME wins; only when it holds no explicit marker do we fall back to the
// parent directory segments (deepest first). That ordering lets
// "Series Vol 3/Series v02.cbz" resolve to v02.
Candidate resolveCandidate(int index, const QString& name, qint64 size)
{
    Candidate c;
    c.index = index;
    c.path = name;
    c.size = size;
    c.cover = MangaVolumeIdentity::coverageForPath(name);
    return c;
}

MangaVolumePick fail(PickFailure why)
{
    MangaVolumePick p;
    p.failure = why;
    return p;
}

MangaVolumePick take(const Candidate& c)
{
    MangaVolumePick p;
    p.index = c.index;
    p.path = c.path;
    p.size = c.size;
    p.failure = PickFailure::None;
    return p;
}

QVector<Candidate> gather(const QJsonArray& files, bool plainToo)
{
    QVector<Candidate> archives;
    archives.reserve(files.size());
    for (const QJsonValue& v : files) {
        const QJsonObject o = v.toObject();
        const QString name = o.value(QStringLiteral("name")).toString();
        if (!isComicArchive(name) && !(plainToo && isPlainArchive(name)))
            continue;
        archives.append(resolveCandidate(
            o.value(QStringLiteral("index")).toInt(),
            name,
            static_cast<qint64>(o.value(QStringLiteral("size")).toDouble())));
    }
    return archives;
}

QString baseName(const QString& path)
{
    QString name = path;
    name.replace(QLatin1Char('\\'), QLatin1Char('/'));
    return QFileInfo(name).completeBaseName();
}

bool namesChapter(const QString& name)
{
    static const QRegularExpression re(
        QStringLiteral(R"(\b(?:c|ch|chap|chapter|chapters|ep|episode)\.?\s*[0-9])"),
        QRegularExpression::CaseInsensitiveOption);
    return re.match(name).hasMatch();
}

// The plain number a file name ends with, ignoring trailing (tags) and [tags]:
// "Dragon Ball Kanzenban 10 (Digital)" -> "10". Years and spans don't count.
QString trailingNumber(const QString& name)
{
    static const QRegularExpression re(QStringLiteral(
        R"((?:^|[\s_])0*([0-9]{1,3}(?:\.[0-9]+)?)\s*(?:(?:\([^)]*\)|\[[^\]]*\]|\{[^}]*\})\s*)*$)"));
    static const QRegularExpression span(QStringLiteral(R"([0-9]\s*[-–~]\s*$)"));
    if (namesChapter(name)) return {};
    const auto m = re.match(name);
    if (!m.hasMatch() || span.match(name.left(m.capturedStart(1))).hasMatch()) return {};
    return MangaVolumeIdentity::canonicalizeNumber(m.captured(1));
}

MangaVolumePick pickFrom(const QString& target, const QVector<Candidate>& archives,
                         const QString& releaseTitle)
{
    if (archives.isEmpty())
        return fail(PickFailure::NoArchive);

    // Tier 1: exact standalone volume declared in the FILE NAME. The shared
    // grammar compares decimal strings, so "10.5" and named volumes isolate
    // here exactly like integers — no int conversion of the target anywhere.
    QVector<int> nameExact;
    for (int i = 0; i < archives.size(); ++i)
        if (archives[i].cover.source == MangaVolumeIdentity::EvidenceSource::Filename
            && archives[i].cover.isSingle()
            && MangaVolumeIdentity::coversTarget(archives[i].cover, target))
            nameExact.append(i);
    if (nameExact.size() == 1)
        return take(archives[nameExact.front()]);
    if (nameExact.size() >= 2)
        return fail(PickFailure::Ambiguous); // equal candidates — needs another source

    // Tier 2: exact standalone volume named only by the parent DIRECTORY.
    QVector<int> dirExact;
    for (int i = 0; i < archives.size(); ++i)
        if (archives[i].cover.source == MangaVolumeIdentity::EvidenceSource::Directory
            && archives[i].cover.isSingle()
            && MangaVolumeIdentity::coversTarget(archives[i].cover, target))
            dirExact.append(i);
    if (dirExact.size() == 1)
        return take(archives[dirExact.front()]);
    if (dirExact.size() >= 2)
        return fail(PickFailure::Ambiguous);

    // No isolable single volume. If an inclusive multi-volume archive covers the
    // target, it is a combined blob we cannot split; say so distinctly.
    for (const Candidate& c : archives)
        if (c.cover.isRange() && MangaVolumeIdentity::coversTarget(c.cover, target))
            return fail(PickFailure::CombinedArchive);

    // Tier 3: weaker names, believed only because the release title vouches for
    // this volume. A plain number could be a chapter, so every plain number in
    // the torrent has to fit the title's volumes, and only one may be the target.
    const auto titled = MangaVolumeIdentity::detectCoverage(
        releaseTitle, MangaVolumeIdentity::EvidenceSource::ReleaseTitle);
    if (MangaVolumeIdentity::coversTarget(titled, target)) {
        QVector<int> plain;
        bool allFit = true;
        for (int i = 0; i < archives.size(); ++i) {
            if (archives[i].cover.has()) continue;
            const QString number = trailingNumber(baseName(archives[i].path));
            if (number.isEmpty()) continue;
            allFit = allFit && MangaVolumeIdentity::coversTarget(titled, number);
            if (MangaVolumeIdentity::labelsEqual(number, target)) plain.append(i);
        }
        if (allFit && plain.size() == 1)
            return take(archives[plain.front()]);
        if (allFit && plain.size() >= 2)
            return fail(PickFailure::Ambiguous);

        // Tier 4: the only archive of a release titled as exactly this volume.
        // A different trailing number is fine only when it is part of the title
        // ("Mob Psycho 100 v01").
        if (titled.isSingle() && archives.size() == 1 && !archives.front().cover.has()) {
            const QString name = baseName(archives.front().path);
            const QString number = trailingNumber(name);
            const bool inTitle = number.isEmpty() || QRegularExpression(
                QStringLiteral("(?:^|\\s)0*%1(?:\\s|$)").arg(QRegularExpression::escape(number)))
                    .match(releaseTitle).hasMatch();
            if (inTitle && !namesChapter(name))
                return take(archives.front());
        }
    }

    // Archives exist, but none of them is (or contains isolably) the target.
    return fail(PickFailure::TargetMissing);
}

bool hasSuffix(const QString& name, const QSet<QString>& suffixes)
{
    return suffixes.contains(QFileInfo(name).suffix().toLower());
}

} // namespace

bool isComicArchive(const QString& name)
{
    static const QSet<QString> exts{
        QStringLiteral("cbz"), QStringLiteral("cbr"),
        QStringLiteral("cb7"), QStringLiteral("cbt")
    };
    return hasSuffix(name, exts);
}

bool isPlainArchive(const QString& name)
{
    static const QSet<QString> exts{
        QStringLiteral("zip"), QStringLiteral("rar"), QStringLiteral("7z")
    };
    return hasSuffix(name, exts);
}

MangaVolumePick pick(const QString& target, const QJsonArray& files, const QString& releaseTitle)
{
    // Comic archives first: a zip beside them is usually extras, or the same
    // volume again, and must not turn a clean match into a tie.
    const MangaVolumePick comic = pickFrom(target, gather(files, false), releaseTitle);
    if (comic.index >= 0 || comic.failure == PickFailure::Ambiguous)
        return comic;
    return pickFrom(target, gather(files, true), releaseTitle);
}

QVector<MangaVolumePick> choices(const QString& target, const QJsonArray& files)
{
    const QVector<Candidate> archives = gather(files, true);
    QVector<MangaVolumePick> equal, unmarked;
    for (const Candidate& c : archives) {
        if (!c.cover.has())
            unmarked.append(take(c));
        else if (c.cover.isSingle() && MangaVolumeIdentity::coversTarget(c.cover, target))
            equal.append(take(c));
    }
    return equal.isEmpty() ? unmarked : equal;
}

QVector<int> unionPriorities(const QVector<int>& picks, int fileCount)
{
    QVector<int> priorities(fileCount, 0); // 0 = do-not-download
    for (const int idx : picks)
        if (idx >= 0 && idx < fileCount)
            priorities[idx] = 7; // 7 = max priority (libtorrent setFilePriorities)
    return priorities;
}

} // namespace MangaVolumeFilePicker
