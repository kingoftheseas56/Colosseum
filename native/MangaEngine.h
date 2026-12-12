#pragma once

// QML bridge over the native WeebCentral scraper (lifted from Tankoban 2's proven
// engine). QML calls the Q_INVOKABLEs and receives results as plain JS arrays/objects
// via the signals — so the QML side never sees a C++ struct. Uses its OWN fresh
// QNetworkAccessManager (no PreferCache) so scrape responses are never served stale.

#include "WeebCentralScraper.h"
#include "engine/TankoyomiChapterService.h"
#include "engine/TankoyomiIdentity.h"
#include "MangaSeriesDetail.h"
#include "ComickCatalogClient.h"

#include <QObject>
#include <QHash>
#include <QNetworkAccessManager>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>
#include <QDebug>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QJsonObject>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QUrlQuery>
#include <functional>
#include <utility>

class MangaEngine : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString chapterDefaultLanguage READ chapterDefaultLanguage
               NOTIFY chapterConfigurationChanged)
    Q_PROPERTY(bool liveReadingEnabled READ liveReadingEnabled NOTIFY liveReadingChanged)
public:
    explicit MangaEngine(QObject *parent = nullptr) : QObject(parent) {
        m_nam = new QNetworkAccessManager(this);
        m_wc = new WeebCentralScraper(m_nam, this);
        m_tankoyomi = new TankoyomiChapterService(m_nam, this);
        m_comick = new tankoban::manga::comick::ComickCatalogClient(m_nam, this);

        // Volume structure comes from our Comick-sourced volume DB (live scrape on a
        // miss), completeness-gated. A gate refusal or any failure emits an EMPTY list
        // -> QML shows the flat WeebCentral chapter list. Same volumesResult contract
        // as ever, so the page's reveal gate never hangs.
        connect(m_comick, &tankoban::manga::comick::ComickCatalogClient::catalogReady,
                this, [this](const QString&, const QVariantList& volumes) {
                    emit volumesResult(QVariantMap{{"volumes", volumes}});
                });
        connect(m_comick, &tankoban::manga::comick::ComickCatalogClient::catalogFailed,
                this, [this](const QString& title, const QString& reason) {
                    qInfo("[comick] volumes unavailable for '%s': %s",
                          qUtf8Printable(title), qUtf8Printable(reason));
                    emit volumesResult(QVariantMap{{"volumes", QVariantList{}}});
                });

        connect(m_wc, &MangaScraper::searchFinished, this, [this](const QList<MangaResult> &r) {
            QVariantList out;
            for (const auto &m : r)
                out.append(QVariantMap{{"id", m.id}, {"url", m.url}, {"title", m.title},
                                       {"author", m.author}, {"cover", m.thumbnailUrl},
                                       {"status", m.status}});
            emit searchResults(out);
        });
        connect(m_wc, &MangaScraper::chaptersReady, this, [this](const QList<ChapterInfo> &r) {
            QVariantList out;
            for (const auto &c : r)
                out.append(QVariantMap{{"id", c.id}, {"name", c.name}, {"number", c.chapterNumber},
                                       {"date", QVariant::fromValue<qlonglong>(c.dateUpload)},
                                       {"volumeScanned", c.isVolumeScanned}});
            emit chaptersResults(out);
        });
        connect(m_wc, &MangaScraper::pagesReady, this, [this](const QList<PageInfo> &r) {
            QVariantList out;
            for (const auto &p : r)
                out.append(QVariantMap{{"index", p.index}, {"url", p.imageUrl}, {"group", p.pageGroup}});
            emit pagesResult(out);
        });
        connect(m_wc, &MangaScraper::detailReady, this, [this](const MangaSeriesDetail &d) {
            emit detailResult(QVariantMap{{"synopsis", d.synopsis}, {"genres", QVariant(d.genres)},
                                          {"year", d.year}, {"status", d.status},
                                          {"author", d.author}, {"cover", d.heroCoverUrl}});
        });
        connect(m_wc, &MangaScraper::errorOccurred, this,
                [this](const QString &e) { emit engineError(e); });

        connect(m_tankoyomi, &TankoyomiChapterService::catalogueReady, this,
                [this](const QString &requestId, const QString &sourceSeriesId,
                       const QVariantList &chapters) {
                    emit chapterCatalogueResults(requestId, sourceSeriesId, chapters);
                });
        connect(m_tankoyomi, &TankoyomiChapterService::catalogueFailed, this,
                [this](const QString &requestId, const QString &message) {
                    emit chapterCatalogueFailed(requestId, message);
                });
        connect(m_tankoyomi, &TankoyomiChapterService::pagesReady, this,
                [this](const QString &, const QVariantList &pages) { emit pagesResult(pages); });
        connect(m_tankoyomi, &TankoyomiChapterService::pagesFailed, this,
                [this](const QString &, const QString &message) { emit engineError(message); });
        if (m_tankoyomi->configuration()) {
            connect(m_tankoyomi->configuration(),
                    &TankoyomiConfigurationStore::configurationChanged,
                    this, &MangaEngine::chapterConfigurationChanged);
            connect(m_tankoyomi->configuration(), &TankoyomiConfigurationStore::liveReadingChanged,
                    this, &MangaEngine::liveReadingChanged);
        }
    }

    // QML entry points. Results arrive on the matching signal (async).
    Q_INVOKABLE void search(const QString &query) { m_wc->search(query); }
    Q_INVOKABLE void chapters(const QString &seriesId) { m_wc->fetchChapters(seriesId); }

    // Chapter Mode enters the Tankoyomi provider layer. The legacy two-argument
    // entry point remains English so existing QML keeps identical behavior while
    // language-aware callers can opt into an explicit language.
    bool liveReadingEnabled() const {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->liveReading();
    }
    Q_INVOKABLE bool setLiveReadingEnabled(bool enabled) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->setLiveReading(enabled);
    }
    Q_INVOKABLE QVariantList chapterLanguages() const {
        return m_tankoyomi ? m_tankoyomi->languages() : QVariantList{};
    }
    Q_INVOKABLE QString chapterDefaultLanguage() const {
        return m_tankoyomi && m_tankoyomi->configuration()
            ? m_tankoyomi->configuration()->defaultLanguage() : QString();
    }
    Q_INVOKABLE QVariantList chapterProviders(const QString &language) const {
        return m_tankoyomi && m_tankoyomi->configuration()
            ? m_tankoyomi->configuration()->providers(language) : QVariantList{};
    }
    Q_INVOKABLE bool setChapterDefaultLanguage(const QString &language) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->setDefaultLanguage(language);
    }
    Q_INVOKABLE bool setChapterProviderEnabled(const QString &language,
                                                const QString &providerId,
                                                bool enabled) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->setProviderEnabled(language, providerId, enabled);
    }
    Q_INVOKABLE bool moveChapterProvider(const QString &language,
                                         const QString &providerId,
                                         int newIndex) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->moveProvider(language, providerId, newIndex);
    }
    Q_INVOKABLE bool moveChapterProviderUp(const QString &language, const QString &providerId) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->moveProviderUp(language, providerId);
    }
    Q_INVOKABLE bool moveChapterProviderDown(const QString &language, const QString &providerId) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->moveProviderDown(language, providerId);
    }
    Q_INVOKABLE bool resetChapterProviderOrder(const QString &language) {
        return m_tankoyomi && m_tankoyomi->configuration()
            && m_tankoyomi->configuration()->resetProviderOrder(language);
    }
    Q_INVOKABLE void chapterCatalogue(const QString &requestId, const QString &title) {
        m_tankoyomi->fetchCatalogue(requestId, title, QStringLiteral("en"));
    }

    Q_INVOKABLE void chapterCatalogueForLanguage(const QString &requestId,
                                                  const QString &title,
                                                  const QString &language) {
        m_tankoyomi->fetchCatalogue(requestId, title, language);
    }
    void setMangaCatalogueLookup(std::function<QVariantMap(int)> lookup) {
        m_mangaCatalogueLookup = std::move(lookup);
    }
    Q_INVOKABLE void chapterCatalogueForProfile(const QString &requestId,
                                                 const QVariantMap &profile,
                                                 const QString &language) {
        m_tankoyomi->fetchCatalogue(requestId, chapterQuery(requestId, profile), language);
    }
    Q_INVOKABLE void weebChapterCatalogue(const QString &requestId, const QVariantMap &profile) {
        const auto query = chapterQuery(requestId, profile);
        const QString searchTitle = TankoyomiSeriesMatcher::weebSearchTitle(query);
        if (searchTitle.isEmpty()) {
            emit weebChapterCatalogueFailed(requestId, tr("Series title unavailable."));
            return;
        }

        auto *lookup = new WeebCentralScraper(m_nam, this);
        const auto fail = [this, lookup, requestId](const QString &) {
            lookup->deleteLater();
            emit weebChapterCatalogueFailed(requestId, tr("Couldn't load the Weeb Central chapter catalogue."));
        };
        connect(lookup, &MangaScraper::errorOccurred, lookup, fail);
        connect(lookup, &MangaScraper::searchFinished, lookup,
                [this, lookup, query, requestId, fail](const QList<MangaResult> &results) {
            QVariantList candidates;
            for (const auto &result : results)
                candidates.append(QVariantMap{{QStringLiteral("id"), result.id},
                                             {QStringLiteral("title"), result.title}});
            const auto matched = TankoyomiSeriesMatcher::match(query, candidates, {QStringLiteral("official")});
            const auto sourceSeries = matched.row.value(QStringLiteral("id")).toString();
            static const QRegularExpression seriesIdPattern(QStringLiteral("^[0-9A-Z]{26}$"));
            if (!matched.accepted || !seriesIdPattern.match(sourceSeries).hasMatch()) {
                fail({});
                return;
            }

            connect(lookup, &MangaScraper::chaptersReady, lookup,
                    [this, lookup, requestId, sourceSeries, fail](const QList<ChapterInfo> &chapters) {
                if (chapters.isEmpty()) {
                    fail({});
                    return;
                }
                QVariantList rows;
                QSet<QString> seen;
                int order = 0;
                for (const auto &chapter : chapters) {
                    if (seen.contains(chapter.id)) continue;
                    seen.insert(chapter.id);
                    // Reconstruct the existing Tankoyomi provider payload for download/resume
                    // lookups. The corrected season/number are display metadata, outside the ID.
                    static const QRegularExpression legacyNumber(QStringLiteral(R"((\d+(?:\.\d+)?))"));
                    const auto number = legacyNumber.match(chapter.name);
                    const QVariantMap providerChapter{
                        {QStringLiteral("id"), chapter.id},
                        {QStringLiteral("title"), chapter.name},
                        {QStringLiteral("number"), number.hasMatch() ? QVariant(number.captured(1).toDouble())
                                                                     : QVariant()},
                        {QStringLiteral("url"), QStringLiteral("https://weebcentral.com/chapters/") + chapter.id},
                        {QStringLiteral("source"), QStringLiteral("weebcentral")},
                        {QStringLiteral("language"), QStringLiteral("en")}
                    };
                    rows.append(QVariantMap{
                        {QStringLiteral("id"), TankoyomiIdentity::qualifyChapter(QStringLiteral("en"),
                                                                                QStringLiteral("weebcentral"),
                                                                                providerChapter)},
                        {QStringLiteral("providerChapterId"), chapter.id},
                        {QStringLiteral("name"), chapter.name},
                        {QStringLiteral("number"), chapter.chapterNumber},
                        {QStringLiteral("season"), chapter.season},
                        {QStringLiteral("cataloguePosition"), chapter.cataloguePosition},
                        {QStringLiteral("rawOrder"), order++}
                    });
                }
                lookup->deleteLater();
                emit weebChapterCatalogueResults(requestId, sourceSeries, rows);
            });
            lookup->fetchChapters(sourceSeries);
        });
        lookup->search(searchTitle);
    }
    // Reader: page images for a chapter. pages() = flat (long-strip/single/double);
    // pagesPaired() = MangaPlus facing-pairs (pageGroup set). Result → pagesResult.
    Q_INVOKABLE void pages(const QString &chapterId) {
        if (TankoyomiIdentity::isQualifiedChapter(chapterId))
            m_tankoyomi->fetchPages(chapterId, chapterId);
        else
            m_wc->fetchPages(chapterId);
    }
    Q_INVOKABLE void pagesPaired(const QString &chapterId) {
        if (TankoyomiIdentity::isQualifiedChapter(chapterId))
            m_tankoyomi->fetchPages(chapterId, chapterId);
        else
            m_wc->fetchPagesPaired(chapterId);
    }
    Q_INVOKABLE void detail(const QString &id, const QString &url, const QString &title,
                            const QString &cover) {
        MangaResult p;
        p.id = id; p.url = url; p.title = title; p.thumbnailUrl = cover;
        p.source = "weebcentral"; p.type = "manga";
        m_wc->fetchDetail(p);
    }

    // Art-lane hosts (AniList/Kitsu) publish AAAA records; on this machine's dead IPv6
    // route Qt stalls ~21s per connection (the TB3 scar). main() passes the startup-resolved
    // IPv4 map so requests here ride the same pins as the QML image factory.
    void setIpv4Pins(const QHash<QString, QString> &pins) { m_pins = pins; }
    TankoyomiChapterService *tankoyomiService() const { return m_tankoyomi; }

    // Rich metadata layer: banner, hi-res cover, synopsis, genres, score, year — a LADDER.
    // AniList GraphQL first (best data; fail-fast 8s — the API went 403-disabled site-wide
    // 2026-07, "severe stability issues"); Kitsu as the keyless fallback (one call carries
    // banner + poster + synopsis + rating + year + categories). ALWAYS emits artResult
    // exactly once (empty map only when BOTH rungs miss) so QML can gate the page reveal
    // on art being resolved — the page must never reveal half-loaded and then reflow.
    Q_INVOKABLE void art(const QString &title) {
        QNetworkRequest req = pinnedRequest(QUrl(QStringLiteral("https://graphql.anilist.co")));
        req.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
        req.setRawHeader("Accept", "application/json");
        const QString query =
            QStringLiteral("query($s:String){Media(search:$s,type:MANGA){bannerImage "
                           "coverImage{extraLarge large} description(asHtml:false) genres "
                           "averageScore status startDate{year}}}");
        const QJsonObject body{{"query", query}, {"variables", QJsonObject{{"s", title}}}};
        auto *reply = m_nam->post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
        connect(reply, &QNetworkReply::finished, this, [this, reply, title]() {
            reply->deleteLater();
            if (reply->error() != QNetworkReply::NoError) { kitsuArt(title); return; }
            const QJsonObject m = QJsonDocument::fromJson(reply->readAll())
                                      .object().value("data").toObject().value("Media").toObject();
            if (m.isEmpty()) { kitsuArt(title); return; }
            QVariantList genres;
            const QJsonArray ga = m.value("genres").toArray();
            for (const auto &g : ga) genres.append(g.toString());
            QString desc = m.value("description").toString();
            desc.remove(QRegularExpression("<[^>]*>"));   // AniList wraps in <i>/<br>
            emit artResult(QVariantMap{
                {"banner", m.value("bannerImage").toString()},
                {"cover", m.value("coverImage").toObject().value("extraLarge").toString()},
                {"description", desc.trimmed()},
                {"genres", genres},
                {"score", m.value("averageScore").toInt()},
                {"year", m.value("startDate").toObject().value("year").toInt()}});
        });
    }

    // VOLUME structure — volume DB by WeebCentral id, live Comick scrape on a miss,
    // completeness-gated. {volumes:[]} = not qualified -> the flat chapter list.
    Q_INVOKABLE void volumes(const QString& seriesId, const QString& title, const QString& malId = QString())
    { m_comick->fetchSeries(seriesId, title, malId); }

    // Dev self-test: resolve a title end-to-end and log the chapter count, so we can
    // confirm the in-app C++ path matches the curl de-risk.
    void selfTest(const QString &title) {
        auto *probe = new WeebCentralScraper(m_nam, this);
        connect(probe, &MangaScraper::searchFinished, this,
                [this, probe, title](const QList<MangaResult> &r) {
                    if (r.isEmpty()) { qInfo("[manga] self-test '%s': 0 results", qUtf8Printable(title)); return; }
                    const QString sid = r.first().id;
                    connect(probe, &MangaScraper::chaptersReady, this,
                            [title, sid](const QList<ChapterInfo> &ch) {
                                qInfo("[manga] self-test '%s' (%s): %d chapters",
                                      qUtf8Printable(title), qUtf8Printable(sid), int(ch.size()));
                            });
                    probe->fetchChapters(sid);
                });
        probe->search(title);
    }

