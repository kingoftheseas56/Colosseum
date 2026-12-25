#include "AudiobookTorrents.h"

#include "BookTorrentMagnet.h"
#include "BookTorrentRanker.h"
#include "TankorentSearchService.h"

#include <QSet>
#include <QStringList>
#include <algorithm>
#include <utility>

namespace {
QString normalized(QString text)
{
    static const QRegularExpression separators(QStringLiteral(R"([^\p{L}\p{M}\p{N}]+)"));
    return text.normalized(QString::NormalizationForm_KC).toCaseFolded()
        .replace(separators, QStringLiteral(" ")).trimmed();
}

QString workAuthor(const QVariantMap& work)
{
    QStringList names;
    for (const auto& value : work.value("authors").toList()) {
        const auto name = value.toMap().value("name").toString().simplified();
        if (normalized(name).isEmpty())
            return {};
        names.append(name);
    }
    return names.join(QStringLiteral(", "));
}

QList<QStringList> knownNarrations(const QVariantList& recordings)
{
    QList<QStringList> groups;
    for (const auto& recording : recordings) {
        QStringList names;
        for (const auto& narrator : recording.toMap().value("narrators").toList()) {
            const auto name = narrator.toMap().value("name").toString().simplified();
            if (!name.isEmpty())
                names.append(name);
        }
        if (!names.isEmpty() && !groups.contains(names))
            groups.append(names);
    }
    return groups;
}

// The worker supplies listing titles and categories. Require the complete
// catalogue title and author, and accept only audio release
// descriptors or a narration credit after them. This prevents a longer title
// (for example a sequel or an upload containing a second work) from matching.
bool workEvidence(const TorrentResult& result, const QString& title, const QString& author,
                  const QList<QStringList>& known, QStringList& narrators, bool* sure = nullptr)
{
    // Strip a single uploader tag only after explicit audio evidence. Never
    // trim numeric volume markers, episode ranges or sample/format labels.
    static const QRegularExpression tag(QStringLiteral(
        R"(\s*\[(?!sample|preview|bonus|epub|pdf|aax|part|abridged|unabridged|audiobook|audio|collection)[a-z]{4,24}\]\s*$)"),
        QRegularExpression::CaseInsensitiveOption);
    QString raw = result.title;
    if (BookTorrentRanker::isAudiobook(result) || !BookTorrentRanker::guessAudioFormat(raw).isEmpty())
        raw.remove(tag);
    QString listing = normalized(raw);
    if (listing.startsWith(title + QStringLiteral(" a novel ")))
        listing.remove(title.size(), 8);
    if (listing.startsWith(title + QStringLiteral(" audiobook by ") + author))
        listing = title + QStringLiteral(" by ") + listing.mid(title.size() + 14) + QStringLiteral(" audiobook");
    const QStringList prefixes{
        title + QStringLiteral(" by ") + author,
        title + QStringLiteral(" ") + author,
        author + QStringLiteral(" ") + title
    };
    const auto prefix = std::find_if(prefixes.cbegin(), prefixes.cend(), [&](const auto& value) {
        return listing == value || listing.startsWith(value + QLatin1Char(' '));
    });
    QString remainder;
    if (prefix != prefixes.cend()) {
        remainder = listing.mid(prefix->size());
    } else {
        // Some releases put their audio descriptors before the author credit.
        // Keep *all* intervening words for the same strict check below.
        const QString end = QStringLiteral(" ") + author;
        if (!listing.startsWith(title + QLatin1Char(' ')) || !listing.endsWith(end))
            return false;
        remainder = listing.mid(title.size(), listing.size() - title.size() - end.size()).trimmed();
        if (remainder.endsWith(QStringLiteral(" by")))
            remainder.chop(3);
    }
    const auto category = normalized(result.category);
    if (result.sourceKey == QStringLiteral("piratebay") && !result.categoryId.isEmpty()
        && !result.categoryId.startsWith(QLatin1Char('1')))
        return false;
    if (category == QStringLiteral("movies") || category == QStringLiteral("tv")
        || category == QStringLiteral("documentaries"))
        return false;
    const bool audiobookCategory = (result.sourceKey == QStringLiteral("piratebay")
        && result.categoryId == QStringLiteral("102")) || category == QStringLiteral("audiobooks");
    TorrentResult releaseEvidence;
    releaseEvidence.title = remainder;
    static const QRegularExpression audioLabel(QStringLiteral(R"(\b(?:unabridged|abridged|graphic ?audio)\b)"));
    if (!audiobookCategory && !audioLabel.match(remainder).hasMatch()
        && !BookTorrentRanker::isAudiobook(releaseEvidence)
        && BookTorrentRanker::guessAudioFormat(remainder).isEmpty())
        return false;

    static const QRegularExpression audioDetails(QStringLiteral(
        R"(\b(?:graphic ?audio|chapteri[sz]ed|audible|dramatized audio|macmillan audio(?: 19\d\d| 20\d\d)?|(?:cbr |vbr )?\d{2,3} ?k(?:bps?)?|audio books?|audiobooks?|m4b|mp3|m4a|flac|ogg|opus|aac|wav|unabridged|abridged|english|stereo|mono|\d{2,3} ?kbps)\b)"));
    remainder = remainder.remove(audioDetails).simplified();
    if (remainder.isEmpty())
        return true;
    // Real listings add a year, a genre and the uploader's tag after the
    // credit ("A Game of Thrones George R R Martin 2003 miok Audiobook
    // Fantasy"). Audio evidence is already proven above, so drop years and
    // genre words and accept one leftover tag word that isn't a number or a
    // pack/sample/volume marker.
    static const QRegularExpression releaseNoise(QStringLiteral(
        R"(\b(?:(?:19|20)\d\d|fantasy|sci ?fi|science fiction|fiction|non ?fiction|thriller|mystery|horror|romance|history|biography|classics?|literature)\b)"));
    static const QRegularExpression tagWord(QStringLiteral(R"(^\p{L}[\p{L}\p{N}]{1,23}$)"));
    static const QRegularExpression packWord(QStringLiteral(
        R"(^(?:another|anthology|bonus|books?|bundle|collection|complete|edition|franchise|movie|novel|omnibus|part|preview|sample|series|stor(?:y|ies)|trailer|video|vol|volumes?|returns?|sequel|prequel)$)"));
    const QString quiet = QString(remainder).remove(releaseNoise).simplified();
    if (quiet.isEmpty() || (tagWord.match(quiet).hasMatch() && !packWord.match(quiet).hasMatch())) {
        // Right after the title it may be a sequel's name: "Frank Herbert - Dune Messiah".
        if (sure && !quiet.isEmpty())
            *sure = listing.startsWith(title + QStringLiteral(" by ") + author) || listing.startsWith(title + QLatin1Char(' ') + author);
        return true;
    }

    static const QRegularExpression credit(QStringLiteral(R"(^(?:narrated by|read by|narrator) )"));
    const bool explicitCredit = credit.match(remainder).hasMatch() || remainder.endsWith(QStringLiteral(" narrator"));
    if (remainder.endsWith(QStringLiteral(" narrator")))
        remainder.chop(9);
    remainder.remove(credit);
    for (const auto& names : known) {
        if (remainder == normalized(names.join(QStringLiteral(" ")))
            || remainder == normalized(names.join(QStringLiteral(" and ")))) {
            narrators = names;
            return true;
        }
    }
    // Unknown explicit credits stay in the original listing title. Never
    // attach catalogue narrator metadata to an unproven version.
    static const QRegularExpression nameLike(QStringLiteral(R"(^[\p{L}\p{M} ]{2,100}$)"));
    static const QRegularExpression nonCredit(QStringLiteral(
        R"(\b(?:another|anthology|bonus|books?|bundle|collection|complete|edition|franchise|movie|novel|omnibus|part|preview|sample|series|stor(?:y|ies)|trailer|video|vol|volumes?)\b)"));
    return explicitCredit && nameLike.match(remainder).hasMatch()
        && !nonCredit.match(remainder).hasMatch();
}

// A likely name that proves less: only the author's surname, or a narrator nobody knows ("Nabokov_Lolita_
// Jeremy_Irons_MP3"). Good enough for Read Along, which listens before it believes, and to pick by hand.
bool likelyEvidence(const TorrentResult& result, const QString& title, const QString& author)
{
    if (result.sourceKey == QStringLiteral("piratebay") ? result.categoryId != QStringLiteral("102")
            : normalized(result.category) != QStringLiteral("audiobooks") && !BookTorrentRanker::isAudiobook(result)
                && BookTorrentRanker::guessAudioFormat(result.title).isEmpty())
        return false;
    static const QRegularExpression article(QStringLiteral("^(?:the|an?) "));
    const auto words = author.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (words.isEmpty() || words.last().size() < 3)
        return false;
    // The author's names, in any order and with the initials run together, before or after the title.
    QString initials;
    QStringList names;
    for (const auto& word : words) {
        if (word.size() == 1) initials += word;
        names.append(QRegularExpression::escape(word));
    }
    if (initials.size() > 1) names.append(initials);
    const QString by = QStringLiteral("(?:(?:%1|s) )*").arg(names.join(QLatin1Char('|')));
    const QString book = QRegularExpression::escape(QString(title).remove(article));
    const QRegularExpression shape(QStringLiteral("^(?:%1(?:the |an? )?%2 (?:(?:unabridged|audio ?books?|mp3|m4b|m4a|flac) )*(?:by )?%1)(.*)$").arg(by, book));
    const QString listing = normalized(result.title) + QLatin1Char(' ');
    const auto match = shape.match(listing);
    if (!match.hasMatch() || !(QLatin1Char(' ') + listing).contains(QLatin1Char(' ') + words.last() + QLatin1Char(' ')))
        return false;
    static const QRegularExpression details(QStringLiteral(
        R"(\b(?:audio ?books?|audio|read|narrated|by|with|and|kbps|(?:cbr |vbr )?\d{2,3} ?k(?:bps?)?|mp[34]|m4[ab]|flac|ogg|opus|aac|wav|unabridged|english|stereo|mono|(?:19|20)\d\d)\b)"));
    static const QRegularExpression other(QStringLiteral(
        R"(\b(?:\d+|epub|mobi|azw3?|pdf|ebooks?|excerpts?|another|anthology|bonus|books?|bundle|collection|complete|edition|franchise|movie|omnibus|part|preview|saga|sample|series|stor(?:y|ies)|trailer|trilogy|video|vol|volumes?|returns?|sequel|prequel)\b)"));
    const auto rest = match.captured(1).remove(details).simplified();
    return !other.match(rest).hasMatch() && rest.split(QLatin1Char(' '), Qt::SkipEmptyParts).size() <= 4;
}

QVariantList buildRows(const QVariantMap& work, const QString& pairKey,
                       const QList<TorrentResult>& results)
{
    const auto title = work.value("title").toString();
    const auto author = workAuthor(work);
    const auto normalizedTitle = normalized(title);
    const auto normalizedAuthor = normalized(author);
    // Strip only a confirmed series/number label. The actual book title
    // and author must still match and ranges are never single-book results.
    const QString series = normalized(work.value("seriesName").toString());
    const int volume = work.value("volume").toString().toInt();
    const QRegularExpression label(series.isEmpty() || volume <= 0 ? QStringLiteral("(?!)")
        : QStringLiteral(R"(\b%1\s+(?:book|vol|volume)\s+0*%2\b)").arg(QRegularExpression::escape(series)).arg(volume));
    const auto known = knownNarrations(work.value("recordings").toList());
    // "(The Stormlight Archive #1)", "(Dune, Book 1)". A search site may cut the last bracket off.
    static const QRegularExpression inSeries(QStringLiteral(
        R"([(\[]\s*\p{L}[^()\[\]#]*(?:#|,?\s(?:book|vol\.?|volume)\s)\s*0*(\d+)\s*(?:[)\]]|$))"),
        QRegularExpression::CaseInsensitiveOption);

    const bool unified = work.value("unified").toBool();
    static const QRegularExpression packLabel(QStringLiteral(
        R"(\b(?:collection|complete series|series|anthology|box set|books|audio ?book set|trilogy|omnibus)\b)"));
    static const QRegularExpression volumeCredit(QStringLiteral(
        R"(\b(?:book|vol|volume|part) (?:[0-9]+|[ivxlcdm]+|one|two|three|four|five) of (?:the )?\p{L})"));
    static const QRegularExpression audioLabel(QStringLiteral(
        R"(\b(?:audio ?books?|mp3|m4b|m4a|flac|unabridged|read by)\b)"));
    QList<TorrentResult> ordered = results;
    std::stable_sort(ordered.begin(), ordered.end(), [](const auto& a, const auto& b) {
        return a.seeders > b.seeders;
    });
    QSet<QString> seen;
    QVariantList rows;
    for (auto result : ordered) {
        const QString printed = result.title;
        const auto place = inSeries.match(printed);
        if (unified && place.hasMatch() && (volume <= 0 || place.captured(1).toInt() == volume))
            result.title.remove(place.capturedStart(), place.capturedLength());
        const auto hash = canonicalizeInfoHash(result.infoHash);
        if (hash.isEmpty() || seen.contains(hash))
            continue;
        const QString listing = normalized(result.title);
        const bool pack = BookTorrentRanker::looksLikeBundle(result.title)
            || packLabel.match(listing).hasMatch();
        QStringList narrators;
        bool fromPack = false, sure = true;
        if (!workEvidence(result, normalizedTitle, normalizedAuthor, known, narrators, &sure)) {
            auto candidate = result;
            candidate.title = listing;
            const auto match = label.match(listing);
            if (match.hasMatch())
                candidate.title.remove(match.capturedStart(), match.capturedLength());
            if (!match.hasMatch() || !workEvidence(candidate, normalizedTitle, normalizedAuthor, known, narrators)) {
                // A pack is only a candidate. The transport must find a unique
                // title in its manifest before any audio file gets priority.
                const QString padded = QStringLiteral(" ") + listing + QStringLiteral(" ");
                const auto mentions = [&](const QString& name) {
                    return !name.isEmpty() && padded.contains(QStringLiteral(" ") + name + QStringLiteral(" "));
                };
                if (unified && !pack && likelyEvidence(result, normalizedTitle, normalizedAuthor)) {
                    sure = false;
                    narrators.clear();
                } else if (!unified || !pack || volumeCredit.match(listing).hasMatch()
                    || !mentions(normalizedAuthor)
                    || !(mentions(normalizedTitle) || mentions(series))
                    || (!audioLabel.match(listing).hasMatch() && normalized(result.category) != QStringLiteral("audiobooks")
                        && !(result.sourceKey == "piratebay" && result.categoryId == "102"))
                    || (result.sourceKey == "piratebay" && !result.categoryId.isEmpty() && result.categoryId != "102"))
                    continue;
                else {
                    fromPack = true;
                    narrators.clear();
                }
            }
        }

        const auto format = BookTorrentRanker::guessAudioFormat(result.title).toUpper();
        // AAX is not supported by the native audiobook torrent file picker.
        if (format == QStringLiteral("AAX"))
            continue;
        seen.insert(hash);

        const QVariantMap request{
            {"sourceKind", QStringLiteral("tankorent")},
            {"selectFromPack", fromPack},
            {"unsure", !sure},
            {"sourceRef", result.sourceKey + QLatin1Char(':') + hash},
            {"pairKey", pairKey},
            {"recordingKey", pairKey + QStringLiteral("#src:") + hash},
            {"workId", work.value("id")},
            {"title", title},
            {"author", author},
            {"infoHash", hash},
            {"trackers", BookTorrentMagnet::trackersOf(result.magnetUri)},
            {"narrators", narrators},
            {"format", format}
        };
        rows.append(QVariantMap{
            {"title", printed},
            {"author", author},
            {"narrators", narrators},
            {"format", format},
            {"size", humanSize(result.sizeBytes)},
            {"sourceLabel", QStringLiteral("Tankorent")},
            {"seeders", result.seeders},
            {"detailsUrl", result.detailsUrl},
            {"unresolved", true},
            {"reason", AudiobookTorrents::tr("Edition unconfirmed")},
            {"request", request}
        });
    }
    std::stable_partition(rows.begin(), rows.end(), [](const QVariant& row) {
        return !row.toMap().value("request").toMap().value("unsure").toBool();
    });
    std::stable_partition(rows.begin(), rows.end(), [](const QVariant& row) {
        return !row.toMap().value("request").toMap().value("selectFromPack").toBool();
    });
    return rows;
}
}

