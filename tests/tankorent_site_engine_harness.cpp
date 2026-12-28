// Tankorent site engine harness.
//
// Default: deterministic checks of site-file loading, request building and
// row reading against canned responses, plus search-service routing.
// --live <sitesDir>: runs each core site file against its live site through
// the C++ engine (never part of a deterministic gate).

#include "torrent/TankorentSearchService.h"
#include "torrent/TankorentSite.h"
#include "torrent/TankorentSiteIndexer.h"
#include "torrent/TankorentSiteSync.h"
#include "torrent/TankorentSiteResolver.h"
#include "torrent/TankorentHtml.h"
#include "torrent/TankorentSiteBridge.h"

#include <QDir>
#include <QFile>
#include <QJSEngine>
#include "torrent/TankorentWorkerIndexer.h"

#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QSettings>
#include <QTemporaryDir>
#include <QTimer>

#include <cstring>
#include <iostream>
#include <utility>

namespace {
int failures = 0;

void check(bool ok, const char *label)
{
    std::cerr << (ok ? "ok   " : "FAIL ") << label << '\n';
    if (!ok)
        ++failures;
}

// Deliver the installed sites and subsequent searches on different event-loop turns.
class SiteReply final : public QNetworkReply {
public:
    SiteReply(const QNetworkRequest &request, QByteArray body, QObject *parent)
        : QNetworkReply(parent), bytes(std::move(body)) {
        setRequest(request);
        setUrl(request.url());
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, 200);
        open(ReadOnly | Unbuffered);
        QTimer::singleShot(0, this, [this] {
            if (isFinished()) return;
            setFinished(true);
            emit readyRead();
            emit finished();
        });
    }
    void abort() override {
        if (isFinished()) return;
        setError(OperationCanceledError, "cancelled");
        setFinished(true);
        emit finished();
    }
    qint64 bytesAvailable() const override { return bytes.size() + QNetworkReply::bytesAvailable(); }
    qint64 readData(char *out, qint64 limit) override {
        if (bytes.isEmpty()) return -1;
        const auto n = qMin<qint64>(limit, bytes.size());
        std::memcpy(out, bytes.constData(), n);
        bytes.remove(0, n);
        return n;
    }
private:
    QByteArray bytes;
};

class SiteNetwork final : public QNetworkAccessManager {
public:
    QByteArray sites;
    int searches = 0;
    QNetworkReply *createRequest(Operation, const QNetworkRequest &request, QIODevice *) override {
        if (request.url().path() == "/v1/sites") return new SiteReply(request, sites, this);
        ++searches;
        return new SiteReply(request, "[]", this);
    }
};

const char *kPirateBay = R"({
  "format": 1, "id": "piratebay", "name": "PirateBay", "version": "t",
  "worlds": ["biblio"], "access": "public", "links": "torrent",
  "mirrors": {"strategy": "ordered", "urls": ["https://apibay.org"]},
  "politeness": {"minIntervalMs": 0},
  "search": {
    "request": {"method": "GET", "path": "/q.php?q={query}&cat={category}"},
    "response": "json", "rows": ".",
    "fields": {
      "title": {"from": "name"}, "infoHash": {"from": "info_hash"},
      "size": {"from": "size", "parse": "count"},
      "seeders": {"from": "seeders", "parse": "count"},
      "leechers": {"from": "leechers", "parse": "count"},
      "published": {"from": "added", "parse": "date"},
      "category": {"from": "category"}
    }
  },
  "categories": {"search": {"books": "601", "audiobooks": "102"},
                 "map": {"601": {"world": "biblio", "kind": "ebook"},
                         "501": {"world": "", "kind": "adult"}}},
  "signals": {"rejectExtensions": [".exe"], "rejectWords": ["No results returned"]},
  "canary": {"query": "sherlock holmes"}
})";