private:
    // Pin a request to the resolved IPv4 when the host is in the map: URL host → IP,
    // real hostname kept for TLS (peerVerifyName) and the Host header. HTTP/2 off —
    // same recipe as CachingNam in main.cpp. All art-lane requests also fail fast.
    QNetworkRequest pinnedRequest(QUrl url) const {
        QNetworkRequest req(url);
        const QString host = url.host();
        const QString ipv4 = m_pins.value(host);
        if (!ipv4.isEmpty()) {
            req.setRawHeader("Host", host.toUtf8());
            req.setPeerVerifyName(host);
            req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
            url.setHost(ipv4);
            req.setUrl(url);
        }
        req.setTransferTimeout(8000);
        return req;
    }

    // Kitsu fallback rung: one keyless JSON:API call covers the whole hero — synopsis,
    // wide banner (coverImage), poster, averageRating (already 0–100 like AniList),
    // start year, and genre categories. Emits artResult exactly once, empty on miss.
    void kitsuArt(const QString &title) {
        QUrl url(QStringLiteral("https://kitsu.io/api/edge/manga"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("filter[text]"), title);
        q.addQueryItem(QStringLiteral("page[limit]"), QStringLiteral("1"));
        q.addQueryItem(QStringLiteral("include"), QStringLiteral("categories"));
        url.setQuery(q);
        QNetworkRequest req = pinnedRequest(url);
        req.setRawHeader("Accept", "application/vnd.api+json");
        auto *reply = m_nam->get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply]() {
            reply->deleteLater();
            if (reply->error() != QNetworkReply::NoError) {
                qInfo("[kitsu] art fallback failed: %s", qUtf8Printable(reply->errorString()));
                emit artResult(QVariantMap{});
                return;
            }
            const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
            const QJsonArray data = root.value("data").toArray();
            if (data.isEmpty()) { emit artResult(QVariantMap{}); return; }
            const QJsonObject attrs = data.first().toObject().value("attributes").toObject();
            QVariantList genres;
            const QJsonArray included = root.value("included").toArray();
            for (const auto &iv : included) {
                const QJsonObject inc = iv.toObject();
                if (inc.value("type").toString() != QLatin1String("categories")) continue;
                const QString g = inc.value("attributes").toObject().value("title").toString();
                if (!g.isEmpty() && genres.size() < 8) genres.append(g);
            }
            emit artResult(QVariantMap{
                {"banner", attrs.value("coverImage").toObject().value("original").toString()},
                {"cover", attrs.value("posterImage").toObject().value("original").toString()},
                {"description", attrs.value("synopsis").toString().trimmed()},
                {"genres", genres},
                {"score", qRound(attrs.value("averageRating").toString().toDouble())},
                {"year", attrs.value("startDate").toString().left(4).toInt()}});
        });
    }

