#include "TankorentSite.h"

#include "TankorentHtml.h"

#include <QMap>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>

#include <climits>
#include <utility>
#include <QStandardPaths>
#include <QTimeZone>
#include <QUrlQuery>
#include <QXmlStreamReader>

namespace {
constexpr int kMaxTitleLength = 512;
constexpr int kMaxRows = 300;

QStringList stringList(const QJsonValue &value)
{
    QStringList out;
    for (const QJsonValue &item : value.toArray())
        if (item.isString() && !item.toString().isEmpty())
            out.append(item.toString());
    return out;
}

bool fail(QString *error, const QString &message)
{
    if (error)
        *error = message;
    return false;
}

// JSON value -> text, the way the checker sees it (numbers stay whole).
QString jsonText(const QJsonValue &value)
{
    switch (value.type()) {
    case QJsonValue::String: return value.toString();
    case QJsonValue::Double: {
        const double d = value.toDouble();
        if (d == static_cast<double>(static_cast<qint64>(d)))
            return QString::number(static_cast<qint64>(d));
        return QString::number(d, 'g', 17);
    }
    case QJsonValue::Bool: return value.toBool() ? QStringLiteral("true") : QStringLiteral("false");
    default: return {};
    }
}

QJsonValue dotPath(const QJsonValue &root, const QString &path)
{
    if (path.isEmpty() || path == QLatin1String("."))
        return root;
    QJsonValue cur = root;
    for (const QString &part : path.split(QLatin1Char('.'))) {
        if (cur.isArray()) {
            bool ok = false;
            const int index = part.toInt(&ok);
            const QJsonArray array = cur.toArray();
            if (!ok || index < 0 || index >= array.size())
                return {};
            cur = array.at(index);
        } else if (cur.isObject()) {
            cur = cur.toObject().value(part);
        } else {
            return {};
        }
    }
    return cur;
}

bool allZero(const QString &hash)
{
    for (const QChar c : hash)
        if (c != QLatin1Char('0'))
            return false;
    return !hash.isEmpty();
}

QString hashFromMagnet(const QString &magnet)
{
    static const QRegularExpression re(QStringLiteral("urn:btih:([a-fA-F0-9]{40})"));
    const auto match = re.match(magnet);
    return match.hasMatch() ? match.captured(1).toLower() : QString();
}

// One row's raw field values, keyed by field name.
using RawRow = QHash<QString, QString>;

TorrentResult buildResult(const TankorentSite &site, const RawRow &raw,
                          const QUrl &baseUrl, bool *keep)
{
    *keep = false;
    TorrentResult result;
    auto valueOf = [&](const QString &name) -> QString {
        const auto field = site.fields.find(name);
        if (field == site.fields.end())
            return {};
        const QString text = raw.value(name).trimmed();
        if (field->parse == QLatin1String("url")) {
            if (text.isEmpty())
                return {};
            const QUrl url = baseUrl.resolved(QUrl(text));
            return site.hostAllowed(url) ? url.toString() : QString();
        }
        if (field->parse == QLatin1String("magnet"))
            return text.startsWith(QLatin1String("magnet:?"), Qt::CaseInsensitive) ? text : QString();
        return text;
    };

    result.title = valueOf(QStringLiteral("title")).simplified().left(kMaxTitleLength);
    if (result.title.isEmpty())
        return result;

    result.magnetUri = valueOf(QStringLiteral("magnet"));
    QString hash = canonicalizeInfoHash(valueOf(QStringLiteral("infoHash")));
    if (hash.isEmpty() && !result.magnetUri.isEmpty())
        hash = hashFromMagnet(result.magnetUri);
    if (allZero(hash))
        return result;                       // Pirate Bay's fake row
    const QString details = valueOf(QStringLiteral("detailsUrl"));
    if (hash.isEmpty()) {
        // A site whose hash lives on the detail page keeps the row; the resolve
        // stage fetches it for the one result picked.
        if (!site.resolve.present || details.isEmpty())
            return result;
    } else {
        result.infoHash = hash;
        if (result.magnetUri.isEmpty())
            result.magnetUri = buildMagnet(hash, result.title);
        if (result.magnetUri.isEmpty())
            return result;
    }

    result.sizeBytes = TankorentSiteParse::size(valueOf(QStringLiteral("size")));
    result.seeders = static_cast<int>(qBound<qint64>(0, TankorentSiteParse::count(valueOf(QStringLiteral("seeders"))), qint64(INT_MAX)));
    result.leechers = static_cast<int>(qBound<qint64>(0, TankorentSiteParse::count(valueOf(QStringLiteral("leechers"))), qint64(INT_MAX)));
    result.publishDate = TankorentSiteParse::date(valueOf(QStringLiteral("published")));
    result.detailsUrl = details;
    if (site.links == QLatin1String("direct")) {
        for (const auto &name : {QStringLiteral("author"), QStringLiteral("year"), QStringLiteral("language"),
                                 QStringLiteral("format"), QStringLiteral("fileName"),
                                 QStringLiteral("series"), QStringLiteral("publisher")}) {
            const QString value = valueOf(name).simplified();
            if (!value.isEmpty())
                result.facts.insert(name, value.left(kMaxTitleLength));
        }
    }
    result.sourceKey = site.id;
    result.sourceName = site.name;

    const QString cat = valueOf(QStringLiteral("category"));
    result.categoryId = cat;
    const QString kind = site.categoryKind.value(cat);
    result.category = kind.isEmpty() ? cat : kind;
    if (kind == QLatin1String("adult"))
        return result;                       // adult is hidden by default

    const QString lowerTitle = result.title.toLower();
    for (const QString &word : site.rejectWords)
        if (lowerTitle.contains(word.toLower()))
            return result;
    for (const QString &ext : site.rejectExtensions)
        if (lowerTitle.endsWith(ext.toLower()))
            return result;

    *keep = true;
    return result;
}

QList<RawRow> jsonRows(const TankorentSite &site, const QByteArray &payload, QString *error)
{
    QJsonParseError parseError{};
    const QJsonDocument doc = QJsonDocument::fromJson(payload, &parseError);
    if (parseError.error != QJsonParseError::NoError) {
        if (error) *error = QStringLiteral("page_changed: response is not JSON");
        return {};
    }
    const QJsonValue root = doc.isArray() ? QJsonValue(doc.array()) : QJsonValue(doc.object());
    const QJsonValue rows = dotPath(root, site.rows);
    if (!rows.isArray()) {
        if (error) *error = QStringLiteral("page_changed: rows not found");
        return {};
    }
    QList<RawRow> out;
    for (const QJsonValue &row : rows.toArray()) {
        RawRow raw;
        for (auto it = site.fields.cbegin(); it != site.fields.cend(); ++it)
            raw.insert(it.key(), jsonText(dotPath(row, it->from)));
        out.append(raw);
    }
    return out;
}

QList<RawRow> rssRows(const TankorentSite &site, const QByteArray &payload, QString *error)
{
    QXmlStreamReader xml(payload);
    QList<RawRow> out;
    bool inRow = false;
    QHash<QString, QString> text;                       // qualified name -> text
    QHash<QString, QXmlStreamAttributes> attrs;
    QString current;
    QString currentText;
    while (!xml.atEnd()) {
        xml.readNext();
        if (xml.isStartElement()) {
            const QString name = xml.qualifiedName().toString();
            if (!inRow && name == site.rows) {
                inRow = true;
                text.clear();
                attrs.clear();
            } else if (inRow) {
                current = name;
                currentText.clear();
                attrs.insert(name, xml.attributes());
            }
        } else if (xml.isCharacters() && inRow && !current.isEmpty()) {
            currentText += xml.text();
        } else if (xml.isEndElement()) {
            const QString name = xml.qualifiedName().toString();
            if (inRow && name == site.rows) {
                RawRow raw;
                for (auto it = site.fields.cbegin(); it != site.fields.cend(); ++it) {
                    if (!it->attr.isEmpty())
                        raw.insert(it.key(), attrs.value(it->from).value(it->attr).toString());
                    else
                        raw.insert(it.key(), text.value(it->from));
                }
                out.append(raw);
                inRow = false;
            } else if (inRow && name == current) {
                text.insert(current, currentText);
                current.clear();
            }
        }
    }
    if (xml.hasError() && out.isEmpty() && error)
        *error = QStringLiteral("page_changed: response is not RSS");
    return out;
}

QList<RawRow> htmlRows(const QHash<QString, TankorentSiteField> &fields, const QString &rowsSelector,
                       const QByteArray &payload, QString *error)
{
    TankorentHtml html(payload);
    QList<RawRow> out;
    if (!html.ok()) {
        if (error) *error = QStringLiteral("page_changed: response is not HTML");
        return out;
    }
    const QList<TankorentHtml::Node> rows = rowsSelector.isEmpty()
        ? QList<TankorentHtml::Node>{nullptr} : html.select(rowsSelector);
    for (TankorentHtml::Node row : rows) {
        RawRow raw;
        for (auto it = fields.cbegin(); it != fields.cend(); ++it)
            raw.insert(it.key(), html.value(row, it.value()));
        out.append(raw);
    }
    if (out.isEmpty() && error)
        *error = QStringLiteral("page_changed: rows not found");
    return out;
}

bool readFields(const QJsonObject &fields, QHash<QString, TankorentSiteField> &out, QString *error)
{
    static const QStringList parsers{QString(), QStringLiteral("size"), QStringLiteral("count"),
                                     QStringLiteral("date"), QStringLiteral("flag"),
                                     QStringLiteral("magnet"), QStringLiteral("url"),
                                     QStringLiteral("credits")};
    for (auto it = fields.begin(); it != fields.end(); ++it) {
        const QJsonObject f = it.value().toObject();
        TankorentSiteField field{f.value(QStringLiteral("from")).toString(),
                                 f.value(QStringLiteral("attr")).toString(),
                                 f.value(QStringLiteral("parse")).toString(),
                                 f.value(QStringLiteral("label")).toString(),
                                 f.value(QStringLiteral("all")).toBool(false)};
        if (!parsers.contains(field.parse))
            return fail(error, QStringLiteral("unknown parser %1").arg(field.parse));
        out.insert(it.key(), field);
    }
    return true;
}
} // namespace