const char *kNyaa = R"({
  "format": 1, "id": "nyaa", "name": "Nyaa", "version": "t",
  "worlds": ["tankoban"], "access": "public", "links": "torrent",
  "mirrors": {"strategy": "ordered", "urls": ["https://nyaa.si"]},
  "politeness": {"minIntervalMs": 0},
  "search": {
    "request": {"method": "GET", "path": "/?page=rss&q={query}&c={category}&f={trustedOnly}"},
    "response": "rss", "rows": "item",
    "fields": {
      "title": {"from": "title"}, "infoHash": {"from": "nyaa:infoHash"},
      "torrentUrl": {"from": "link", "parse": "url"},
      "detailsUrl": {"from": "guid", "parse": "url"},
      "size": {"from": "nyaa:size", "parse": "size"},
      "seeders": {"from": "nyaa:seeders", "parse": "count"},
      "published": {"from": "pubDate", "parse": "date"},
      "category": {"from": "nyaa:categoryId"}
    }
  },
  "switches": {"trustedOnly": {"default": "0", "on": "2"}},
  "canary": {"query": "one piece"}
})";

const char *kNyaaRss = R"(<?xml version="1.0" encoding="utf-8"?>
<rss xmlns:atom="http://www.w3.org/2005/Atom" xmlns:nyaa="https://nyaa.si/xmlns/nyaa" version="2.0">
<channel><title>Nyaa</title>
<item>
  <title>[1r0n] One Piece v01 (Digital)</title>
  <link>https://nyaa.si/download/1.torrent</link>
  <guid isPermaLink="true">https://nyaa.si/view/1</guid>
  <pubDate>Tue, 16 Dec 2026 10:00:00 -0000</pubDate>
  <nyaa:seeders>42</nyaa:seeders>
  <nyaa:infoHash>AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA</nyaa:infoHash>
  <nyaa:categoryId>3_1</nyaa:categoryId>
  <nyaa:size>1.5 GiB</nyaa:size>
</item>
<item>
  <title>Offsite link</title>
  <link>https://evil.example/x.torrent</link>
  <guid>https://evil.example/view</guid>
  <nyaa:infoHash>bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb</nyaa:infoHash>
</item>
</channel></rss>)";

QByteArray pirateBayRows()
{
    return R"([
      {"name":"The Hound of the Baskervilles EPUB","info_hash":"0123456789ABCDEF0123456789ABCDEF01234567",
       "size":"524288","seeders":"11","leechers":"2","added":"1700000000","category":"601"},
      {"name":"No results returned","info_hash":"0000000000000000000000000000000000000000",
       "size":"0","seeders":"0","leechers":"0","added":"0","category":"0"},
      {"name":"Adult imageset","info_hash":"1111111111111111111111111111111111111111",
       "size":"1","seeders":"1","leechers":"0","added":"1700000000","category":"501"},
      {"name":"setup.exe","info_hash":"2222222222222222222222222222222222222222",
       "size":"1","seeders":"9","leechers":"0","added":"1700000000","category":"601"},
      {"name":"Duplicate hash","info_hash":"0123456789abcdef0123456789abcdef01234567",
       "size":"1","seeders":"1","leechers":"0","added":"1700000000","category":"601"}
    ])";
}

