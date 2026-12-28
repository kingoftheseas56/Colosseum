#include "SessionStore.h"
#include "feria/FeriaBrowserPolicy.h"
#include "feria/FeriaRequestRules.h"
#include "feria/FeriaHostList.h"
#include "feria/FeriaTrackerBaselineValidation.h"
#include "feria/FeriaShareLink.h"
#include <QtTest>
#include <QUrlQuery>

class FoundationPolicyTest : public QObject {
    Q_OBJECT
private slots:
    void independentAdoptionRequiresPatchedRegisteredRuntime() {
        FeriaBrowserPolicy policy;
        QObject view;
        bool repaired = true;
        QVERIFY(QMetaObject::invokeMethod(&policy, "independentAdoptionAvailable",
            Q_RETURN_ARG(bool, repaired), Q_ARG(QObject *, &view)));
        QVERIFY(!repaired);
        policy.registerRuntimeView(&view);
        QVERIFY(QMetaObject::invokeMethod(&policy, "independentAdoptionAvailable",
            Q_RETURN_ARG(bool, repaired), Q_ARG(QObject *, &view)));
        QVERIFY(!repaired);
        view.setProperty("_colosseumAdoptionInputRebound", "true");
        QMetaObject::invokeMethod(&policy, "independentAdoptionAvailable",
            Q_RETURN_ARG(bool, repaired), Q_ARG(QObject *, &view));
        QVERIFY(!repaired);
        view.setProperty("_colosseumAdoptionInputRebound", true);
        QMetaObject::invokeMethod(&policy, "independentAdoptionAvailable",
            Q_RETURN_ARG(bool, repaired), Q_ARG(QObject *, &view));
        QVERIFY(repaired);
    }
    void bundledTrackerRules() {
        using namespace FeriaRequestRules;
        const auto &list = trackerBaseline();
        QCOMPARE(list.size(), trackerBaselineExpectedCount());
        QVERIFY(list.size() >= 50000);
        for (const auto &ip : QStringList{"127.1", "10.0.1", "192.168.1", "0x7f.1", "0177.0.0.1"})
            QVERIFY(!validTrackerDomain(ip));
        QVERIFY(validTrackerDomain("abc.example"));
        QVERIFY(validTrackerDomain("abc.xn--p1ai"));
        const QSet<QString> fixture{"tracker.example"};
        const QUrl site("https://reader.example/page");
        const QUrl tracker("https://tracker.example/p");
        Match hit;
        QVERIFY(matches({}, {}, site, tracker, &hit, fixture));
        QCOMPARE(hit.rule, QStringLiteral("tracker.example"));
        QVERIFY(matches({}, {}, site, QUrl("https://child.tracker.example/p"), nullptr, fixture));
        QVERIFY(!matches({}, {}, site, QUrl("https://nottracker.example/p"), nullptr, fixture));
        QVERIFY(!matches({}, {}, tracker, tracker, nullptr, fixture));
        QVERIFY(!matches({}, {siteOrigin(site)}, site, tracker, nullptr, fixture));
        QVERIFY(!matches({}, {}, site, tracker, nullptr, fixture, {{siteOrigin(site), {"tracker.example"}}}));
    }
    void hostListFormat() {
        const auto rules = FeriaHostList::parse(
            "\xef\xbb\xbf# local file\r\n\n"
            "0.0.0.0 ADS.example ads2.example  # note\r\n"
            "127.0.0.1 ads.example\n"
            "::1 second.example\n"
            "first.example\n"
            "localhost\n127.0.0.1\n8.8.8.8 invalid.example\n"
            "bad.example##.element\n||rule.example^\n@@||allow.example^\n"
            "bad-.example\n*.example.com\nhttps://url.example/path\n");
        QCOMPARE(rules.hosts, QSet<QString>({"ads.example", "ads2.example", "second.example", "first.example"}));
        QCOMPARE(rules.duplicates, 1);
        QCOMPARE(rules.skipped, 9);
        QCOMPARE(rules.examples.size(), 3);
        QVERIFY(FeriaHostList::parse(QByteArray(FeriaHostList::maxBytes + 1, 'a')).tooLarge);
        QVERIFY(FeriaHostList::parse(QByteArray("a.example\n") + char(0xff)).hosts.isEmpty());
        const QUrl app("https://reading.example:8080");
        const QUrl tracker("https://log.ads.example/t");
        FeriaRequestRules::Match hit;
        QVERIFY(FeriaRequestRules::matches({}, {}, app, tracker, &hit, rules.hosts));
        QCOMPARE(hit.rule, QStringLiteral("ads.example"));
        QVERIFY(!FeriaRequestRules::matches({}, {"https://reading.example:8080"}, app, tracker, nullptr, rules.hosts));
        QVERIFY(!FeriaRequestRules::matches({}, {}, tracker, tracker, nullptr, rules.hosts));
        QVERIFY(!FeriaRequestRules::matches({}, {}, app, QUrl("https://notads.example"), nullptr, rules.hosts));
    }
    void importedRuleExceptions() {
        const auto imported = FeriaHostList::parse(
            "stats.localhost\nother.localhost\ncdn.stats.localhost\ndoubleclick.net\n").hosts;
        QCOMPARE(imported.size(), 4);
        const QUrl page("https://reading.example:8443/book");
        const FeriaRequestRules::AllowedHostRules allowed{
            {"https://reading.example:8443", {"stats.localhost", "doubleclick.net"}}};
        const auto defaults = FeriaRequestRules::rules({});
        const QUrl stats("https://img.stats.localhost/a");
        FeriaRequestRules::Match hit;
        auto blocked = [&](const QUrl &top, const QUrl &request) {
            return FeriaRequestRules::matches(defaults, {}, top, request, &hit, imported, allowed);
        };
        QVERIFY(!blocked(page, stats));
        QVERIFY(!blocked(page, QUrl("https://stats.localhost/b")));
        QVERIFY(blocked(page, QUrl("https://other.localhost/")));
        QVERIFY(blocked(page, QUrl("https://cdn.stats.localhost/")));
        QCOMPARE(hit.rule, QStringLiteral("cdn.stats.localhost"));
        QVERIFY(blocked(QUrl("https://reading.example"), stats));
        QVERIFY(blocked(QUrl("http://reading.example:8443"), stats));
        QVERIFY(blocked(QUrl("https://sub.reading.example:8443"), stats));
        QVERIFY(blocked(page, QUrl("https://doubleclick.net/"))); // built-in rule wins
        QVERIFY(FeriaRequestRules::matches({"stats.localhost"}, {}, page, stats, &hit, imported, allowed));
        QVERIFY(FeriaRequestRules::matches({"localhost"}, {}, page, stats, &hit, imported, allowed));
        QCOMPARE(hit.rule, QStringLiteral("localhost")); // manual parent still applies
        QVERIFY(FeriaRequestRules::matches(defaults, {}, page, stats, &hit, imported));
        QVERIFY(!FeriaRequestRules::matches(defaults, {"https://reading.example:8443"},
            page, QUrl("https://other.localhost/"), &hit, imported, allowed));
    }
    void importedRuleLimits() {
        using FeriaRequestRules::validAllowedHostRules;
        QVERIFY(validAllowedHostRules("stats.localhost other.localhost"));
        for (const auto &text : {"", "localhost", "127.0.0.1", "stats.localhost stats.localhost",
                                 "*.localhost", "Stats.localhost", "stats.localhost ", "stats.localhost/a"})
            QVERIFY(!validAllowedHostRules(text));
        QStringList names;
        for (int i = 0; i < 32; ++i) names.append(QString::number(i) + ".example");
        QVERIFY(validAllowedHostRules(names.join(' ')));
        names.append("extra.example");
        QVERIFY(!validAllowedHostRules(names.join(' ')));
    }
    void hostListOwnership() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto root = dir.filePath("account");
        const auto source = dir.filePath("source.txt");
        const auto list = QUrl::fromLocalFile(source);
        QFile input(source);
        QVERIFY(input.open(QIODevice::WriteOnly));
        input.write("one.example\ntwo.example\n");
        input.close();
        FeriaBrowserPolicy policy;
        policy.setStorageRoot(root);
        QVERIFY(!policy.reviewHostList(QUrl("https://example.org/list.txt")).contains("token"));
        QVERIFY(!policy.reviewHostList(QUrl("file://server/share/list.txt")).contains("token"));
        const auto stale = policy.reviewHostList(list).value("token").toString();
        QVERIFY(!stale.isEmpty());
        QCOMPARE(policy.hostListInfo().value("count").toInt(), 0);
        policy.setStorageRoot(dir.filePath("different"));
        QVERIFY(!policy.applyHostList(stale));
        policy.setStorageRoot(root);
        const auto cancelled = policy.reviewHostList(list).value("token").toString();
        policy.discardHostListReview(cancelled);
        QVERIFY(!policy.applyHostList(cancelled));
        const auto old = policy.reviewHostList(list).value("token").toString();
        const auto accepted = policy.reviewHostList(list).value("token").toString();
        QVERIFY(!policy.applyHostList(old));
        // Only apply the domains actually reviewed, even if the input changes.
        QVERIFY(input.open(QIODevice::WriteOnly | QIODevice::Truncate));
        input.write("three.example\n");
        input.close();
        QVERIFY(policy.applyHostList(accepted));
        QVERIFY(!policy.applyHostList(accepted));
        QCOMPARE(policy.hostListInfo().value("count").toInt(), 2);
        const auto version = policy.hostListInfo().value("revision").toString();
        const auto next = policy.reviewHostList(list).value("token").toString();
        QVERIFY(policy.applyHostList(next));
        QVERIFY(!policy.removeHostList(version));
        FeriaBrowserPolicy restart;
        restart.setStorageRoot(root);
        const auto stored = restart.hostListInfo();
        QCOMPARE(stored.value("count").toInt(), 1);
        QVERIFY(!stored.value("invalid").toBool());
        QVERIFY(restart.removeHostList(stored.value("revision").toString()));
        QCOMPARE(restart.hostListInfo().value("count").toInt(), 0);
        QVERIFY(input.open(QIODevice::ReadOnly));
        QCOMPARE(input.readAll(), QByteArray("three.example\n"));
    }
    void reviewDownloadsBeforeWriting() {
        FeriaBrowserPolicy policy;
        const QUrl url("https://user@files.example:8443/hidden/name?token=private#id");
        const auto origin = QStringLiteral("https://files.example:8443");
        auto review = [&](const QString &name, const QString &type = {}) {
            return policy.downloadReview(name, type, url);
        };
        QVERIFY(review(QString::fromUtf8("봄 阅读 📕.pdf"), "application/octet-stream").isEmpty());
        QVERIFY(review("summer.guide (1).mp4").isEmpty());
        for (const auto &name : QStringList{"album.pdf.EXE", "mail.lnk", "game.Jar", "work.docm",
                                           "music.url", "file.iso", "book.ps1", "book.appimage"}) {
            const auto item = review(name);
            QVERIFY2(item.value("review").toBool(), qPrintable(name));
            QCOMPARE(item.value("name").toString(), name);
            QCOMPARE(item.value("source").toString(), origin);
        }
        const auto disguised = review("note.txt", "application/X-MSDOWNLOAD; charset=utf-8");
        QVERIFY(disguised.value("review").toBool());
        QCOMPARE(disguised.value("type").toString(), QStringLiteral("application/x-msdownload"));
        QCOMPARE(disguised.value("source").toString(), origin);
        QVERIFY(!disguised.value("nativePicker").toBool()); // no GUI
        const auto key = disguised.value("resource").toString();
        QCOMPARE(key.size(), 64);
        QVERIFY(!key.contains("private"));
        QUrl other = url;
        other.setQuery("token=changed");
        QVERIFY(policy.downloadReview("note.txt", "application/x-msdownload", other)
                    .value("resource").toString() != key);
        QCOMPARE(policy.downloadReview("work.msi", {}, QUrl("blob:https://files.example:8443/opaque"))
                     .value("source").toString(), origin);
        QVERIFY(policy.downloadReview("work.msi", {}, QUrl("data:,untrusted"))
                    .value("source").toString().isEmpty());
        QStringList invalid{"", "..", "name.", "book.pdf ", "book.pdf:backup", "a\\file", "a/file",
                            "test\n.txt", "report\u202efdp.txt", "\u2066report\u2069.pdf"};
#ifdef Q_OS_WIN
        invalid << "LPT1.doc" << "NuL" << "COM\u00b2.mp4" << "Aux .png" << "name?.txt";
#endif
        for (const auto &name : invalid) {
            QVERIFY2(review(name).value("blocked").toBool(), qPrintable(name));
            QVERIFY(!policy.canOpenDownload(QDir::temp().filePath(name)));
        }
    }
    void concurrentDownloadTargets() {
        FeriaBrowserPolicy policy;
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto choose = [&](const QString &name, const QStringList &active = {}, bool chosen = false) {
            return policy.availableDownloadName(dir.path(), name, active, chosen);
        };
        const QStringList active{dir.filePath("file.txt")};
        QCOMPARE(choose("file.txt", {}), "file.txt");
        QCOMPARE(choose("file.txt", active), "file (1).txt");
        QVERIFY(choose("file.txt", active, true).isEmpty());
        QVERIFY(choose("file.txt.download", active, true).isEmpty());
        QVERIFY(choose("file.txt", {dir.filePath("file.txt.download")}, true).isEmpty());
        QCOMPARE(choose(".notes", {dir.filePath(".notes")}), ".notes (1)");
        QCOMPARE(choose("report", {dir.filePath("report")}), "report (1)");
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
        QCOMPARE(choose("FILE.TXT", active), "FILE (1).TXT");
#endif
        QFile previous(dir.filePath("file (1).txt"));
        QVERIFY(previous.open(QIODevice::WriteOnly));
        previous.close();
        QFile temp(dir.filePath("file (2).txt.download"));
        QVERIFY(temp.open(QIODevice::WriteOnly));
        temp.close();
        QCOMPARE(choose("file.txt", active), "file (3).txt");
        QCOMPARE(choose("file (1).txt", {}, true), "file (1).txt");
        QVERIFY(choose("file (2).txt", {}, true).isEmpty());
        QVERIFY(choose("../escape").isEmpty());
        QVERIFY(choose("sub\\file.txt").isEmpty());
        QVERIFY(choose("").isEmpty());
        QVERIFY(choose("bad.").isEmpty());
    }
    void downloadOpenBoundary() {
        FeriaBrowserPolicy policy;
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString media = dir.filePath("my lecture.MP4");
        QVERIFY(policy.canOpenDownload(media));
        QVERIFY(policy.canOpenDownload(dir.filePath("shelf.epub")));
        QVERIFY(!policy.canOpenDownload(dir.filePath("lecture.pdf.exe")));
        QVERIFY(!policy.canOpenDownload(dir.filePath("lecture.url")));
        QVERIFY(!policy.canOpenDownload(dir.filePath("lecture.lnk")));
        QVERIFY(!policy.canOpenDownload(dir.filePath("lecture.html")));
        QVERIFY(!policy.canOpenDownload(dir.filePath("a/../lecture.pdf")));
        QVERIFY(!policy.canOpenDownload(dir.filePath("file\u202Efdp.txt")));
        QVERIFY(!policy.canOpenDownload("https://example.org/file.pdf"));
        QVERIFY(!policy.canOpenDownload("file:///example/lecture.txt"));
        QVERIFY(!policy.canOpenDownload("//server/share/lecture.mp4"));
        QVERIFY(!policy.canOpenDownload("relative.txt"));
        QVERIFY(!policy.openDownload(media, false));
        QVERIFY(!policy.openDownload("https://example.org/file.pdf", true));
        const auto result = policy.chooseDownloadTarget(nullptr, dir.path(), "new.txt", QUrl("https://example.org"));
        QVERIFY(!result.value("error").toString().isEmpty());
        QVERIFY(!result.contains("name"));
    }
    void linkDestinations() {
        FeriaBrowserPolicy policy;
        QCOMPARE(policy.linkPreview(QUrl("https://example.org:444/doc?a=1#section")), "https://example.org:444/doc?a=1#section");
        QCOMPARE(policy.linkPreview(QUrl(QString::fromUtf8("https://bücher.de/hallo"))), "https://xn--bcher-kva.de/hallo");
        QCOMPARE(policy.linkPreview(QUrl("https://example.org/%E2%80%AEcontents")), "https://example.org/%E2%80%AEcontents");
        QCOMPARE(policy.linkPreview(QUrl("https://other.example@destination.test/path")), QStringLiteral("https://destination.test/…"));
        QCOMPARE(policy.linkPreview(QUrl("https://example.org/redirect?access_token=secret")), QStringLiteral("https://example.org/…"));
        QCOMPARE(policy.linkPreview(QUrl("https://example.org/sign-in/secret")), QStringLiteral("https://example.org/…"));
        QCOMPARE(policy.linkPreview(QUrl("data:text/plain,private")), "Embedded data");
        QCOMPARE(policy.linkPreview(QUrl("javascript:void(0)")), "Page script");
        QVERIFY(policy.linkPreview(QUrl("file:///sample.html")).isEmpty());
        QVERIFY(policy.linkPreview(QUrl()).isEmpty());
        QVERIFY(policy.documentResponse(QStringLiteral("text/html")).isEmpty());
    }
    void addresses_data() {
        QTest::addColumn<QString>("input");
        QTest::addColumn<QString>("host");
        QTest::newRow("hostname") << "example.org/path" << "example.org";
        QTest::newRow("uppercase") << "HTTPS://EXAMPLE.ORG/a" << "example.org";
        QTest::newRow("localhost-port") << "localhost:8123/a" << "localhost";
        QTest::newRow("ipv6") << "[::1]:8123/a" << "::1";
        QTest::newRow("idn") << QString::fromUtf8("https://bücher.de") << QString::fromUtf8("bücher.de");
    }
    void addresses() {
        QFETCH(QString, input); QFETCH(QString, host);
        FeriaBrowserPolicy policy;
        const auto url = policy.omniboxUrl(input);
        QVERIFY(url.isValid()); QCOMPARE(url.host(), host);
    }
    void localhostBoundaries_data() {
        QTest::addColumn<QString>("input");
        QTest::addColumn<QString>("expected");
        QTest::newRow("path") << "localhost/account?code=private-token" << "http://localhost/account?code=private-token";
        QTest::newRow("query") << "localhost?code=private-token" << "http://localhost?code=private-token";
        QTest::newRow("fragment") << "localhost#section" << "http://localhost#section";
        QTest::newRow("case") << "LOCALHOST/account" << "http://localhost/account";
        QTest::newRow("word") << "localhostish" << "https://duckduckgo.com/?q=localhostish";
    }
    void localhostBoundaries() {
        QFETCH(QString, input); QFETCH(QString, expected);
        FeriaBrowserPolicy policy;
        QCOMPARE(policy.omniboxUrl(input).toString(), expected);
    }
    void httpsOnlyPages() {
        const auto page = [](const char *address, QByteArray method = "GET", bool ordinary = true) {
            return FeriaRequestRules::securePage(QUrl(address), method, ordinary);
        };
        QCOMPARE(page("http://news.example:80/a?q=hello#read"), QUrl("https://news.example/a?q=hello#read"));
        QCOMPARE(page("http://news.example:8012/b"), QUrl("https://news.example:8012/b"));
        QCOMPARE(page("https://news.example/", "POST", false), QUrl("https://news.example/"));
        QCOMPARE(page("http://localhost:1234/a"), QUrl("http://localhost:1234/a"));
        QCOMPARE(page("http://127.0.0.2:1234/a", "POST"), QUrl("http://127.0.0.2:1234/a"));
        QCOMPARE(page("http://[::1]:1234/"), QUrl("http://[::1]:1234/"));
        QCOMPARE(page("http://localhost.news.example/"), QUrl("https://localhost.news.example/"));
        QVERIFY(page("http://news.example/form", "POST").isEmpty());
        QVERIFY(page("http://news.example/form", "GET", false).isEmpty());
        QVERIFY(page("http://news.example/?signature=sample").isEmpty());
        QVERIFY(page("http://news.example/#access_token=sample").isEmpty());
        QVERIFY(page("http://name@news.example/a").isEmpty());
        QVERIFY(page("http://news.example/sign-in").isEmpty());
        FeriaBrowserPolicy policy;
        QObject other;
        QVERIFY(policy.pageTransportCounts(&other).isEmpty());
        QVERIFY(!policy.reviewSiteCookies(&other));
    }
    void scriptDocumentDuringNavigation() {
        const QUrl previous("http://127.0.0.1:8123/article");
        const QUrl next("http://localhost:8123/edition");
        using FeriaRequestRules::scriptOrigin;
        QCOMPARE(scriptOrigin(previous, next), QStringLiteral("http://localhost:8123"));
        QCOMPARE(scriptOrigin(next, previous), QStringLiteral("http://127.0.0.1:8123"));
        QCOMPARE(scriptOrigin(next, {}), QStringLiteral("http://localhost:8123"));
        QCOMPARE(scriptOrigin(next, QUrl("about:blank")), QStringLiteral("http://localhost:8123"));
        QVERIFY(scriptOrigin({}, {}).isEmpty());
    }
    void requestFilterScope() {
        const QUrl page("https://book.example.org/read");
        const QUrl beacon("https://img.metrics.example/collect");
        const auto rules = FeriaRequestRules::rules({"metrics.example"});
        FeriaRequestRules::Match hit;
        QVERIFY(FeriaRequestRules::matches(rules, {},
            QUrl("https://id@book.example.org:443/read?page=12#local"),
            QUrl("https://account.img.metrics.example/collect?visitor=secret"), &hit));
        QCOMPARE(hit.origin, QString("https://book.example.org"));
        QCOMPARE(hit.rule, QString("metrics.example"));
        QCOMPARE(FeriaRequestRules::siteOrigin(QUrl("http://[::1]:8231/main")), QString("http://[::1]:8231"));
        QVERIFY(FeriaRequestRules::siteOrigin(QUrl("file:///Users/Reader")).isEmpty());
        QVERIFY(FeriaRequestRules::siteOrigin(QUrl("data:text/plain,hello")).isEmpty());
        QVERIFY(FeriaRequestRules::matches(rules, {}, page, beacon));
        QVERIFY(FeriaRequestRules::matches(rules, {}, page, QUrl("https://analytics.google-analytics.com/g")));
        QVERIFY(!FeriaRequestRules::matches(rules, {}, page, QUrl("https://notmetrics.example/g")));
        QVERIFY(!FeriaRequestRules::matches(rules, {}, page, QUrl("https://metrics.example.org/g")));
        QVERIFY(!FeriaRequestRules::matches(rules, {}, page, QUrl("data:text/plain,test")));
        QVERIFY(!FeriaRequestRules::matches(rules, {}, QUrl("https://www.metrics.example/home"), beacon));
        QVERIFY(!FeriaRequestRules::matches(rules, {"https://book.example.org"}, page, beacon));
        QVERIFY(FeriaRequestRules::matches(rules, {"http://book.example.org"}, page, beacon));
        QVERIFY(FeriaRequestRules::matches(rules, {"https://book.example.org:5000"}, page, beacon));
        QVERIFY(!FeriaRequestRules::matches(rules, {}, QUrl(), beacon));
        FeriaBrowserPolicy policy;
        QObject other;
        QVERIFY(!policy.configureRequestFilter(&other, true, {}, {}));
        QVERIFY(policy.blockedSiteRequests(&other).isEmpty());
        policy.clearBlockedSites(nullptr);
        QCOMPARE(policy.blockedRequestCount(&other), 0ULL);
    }
    void searchEscaping() {
        FeriaBrowserPolicy policy;
        const QString text = QString::fromUtf8("music & words # + 🎵 Telugu");
        const QUrl url = policy.omniboxUrl(text);
        QCOMPARE(url.host(), "duckduckgo.com");
        QCOMPARE(QUrlQuery(url).queryItemValue("q", QUrl::FullyDecoded), text);
        QVERIFY(url.fragment().isEmpty());
        QVERIFY(url.toEncoded().contains("%2B"));
        QCOMPARE(QUrlQuery(url).queryItems().size(), 1);
        QCOMPARE(QUrlQuery(policy.omniboxUrl("httpfoo")).queryItemValue("q"), "httpfoo");
    }
    void localLinkSharing() {
        const QUrl page("https://example.org/article?one=a%26b&UtM_MeDium=paper&one=x+y&fbclid=2#part");
        const auto links = FeriaShare::forPage(page);
        QCOMPARE(links.original, QString::fromLatin1(page.toEncoded()));
        QCOMPARE(links.clean, "https://example.org/article?one=a%26b&one=x+y#part");
        QCOMPARE(links.removed, 2);
        const auto quoted = FeriaShare::forPage(page, "  one-two   & three, four#  ");
        QCOMPARE(quoted.clean, "https://example.org/article?one=a%26b&one=x+y#:~:text=one%2Dtwo%20%26%20three%2C%20four%23");
        QCOMPARE(quoted.removed, 2);
        QCOMPARE(FeriaShare::forPage(QUrl("https://a.example/?gclid=123#x")).clean, "https://a.example/#x");
        QCOMPARE(FeriaShare::forPage(QUrl("https://a.example/?mc_eid&other=utm_content")).clean,
                 "https://a.example/?other=utm_content");
        for (auto address : {"file:///file.html", "https://user@example.org/", "data:text/plain,test",
                             "https://a.example/?%74oken=1", "https://a.example/#access_token=1",
                             "https://a.example/?code=abc", "javascript:alert(1)"})
            QVERIFY2(FeriaShare::forPage(QUrl(address)).original.isEmpty(), address);
        QVERIFY(FeriaShare::forPage(page, "two\nlines").original.isEmpty());
        QVERIFY(FeriaShare::forPage(page, QString(513, 'a')).original.isEmpty());
        QVERIFY(FeriaShare::forPage(QUrl("https://a.example/" + QString(8300, 'a'))).original.isEmpty());
    }
    void siteSearchShortcuts() {
        FeriaBrowserPolicy policy;
        QVariantMap searches{{"books", QVariantMap{{"label", "Books"},
            {"pattern", "https://example.org/find?lang=en&term=%s"}}}};
        const QString words = QString::fromUtf8("C++ café & q=1 # %s");
        const auto url = policy.omniboxUrl("@Books " + words, "bing", searches);
        QCOMPARE(url.host(), "example.org");
        QCOMPARE(QUrlQuery(url).queryItemValue("term", QUrl::FullyDecoded), words);
        QCOMPARE(QUrlQuery(url).queryItems().size(), 2);
        QVERIFY(url.toEncoded().contains("%2B"));
        QCOMPARE(policy.omniboxUrl(words, "books", searches), url);
        QCOMPARE(policy.omniboxUrl("@google qt", "books", searches).host(), "www.google.com");
        QCOMPARE(policy.omniboxUrl("? @google qt", "books", searches).host(), "example.org");
        QCOMPARE(policy.omniboxUrl("feria.example", "books", searches).host(), "feria.example");
        QVERIFY(policy.omniboxUrl("@books", "bing", searches).isEmpty());
        QVERIFY(policy.omniboxUrl("@history private words", "bing", searches).isEmpty());
        for (const auto *bad : {"http://example.com/?q=%s", "https://%s.example.com/",
                                "https://example.com@other.example/%s", "file:///tmp/%s",
                                "https://example.com/?token=x&q=%s", "https://x/?q=%s&x=%s"}) {
            searches["books"] = QVariantMap{{"label", "Bad"}, {"pattern", bad}};
            QVERIFY(policy.omniboxUrl("@books query", "google", searches).isEmpty());
        }
    }
    void omniboxSearchModeAndTls() {
        FeriaBrowserPolicy policy;
        QCOMPARE(policy.omniboxUrl("example.org/guide").toString(), "https://example.org/guide");
        QCOMPARE(policy.omniboxUrl("http://example.org").scheme(), "http");
        QCOMPARE(policy.omniboxUrl("127.0.0.1").scheme(), "http");
        QCOMPARE(policy.omniboxUrl("example.org:8080").scheme(), "http");
        QVERIFY(policy.omniboxUrl("user@private.example.org").isEmpty());
        QVERIFY(policy.omniboxUrl("?  ").isEmpty());
        QVERIFY(policy.omniboxUrl("    > unrecognized task").isEmpty());
        QVERIFY(policy.omniboxUrl("= 5 * 10").isEmpty());
        QVERIFY(policy.omniboxUrl("=unfinished").isEmpty());
        QCOMPARE(QUrlQuery(policy.omniboxUrl("? > task", "google")).queryItemValue("q"), "> task");
        const auto result = policy.omniboxUrl("? example.org", "google");
        QCOMPARE(result.host(), "www.google.com");
        QCOMPARE(QUrlQuery(result).queryItemValue("q"), "example.org");
        QCOMPARE(policy.omniboxUrl("a + b", "bing").host(), "www.bing.com");
        QCOMPARE(policy.omniboxUrl("a + b", "brave").host(), "search.brave.com");
        QCOMPARE(policy.omniboxUrl("a + b", "ecosia").host(), "www.ecosia.org");
        QCOMPARE(policy.omniboxUrl("a + b", "startpage").query(QUrl::FullyEncoded), "query=a%20%2B%20b");
        QCOMPARE(policy.omniboxUrl("a + b", "wikipedia").query(QUrl::FullyEncoded), "search=a%20%2B%20b");
        QCOMPARE(policy.omniboxUrl("search", "not-an-engine").host(), "duckduckgo.com");
        QObject unknownProfile;
        QVERIFY(!policy.setThirdPartyCookieBlocking(&unknownProfile, true));
        QVERIFY(!policy.requestCookieDeletion(&unknownProfile));
    }

    void rejectedInput_data() {
        QTest::addColumn<QString>("input");
        for (const auto *text : {"javascript:alert(1)", "file:///tmp/test", "data:text/html,test",
             "about:config", "chrome://settings", "https://", "https://user:secret@example.org",
             "C:\\private\\book.pdf", "/tmp/private.pdf"})
            QTest::newRow(text) << QString(text);
        QTest::newRow("control") << QString("https://example.org/\nsecret");
        QTest::newRow("too-long") << QString(8193, 'x');
    }
    void rejectedInput() {
        QFETCH(QString, input); FeriaBrowserPolicy policy;
        QVERIFY2(policy.omniboxUrl(input).isEmpty(), qPrintable(input));
    }
    void engineIdentityAndUnregisteredView() {
        FeriaBrowserPolicy policy;
        const auto versions = policy.engineVersions();
        QVERIFY(!versions.value("webEngine").toString().isEmpty());
        QVERIFY(!versions.value("chromium").toString().isEmpty());
        QObject unrelated;
        unrelated.setProperty("renderProcessPid", 1);
        QVERIFY(policy.rendererSample(nullptr).isEmpty());
        QVERIFY(policy.rendererSample(&unrelated).isEmpty());
    }
    void multiTabEditsAreAtomicAndModeLocal() {
        SessionStore store;
        store.setBrowserProfile("A");
        QVariantMap tab{{"providerId", "browser"}, {"url", "https://example.org/work"}};
        const auto a = store.openBrowser(tab, true);
        const auto b = store.openBrowser(tab, true);
        const auto c = store.openBrowser(tab, true);
        tab.insert("privateBrowsing", true);
        const auto other = store.openBrowser(tab, true);
        const auto identity = store.browserIdentity(a);
        const auto original = store.revision();
        QVERIFY(!store.groupBrowserTabs({a, a}, "Research", 4));
        QVERIFY(!store.groupBrowserTabs({a, other}, "Research", 4));
        QVERIFY(!store.groupBrowserTabs({a, b}, "Research", 9));
        QVERIFY(!store.pinBrowserTabs({a, "gone"}, true));
        QCOMPARE(store.revision(), original);
        QVERIFY(store.groupBrowserTabs({a, b}, "  Research  ", 3));
        QCOMPARE(store.revision(), original + 1);
        auto target = [&](const QString &id) { return store.get(id).value("target").toMap(); };
        QCOMPARE(target(a).value("tabGroup").toString(), "Research");
        QCOMPARE(target(b).value("tabGroupColor").toInt(), 3);
        QVERIFY(store.groupBrowserTabs({c}, "Research", 7));
        QCOMPARE(target(c).value("tabGroupColor").toInt(), 3);
        QVERIFY(store.groupBrowserTabs({other}, "Research", 7));
        QCOMPARE(target(other).value("tabGroupColor").toInt(), 7);
        QVERIFY(store.groupBrowserTabs({b, c, a}, "Research", 2));
        QCOMPARE(target(b).value("tabGroupColor").toInt(), 2);
        QCOMPARE(target(other).value("tabGroupColor").toInt(), 7);
        QVERIFY(store.pinBrowserTabs({b, c}, true));
        QVERIFY(!target(a).value("pinned").toBool() && target(b).value("pinned").toBool());
        QCOMPARE(store.activeId(), other);
        QCOMPARE(store.browserIdentity(a), identity);
        const auto window = store.setBrowserHost(store.browserIdentity(c), "desktop:1");
        QVERIFY(!window.isEmpty());
        QVERIFY(!store.pinBrowserTabs({b, c}, false));
        QVERIFY(target(b).value("pinned").toBool());
        const auto closing = store.browserIdentity(b);
        const auto attempt = store.beginBrowserClose(closing);
        QVERIFY(!attempt.isEmpty());
        QVERIFY(!store.groupBrowserTabs({a, b}, "Changed", 6));
        QCOMPARE(target(a).value("tabGroup").toString(), "Research");
        QVERIFY(store.settleBrowserClose(closing, attempt, true, {}));
        const auto closed = store.closedBrowserRecords("browser");
        QCOMPARE(closed.size(), 1);
        QCOMPARE(closed.first().toMap().value("descriptor").toMap().value("tabGroupColor").toInt(), 2);
        QVERIFY(store.organizeBrowser(a, false, ""));
        QVERIFY(!target(a).contains("tabGroupColor"));
    }
    void tabSelectionBelongsToOneWindow() {
        SessionStore store;
        store.setBrowserProfile("A");
        const QVariantMap tab{{"providerId", "browser"}, {"url", "https://example.org/window"}};
        const auto embedded = store.openBrowser(tab, true);
        const auto a = store.openBrowser(tab, true);
        const auto other = store.openBrowser(tab, true);
        const auto b = store.openBrowser(tab, true);
        QVERIFY(!store.setBrowserHost(store.browserIdentity(a), "desktop:7").isEmpty());
        QVERIFY(!store.setBrowserHost(store.browserIdentity(b), "desktop:7").isEmpty());
        QVERIFY(!store.setBrowserHost(store.browserIdentity(other), "desktop:8").isEmpty());
        const auto original = store.revision();
        QVERIFY(!store.pinBrowserTabs({a, b}, true));
        QVERIFY(!store.pinBrowserTabs({a, embedded}, true, "desktop:7"));
        QVERIFY(!store.groupBrowserTabs({a, other}, "Reading", 2, "desktop:7"));
        QVERIFY(!store.moveBrowserTo(a, other));
        QVERIFY(!store.moveBrowserTabsToWorkspace({a, b}, "Elsewhere"));
        QCOMPARE(store.revision(), original);
        QVERIFY(store.groupBrowserTabs({embedded}, "Reading", 4));
        QVERIFY(store.groupBrowserTabs({a, b}, "Reading", 2, "desktop:7"));
        QCOMPARE(store.get(b).value("target").toMap().value("tabGroupColor").toInt(), 2);
        QVERIFY(store.moveBrowser(a, 1));
        QCOMPARE(store.browsers().at(1).toMap().value("id").toString(), b);
        QCOMPARE(store.browsers().at(2).toMap().value("id").toString(), other);
        QVERIFY(store.pinBrowserTabs({a, b}, true, "desktop:7"));
        QVERIFY(!store.setBrowserHost(store.browserIdentity(b), "desktop:8").isEmpty());
        QVERIFY(!store.pinBrowserTabs({a, b}, false, "desktop:7"));
        QVERIFY(store.get(a).value("target").toMap().value("pinned").toBool());
    }
    void closedWindowLinksStayWithTheAcceptedRecords() {
        SessionStore store;
        store.setBrowserProfile("one");
        const QVariantMap tab{{"providerId", "browser"}, {"url", "https://example.org/read"}};
        const QVariantMap position{{"windowSequence", 1}, {"windowAnchor", 8},
                                   {"windowIndex", 2}, {"windowSelected", true}};
        const auto first = store.openBrowser(tab, true);
        const auto key = store.setBrowserHost(store.browserIdentity(first), "desktop:5");
        const auto rejected = store.beginBrowserClose(key);
        QVERIFY(store.settleBrowserClose(key, rejected, false, position));
        QVERIFY(store.closedBrowserRecords("browser").isEmpty());
        const auto confirmed = store.beginBrowserClose(key);
        QVERIFY(store.settleBrowserClose(key, confirmed, true, position));
        const auto record = store.prepareBrowserReopen("browser");
        QCOMPARE(record.value("windowGroup").toString(), "desktop:5/8/1");
        QCOMPARE(record.value("windowIndex").toInt(), 2);
        QVERIFY(record.value("windowSelected").toBool());
        const auto descriptor = record.value("descriptor").toMap();
        for (const auto &name : {"windowSequence", "windowAnchor", "windowIndex", "windowSelected", "windowGroup"})
            QVERIFY(!descriptor.contains(QString::fromLatin1(name)));

        auto temporary = tab;
        temporary.insert("privateBrowsing", true);
        const auto secret = store.openBrowser(temporary, true);
        const auto hidden = store.setBrowserHost(store.browserIdentity(secret), "desktop:6");
        QVERIFY(store.settleBrowserClose(hidden, store.beginBrowserClose(hidden), true, position));
        QCOMPARE(store.closedBrowserRecords("browser").size(), 1);
        const auto embedded = store.openBrowser(tab, true);
        const auto main = store.browserIdentity(embedded);
        QVERIFY(store.settleBrowserClose(main, store.beginBrowserClose(main), true, position));
        QVERIFY(!store.prepareBrowserReopen("browser").contains("windowGroup"));
        QVERIFY(store.forgetBrowserClose(record.value("recordId").toString()));
        QVERIFY(store.prepareBrowserReopen("browser", record.value("recordId").toString()).isEmpty());
    }
    void workspacesKeepTabIdentitiesAndSeparateOrders() {
        SessionStore store;
        store.setBrowserProfile("one");
        QVariantMap tab{{"providerId", "browser"}, {"url", "https://example.org/current"}};
        const auto a = store.openBrowser(tab, true);
        const auto b = store.openBrowser(tab, true);
        const auto c = store.openBrowser(tab, true);
        const auto d = store.openBrowser(tab, true);
        auto target = [&](const QString &id) { return store.get(id).value("target").toMap(); };
        const auto identity = store.browserIdentity(b);
        QVERIFY(store.groupBrowserTabs({a, b}, "Books", 6));
        const int revision = store.revision();
        for (const auto &invalid : QStringList{"   ", "mAin", "Name\nline", "a\u202E", QString(49, 'x')})
            QVERIFY(!store.moveBrowserTabsToWorkspace({b}, invalid));
        QVERIFY(!store.moveBrowserTabsToWorkspace({b, "stale"}, "Project"));
        QVERIFY(!store.moveBrowserTabsToWorkspace({b, b}, "Project"));
        QCOMPARE(store.revision(), revision);
        QVERIFY(store.moveBrowserTabsToWorkspace({b, d}, "  Project   A   "));
        QCOMPARE(store.revision(), revision + 1);
        QCOMPARE(store.browserIdentity(b), identity);
        QCOMPARE(store.activeId(), d);
        QCOMPARE(target(d).value("workspace").toString(), "Project A");
        QCOMPARE(target(b).value("tabGroupColor").toInt(), 6);
        QVERIFY(!store.moveBrowserTo(b, a));
        QVERIFY(!store.groupBrowserTabs({b, a}, "Other", 2));
        QVERIFY(!store.moveBrowserTabsToWorkspace({d, c}, "Together"));
        QVERIFY(store.groupBrowserTabs({b}, "Books", 3));
        QCOMPARE(target(b).value("tabGroupColor").toInt(), 3);
        QCOMPARE(target(a).value("tabGroupColor").toInt(), 6);
        QVERIFY(store.moveBrowser(b, 1));
        QCOMPARE(store.browsers()[1].toMap().value("id").toString(), d);
        QCOMPARE(store.browsers()[2].toMap().value("id").toString(), c);
        QVERIFY(store.moveBrowserTabsToWorkspace({a}, "Project A"));
        QCOMPARE(target(a).value("tabGroupColor").toInt(), 3);
        QVERIFY(store.moveBrowserTabsToWorkspace({d}, ""));
        QVERIFY(!target(d).contains("workspace"));
        tab.insert("workspace", "Project A");
        QCOMPARE(store.openBrowser(tab), b);
        tab.insert("privateBrowsing", true);
        const auto secret = store.openBrowser(tab, true);
        QVERIFY(!target(secret).contains("workspace"));
        QVERIFY(!store.moveBrowserTabsToWorkspace({secret}, "Project A"));
        tab.insert("privateBrowsing", false);
        tab.insert("providerId", "youtube");
        const auto provider = store.openBrowser(tab, true);
        QVERIFY(!target(provider).contains("workspace"));
        QVERIFY(!store.moveBrowserTabsToWorkspace({c, provider}, "Project A"));
        QVERIFY(!store.setBrowserHost(store.browserIdentity(a), "desktop:42").isEmpty());
        QVERIFY(!store.moveBrowserTabsToWorkspace({b, a}, "Hidden"));
        const auto attempt = store.beginBrowserClose(identity);
        QVERIFY(!attempt.isEmpty());
        QVERIFY(!store.moveBrowserTabsToWorkspace({b}, "Hidden"));
        QVERIFY(store.settleBrowserClose(identity, attempt, true, {}));
        const auto saved = store.prepareBrowserReopen("browser").value("descriptor").toMap();
        QCOMPARE(saved.value("workspace").toString(), "Project A");
        const auto reopened = store.openBrowser(saved, true);
        QCOMPARE(target(reopened).value("workspace").toString(), "Project A");
        store.setBrowserProfile("two");
        QVERIFY(store.browsers().isEmpty());
        QVERIFY(store.closedBrowserRecords("browser").isEmpty());
    }
    void tabOrganizationPreservesSessions() {
        SessionStore store;
        store.setBrowserProfile("profile");
        const QVariantMap desc{{"providerId", "youtube"}, {"url", "https://example.org"}};
        const QString a = store.openBrowser(desc, true);
        const QString b = store.openBrowser(desc, true);
        const QString c = store.openBrowser(desc, true);
        const auto identity = store.browserIdentity(b);
        auto order = [&] {
            QStringList ids;
            for (const auto &record : store.browsers()) ids.append(record.toMap().value("id").toString());
            return ids;
        };
        QVERIFY(store.organizeBrowser(b, true, "   Books   to read "));
        QCOMPARE(order(), QStringList({b, a, c}));
        QCOMPARE(store.get(b).value("target").toMap().value("tabGroup").toString(), "Books to read");
        QVERIFY(!store.moveBrowser(b, 1));
        QVERIFY(!store.moveBrowser(a, -1));
        QVERIFY(!store.moveBrowser(a, 2));
        QVERIFY(store.moveBrowser(a, 1));
        QCOMPARE(order(), QStringList({b, c, a}));
        QCOMPARE(store.activeId(), c);
        QCOMPARE(store.browserIdentity(b), identity);
        QVERIFY(!store.organizeBrowser(b, false, QString(65, 'x')));
        QVERIFY(store.organizeBrowser(b, false, ""));
        QCOMPARE(order(), QStringList({c, b, a}));
        store.setBrowserProfile("another");
        QVERIFY(!store.organizeBrowser(b, true, "keep"));
        QVERIFY(!store.moveBrowser(c, 1));
    }

    void dragReordersOnlyMatchingBrowserSlots() {
        SessionStore store;
        store.setBrowserProfile("profile");
        const QVariantMap normal{{"providerId", "browser"}, {"url", "https://example.org"}};
        auto privatePage = normal;
        privatePage.insert("privateBrowsing", true);
        const auto a = store.openBrowser(normal, true);
        const auto hidden = store.openBrowser(privatePage, true);
        const auto b = store.openBrowser(normal, true);
        const auto pinned = store.openBrowser(normal, true);
        const auto c = store.openBrowser(normal, true);
        const auto identity = store.browserIdentity(a);
        auto order = [&] {
            QStringList ids;
            for (const auto &record : store.browsers()) ids.append(record.toMap().value("id").toString());
            return ids;
        };
        QVERIFY(store.organizeBrowser(pinned, true, "Group"));
        QVERIFY(!store.moveBrowserTo(a, pinned));
        QVERIFY(!store.moveBrowserTo(hidden, c));
        QVERIFY(!store.moveBrowserTo(a, "missing"));
        QVERIFY(!store.moveBrowserTo(a, a));
        QVERIFY(store.moveBrowserTo(a, c));
        QCOMPARE(order(), QStringList({pinned, b, hidden, c, a}));
        QVERIFY(store.moveBrowserTo(a, b));
        QCOMPARE(order(), QStringList({pinned, a, hidden, b, c}));
        QVERIFY(store.moveBrowser(a, 1));
        QCOMPARE(order(), QStringList({pinned, b, hidden, a, c}));
        QCOMPARE(store.activeId(), c);
        QCOMPARE(store.browserIdentity(a), identity);
    }

    void canonicalSpaces() {
        SessionStore store; store.setBrowserProfile("fixture");
        QVariantMap d{{"providerId", "youtube"}, {"providerName", "YouTube"},
            {"url", "https://youtube.com/"}, {"mode", "watch"}};
        const QString a = store.openBrowser(d, true);
        const QString b = store.openBrowser(d, true, false, false);
        QVERIFY(!a.isEmpty()); QVERIFY(a != b);
        QCOMPARE(store.activeId(), a);
        QCOMPARE(store.browserApps().size(), 1);
        QCOMPARE(store.browserSpaces("youtube").size(), 2);
        store.updateBrowser(a, "https://accounts.google.com/login", "Another title");
        QCOMPARE(store.browserApps().first().toMap().value("providerId").toString(), "youtube");
        QCOMPARE(store.browserApps().first().toMap().value("selectedSpaceId").toString(), a);
        QVERIFY(store.activateBrowserApp("youtube")); QCOMPARE(store.activeId(), "");
        QVERIFY(store.activateBrowserApp("youtube")); QCOMPARE(store.activeId(), a);
        store.close(a);
        QVERIFY(store.activeId().isEmpty());
        QVERIFY(store.activateBrowserApp("youtube")); QCOMPARE(store.activeId(), b);
        store.setBrowserProfile("another-profile");
        QVERIFY(store.browserApps().isEmpty());
        QVERIFY(!store.activateBrowserApp("youtube"));
    }
};
QTEST_GUILESS_MAIN(FoundationPolicyTest)
#include "feria_foundation_policy_test.moc"