bool TankorentSite::fromJson(const QByteArray &json, TankorentSite &out, QString *error)
{
    QJsonParseError parseError{};
    const QJsonDocument doc = QJsonDocument::fromJson(json, &parseError);
    if (!doc.isObject())
        return fail(error, QStringLiteral("not a JSON object"));
    const QJsonObject o = doc.object();
    if (o.value(QStringLiteral("format")).toInt() != 1)
        return fail(error, QStringLiteral("format must be 1"));

    TankorentSite s;
    s.id = o.value(QStringLiteral("id")).toString();
    static const QRegularExpression idRe(QStringLiteral("^[a-z0-9][a-z0-9-]*$"));
    if (!idRe.match(s.id).hasMatch())
        return fail(error, QStringLiteral("id must be lowercase letters, digits, dashes"));
    s.name = o.value(QStringLiteral("name")).toString(s.id);
    s.version = o.value(QStringLiteral("version")).toString();
    s.links = o.value(QStringLiteral("links")).toString(QStringLiteral("torrent"));
    if (o.value(QStringLiteral("access")).toString(QStringLiteral("public")) != QLatin1String("public"))
        return fail(error, QStringLiteral("only public sites are supported"));

    const QJsonObject mirrors = o.value(QStringLiteral("mirrors")).toObject();
    for (const QString &u : stringList(mirrors.value(QStringLiteral("urls")))) {
        const QUrl url(u);
        if (url.scheme() != QLatin1String("https") || url.host().isEmpty())
            return fail(error, QStringLiteral("mirror must be an https URL: %1").arg(u));
        s.mirrors.append(u);
        if (!s.hosts.contains(url.host()))
            s.hosts.append(url.host());
    }
    if (s.mirrors.isEmpty())
        return fail(error, QStringLiteral("mirrors.urls is empty"));

    s.minIntervalMs = qBound(0, o.value(QStringLiteral("politeness")).toObject()
                                    .value(QStringLiteral("minIntervalMs")).toInt(1000), 60000);

    const QJsonObject search = o.value(QStringLiteral("search")).toObject();
    const QJsonObject request = search.value(QStringLiteral("request")).toObject();
    s.method = request.value(QStringLiteral("method")).toString(QStringLiteral("GET")).toUpper();
    if (s.method != QLatin1String("GET") && s.method != QLatin1String("POST"))
        return fail(error, QStringLiteral("search.request.method must be GET or POST"));
    s.path = request.value(QStringLiteral("path")).toString();
    if (s.path.isEmpty())
        return fail(error, QStringLiteral("search.request.path is empty"));
    s.body = request.value(QStringLiteral("body"));
    const QJsonObject headers = request.value(QStringLiteral("headers")).toObject();
    for (auto it = headers.begin(); it != headers.end(); ++it)
        s.headers.insert(it.key(), it.value().toString());
    s.response = search.value(QStringLiteral("response")).toString();
    if (s.response != QLatin1String("json") && s.response != QLatin1String("rss")
        && s.response != QLatin1String("html"))
        return fail(error, QStringLiteral("search.response must be json, rss or html"));
    s.rows = search.value(QStringLiteral("rows")).toString();
    s.lowercaseQuery = request.value(QStringLiteral("lowercaseQuery")).toBool(false);

    if (!readFields(search.value(QStringLiteral("fields")).toObject(), s.fields, error))
        return false;
    if (!s.fields.contains(QStringLiteral("title")))
        return fail(error, QStringLiteral("search.fields.title is required"));

    const QJsonObject resolve = o.value(QStringLiteral("resolve")).toObject();
    if (!resolve.isEmpty()) {
        s.resolve.present = true;
        s.resolve.prefer = stringList(resolve.value(QStringLiteral("prefer")));
        s.resolve.path = resolve.value(QStringLiteral("request")).toObject()
                             .value(QStringLiteral("path")).toString();
        s.resolve.response = resolve.value(QStringLiteral("response")).toString(QStringLiteral("html"));
        s.resolve.idPath = resolve.value(QStringLiteral("idPath")).toString();
        if (!s.resolve.idPath.isEmpty() && (!s.resolve.idPath.startsWith(QLatin1Char('/'))
                                            || !s.resolve.idPath.contains(QStringLiteral("{id}"))))
            return fail(error, QStringLiteral("resolve.idPath must be a path with {id}"));
        if (s.resolve.path.isEmpty())
            return fail(error, QStringLiteral("resolve.request.path is empty"));
        if (s.resolve.response != QLatin1String("html") && s.resolve.response != QLatin1String("json"))
            return fail(error, QStringLiteral("resolve.response must be html or json"));
        if (!readFields(resolve.value(QStringLiteral("fields")).toObject(), s.resolve.fields, error))
            return false;
    }

    const QJsonObject categories = o.value(QStringLiteral("categories")).toObject();
    const QJsonObject catSearch = categories.value(QStringLiteral("search")).toObject();
    for (auto it = catSearch.begin(); it != catSearch.end(); ++it)
        s.searchCategories.insert(it.key(), it.value().toString());
    s.keepRequestedCategory = categories.value(QStringLiteral("keepOnly")).toBool(false);
    const QJsonObject catMap = categories.value(QStringLiteral("map")).toObject();
    for (auto it = catMap.begin(); it != catMap.end(); ++it) {
        const QJsonObject m = it.value().toObject();
        s.categoryWorld.insert(it.key(), m.value(QStringLiteral("world")).toString());
        s.categoryKind.insert(it.key(), m.value(QStringLiteral("kind")).toString());
    }

    const QJsonObject sig = o.value(QStringLiteral("signals")).toObject();
    s.rejectExtensions = stringList(sig.value(QStringLiteral("rejectExtensions")));
    s.rejectWords = stringList(sig.value(QStringLiteral("rejectWords")));

    const QJsonObject switches = o.value(QStringLiteral("switches")).toObject();
    for (auto it = switches.begin(); it != switches.end(); ++it)
        s.switchDefaults.insert(it.key(), it.value().toObject().value(QStringLiteral("default")).toString());

    out = s;
    return true;
}