void deterministic()
{
    TankorentSite pb;
    QString error;
    check(TankorentSite::fromJson(kPirateBay, pb, &error), "Pirate Bay site file loads");
    check(pb.engineSupports(), "engine supports a JSON torrent site");
    check(pb.categoryFor(QStringLiteral("books")) == QLatin1String("601")
              && pb.categoryFor(QStringLiteral("audiobooks")) == QLatin1String("102")
              && pb.categoryFor(QStringLiteral("videos")).isEmpty(),
          "media-type categories match the old Worker mapping");

    const QList<TorrentResult> rows = TankorentSiteParse::rows(pb, pirateBayRows(), QUrl("https://apibay.org/q.php"));
    check(rows.size() == 1, "fake zero-hash row, adult row, .exe and duplicate hash are dropped");

    {
        // Black Hole Bay shape: the site ignores its category filter, keepOnly enforces it.
        TankorentSite bhb;
        QString bhbError;
        const bool bhbOk = TankorentSite::fromJson(R"({"format":1,"id":"bhb","name":"BHB","version":"1",
          "access":"public","links":"torrent","mirrors":{"urls":["https://bhb.example"]},
          "search":{"request":{"path":"/api/search?q={query}&category={category}"},"response":"json","rows":"results",
            "fields":{"title":{"from":"name"},"infoHash":{"from":"info_hash"},"category":{"from":"category"}}},
          "categories":{"keepOnly":true,"search":{"audiobooks":"102"}}})", bhb, &bhbError);
        QList<TorrentResult> mixed = TankorentSiteParse::rows(bhb, R"({"results":[
          {"name":"Sherlock audiobook","info_hash":"1111111111111111111111111111111111111111","category":102},
          {"name":"Sherlock film","info_hash":"2222222222222222222222222222222222222222","category":207}]})",
          QUrl(QStringLiteral("https://bhb.example/")));
        QList<TorrentResult> untouched = mixed;
        TankorentSiteParse::keepRequestedCategory(bhb, mixed, QStringLiteral("102"));
        check(bhbOk && mixed.size() == 1 && mixed.first().title == QLatin1String("Sherlock audiobook"),
              "keepOnly drops rows outside the asked category (numeric category read as text)");
        TankorentSiteParse::keepRequestedCategory(bhb, untouched, QString());
        check(untouched.size() == 2, "keepOnly with no category asked keeps everything");
        bhb.keepRequestedCategory = false;
        QList<TorrentResult> plain = TankorentSiteParse::rows(bhb, R"({"results":[
          {"name":"a","info_hash":"1111111111111111111111111111111111111111","category":102},
          {"name":"b","info_hash":"2222222222222222222222222222222222222222","category":207}]})",
          QUrl(QStringLiteral("https://bhb.example/")));
        TankorentSiteParse::keepRequestedCategory(bhb, plain, QStringLiteral("102"));
        check(plain.size() == 2, "sites without keepOnly are never filtered by the engine");
    }
    if (!rows.isEmpty()) {
        const TorrentResult &r = rows.first();
        check(r.infoHash == QLatin1String("0123456789abcdef0123456789abcdef01234567"), "hash is canonical lowercase");
        check(r.magnetUri.startsWith(QLatin1String("magnet:?xt=urn:btih:0123456789abcdef")), "magnet is built from the hash");
        check(r.sizeBytes == 524288 && r.seeders == 11 && r.leechers == 2, "counts are read");
        check(r.publishDate.toSecsSinceEpoch() == 1700000000, "unix date string is read");
        check(r.sourceKey == QLatin1String("piratebay") && r.sourceName == QLatin1String("PirateBay"),
              "source id and name stay stable");
        check(r.categoryId == QLatin1String("601") && r.category == QLatin1String("ebook"), "category is labelled");
    }

    TankorentSite nyaa;
    check(TankorentSite::fromJson(kNyaa, nyaa, &error), "Nyaa site file loads");
    const QList<TorrentResult> nrows = TankorentSiteParse::rows(nyaa, kNyaaRss, QUrl("https://nyaa.si/?page=rss"));
    check(nrows.size() == 2, "both RSS items with hashes are read");
    if (!nrows.isEmpty()) {
        const TorrentResult &r = nrows.first();
        check(r.title == QLatin1String("[1r0n] One Piece v01 (Digital)"), "RSS title is read");
        check(r.infoHash == QString(40, QLatin1Char('a')), "namespaced nyaa:infoHash is read");
        check(r.seeders == 42 && r.sizeBytes == qint64(1.5 * 1024 * 1024 * 1024), "nyaa counts and GiB size are read");
        check(r.detailsUrl == QLatin1String("https://nyaa.si/view/1"), "details URL inside the fence is kept");
        check(r.publishDate.isValid(), "RFC 2822 date is read");
    }
    if (nrows.size() == 2)
        check(nrows.at(1).detailsUrl.isEmpty(), "details URL outside the host fence is dropped");

    QNetworkAccessManager nam;
    check(TankorentSiteParse::fillTemplate(nyaa.path,
              {{QStringLiteral("query"), QStringLiteral("one piece & co")},
               {QStringLiteral("category"), QStringLiteral("3_1")},
               {QStringLiteral("trustedOnly"), QStringLiteral("0")}}, true)
              == QLatin1String("/?page=rss&q=one%20piece%20%26%20co&c=3_1&f=0"),
          "query is percent-encoded into the path");

    TankorentSite bad;
    check(!TankorentSite::fromJson(R"({"format":2})", bad, &error), "a newer format is refused");
    check(!TankorentSite::fromJson(QByteArray(kPirateBay).replace("https://apibay.org", "http://apibay.org"), bad, &error),
          "plain-http mirrors are refused");
    check(TankorentSite::fromJson(QByteArray(kPirateBay).replace("\"json\"", "\"html\""), bad, &error)
              && bad.engineSupports(),
          "html sites load and run on the engine");

    {
        // Web pages: rows by selector, label fields, "all" fields, and the resolve stage.
        TankorentSite page;
        QString pageError;
        const bool pageOk = TankorentSite::fromJson(R"({"format":1,"id":"pages","name":"Pages","version":"1",
          "access":"public","links":"torrent","mirrors":{"urls":["https://pages.example"]},
          "search":{"request":{"path":"/?s={query}","lowercaseQuery":true},"response":"html","rows":"div.post",
            "fields":{"title":{"from":"h2 a"},"detailsUrl":{"from":"h2 a","attr":"href","parse":"url"}}},
          "resolve":{"request":{"path":"{detailsUrl}"},"response":"html",
            "fields":{"title":{"from":"h1"},"infoHash":{"from":"td","label":"Info Hash"},
              "trackers":{"from":"td","label":"Tracker","all":true},
              "size":{"from":"td","label":"Combined File Size","parse":"size"},
              "narrator":{"from":"span.narrator","all":true}}}})", page, &pageError);
        check(pageOk && page.resolve.present && page.lowercaseQuery, "site with a resolve stage loads");
        const QList<TorrentResult> listed = TankorentSiteParse::rows(page, R"(<html><body>
          <div class="post"><h2><a href="/abss/one/">Book One - Author</a></h2></div>
          <div class="decoy"><h2><a href="/abss/decoy/">Decoy</a></h2></div>
          <div class="post"><h2><a href="https://elsewhere.example/abss/two/">Off-site</a></h2></div>
          <div class="post"><h2><a href="/abss/one/">Book One again</a></h2></div></body></html>)",
          QUrl(QStringLiteral("https://pages.example/?s=x")));
        check(listed.size() == 1 && listed.first().detailsUrl == QLatin1String("https://pages.example/abss/one/")
                  && listed.first().infoHash.isEmpty(),
              "html rows: only matching blocks, off-site links fenced, hashless rows kept for resolve, deduped by link");
        const QHash<QString, QString> facts = TankorentSiteParse::resolveDetail(page, R"(<html><body>
          <h1>Book One</h1><span class="narrator">A Reader</span><span class="narrator">B Reader</span>
          <table><tr><td>Combined File Size:</td><td><span>876.59</span> MBs</td></tr>
          <tr><td>Tracker:</td><td>udp://one.example:80/announce</td></tr>
          <tr><td>Tracker:</td><td>http://two.example/announce</td></tr>
          <tr><td> Info Hash: </td><td>2F1C3573D617CD7DBB3BB23E330AD3BB04A639F6</td></tr></table></body></html>)",
          QUrl(QStringLiteral("https://pages.example/abss/one/")));
        check(facts.value(QStringLiteral("infoHash")) == QLatin1String("2f1c3573d617cd7dbb3bb23e330ad3bb04a639f6")
                  && facts.value(QStringLiteral("magnet")).startsWith(QLatin1String("magnet:?xt=urn:btih:2f1c"))
                  && facts.value(QStringLiteral("size")) == QLatin1String("876590000")
                  && facts.value(QStringLiteral("trackers")) == QLatin1String("udp://one.example:80/announce, http://two.example/announce")
                  && facts.value(QStringLiteral("narrator")) == QLatin1String("A Reader, B Reader"),
              "resolve reads the labelled hash, the size in MBs, every narrator, and builds the magnet");
        QString noHash;
        check(TankorentSiteParse::resolveDetail(page, "<html><h1>No hash</h1></html>",
                                                QUrl(QStringLiteral("https://pages.example/x/")), &noHash).isEmpty()
                  && noHash.contains(QLatin1String("page_changed")),
              "a detail page without a hash is reported as a changed page");
        check(TankorentSiteResolver::requestUrl(page, QStringLiteral("https://pages.example/abss/one/")).isValid()
                  && !TankorentSiteResolver::requestUrl(page, QStringLiteral("https://evil.example/abss/one/")).isValid(),
              "the resolve address stays inside the site's hosts");
        check(TankorentSiteParse::size(QStringLiteral("876.59 MBs")) == 876590000, "size reads plural units");
    }
    {
        // LibGen's table: the bold line above a title is its series, and most books have none.
        TankorentSite library;
        QString why;
        check(TankorentSite::fromJson(R"JSON({"format":1,"id":"library","name":"Library","version":"1",
          "access":"public","links":"direct","mirrors":{"urls":["https://library.example"]},
          "search":{"request":{"path":"/?req={query}"},"response":"html","rows":"#t > tbody > tr",
            "fields":{"title":{"from":"td:nth-child(1) a[href^=\"edition.php\"]"},"series":{"from":"td:nth-child(1) > b"},
              "publisher":{"from":"td:nth-child(2)"},"detailsUrl":{"from":"td:nth-child(3) a","attr":"href","parse":"url"}}},
          "resolve":{"request":{"path":"{detailsUrl}"},"response":"html",
            "fields":{"downloadUrl":{"from":"a","attr":"href","parse":"url"}}}})JSON", library, &why), "a library's site file loads");
        const auto books = TankorentSiteParse::rows(library, R"(<table id="t"><tbody>
          <tr><td><b>SparkNotes Literature Guide</b><br><a href="edition.php?id=1">1984, George Orwell <i></i></a>
            <nobr><span><a title="x">b</a></span></nobr></td><td>Spark Publishing</td><td><a href="/ads.php?md5=1">1</a></td></tr>
          <tr><td><a href="edition.php?id=2">1984</a></td><td></td><td><a href="/ads.php?md5=2">1</a></td></tr></tbody></table>)",
          QUrl(QStringLiteral("https://library.example/")));
        check(books.size() == 2 && books[0].title == QLatin1String("1984, George Orwell")
                  && books[0].facts.value(QStringLiteral("series")) == QLatin1String("SparkNotes Literature Guide")
                  && books[0].facts.value(QStringLiteral("publisher")) == QLatin1String("Spark Publishing")
                  && !books[1].facts.contains(QStringLiteral("series")) && !books[1].facts.contains(QStringLiteral("publisher")),
              "a direct row says its series and publisher, and nothing when it has none");

        // Pirate Bay: a row has its hash, and its number leads to a JSON page with the description.
        TankorentSite bay;
        check(TankorentSite::fromJson(R"({"format":1,"id":"bay","name":"Bay","version":"1",
          "access":"public","links":"torrent","mirrors":{"urls":["https://bay.example"]},
          "search":{"request":{"path":"/q.php?q={query}"},"response":"json","rows":".",
            "fields":{"title":{"from":"name"},"infoHash":{"from":"info_hash"},"detailsUrl":{"from":"id"}}},
          "resolve":{"request":{"path":"https://bay.example/t.php?id={detailsUrl}"},"response":"json",
            "fields":{"title":{"from":"name"},"infoHash":{"from":"info_hash"},"description":{"from":"descr"}}}})", bay, &why),
              "a site whose detail page is JSON loads");
        const auto shared = TankorentSiteParse::rows(bay,
            R"([{"id":"42","name":"A Book","info_hash":"0123456789ABCDEF0123456789ABCDEF01234567"}])", QUrl(QStringLiteral("https://bay.example/q.php")));
        check(shared.size() == 1 && shared[0].detailsUrl == QLatin1String("42") && !shared[0].magnetUri.isEmpty()
                  && TankorentSiteResolver::requestUrl(bay, shared[0].detailsUrl) == QUrl(QStringLiteral("https://bay.example/t.php?id=42")),
              "its number becomes the page's address");
        check(TankorentSiteParse::resolveDetail(bay, R"({"id":42,"name":"A Book","descr":"An abridged\n reading.",
                  "info_hash":"0123456789ABCDEF0123456789ABCDEF01234567"})", QUrl(QStringLiteral("https://bay.example/t.php?id=42")))
                  .value(QStringLiteral("description")) == QLatin1String("An abridged reading."), "which gives the description");
    }

    // Routing: with Pirate Bay's file installed, search uses the engine for it
    // and keeps the Worker for the others.
    QTemporaryDir dir;
    QFile f(dir.filePath(QStringLiteral("piratebay.json")));
    f.open(QIODevice::WriteOnly);
    f.write(kPirateBay);
    f.close();
    QFile junk(dir.filePath(QStringLiteral("broken.json")));
    junk.open(QIODevice::WriteOnly);
    junk.write("{ not json");
    junk.close();
    QStringList errors;
    const auto catalog = TankorentSiteCatalog::load(dir.path(), &errors);
    check(catalog.size() == 1 && errors.size() == 1, "catalog loads good files and reports broken ones");

    struct Peek : TankorentSearchService {
        using TankorentSearchService::TankorentSearchService;
        using TankorentSearchService::buildIndexersFor;
    };
    Peek service(&nam);
    service.setSitesDirectory(dir.path());
    const QList<TorrentIndexer *> built = service.buildIndexersFor(QStringLiteral("books"), QStringLiteral("all"));
    bool pbEngine = false, othersWorker = true;
    for (TorrentIndexer *idx : built) {
        if (idx->id() == QLatin1String("piratebay"))
            pbEngine = qobject_cast<TankorentSiteIndexer *>(idx) != nullptr;
        else
            othersWorker = othersWorker && qobject_cast<TankorentWorkerIndexer *>(idx) != nullptr;
        delete idx;
    }
    check(pbEngine, "installed Pirate Bay file routes Pirate Bay through the engine");
    check(othersWorker, "sources without a file keep the Worker");

    // Delivery: the add-on's /v1/sites payload becomes the installed files.
    check(TankorentSiteSync::sitesUrlFor(QUrl("https://w.example/manifest.json"))
              == QUrl("https://w.example/v1/sites"),
          "site list address sits beside the add-on manifest");
    check(!TankorentSiteSync::sitesUrlFor(QUrl("http://w.example/manifest.json")).isValid(),
          "plain-http add-ons get no site files");
    QTemporaryDir installDir;
    QFile stale(installDir.filePath(QStringLiteral("oldsite.json")));
    stale.open(QIODevice::WriteOnly);
    stale.write("{}");
    stale.close();
    const QByteArray payload = QByteArray(R"({"contractVersion":1,"sites":[)") + kPirateBay + "," + kNyaa
        + R"(,{"format":9,"id":"future"}]})";
    QString installError;
    const int written = TankorentSiteSync::install(payload, installDir.path(), &installError);
    const auto installed = TankorentSiteCatalog::load(installDir.path());
    check(written == 2 && installed.size() == 2 && installed.contains(QStringLiteral("nyaa")),
          "valid site files install, a newer-format file is skipped");
    check(!QFile::exists(installDir.filePath(QStringLiteral("oldsite.json"))),
          "files the add-on no longer lists are removed");
    check(TankorentSiteSync::install("{ broken", installDir.path(), &installError) == -1
              && TankorentSiteCatalog::load(installDir.path()).size() == 2,
          "a broken download leaves the installed files alone");
    TankorentSiteSync sync(&nam, installDir.path());
    sync.clear();
    check(TankorentSiteCatalog::load(installDir.path()).isEmpty(), "removing Tankorent deletes its site files");

    SiteNetwork network;
    network.sites = payload;
    TankorentSiteSync installing(&network, installDir.path());
    QJSEngine js;
    TankorentSiteBridge bridge(&network, installDir.path(), nullptr, &installing);
    QJSEngine::setObjectOwnership(&bridge, QJSEngine::CppOwnership);
    js.globalObject().setProperty("sites", js.newQObject(&bridge));
    installing.sync(QUrl("https://w.example/manifest.json"));
    const auto callbacks = js.evaluate("var completed=0, missing=0; (function(rows, e) {"
                                       " ++completed; if(e==='not-installed') ++missing; })");
    bridge.search("piratebay", "test", "books", callbacks);
    bridge.cancel(bridge.search("piratebay", "test", "audiobooks", callbacks));
    QEventLoop wait;
    QTimer::singleShot(600, &wait, &QEventLoop::quit);
    wait.exec();
    check(network.searches == 1 && js.evaluate("completed===1 && missing===0").toBool(),
          "first searches wait for site delivery and respect cancellation");
    installing.clear();
    network.sites = "{}";
    installing.sync(QUrl("https://w.example/manifest.json"));
    bridge.search("piratebay", "test", "books", callbacks);
    QTimer::singleShot(200, &wait, &QEventLoop::quit);
    wait.exec();
    check(network.searches == 1 && js.evaluate("completed===2 && missing===1").toBool(),
          "a failed site install releases the waiting search once");
}

