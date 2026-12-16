// native/torrent/MangaNyaaSource.cpp
#include "torrent/MangaNyaaSource.h"

#include "engine/MangaTankobanLogic.h" // MangaTankoban::volumeId
#include "torrent/BookTorrentMagnet.h" // buildMagnet() — tracker-bearing magnet for a bare infohash
#include "torrent/MangaTorrentDiscovery.h" // Arc 18 M2 alias-aware bounded query family
#include "torrent/MangaVolumeIdentity.h" // the ONE shared volume-identity grammar (Arc 18 M1)

#include <QDateTime>

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QXmlStreamReader>
#include <algorithm>
#include <cmath>
#include <limits>

namespace MangaTankoban {
namespace {

constexpr const char* kTrustResource = ":/tankoban/manga_uploader_trust.json";
constexpr int kMaxQueryLength = 512;
constexpr int kMaxQueries = 8;
constexpr int kMaxResponseBytes = 1024 * 1024;
constexpr int kMaxTitleLength = 512;
constexpr int kMaxUploaderLength = 256;
constexpr int kMaxTorrentUrlLength = 128;
constexpr int kMaxRssItems = 100;
constexpr int kMaxXmlNesting = 64;

bool hasControlCharacters(const QString& value)
{
    for (const QChar ch : value) {
        if (ch.isNull() || ch.category() == QChar::Other_Control)
            return true;
    }
    return false;
}

bool validInfoHash(const QString& hash)
{
    static const QRegularExpression shape(QStringLiteral("^[0-9a-fA-F]{40}$"));
    return shape.match(hash).hasMatch();
}

bool parseCount(const QString& raw, int& count)
{
    static const QRegularExpression digits(QStringLiteral("^[0-9]{1,10}$"));
    const QString value = raw.trimmed();
    if (!digits.match(value).hasMatch())
        return false;
    bool ok = false;
    const int parsed = value.toInt(&ok);
    if (!ok || parsed < 0)
        return false;
    count = parsed;
    return true;
}

QString norm(const QString& s)
{
    return s.trimmed().toLower();
}

// Fold to a whitespace-separated lower-case token stream: every non-alphanumeric
// character becomes a space, runs collapse. Robust series/alias containment check
// that ignores punctuation, casing and separator noise in Nyaa titles.
QString foldWords(const QString& s)
{
    QString out;
    out.reserve(s.size());
    for (const QChar c : s) {
        // Drop apostrophes entirely so "JoJo's" and "JoJos" fold to one token.
        if (c == QLatin1Char('\'') || c == QChar(0x2019)) // ' and ’
            continue;
        out.append(c.isLetterOrNumber() ? c.toLower() : QLatin1Char(' '));
    }
    return out.simplified();
}

// Parse Nyaa's human-readable size without allowing malformed or huge values
// to overflow the signed byte count. Zero represents an absent/invalid size.
qint64 parseSize(const QString& raw)
{
    static const QRegularExpression re(
        QStringLiteral(R"(^\s*([0-9]{1,18}(?:\.[0-9]{1,6})?)\s*(TiB|GiB|MiB|KiB|B)\s*$)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(raw);
    if (!m.hasMatch())
        return 0;
    bool ok = false;
    const double value = m.captured(1).toDouble(&ok);
    if (!ok || !std::isfinite(value) || value < 0)
        return 0;
    const QString unit = m.captured(2).toLower();
    double mult = 1.0;
    if (unit == QLatin1String("kib")) mult = 1024.0;
    else if (unit == QLatin1String("mib")) mult = 1024.0 * 1024.0;
    else if (unit == QLatin1String("gib")) mult = 1024.0 * 1024.0 * 1024.0;
    else if (unit == QLatin1String("tib")) mult = 1024.0 * 1024.0 * 1024.0 * 1024.0;
    const double bytes = value * mult;
    const double signedLimit = std::ldexp(1.0, std::numeric_limits<qint64>::digits);
    if (!std::isfinite(bytes) || bytes >= signedLimit)
        return 0;
    return static_cast<qint64>(bytes);
}

// Volume-coverage detection for release titles lives in the ONE shared owner,
// MangaVolumeIdentity (Arc 18 M1) — the local integer-era grammar this file
// used to carry is gone so search-time and file-time identity cannot drift.
// The shared grammar keeps every pinned rule: explicit v / vol / volume /
// volumes markers only (a bare number is never coverage, which is what keeps
// "Chapter 2" out of the volume model), inclusive ranges with an optional
// repeated prefix on the upper bound, zero-stripped canonical decimal strings —
// now extended to fractional forms ("v1.5") the int grammar could not see.

bool titleHasDigitalHint(const QString& title)
{
    const QString l = title.toLower();
    if (l.contains(QLatin1String("digital")) || l.contains(QLatin1String("official")))
        return true;
    static const QRegularExpression viz(QStringLiteral(R"(\bviz\b)"),
                                        QRegularExpression::CaseInsensitiveOption);
    return title.contains(viz);
}

// A chapter release (Chapter / Ch. / chapters + a number) must never be read as a
// volume, however trusted its uploader.
bool isChapterPack(const QString& title)
{
    static const QRegularExpression re(QStringLiteral(R"(\b(?:chapters?|ch)\b\.?\s*[0-9])"),
                                       QRegularExpression::CaseInsensitiveOption);
    return title.contains(re);
}

// True when `s` uses the standalone word "raw".
bool hasRawWord(const QString& s)
{
    static const QRegularExpression rawWord(QStringLiteral(R"(\braw\b)"),
                                            QRegularExpression::CaseInsensitiveOption);
    return s.contains(rawWord);
}

// A clearly-raw / untranslated Japanese release. The bare-"raw" word check is
// suppressed when the series is itself legitimately named with "Raw" (e.g. "Raw
// Hero"), so a real volume of that series is never mistaken for a raw scan; the
// explicit (Japanese) / untranslated / 日本語 markers stay unconditional.
bool isRaw(const QString& title, bool seriesHasRawWord)
{
    if (!seriesHasRawWord && hasRawWord(title))
        return true;
    const QString l = title.toLower();
    if (l.contains(QLatin1String("(japanese)")) || l.contains(QLatin1String("untranslated")))
        return true;
    if (title.contains(QString::fromUtf8("\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e"))) // 日本語
        return true;
    return false;
}

bool matchWorkTitle(const QString& title, const SeriesSnapshot& series)
{
    // Leading square brackets conventionally identify the release group.
    static const QRegularExpression groups(QStringLiteral(R"(^\s*(?:\[[^\]]+\]\s*)+)"));
    static const QRegularExpression volumeStart(QStringLiteral(R"(^v(?:ol(?:ume)?s?)?(?:\s|[0-9]))"));
    static const QRegularExpression metadata(QStringLiteral(
        R"(^(?:digital|official|english|complete[d]?|collection|batch|omnibus|(?:19|20)[0-9]{2})(?: |$))"));
    static const QRegularExpression colorEdition(QStringLiteral(
        R"(^(?:(?:digital )?colou?red(?: comics)?|full colou?r)(?: |$))"));

    QStringList names = series.aliases;
    names.prepend(series.title);
    if (!series.requiredTitleMarkers.isEmpty()) {
        names.append(series.discoveryTitle);
        names.append(series.discoveryAliases);
    }
    for (QString& name : names)
        name = foldWords(name);
    names.removeAll(QString());
    std::sort(names.begin(), names.end(), [](const QString& a, const QString& b) {
        return a.size() > b.size();
    });

    QString remainder = foldWords(QString(title).remove(groups));
    bool matched = false;
    // A release can begin with multiple complete names for the same work, as in
    // "Shingeki no Kyojin / Attack on Titan". A subtitle belonging to a
    // different work remains in the remainder.
    while (!remainder.isEmpty()) {
        const auto name = std::find_if(names.cbegin(), names.cend(), [&](const QString& n) {
            return remainder == n || remainder.startsWith(n + QLatin1Char(' '));
        });
        if (name == names.cend())
            break;
        remainder = remainder.mid(name->size()).trimmed();
        matched = true;
    }
    if (!matched)
        return false;
    if (!series.requiredTitleMarkers.isEmpty()) {
        const auto edition = colorEdition.match(remainder);
        if (edition.hasMatch())
            remainder = remainder.mid(edition.capturedLength()).trimmed();
    }
    return remainder.isEmpty() || volumeStart.match(remainder).hasMatch()
        || metadata.match(remainder).hasMatch();
}

bool matchesRequiredTitleMarker(const QString& title, const QStringList& requiredMarkers)
{
    if (requiredMarkers.isEmpty())
        return true;
    const QString hay = foldWords(title);
    for (const QString& marker : requiredMarkers) {
        const QString needle = foldWords(marker);
        if (!needle.isEmpty() && (QLatin1Char(' ') + hay + QLatin1Char(' '))
                .contains(QLatin1Char(' ') + needle + QLatin1Char(' ')))
            return true;
    }
    return false;
}

bool looksLikeUnnumberedPack(const QString& title)
{
    static const QRegularExpression hint(QStringLiteral(
        R"((?:\((?:19|20)[0-9]{2}\s*[-–—]\s*(?:19|20)[0-9]{2}\)|\b(?:complete[d]?|batch|collection)\b))"),
        QRegularExpression::CaseInsensitiveOption);
    return hint.match(title).hasMatch();
}

// Does the [lo,hi] coverage include the exact target volume? Rebuilt as a
// VolumeCoverage and answered by the shared grammar: exact decimal-string
// comparison for singles (numeric by value, named by folded text — never a
// double round-trip) and inclusive numeric bounds for ranges.
bool coverageIncludesTarget(const QString& lo, const QString& hi, const QString& target)
{
    if (lo.isEmpty() || hi.isEmpty())
        return false;
    MangaVolumeIdentity::VolumeCoverage coverage;
    coverage.lo = MangaVolumeIdentity::makeLabel(lo);
    coverage.hi = MangaVolumeIdentity::makeLabel(hi);
    if (!coverage.lo.isNumeric() || !coverage.hi.isNumeric()) {
        // Named coverage (lo == hi textual): only an exact named match covers.
        coverage.kind = MangaVolumeIdentity::CoverageKind::Single;
        return coverage.lo.isNamed() && coverage.lo.canonical == coverage.hi.canonical
            && MangaVolumeIdentity::coversTarget(coverage, target);
    }
    coverage.kind = (MangaVolumeIdentity::numericCompare(coverage.lo.canonical,
                                                         coverage.hi.canonical) == 0)
        ? MangaVolumeIdentity::CoverageKind::Single
        : MangaVolumeIdentity::CoverageKind::Range;
    return MangaVolumeIdentity::coversTarget(coverage, target);
}

int tierForUploader(const QString& uploader, const TrustTable& trust)
{
    const QString u = norm(uploader);
    if (trust.blocked.contains(u)) return -1; // blocked → drop entirely
    if (trust.tier1.contains(u)) return 1;
    if (trust.tier2.contains(u)) return 2;
    return 99;
}

// When the RSS row carries no uploader, infer one by scanning the title for a
// known trusted uploader (tier1 then tier2), mirroring TB2.
QString inferUploaderFromTitle(const QString& title, const TrustTable& trust)
{
    const QString hay = norm(title);
    for (const QString& u : trust.tier1)
        if (hay.contains(u)) return u;
    for (const QString& u : trust.tier2)
        if (hay.contains(u)) return u;
    return QString();
}

} // namespace

QStringList queryVariants(const QString& rawSeriesTitle, const QString& volumeNumber)
{
    // Nyaa's search reads "-word" as "exclude word", so "One Punch-Man" asked for
    // every Punch result WITHOUT "Man" and came back empty. Dashes are search
    // operators there, never title text: send them as spaces. Matching folds
    // punctuation anyway (foldWords), so "One-Punch Man" results still match.
    QString seriesTitle = rawSeriesTitle;
    for (QChar& c : seriesTitle) {
        if (c.category() == QChar::Punctuation_Dash)
            c = QLatin1Char(' ');
    }
    if (seriesTitle.trimmed().isEmpty())
        return {};

    QStringList out;
    const auto add = [&out](const QString& q) {
        const QString t = q.simplified();
        if (!t.isEmpty() && !out.contains(t))
            out.append(t);
    };

    bool ok = false;
    const int n = volumeNumber.trimmed().toInt(&ok);
    if (ok) {
        add(QStringLiteral("%1 %2").arg(seriesTitle).arg(n));
        add(QStringLiteral("%1 %2").arg(seriesTitle).arg(n, 2, 10, QChar('0')));
        add(QStringLiteral("%1 %2").arg(seriesTitle).arg(n, 3, 10, QChar('0')));
        add(QStringLiteral("%1 Vol %2").arg(seriesTitle).arg(n));
    } else {
        // Named / fractional volume — carry the raw token, no zero-pad math.
        const QString v = volumeNumber.trimmed();
        add(QStringLiteral("%1 %2").arg(seriesTitle, v));
        add(QStringLiteral("%1 Vol %2").arg(seriesTitle, v));
    }
    add(seriesTitle);
    return out;
}

namespace {

bool parseRssPayload(const QByteArray& payload, const TankorentSite& site,
                     QList<MangaNyaaCandidate>& candidates, QString& error)
{
    candidates.clear();
    if (payload.isEmpty() || payload.size() > kMaxResponseBytes) {
        error = payload.isEmpty() ? QStringLiteral("RSS response is empty")
                                  : QStringLiteral("RSS response exceeds the 1 MiB limit");
        return false;
    }

    // Element names come from the site file ("nyaa:seeders" -> local "seeders").
    QHash<QString, QString> elementField;
    for (const QString& name : {QStringLiteral("title"), QStringLiteral("infoHash"),
                                QStringLiteral("torrentUrl"), QStringLiteral("size"),
                                QStringLiteral("seeders"), QStringLiteral("leechers")}) {
        const QString from = site.fields.value(name).from.section(QLatin1Char(':'), -1);
        if (!from.isEmpty())
            elementField.insert(from, name);
    }
    if (!elementField.values().contains(QStringLiteral("title"))) {
        error = QStringLiteral("Nyaa site file has no title field");
        return false;
    }

    QXmlStreamReader xml(payload);
    QList<MangaNyaaCandidate> parsed;
    MangaNyaaCandidate current;
    QString title;
    QString infoHash;
    QString torrentUrl;
    QString uploader;
    QString fallbackAuthor;
    QString sizeText;
    QString seedersText;
    QString leechersText;
    QString field;
    bool rootSeen = false;
    bool inItem = false;
    int xmlDepth = 0;
    int itemCount = 0;
    int invalidItemCount = 0;

    while (!xml.atEnd() && !xml.hasError()) {
        const auto t = xml.readNext();
        if (t == QXmlStreamReader::DTD) {
            error = QStringLiteral("RSS document type declarations are not accepted");
            return false;
        }
        if (t == QXmlStreamReader::StartElement) {
            if (++xmlDepth > kMaxXmlNesting) {
                error = QStringLiteral("RSS XML exceeds the nesting limit");
                return false;
            }
            const QString name = xml.name().toString(); // namespace-aware local name
            if (!rootSeen) {
                rootSeen = true;
                if (name != QLatin1String("rss")) {
                    error = QStringLiteral("response root is not RSS");
                    return false;
                }
            }
            if (name == QLatin1String("item")) {
                if (inItem || ++itemCount > kMaxRssItems) {
                    error = QStringLiteral("RSS contains too many or nested items");
                    return false;
                }
                current = MangaNyaaCandidate{};
                title.clear();
                infoHash.clear();
                torrentUrl.clear();
                uploader.clear();
                fallbackAuthor.clear();
                sizeText.clear();
                seedersText.clear();
                leechersText.clear();
                inItem = true;
            } else if (inItem) {
                // "uploader"/"author" are generic credit elements, read when a feed has them.
                field = (name == QLatin1String("author") || name == QLatin1String("uploader"))
                    ? name : elementField.value(name);
            }
        } else if (t == QXmlStreamReader::EndElement) {
            --xmlDepth;
            const QString name = xml.name().toString();
            if (name == QLatin1String("item") && inItem) {
                inItem = false;
                int seeders = 0;
                int leechers = 0;
                const QString chosenUploader = uploader.trimmed().isEmpty()
                    ? fallbackAuthor : uploader;
                if (title.trimmed().isEmpty() || title.size() > kMaxTitleLength
                    || hasControlCharacters(title) || !validInfoHash(infoHash.trimmed())
                    || !MangaNyaaSource::isValidTorrentUrl(torrentUrl.trimmed())
                    || chosenUploader.size() > kMaxUploaderLength
                    || hasControlCharacters(chosenUploader)
                    || !parseCount(seedersText, seeders) || !parseCount(leechersText, leechers)) {
                    ++invalidItemCount;
                    field.clear();
                    continue;
                }

                current.title = title.trimmed();
                current.infoHash = infoHash.trimmed().toLower();
                current.magnetUri = BookTorrentMagnet::buildMagnet(current.infoHash);
                current.torrentUrl = torrentUrl.trimmed();
                current.uploader = chosenUploader.trimmed();
                current.seeders = seeders;
                current.leechers = leechers;
                current.sizeBytes = parseSize(sizeText);
                const auto coverage = MangaVolumeIdentity::detectCoverage(
                    current.title, MangaVolumeIdentity::EvidenceSource::ReleaseTitle);
                if (coverage.has()) {
                    current.coverageLo = coverage.lo.canonical;
                    current.coverageHi = coverage.hi.canonical;
                    current.standalone = coverage.isSingle();
                }
                current.digitalHint = titleHasDigitalHint(current.title);
                parsed.append(current);
            } else if (inItem && !field.isEmpty()) {
                field.clear();
            }
        } else if (t == QXmlStreamReader::Characters && inItem && !field.isEmpty()) {
            const QString text = xml.text().toString();
            if (field == QLatin1String("title")) {
                title += text;
            } else if (field == QLatin1String("infoHash")) {
                infoHash += text;
            } else if (field == QLatin1String("seeders")) {
                seedersText += text;
            } else if (field == QLatin1String("leechers")) {
                leechersText += text;
            } else if (field == QLatin1String("size")) {
                sizeText += text;
            } else if (field == QLatin1String("uploader")) {
                uploader += text;
            } else if (field == QLatin1String("author")) {
                fallbackAuthor += text;
            } else if (field == QLatin1String("torrentUrl")) {
                torrentUrl += text;
            }
        }
    }

    if (xml.hasError() || !rootSeen || inItem) {
        candidates.clear(); // malformed input fails closed; never return a partial batch
        error = QStringLiteral("RSS XML is malformed");
        return false;
    }
    if (itemCount > 0 && parsed.isEmpty() && invalidItemCount == itemCount) {
        error = QStringLiteral("RSS items failed validation");
        return false;
    }
    candidates = std::move(parsed);
    return true;
}

} // namespace

QList<MangaNyaaCandidate> MangaNyaaSource::parseRss(const QByteArray& payload)
{
    const auto site = installedSite();
    QList<MangaNyaaCandidate> candidates;
    QString error;
    if (!site || !parseRssPayload(payload, *site, candidates, error))
        return {};
    return candidates;
}

bool MangaNyaaSource::matchesSeriesTitle(const QString& title, const SeriesSnapshot& series)
{
    return matchWorkTitle(title, series)
        && matchesRequiredTitleMarker(title, series.requiredTitleMarkers);
}

QList<MangaNyaaCandidate> MangaNyaaSource::filterAndRank(const SeriesSnapshot& series,
                                                        const QString& targetVolume,
                                                        const QList<MangaNyaaCandidate>& parsed,
                                                        const TrustTable& trust,
                                                        bool seriesMode)
{
    QList<MangaNyaaCandidate> kept;
    QSet<QString> seenInfoHashes;

    // A series legitimately named with "Raw" (e.g. "Raw Hero") must not have its
    // volumes rejected by the bare-"raw" scan filter.
    QString seriesText = series.title;
    for (const QString& a : series.aliases)
        seriesText += QLatin1Char(' ') + a;
    const bool seriesHasRawWord = hasRawWord(seriesText);

    for (MangaNyaaCandidate c : parsed) {
        if (c.infoHash.isEmpty())
            continue;                       // no infohash → unusable
        // Chapter-pack reject applies ONLY when there is no volume marker at all.
        // An annotated volume ("v02 (Ch. 8-15)") carries coverage and survives; a
        // pure chapter release has empty coverage and is dropped by the coverage
        // check below, so gating here loses no protection.
        if (c.coverageLo.isEmpty() && isChapterPack(c.title))
            continue;
        if (isRaw(c.title, seriesHasRawWord))
            continue;                       // raw / untranslated Japanese release
        if (!matchesSeriesTitle(c.title, series))
            continue;                       // wrong work or edition
        // Series mode has no volume to target — every strongly-matched, kept
        // release is in scope regardless of what it covers.
        if (!seriesMode && !coverageIncludesTarget(c.coverageLo, c.coverageHi, targetVolume)) {
            if (!c.coverageLo.isEmpty() || c.torrentUrl.isEmpty()
                || !looksLikeUnnumberedPack(c.title))
                continue;
            c.requiresMetainfo = true;
        }

        QString uploader = c.uploader;
        if (uploader.trimmed().isEmpty())
            uploader = inferUploaderFromTitle(c.title, trust);
        const int tier = tierForUploader(uploader, trust);
        if (tier < 0)
            continue;                       // blocked uploader

        if (seenInfoHashes.contains(c.infoHash))
            continue;                       // dedup by infohash (document order kept)
        seenInfoHashes.insert(c.infoHash);

        c.uploader = uploader;
        c.tier = tier;
        kept.append(c);
    }

    // Advisory ordering only — NEVER an auto-pick. stable_sort so equal keys keep
    // document order.
    std::stable_sort(kept.begin(), kept.end(),
                     [](const MangaNyaaCandidate& a, const MangaNyaaCandidate& b) {
                         if (a.tier != b.tier) return a.tier < b.tier;             // trusted first
                         if (a.standalone != b.standalone) return a.standalone;    // volume before pack
                         if (a.digitalHint != b.digitalHint) return a.digitalHint; // digital/official first
                         if (a.seeders != b.seeders) return a.seeders > b.seeders; // seeders desc
                         return a.title.toCaseFolded() < b.title.toCaseFolded();   // case-folded title
                     });
    return kept;
}

MangaNyaaSource::MangaNyaaSource(QNetworkAccessManager* nam, QObject* parent)
    : QObject(parent), m_nam(nam)
{
    qRegisterMetaType<QList<MangaTankoban::MangaNyaaCandidate>>(
        "QList<MangaTankoban::MangaNyaaCandidate>");
    loadTrustResource();
}

#ifdef COLOSSEUM_MANGA_NYAA_TESTING
MangaNyaaSource::MangaNyaaSource(QNetworkAccessManager* nam,
                                 const QUrl& rssEndpoint,
                                 int deadlineMs,
                                 QObject* parent)
    : QObject(parent), m_nam(nam), m_rssEndpoint(rssEndpoint),
      m_deadlineMs(qMax(1, deadlineMs))
{
    qRegisterMetaType<QList<MangaTankoban::MangaNyaaCandidate>>(
        "QList<MangaTankoban::MangaNyaaCandidate>");
    loadTrustResource();
}
#endif

MangaNyaaSource::~MangaNyaaSource()
{
    cancel();
}

std::optional<TankorentSite> MangaNyaaSource::installedSite()
{
#ifdef COLOSSEUM_TANKORENT_TEST_SITES_DIR
    const QString dir = QStringLiteral(COLOSSEUM_TANKORENT_TEST_SITES_DIR);
#else
    const QString dir = TankorentSiteCatalog::defaultDirectory();
#endif
    const auto sites = TankorentSiteCatalog::load(dir);
    const auto it = sites.constFind(QStringLiteral("nyaa"));
    if (it == sites.cend() || it->response != QLatin1String("rss") || it->mirrors.isEmpty())
        return std::nullopt;
    return *it;
}

bool MangaNyaaSource::isValidTorrentUrl(const QString& raw)
{
    if (raw.size() > kMaxTorrentUrlLength || hasControlCharacters(raw)
        || raw.contains(QLatin1Char('%')))
        return false;
    static const QRegularExpression path(QStringLiteral("^/[A-Za-z0-9/_.-]+\\.torrent$"));
    const QUrl url(raw, QUrl::StrictMode);
    if (!url.isValid() || url.scheme() != QLatin1String("https") || url.port(-1) != -1
        || !url.userInfo().isEmpty() || url.hasQuery() || url.hasFragment()
        || !path.match(url.path()).hasMatch())
        return false;
    const auto site = installedSite();
    return site && site->hostAllowed(url);
}

void MangaNyaaSource::loadTrustResource()
{
    QFile f(QString::fromLatin1(kTrustResource));
    if (!f.open(QIODevice::ReadOnly))
        return; // degrade to all-untrusted; no uploader filter
    QJsonParseError err{};
    const QJsonObject root = QJsonDocument::fromJson(f.readAll(), &err).object();
    if (err.error != QJsonParseError::NoError)
        return;
    const auto fill = [](const QJsonArray& arr, QSet<QString>& set) {
        for (const auto& v : arr) {
            const QString u = v.toString().trimmed().toLower();
            if (!u.isEmpty())
                set.insert(u);
        }
    };
    fill(root.value(QStringLiteral("tier1")).toArray(), m_trust.tier1);
    fill(root.value(QStringLiteral("tier2")).toArray(), m_trust.tier2);
    fill(root.value(QStringLiteral("blocked")).toArray(), m_trust.blocked);
}

void MangaNyaaSource::search(const SeriesSnapshot& series, const QString& targetVolume)
{
    startSearch(volumeId(series.seriesId, targetVolume), series, targetVolume, /*seriesMode=*/false);
}

void MangaNyaaSource::searchSeries(const SeriesSnapshot& series)
{
    // The caller (the façade) already hands us the opaque key it wants results
    // grouped under — series.seriesId here is that key, not a raw malId/title.
    startSearch(series.seriesId, series, QString(), /*seriesMode=*/true);
}

void MangaNyaaSource::startSearch(const QString& vid, const SeriesSnapshot& series,
                                  const QString& targetVolume, bool seriesMode)
{
    if (!m_nam) {
        emit searchFailed(vid, QStringLiteral("network manager unavailable"));
        return;
    }
    // Re-entrancy guard: a search for this key is already in flight. Overwriting
    // m_pending[vid] would reset the reply counter and mismerge the two batches, so
    // ignore the duplicate call.
    if (m_pending.contains(vid))
        return;
    const auto site = installedSite();
    if (!site) {
        emit searchFailed(vid, QStringLiteral("Nyaa search needs the Tankorent add-on"));
        return;
    }
    // Arc 18 M2: the query family is planned by MangaTorrentDiscovery —
    // canonical-title variants first (byte-identical to the pre-Arc-18
    // queryVariants family when a series has no aliases), then alias variants,
    // deduped and capped so aliases are now discovery INPUTS, not just
    // validation needles.
    QStringList queries = MangaTorrentDiscovery::queryFamily(series, targetVolume);
    if (queries.size() > kMaxQueries)
        queries = queries.mid(0, kMaxQueries);
    PendingSearch pending;
    pending.volumeId = vid;
    pending.series = series;
    pending.targetVolume = targetVolume;
    pending.seriesMode = seriesMode;
    pending.site = *site;
    QStringList validQueries;
    for (const QString& query : queries) {
        if (query.isEmpty() || query.size() > kMaxQueryLength
            || hasControlCharacters(query)) {
            pending.errors.append(QStringLiteral("query is empty, invalid, or exceeds 512 characters"));
            continue;
        }
        validQueries.append(query);
    }
    pending.pendingReplies = validQueries.size();
    m_pending.insert(vid, pending);

    for (const QString& query : validQueries) {
        QHash<QString, QString> values = site->switchDefaults;
        values.insert(QStringLiteral("query"), query);
        values.insert(QStringLiteral("category"), site->categoryFor(QStringLiteral("tankoban")));
        QString base = m_rssEndpoint.isValid() ? m_rssEndpoint.toString() : site->mirrors.first();
        while (base.endsWith(QLatin1Char('/')))
            base.chop(1);
        const QString path = TankorentSiteParse::fillTemplate(site->path, values, true);
        const QUrl url(base + (path.startsWith(QLatin1Char('/')) ? path : QLatin1Char('/') + path));
        if (!site->hostAllowed(url)) {
            completeQuery(vid, {}, QStringLiteral("Nyaa address is outside the site file's hosts"));
            continue;
        }

        QNetworkRequest request(url);
        request.setRawHeader("Accept", "application/rss+xml, application/xml;q=0.9, text/xml;q=0.8");
        request.setRawHeader("User-Agent", "Colosseum-Nyaa/1");
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                             QNetworkRequest::ManualRedirectPolicy);
        request.setTransferTimeout(m_deadlineMs);

        QNetworkReply* reply = m_nam->get(request);
        if (!reply) {
            completeQuery(vid, {}, QStringLiteral("network manager did not create a reply"));
            continue;
        }

        ReplyState state;
        state.volumeId = vid;
        state.query = query;
        state.reply = reply;
        state.deadline = new QTimer(this);
        state.deadline->setSingleShot(true);
        m_replies.insert(reply, state);
        connect(state.deadline, &QTimer::timeout, this,
                [this, reply] {
                    failReply(reply, QStringLiteral("query exceeded the 20 second deadline"));
                });
        connect(reply, &QIODevice::readyRead, this,
                [this, reply] { readAvailable(reply); });
        connect(reply, &QNetworkReply::finished, this,
                [this, reply] { onReplyFinished(reply); });
        connect(reply, &QObject::destroyed, this,
                [this, reply] { onReplyDestroyed(reply); });
        reply->setReadBufferSize(kMaxResponseBytes + 1);
        state.deadline->start(m_deadlineMs);

        bool contentLengthOk = false;
        const qlonglong contentLength = reply->header(QNetworkRequest::ContentLengthHeader)
                                            .toLongLong(&contentLengthOk);
        if (contentLengthOk && contentLength > kMaxResponseBytes) {
            failReply(reply, QStringLiteral("response exceeds the 1 MiB limit"));
        } else if (reply->isFinished()) {
            // Real replies finish asynchronously, but this also makes the
            // transport safe for injected managers that return a completed reply.
            onReplyFinished(reply);
        }
    }

    if (m_pending.contains(vid) && m_pending.value(vid).pendingReplies == 0)
        completeSearch(vid);
}

void MangaNyaaSource::readAvailable(QNetworkReply* reply)
{
    auto it = m_replies.find(reply);
    if (!reply || it == m_replies.end() || it->tooLarge)
        return;

    while (reply->bytesAvailable() > 0) {
        const qint64 remaining = qint64(kMaxResponseBytes) + 1 - it->body.size();
        if (remaining <= 0) {
            failReply(reply, QStringLiteral("response exceeds the 1 MiB limit"));
            return;
        }
        const QByteArray chunk = reply->read(qMin<qint64>(remaining, reply->bytesAvailable()));
        if (chunk.isEmpty())
            break;
        it->body.append(chunk);
        if (it->body.size() > kMaxResponseBytes) {
            failReply(reply, QStringLiteral("response exceeds the 1 MiB limit"));
            return;
        }
    }
}

void MangaNyaaSource::onReplyFinished(QNetworkReply* reply)
{
    if (!reply || !m_replies.contains(reply))
        return;
    readAvailable(reply);
    if (!m_replies.contains(reply))
        return;

    const ReplyState state = m_replies.value(reply);
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QNetworkReply::NetworkError networkError = reply->error();
    releaseReply(reply, false);

    if (status >= 300 && status < 400) {
        completeQuery(state.volumeId, {},
                      QStringLiteral("redirects are not followed (HTTP %1)").arg(status));
        return;
    }
    if (status < 200 || status >= 300) {
        const QString message = status > 0
            ? QStringLiteral("Nyaa search failed (HTTP %1)").arg(status)
            : QStringLiteral("Nyaa request failed (network error %1)").arg(int(networkError));
        completeQuery(state.volumeId, {}, message);
        return;
    }
    if (networkError != QNetworkReply::NoError) {
        completeQuery(state.volumeId, {},
                      QStringLiteral("Nyaa request failed (network error %1)").arg(int(networkError)));
        return;
    }

    QList<MangaNyaaCandidate> batch;
    QString parseError;
    const auto pendingIt = m_pending.constFind(state.volumeId);
    if (pendingIt == m_pending.cend())
        return;
    if (!parseRssPayload(state.body, pendingIt->site, batch, parseError)) {
        completeQuery(state.volumeId, {},
                      QStringLiteral("Invalid Nyaa RSS: %1").arg(parseError));
        return;
    }
    const qint64 discoveredAt = QDateTime::currentMSecsSinceEpoch();
    for (MangaNyaaCandidate& candidate : batch) {
        candidate.query = state.query;
        candidate.discoveredAt = discoveredAt;
    }
    completeQuery(state.volumeId, batch);
}

void MangaNyaaSource::onReplyDestroyed(QNetworkReply* reply)
{
    const auto it = m_replies.find(reply);
    if (it == m_replies.end())
        return;
    const QString vid = it->volumeId;
    releaseReply(reply, false);
    completeQuery(vid, {}, QStringLiteral("network reply was destroyed before completion"));
}

void MangaNyaaSource::failReply(QNetworkReply* reply, const QString& reason)
{
    const auto it = m_replies.find(reply);
    if (it == m_replies.end())
        return;
    const QString vid = it->volumeId;
    releaseReply(reply, true);
    completeQuery(vid, {}, reason);
}

void MangaNyaaSource::releaseReply(QNetworkReply* reply, bool abort)
{
    auto it = m_replies.find(reply);
    if (it == m_replies.end())
        return;
    const ReplyState state = it.value();
    m_replies.erase(it);
    if (state.deadline) {
        state.deadline->stop();
        state.deadline->deleteLater();
    }
    if (state.reply) {
        QObject::disconnect(state.reply, nullptr, this, nullptr);
        if (abort)
            state.reply->abort();
        state.reply->deleteLater();
    }
}

void MangaNyaaSource::completeQuery(const QString& vid,
                                    const QList<MangaNyaaCandidate>& rows,
                                    const QString& error)
{
    auto it = m_pending.find(vid);
    if (it == m_pending.end())
        return;
    if (!error.isEmpty()) {
        // Keep provider text short and title-independent: repeated failures from
        // an alias/query family collapse to one reason before QML displays it.
        if (!it->errors.contains(error))
            it->errors.append(error);
    } else {
        it->parsed.append(rows);
    }
    if (--it->pendingReplies > 0)
        return;
    completeSearch(vid);
}

void MangaNyaaSource::completeSearch(const QString& vid)
{
    auto it = m_pending.find(vid);
    if (it == m_pending.end())
        return;
    const SeriesSnapshot series = it->series;
    const QString target = it->targetVolume;
    const bool seriesMode = it->seriesMode;
    const QList<MangaNyaaCandidate> parsed = it->parsed;
    const QStringList errors = it->errors;
    m_pending.erase(it);

    const QList<MangaNyaaCandidate> ranked = filterAndRank(series, target, parsed, m_trust, seriesMode);
    if (ranked.isEmpty() && !errors.isEmpty()) {
        emit searchFailed(vid, errors.join(QStringLiteral("; ")));
        return;
    }
    emit searchSucceeded(vid, ranked);
}

void MangaNyaaSource::cancel()
{
    m_pending.clear();
    while (!m_replies.isEmpty())
        releaseReply(m_replies.constBegin().key(), true);
}

} // namespace MangaTankoban