bool TankorentSite::engineSupports() const
{
    if (links == QLatin1String("direct"))
        return resolve.present && resolve.response == QLatin1String("html")
            && resolve.fields.contains(QStringLiteral("downloadUrl"));
    return links == QLatin1String("torrent")
        && (response == QLatin1String("json") || response == QLatin1String("rss")
            || response == QLatin1String("html"));
}

bool TankorentSite::hostAllowed(const QUrl &url) const
{
    if (url.scheme() != QLatin1String("https"))
        return false;
    const QString host = url.host().toLower();
    for (const QString &h : hosts)
        if (host == h || host.endsWith(QLatin1Char('.') + h))
            return true;
    return false;
}

namespace TankorentSiteParse {

qint64 size(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("([\\d.,]+)\\s*([KMGT]?i?B)s?\\b"),
                                       QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(text);
    if (!m.hasMatch())
        return count(text);
    const double number = QString(m.captured(1)).remove(QLatin1Char(',')).toDouble();
    const QString unit = m.captured(2).toLower();
    double mult = 1;
    if (unit == QLatin1String("kb")) mult = 1e3;
    else if (unit == QLatin1String("mb")) mult = 1e6;
    else if (unit == QLatin1String("gb")) mult = 1e9;
    else if (unit == QLatin1String("tb")) mult = 1e12;
    else if (unit == QLatin1String("kib")) mult = 1024.0;
    else if (unit == QLatin1String("mib")) mult = 1024.0 * 1024;
    else if (unit == QLatin1String("gib")) mult = 1024.0 * 1024 * 1024;
    else if (unit == QLatin1String("tib")) mult = 1024.0 * 1024 * 1024 * 1024;
    return static_cast<qint64>(number * mult);
}

qint64 count(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("\\d[\\d,]*"));
    const auto m = re.match(text);
    return m.hasMatch() ? QString(m.captured(0)).remove(QLatin1Char(',')).toLongLong() : 0;
}