signals:
    void searchResults(const QVariantList &results);
    void chaptersResults(const QVariantList &chapters);
    void chapterCatalogueResults(const QString &requestId, const QString &sourceSeriesId,
                                 const QVariantList &chapters);
    void chapterCatalogueFailed(const QString &requestId, const QString &message);
    void weebChapterCatalogueResults(const QString &requestId, const QString &sourceSeriesId,
                                     const QVariantList &chapters);
    void weebChapterCatalogueFailed(const QString &requestId, const QString &message);
    void chapterConfigurationChanged();
    void liveReadingChanged();
    void pagesResult(const QVariantList &pages);
    void detailResult(const QVariantMap &detail);
    void artResult(const QVariantMap &art);
    void volumesResult(const QVariantMap &result);
    void engineError(const QString &message);

private:
    TankoyomiSeriesQuery chapterQuery(const QString &requestId, const QVariantMap &profile) const {
        TankoyomiSeriesQuery query;
        query.title = profile.value(QStringLiteral("title")).toString().trimmed();
        query.discoveryTitle = profile.value(QStringLiteral("discoveryTitle")).toString().trimmed();
        for (const auto &alias : profile.value(QStringLiteral("aliases")).toList())
            query.aliases.append(alias.toString());
        for (const auto &marker : profile.value(QStringLiteral("requiredTitleMarkers")).toList())
            query.requiredTitleMarkers.append(marker.toString());
        // Both series pages route chapter requests as <seriesId>|<generation>.
        const int malId = TankoyomiSeriesMatcher::catalogueMalId(requestId.section(QLatin1Char('|'), 0, 0));
        if (malId > 0 && m_mangaCatalogueLookup)
            return TankoyomiSeriesMatcher::withCatalogueTitles(query, m_mangaCatalogueLookup(malId));
        return query;
    }
    std::function<QVariantMap(int)> m_mangaCatalogueLookup;
    QNetworkAccessManager *m_nam;
    WeebCentralScraper *m_wc;
    TankoyomiChapterService *m_tankoyomi;
    tankoban::manga::comick::ComickCatalogClient *m_comick;
    QHash<QString, QString> m_pins;   // host → IPv4 (dead-IPv6 machine; see setIpv4Pins)
};