AudiobookTorrents::AudiobookTorrents(QNetworkAccessManager* searchNam, QObject* parent)
    : QObject(parent), m_search(new TankorentSearchService(searchNam, this))
{
    wire();
}

AudiobookTorrents::AudiobookTorrents(TankorentSearchService* search, QObject* parent)
    : QObject(parent), m_search(search)
{
    if (m_search)
        m_search->setParent(this);
    wire();
}

void AudiobookTorrents::wire()
{
    connect(m_search, &TankorentSearchService::resultsReady, this, &AudiobookTorrents::onIndexerResults);
    connect(m_search, &TankorentSearchService::searchFinished, this, &AudiobookTorrents::onSearchDone);
    connect(m_search, &TankorentSearchService::indexerError, this, [this](const QString& handle) {
        if (handle == m_handle)
            m_indexerFailed = true;
    });
}

bool AudiobookTorrents::isEligible(const QVariantMap& work) const
{
    const auto series = work.value("series");
    const auto recordings = work.value("recordings");
    const auto title = work.value("title").toString();
    return !work.value("id").toString().trimmed().isEmpty()
        && !normalized(title).isEmpty() && !workAuthor(work).isEmpty()
        && series.metaType().id() == QMetaType::QVariantList && series.toList().isEmpty()
        && recordings.metaType().id() == QMetaType::QVariantList && !recordings.toList().isEmpty()
        && !work.value("bundle").toBool() && !BookTorrentRanker::looksLikeBundle(title)
        && !work.value("franchise").toBool() && work.value("franchise").toMap().isEmpty()
        && work.value("franchiseId").toString().trimmed().isEmpty()
        && work.value("franchises").toList().isEmpty();
}