QDateTime date(const QString &text)
{
    const QString s = text.trimmed();
    if (s.isEmpty())
        return {};
    static const QRegularExpression epoch(QStringLiteral("^\\d{9,11}$"));
    if (epoch.match(s).hasMatch())
        return QDateTime::fromSecsSinceEpoch(s.toLongLong(), QTimeZone::UTC);
    // RSS feeds (Nyaa) often write "unknown zone" as -0000, which Qt refuses.
    // The weekday is redundant and sometimes wrong; Qt rejects a mismatch.
    static const QRegularExpression weekday(QStringLiteral("^[A-Za-z]{3},\\s*"));
    QString rfc = s;
    rfc.remove(weekday);
    if (rfc.endsWith(QLatin1String(" -0000")))
        rfc.replace(rfc.size() - 5, 5, QStringLiteral("+0000"));
    QDateTime d = QDateTime::fromString(rfc, Qt::RFC2822Date);
    if (d.isValid()) return d.toUTC();
    d = QDateTime::fromString(s, Qt::ISODate);
    if (d.isValid()) return d.toUTC();
    for (const char *fmt : {"yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"}) {
        d = QDateTime::fromString(s, QLatin1String(fmt));
        if (d.isValid()) { d.setTimeZone(QTimeZone::UTC); return d; }
    }
    return {};
}