int live(const QString &sitesDir)
{
    QNetworkAccessManager nam;
    const auto sites = TankorentSiteCatalog::load(sitesDir);
    const QList<QPair<QString, QString>> runs{
        {QStringLiteral("piratebay"), QStringLiteral("sherlock holmes")},
        {QStringLiteral("torrentscsv"), QStringLiteral("sherlock")},
        {QStringLiteral("exttorrents"), QStringLiteral("sherlock")},
        {QStringLiteral("nyaa"), QStringLiteral("one piece")},
        {QStringLiteral("blackholebay"), QStringLiteral("sherlock holmes")},
        {QStringLiteral("audiobookbay"), QStringLiteral("Sherlock Holmes")}};
    for (const auto &run : runs) {
        if (!sites.contains(run.first)) {
            check(false, qPrintable(QStringLiteral("%1 site file present").arg(run.first)));
            continue;
        }
        TankorentSiteIndexer indexer(&nam, sites.value(run.first));
        QEventLoop loop;
        QList<TorrentResult> got;
        QString err;
        QObject::connect(&indexer, &TorrentIndexer::searchFinished, &loop,
                         [&](const QList<TorrentResult> &r) { got = r; loop.quit(); });
        QObject::connect(&indexer, &TorrentIndexer::searchError, &loop,
                         [&](const QString &e) { err = e; loop.quit(); });
        QTimer::singleShot(45000, &loop, &QEventLoop::quit);
        const bool audio = run.first == QLatin1String("blackholebay") || run.first == QLatin1String("audiobookbay");
        const QString media = audio ? QStringLiteral("audiobooks") : QStringLiteral("books");
        indexer.search(run.second, 30, sites.value(run.first).categoryFor(media));
        loop.exec();
        std::cerr << "  " << qPrintable(run.first) << ": " << got.size() << " results"
                  << (err.isEmpty() ? "" : " error: ") << qPrintable(err) << '\n';
        for (int i = 0; i < qMin(2, got.size()); ++i)
            std::cerr << "    " << qPrintable(got.at(i).title.left(70)) << "  S" << got.at(i).seeders << '\n';
        check(err.isEmpty() && got.size() >= 3, qPrintable(QStringLiteral("%1 answers live through the engine").arg(run.first)));
        if (sites.value(run.first).resolve.present && !got.isEmpty()) {
            TankorentSiteResolver resolver(&nam);
            QEventLoop wait;
            QHash<QString, QString> facts;
            QString why;
            QObject::connect(&resolver, &TankorentSiteResolver::resolved, &wait,
                             [&](const QString &, const QHash<QString, QString> &v) { facts = v; wait.quit(); });
            QObject::connect(&resolver, &TankorentSiteResolver::failed, &wait,
                             [&](const QString &, const QString &r) { why = r; wait.quit(); });
            QTimer::singleShot(45000, &wait, &QEventLoop::quit);
            resolver.resolve(sites.value(run.first), got.first().detailsUrl);
            wait.exec();
            std::cerr << "    resolve: " << qPrintable(facts.value(QStringLiteral("infoHash")))
                      << " narrator=" << qPrintable(facts.value(QStringLiteral("narrator")))
                      << " edition=" << qPrintable(facts.value(QStringLiteral("edition")))
                      << " trackers=" << qPrintable(facts.value(QStringLiteral("trackers")))
                      << (why.isEmpty() ? "" : " error: ") << qPrintable(why) << '\n';
            check(facts.value(QStringLiteral("infoHash")).size() == 40,
                  qPrintable(QStringLiteral("%1 detail page gives the hash live").arg(run.first)));
        }
    }

    // Biblio's audiobook editions end to end: qml/AudiobookReleases.js through
    // the TankorentSites bridge, against the live site.
    {
        QJSEngine js;
        TankorentSiteBridge bridge(&nam, sitesDir);
        QJSEngine::setObjectOwnership(&bridge, QJSEngine::CppOwnership);
        js.globalObject().setProperty(QStringLiteral("TankorentSites"), js.newQObject(&bridge));
        QFile file(QDir(sitesDir).absoluteFilePath(QStringLiteral("../../../qml/AudiobookReleases.js")));
        check(file.open(QIODevice::ReadOnly), "AudiobookReleases.js found");
        QString code = QString::fromUtf8(file.readAll()).replace(QStringLiteral(".pragma library"), QString());
        js.globalObject().setProperty(QStringLiteral("console"), js.newObject());
        js.evaluate(QStringLiteral("console.warn = function() {}; console.log = function() {};"));
        const QJSValue loaded = js.evaluate(code);
        check(!loaded.isError(), qPrintable(QStringLiteral("AudiobookReleases.js loads: %1").arg(loaded.toString())));
        js.evaluate(QStringLiteral(
            "var out = null;"
            "var a = adapter(TankorentSites);"
            "a.search('sherlock holmes', 1, function(page, err) {"
            "  if (err || !page.rows.length) { out = { err: err || 'no rows' }; return; }"
            "  var row = page.rows[0];"
            "  a.detail(row.slug, function(facts, e) { out = { row: row, facts: facts, err: e || '' }; });"
            "});"));
        QEventLoop wait;
        QTimer poll;
        QObject::connect(&poll, &QTimer::timeout, &wait, [&] {
            if (!js.globalObject().property(QStringLiteral("out")).isNull()) wait.quit();
        });
        poll.start(100);
        QTimer::singleShot(90000, &wait, &QEventLoop::quit);
        wait.exec();
        const QJSValue out = js.globalObject().property(QStringLiteral("out"));
        const QJSValue facts = out.property(QStringLiteral("facts"));
        std::cerr << "  biblio adapter: " << qPrintable(out.property(QStringLiteral("row")).property(QStringLiteral("title")).toString())
                  << " | " << qPrintable(facts.property(QStringLiteral("infoHash")).toString())
                  << " | narrators " << facts.property(QStringLiteral("narrator")).property(QStringLiteral("length")).toInt()
                  << " | " << qPrintable(facts.property(QStringLiteral("abridgement")).toString())
                  << " | " << qPrintable(facts.property(QStringLiteral("size")).toString())
                  << (out.property(QStringLiteral("err")).toString().isEmpty() ? "" : " error: ")
                  << qPrintable(out.property(QStringLiteral("err")).toString()) << '\n';
        check(facts.property(QStringLiteral("infoHash")).toString().size() == 40
                  && !out.property(QStringLiteral("row")).property(QStringLiteral("slug")).toString().isEmpty(),
              "Biblio's audiobook adapter searches and opens a book page live");
    }
    return failures;
}
} // namespace

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QCoreApplication::setOrganizationName(QStringLiteral("ColosseumTankorentSiteEngineHarness"));
    QSettings::setDefaultFormat(QSettings::IniFormat);
    const QStringList args = app.arguments();
    const int liveAt = args.indexOf(QStringLiteral("--live"));
    if (liveAt >= 0 && liveAt + 1 < args.size())
        return live(args.at(liveAt + 1)) ? 1 : 0;
    deterministic();
    std::cerr << (failures ? "FAILED " : "PASSED ") << failures << " failure(s)\n";
    return failures ? 1 : 0;
}