void AudiobookTorrents::search(const QString& token, const QVariantMap& work,
                               const QString& recordingId, const QString& pairKey)
{
    if (token.isEmpty())
        return;
    cancel(m_token);
    const auto workId = work.value("id").toString();
    const auto recordings = work.value("recordings").toList();
    const auto targetCount = std::count_if(recordings.cbegin(), recordings.cend(), [&](const auto& value) {
        const auto recording = value.toMap();
        return recording.value("id").toString() == recordingId
            && recording.value("workId").toString() == workId && !recording.value("bundle").toBool();
    });
    if (!m_search || !isEligible(work) || recordingId.trimmed().isEmpty()
        || targetCount != 1 || pairKey.trimmed().isEmpty()) {
        emit searchFinished(token, {}, tr("Tankorent requires a standalone audiobook."));
        return;
    }

    start(token, work, pairKey);
}

void AudiobookTorrents::searchBook(const QString& token, const QString& title, const QString& author,
                                    const QString& pairKey, const QVariantMap& context)
{
    if (token.isEmpty())
        return;
    cancel(m_token);
    if (normalized(title).isEmpty() || normalized(author).isEmpty() || pairKey.trimmed().isEmpty()
        || BookTorrentRanker::looksLikeBundle(title)) {
        emit searchFinished(token, {}, tr("Choose a single book with an author."));
        return;
    }
    start(token, {{"unified", true}, {"id", context.value("workId")}, {"title", title.trimmed()},
                  {"seriesName", context.value("seriesName")}, {"volume", context.value("volume")},
                  {"authors", QVariantList{QVariantMap{{"name", author.trimmed()}}}}}, pairKey);
}