bool flag(const QString &text)
{
    const QString t = text.trimmed().toLower();
    return t == QLatin1String("yes") || t == QLatin1String("true") || t == QLatin1String("1")
        || t == QLatin1String("y");
}

QString fillTemplate(const QString &templ, const QHash<QString, QString> &values, bool urlEncode)
{
    static const QRegularExpression re(QStringLiteral("\\{(\\w+)\\}"));
    QString out;
    qsizetype last = 0;
    auto it = re.globalMatch(templ);
    while (it.hasNext()) {
        const auto m = it.next();
        out += templ.mid(last, m.capturedStart() - last);
        const QString v = values.value(m.captured(1));
        out += urlEncode ? QString::fromUtf8(QUrl::toPercentEncoding(v)) : v;
        last = m.capturedEnd();
    }
    out += templ.mid(last);
    return out;
}

QJsonValue fillBody(const QJsonValue &body, const QHash<QString, QString> &values)
{
    if (body.isObject()) {
        QJsonObject o = body.toObject();
        for (auto it = o.begin(); it != o.end(); ++it)
            it.value() = fillBody(it.value(), values);
        return o;
    }
    if (body.isArray()) {
        QJsonArray a;
        for (const QJsonValue &v : body.toArray())
            a.append(fillBody(v, values));
        return a;
    }
    if (body.isString()) {
        static const QRegularExpression whole(QStringLiteral("^\\{(\\w+)\\}$"));
        const auto m = whole.match(body.toString());
        if (m.hasMatch()) {
            // A whole-value placeholder takes its natural type.
            const QString v = values.value(m.captured(1));
            bool ok = false;
            const qint64 n = v.toLongLong(&ok);
            return ok ? QJsonValue(n) : QJsonValue(v);
        }
        return fillTemplate(body.toString(), values, false);
    }
    return body;
}

