#include "BiblioMatching.h"
#include "MediaTitleNormalization.h"

#include <QJsonArray>
#include <QUrlQuery>

namespace BiblioMatching {
namespace {
QString fold(QString s)
{
    static const QRegularExpression marks(R"(\p{M}+)");
    return s.normalized(QString::NormalizationForm_D).remove(marks).toCaseFolded();
}

QString key(QString s)
{
    static const QRegularExpression punctuation(R"([^\p{L}\p{N}]+)");
    return fold(s).replace(punctuation, " ").simplified();
}

QString titleKey(QString s)
{
    static const QRegularExpression article(R"(^the\s+)", QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tie(R"(\s*\((?:television|movie) tie-in\)$)", QRegularExpression::CaseInsensitiveOption);
    // Keep word boundaries (e.g. "Now Here" vs "Nowhere"), but fold apostrophes.
    static const QRegularExpression apostrophes(QStringLiteral("[’']"));
    return key(s.trimmed().remove(article).remove(tie).remove(apostrophes));
}

QStringList credits(const QStringList &authors)
{
    static const QRegularExpression separator(R"(\s+(?:&|and)\s+)", QRegularExpression::CaseInsensitiveOption);
    QStringList result;
    for (const auto &line : authors) {
        for (auto name : line.split(separator, Qt::SkipEmptyParts)) {
            if (name.count(',') == 1)
                name = name.section(',', 1) + " " + name.section(',', 0, 0);
            auto id = MediaTitleNormalization::bookAuthorIdentityKey(fold(name));
            if (!id.isEmpty())
                result.append(id);
        }
    }
    return result;
}

// Every listed book author must be accounted for. An audio edition may credit more.
bool sameAuthors(const Work &a, const Work &b)
{
    auto expected = credits(a.authors);
    auto actual = credits(b.authors);
    for (const auto &id : expected)
        if (!actual.contains(id))
            return false;
    return !expected.isEmpty();
}

bool variant(const Work &a, const Work &b)
{
    const auto authors = credits(a.authors);
    if (authors.size() != 1)
        return false;
    const auto left = authors.first().split(' ');
    for (const auto &name : credits(b.authors)) {
        const auto right = name.split(' ');
        if (qMin(left.size(), right.size()) != 2 || left.last() != right.last())
            continue;
        if (left.first() == right.first() ||
            (qMin(left.first().size(), right.first().size()) == 1 && left.first().front() == right.first().front()))
            return true;
    }
    return false;
}

QSet<QString> terms(const QString &text)
{
    static const QRegularExpression word(R"(\p{L}{5,})");
    static const QSet<QString> ignore = {"author","novel","series","books","times","edition","bestselling",
                                         "bestseller","story","world","first","years"};
    auto it = word.globalMatch(fold(text));
    QSet<QString> result;
    while (it.hasNext())
        result.insert(it.next().captured());
    return result.subtract(ignore);
}

bool overlap(const Work &a, const Work &b)
{
    for (const auto &x : a.descriptions) {
        const auto left = terms(x);
        if (left.size() < 10)
            continue;
        for (const auto &y : b.descriptions) {
            const auto right = terms(y);
            const auto common = (left & right).size();
            if (right.size() >= 10 && common >= 5 && common >= .15 * (left.size() + right.size() - common))
                return true;
        }
    }
    return false;
}

QString seriesKey(QString name)
{
    static const QRegularExpression suffix(R"( (series|trilogy)$)");
    return titleKey(name.toCaseFolded().remove(suffix));
}

QString extractSeries(QString title, QList<Series> &series)
{
    static const QRegularExpression numbered(
        R"(^(?:(.+?)\s*\(([^()]+)|([^:]+)),\s*book\s+(one|two|three|\d+)(?:\)|:\s*(.+))$)",
        QRegularExpression::CaseInsensitiveOption);
    auto m = numbered.match(title);
    if (!m.hasMatch() || m.captured(1).isEmpty() == m.captured(5).isEmpty())
        return title;
    static const QStringList numbers = {"one","two","three"};
    auto pos = m.captured(4).toLower();
    auto n = numbers.indexOf(pos);
    series.append({m.captured(2) + m.captured(3), n < 0 ? pos : QString::number(n + 1)});
    return m.captured(1) + m.captured(5);
}

QJsonValue claim(QJsonValue statement)
{
    return statement["rank"] == "deprecated" ? QJsonValue() : statement["mainsnak"]["datavalue"]["value"];
}

QString label(const QJsonObject &entities, QString id)
{
    return entities[id]["labels"]["en"]["value"].toString();
}
} // namespace

Match compare(const Work &book, const Work &audio)
{
    auto a = book.series, b = audio.series;
    const auto left = titleKey(extractSeries(book.title, a));
    const auto right = titleKey(extractSeries(audio.title, b));
    if (left.isEmpty() || right.isEmpty())
        return Match::None;
    bool position = false;
    for (const auto &x : a) {
        for (const auto &y : b) {
            if (seriesKey(x.name).isEmpty() || seriesKey(x.name) != seriesKey(y.name)
                || x.position.isEmpty() || y.position.isEmpty())
                continue;
            if (x.position != y.position)
                return Match::None;
            position = true;
        }
    }
    if (!position && (a.size() != book.series.size() || b.size() != audio.series.size())
        && key(book.title) != key(audio.title))
        return Match::None;
    if (left != right) {
        static const QRegularExpression derivative(
            R"(\b(part|volume|book \d+|collection|companion|adaptation|dramatized|abridged|omnibus|bundle|boxed set|study guide)\b)",
            QRegularExpression::CaseInsensitiveOption);
        if (!sameAuthors(book, audio) || derivative.match(book.title + " " + audio.title).hasMatch())
            return Match::None;
        for (const auto &alias : book.aliases)
            if (titleKey(alias) == right)
                return Match::Alias;
        for (const auto &alias : audio.aliases)
            if (titleKey(alias) == left)
                return Match::Alias;
        return Match::None;
    }
    if (sameAuthors(book, audio))
        return position ? Match::SeriesPosition : Match::TitleAuthor;
    return variant(book, audio) && overlap(book, audio) ? Match::Description : Match::None;
}

QUrl googleSearch(const Work &book)
{
    QUrl url("https://www.googleapis.com/books/v1/volumes");
    QUrlQuery query;
    QString term = "intitle:\"" + book.title + "\"";
    if (!book.authors.isEmpty())
        term += " inauthor:\"" + book.authors.first() + "\"";
    query.addQueryItem("q", term);
    query.addQueryItem("maxResults", "5");
    query.addQueryItem("fields", "totalItems,items(id,volumeInfo(title,subtitle,authors,description,industryIdentifiers,language))");
    url.setQuery(query);
    return url;
}

QUrl wikidataSearch(const Work &book)
{
    QUrl url("https://www.wikidata.org/w/api.php");
    url.setQuery(QUrlQuery({{"action","wbsearchentities"},{"search",book.title},{"language","en"},
                            {"format","json"},{"limit","5"}}));
    return url;
}

int addGoogleBooks(Work &book, const QJsonObject &response)
{
    int accepted = 0;
    for (QJsonValue item : response["items"].toArray()) {
        auto info = item["volumeInfo"];
        Work candidate;
        candidate.title = info["title"].toString();
        for (QJsonValue author : info["authors"].toArray())
            candidate.authors.append(author.toString());
        auto full = candidate.title + ": " + info["subtitle"].toString();
        if (!sameAuthors(book, candidate) || titleKey(book.title).isEmpty()
            || (titleKey(book.title) != titleKey(candidate.title) && titleKey(book.title) != titleKey(full)))
            continue;
        auto text = info["description"].toString();
        if (!text.isEmpty() && !book.descriptions.contains(text))
            book.descriptions.append(text);
        if (!candidate.title.isEmpty() && titleKey(full) == titleKey(book.title) && !info["subtitle"].toString().isEmpty())
            book.aliases.append(candidate.title);
        ++accepted;
    }
    return accepted;
}

int addWikidata(Work &work, const QJsonObject &search, const QJsonObject &entities)
{
    int accepted = 0;
    for (QJsonValue hit : search["search"].toArray()) {
        const auto id = hit["id"].toString();
        const auto entity = entities[id];
        const auto claims = entity["claims"];
        Work candidate;
        candidate.title = label(entities, id);
        for (QJsonValue author : claims["P50"].toArray())
            candidate.authors.append(label(entities, claim(author)["id"].toString()));
        bool linked = false;
        for (QJsonValue ol : claims["P648"].toArray())
            linked |= !work.openLibraryWork.isEmpty() && claim(ol).toString() == work.openLibraryWork;
        if (!linked && (titleKey(candidate.title).isEmpty() || titleKey(candidate.title) != titleKey(work.title)
                        || !sameAuthors(work, candidate)))
            continue;
        if (linked && work.authors.isEmpty())
            work.authors = candidate.authors;
        work.aliases.append(candidate.title);
        for (QJsonValue alias : entity["aliases"]["en"].toArray())
            work.aliases.append(alias["value"].toString());
        for (QJsonValue s : claims["P179"].toArray()) {
            auto name = label(entities, claim(s)["id"].toString());
            auto pos = s["qualifiers"]["P1545"][0]["datavalue"]["value"].toString();
            if (!name.isEmpty() && !pos.isEmpty())
                work.series.append({name, pos});
        }
        ++accepted;
    }
    return accepted;
}
} // namespace BiblioMatching