void AudiobookTorrents::start(const QString& token, const QVariantMap& work, const QString& pairKey)
{
    m_token = token;
    m_work = work;
    m_pairKey = pairKey;
    // Sites want every word: "J. R. R. Tolkien" would miss "JRR Tolkien". The names are checked afterwards.
    const auto author = workAuthor(work);
    m_handle = m_search->startSearch(QStringLiteral("audiobooks"), QStringLiteral("all"), work.value("title").toString() + QLatin1Char(' ')
        + (work.value("unified").toBool() ? author.section(QLatin1Char(','), 0, 0).section(QLatin1Char(' '), -1) : author), 30);
    if (m_handle.isEmpty()) {
        cancel(token);
        emit searchFinished(token, {}, tr("No Tankorent audiobook indexers are enabled."));
    }
}

void AudiobookTorrents::cancel(const QString& token)
{
    if (token.isEmpty() || m_token != token)
        return;
    auto handle = std::exchange(m_handle, QString());
    m_token.clear();
    m_work.clear();
    m_pairKey.clear();
    m_accum.clear();
    m_receivedResults = false;
    m_indexerFailed = false;
    if (!handle.isEmpty())
        m_search->cancelSearch(handle);
}

void AudiobookTorrents::onIndexerResults(const QString& handle, const QList<TorrentResult>& results)
{
    if (handle != m_handle)
        return;
    m_receivedResults = true;
    m_accum += results;
    if (!results.isEmpty())
        emit searchProgress(m_token, buildRows(m_work, m_pairKey, m_accum));
}

void AudiobookTorrents::onSearchDone(const QString& handle)
{
    if (handle != m_handle)
        return;
    const auto token = m_token;
    const auto rows = buildRows(m_work, m_pairKey, m_accum);
    QString error;
    if (!m_receivedResults)
        error = tr("Tankorent search is unavailable.");
    else if (rows.isEmpty() && m_indexerFailed)
        error = tr("Some Tankorent audiobook sources could not be reached.");
    m_handle.clear();
    cancel(token);
    emit searchFinished(token, rows, error);
}