QList<TorrentResult> rows(const TankorentSite &site, const QByteArray &payload,
                          const QUrl &baseUrl, QString *error)
{
    QList<RawRow> raw;
    if (site.response == QLatin1String("json"))
        raw = jsonRows(site, payload, error);
    else if (site.response == QLatin1String("rss"))
        raw = rssRows(site, payload, error);
    else
        raw = htmlRows(site.fields, site.rows, payload, error);

    QList<TorrentResult> out;
    QSet<QString> seen;
    for (const RawRow &r : raw) {
        bool keep = false;
        const TorrentResult result = buildResult(site, r, baseUrl, &keep);
        // Rows still waiting on the resolve stage have no hash yet: their link is the key.
        const QString key = result.infoHash.isEmpty() ? result.detailsUrl : result.infoHash;
        if (!keep || seen.contains(key))
            continue;
        seen.insert(key);
        out.append(result);
        if (out.size() >= kMaxRows)
            break;
    }
    return out;
}

QStringList directLinks(const TankorentSite &site, const QByteArray &payload, const QUrl &baseUrl)
{
    if (site.links != QLatin1String("direct") || !site.engineSupports()
        || !site.hostAllowed(baseUrl) || payload.size() > 4 * 1024 * 1024)
        return {};
    const auto field = site.resolve.fields.value(QStringLiteral("downloadUrl"));
    TankorentHtml html(payload);
    QMap<int, QStringList> ranked;
    QSet<QString> seen;
    for (auto node : html.select(field.from)) {
        const auto href = html.attribute(node, field.attr);
        if (href.isEmpty()) continue;
        const QUrl url = baseUrl.resolved(QUrl(href, QUrl::StrictMode));
        if (!url.isValid() || !site.mirrors.contains(QStringLiteral("https://") + url.host())
            || !site.hostAllowed(url) || !url.userInfo().isEmpty() || url.port(-1) != -1)
            continue;
        const QString encoded = url.toString(QUrl::FullyEncoded);
        if (seen.contains(encoded))
            continue;
        seen.insert(encoded);
        const QString label = html.attribute(node, QStringLiteral("title")) + ' ' + html.text(node);
        int rank = 0;
        while (rank < site.resolve.prefer.size()
               && !label.contains(site.resolve.prefer.at(rank), Qt::CaseInsensitive))
            ++rank;
        ranked[rank].append(encoded);
        if (seen.size() >= 32) break;
    }
    QStringList links;
    for (const auto &group : std::as_const(ranked))
        links.append(group);
    return links;
}

QHash<QString, QString> resolveDetail(const TankorentSite &site, const QByteArray &payload,
                                      const QUrl &baseUrl, QString *error)
{
    if (site.links == QLatin1String("direct")) {
        const auto urls = directLinks(site, payload, baseUrl);
        if (urls.isEmpty()) {
            if (error) *error = QStringLiteral("no direct download links");
            return {};
        }
        return {{QStringLiteral("downloadUrl"), urls.first()}};
    }
    QHash<QString, QString> raw;
    if (site.resolve.response == QLatin1String("json")) {
        const QJsonDocument doc = QJsonDocument::fromJson(payload);
        const QJsonValue root = doc.isArray() ? QJsonValue(doc.array()) : QJsonValue(doc.object());
        for (auto it = site.resolve.fields.cbegin(); it != site.resolve.fields.cend(); ++it)
            raw.insert(it.key(), jsonText(dotPath(root, it->from)));
    } else {
        const QList<RawRow> page = htmlRows(site.resolve.fields, QString(), payload, error);
        if (!page.isEmpty())
            raw = page.first();
    }

    QHash<QString, QString> out;
    for (auto it = site.resolve.fields.cbegin(); it != site.resolve.fields.cend(); ++it) {
        const QString text = raw.value(it.key()).trimmed();
        if (text.isEmpty())
            continue;
        const QString &parse = it->parse;
        QString value;
        if (parse == QLatin1String("size")) {
            const qint64 n = size(text);
            value = n > 0 ? QString::number(n) : QString();
        } else if (parse == QLatin1String("count")) {
            value = QString::number(qMax<qint64>(0, count(text)));
        } else if (parse == QLatin1String("date")) {
            const QDateTime d = date(text);
            value = d.isValid() ? d.toString(Qt::ISODate) : QString();
        } else if (parse == QLatin1String("flag")) {
            value = flag(text) ? QStringLiteral("1") : QStringLiteral("0");
        } else if (parse == QLatin1String("url")) {
            const QUrl url = baseUrl.resolved(QUrl(text));
            value = site.hostAllowed(url) ? url.toString() : QString();
        } else if (parse == QLatin1String("magnet")) {
            value = text.startsWith(QLatin1String("magnet:?"), Qt::CaseInsensitive) ? text : QString();
        } else {
            value = text.simplified().left(kMaxTitleLength * 4);
        }
        if (!value.isEmpty())
            out.insert(it.key(), value);
    }

    QString hash = canonicalizeInfoHash(out.value(QStringLiteral("infoHash")));
    if (hash.isEmpty())
        hash = hashFromMagnet(out.value(QStringLiteral("magnet")));
    if (hash.isEmpty() || allZero(hash)) {
        if (error)
            *error = QStringLiteral("page_changed: detail page has no info hash");
        return {};
    }
    out.insert(QStringLiteral("infoHash"), hash);
    if (out.value(QStringLiteral("magnet")).isEmpty())
        out.insert(QStringLiteral("magnet"), buildMagnet(hash, out.value(QStringLiteral("title"))));
    return out;
}

void keepRequestedCategory(const TankorentSite &site, QList<TorrentResult> &results,
                           const QString &asked)
{
    if (site.keepRequestedCategory && !asked.isEmpty())
        results.removeIf([&asked](const TorrentResult &r) { return r.categoryId != asked; });
}

} // namespace TankorentSiteParse

QString TankorentSiteCatalog::defaultDirectory()
{
    const QString env = qEnvironmentVariable("COLOSSEUM_TANKORENT_SITES_DIR");
    if (!env.isEmpty())
        return env;
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/tankorent/sites");
}

QHash<QString, TankorentSite> TankorentSiteCatalog::load(const QString &dir, QStringList *errors)
{
    QHash<QString, TankorentSite> out;
    const QDir d(dir);
    for (const QString &name : d.entryList({QStringLiteral("*.json")}, QDir::Files, QDir::Name)) {
        QFile file(d.filePath(name));
        if (!file.open(QIODevice::ReadOnly) || file.size() > 256 * 1024) {
            if (errors) errors->append(QStringLiteral("%1: unreadable").arg(name));
            continue;
        }
        TankorentSite site;
        QString error;
        if (!TankorentSite::fromJson(file.readAll(), site, &error)) {
            if (errors) errors->append(QStringLiteral("%1: %2").arg(name, error));
            continue;
        }
        out.insert(site.id, site);
    }
    return out;
}
