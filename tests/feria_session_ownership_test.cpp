#include "SessionStore.h"
#include "feria/FeriaAccountStore.h"
#include "feria/FeriaBrowserPolicy.h"
#include <QSignalSpy>
#include <QCoreApplication>
#include <QMetaObject>
#include <QTemporaryDir>
#include <QUrlQuery>
#include <QtTest>

class FeriaSessionOwnershipTest : public QObject {
    Q_OBJECT
private slots:
    void browserOmniboxKeepsAddressesAndSearchSeparate() {
        FeriaBrowserPolicy policy;
        QCOMPARE(policy.omniboxUrl("example.com/chapter?q=a%20b").host(), QStringLiteral("example.com"));
        QCOMPARE(policy.omniboxUrl("localhost:8080/fixture").port(), 8080);
        const QUrl search = policy.omniboxUrl("manga & music", "duckduckgo");
        QCOMPARE(search.host(), QStringLiteral("duckduckgo.com"));
        QCOMPARE(QUrlQuery(search).queryItemValue("q"), QStringLiteral("manga & music"));
        QCOMPARE(policy.omniboxUrl("One Piece", "google").host(), QStringLiteral("www.google.com"));
        QCOMPARE(policy.omniboxUrl("One Piece", "bing").host(), QStringLiteral("www.bing.com"));
        for (const auto &input : {"file:///private.txt", "javascript:alert(1)", "data:text/html,x", ""})
            QVERIFY(policy.omniboxUrl(QString::fromLatin1(input)).isEmpty());
    }
    void privateMruAndBackgroundOpen() {
        SessionStore sessions;
        sessions.setBrowserProfile(QStringLiteral("fixture"));
        const QVariantMap regular{{"providerId", "youtube"}, {"url", "https://example.com/a"}};
        auto privateTab = regular; privateTab.insert("privateBrowsing", true);
        const QString normal = sessions.openBrowser(regular, true);
        const QString privateId = sessions.openBrowser(privateTab, true);
        QVERIFY(normal != privateId);
        QCOMPARE(sessions.openBrowser(regular), normal);
        QCOMPARE(sessions.openBrowser(privateTab), privateId);
        QVERIFY(sessions.metaObject()->indexOfMethod("openBrowser(QVariantMap,bool,bool,bool)") >= 0);
        QString background;
        QVERIFY(QMetaObject::invokeMethod(&sessions, "openBrowser", Q_RETURN_ARG(QString, background),
            Q_ARG(QVariantMap, regular), Q_ARG(bool, true), Q_ARG(bool, false), Q_ARG(bool, false)));
        QVERIFY(!background.isEmpty());
        QCOMPARE(sessions.activeId(), privateId);
        QCOMPARE(sessions.browsers().size(), 3);
        QVERIFY(sessions.metaObject()->indexOfMethod("openBrowser(QVariantMap,bool,bool)") >= 0);
        QVERIFY(sessions.metaObject()->indexOfMethod("openBrowser(QVariantMap,bool)") >= 0);
    }
    void groupTabsBySiteRespectsStripAndExistingGroups() {
        SessionStore sessions;
        sessions.setBrowserProfile("fixture");
        const auto open = [&](const QString &url, QVariantMap tab = {}) {
            tab.insert("url", url);
            if (!tab.contains("providerId")) tab.insert("providerId", "browser");
            return sessions.openBrowser(tab, true, false, false);
        };
        const auto target = [&](const QString &id) { return sessions.get(id).value("target").toMap(); };
        const QString url = "https://one.example/a";
        const auto a = open(url);
        const auto b = open("https://two.example/b");
        const auto c = open("http://ONE.example:8080/c");
        const auto d = open("https://two.example/d");
        QVERIFY(!open(url, {{"tabGroup", "One.example"}, {"tabGroupColor", 6}}).isEmpty());
        QVERIFY(!open(url, {{"pinned", true}}).isEmpty());
        QVERIFY(!open("https://sub.one.example/").isEmpty());
        const auto service = open(url, {{"providerId", "youtube"}});
        QVERIFY(!open(url, {{"workspace", "Research"}}).isEmpty());
        QVERIFY(!open("https://one.example/sign-in").isEmpty());
        const auto pending = open(url);
        QVERIFY(!sessions.beginBrowserClose(sessions.browserIdentity(pending)).isEmpty());
        const auto hidden = open(url, {{"privateBrowsing", true}});
        const auto hiddenPeer = open(url, {{"privateBrowsing", true}});
        const auto detached = open(url), peer = open(url);
        for (const auto &id : {detached, peer})
            QVERIFY(!sessions.setBrowserHost(sessions.browserIdentity(id), "desktop:2").isEmpty());
        sessions.switchTo(c);
        const auto before = sessions.browsers();
        const auto revision = sessions.revision();
        QCOMPARE(sessions.groupBrowserTabsBySite(a, "desktop:2"), -1);
        QCOMPARE(sessions.groupBrowserTabsBySite(service), -1);
        QCOMPARE(sessions.groupBrowserTabsBySite(a), 2);
        QCOMPARE(sessions.revision(), revision + 1);
        QCOMPARE(sessions.activeId(), c);
        const auto after = sessions.browsers();
        QCOMPARE(after.size(), before.size());
        for (int i = 0; i < after.size(); ++i) {
            const auto id = before[i].toMap().value("id").toString();
            QCOMPARE(after[i].toMap().value("id").toString(), id);
            if (id != a && id != b && id != c && id != d) QCOMPARE(after[i], before[i]);
        }
        for (const auto &id : {a, c}) {
            QCOMPARE(target(id).value("tabGroup").toString(), QStringLiteral("one.example (2)"));
            QCOMPARE(target(id).value("tabGroupColor").toInt(), 1);
        }
        for (const auto &id : {b, d}) {
            QCOMPARE(target(id).value("tabGroup").toString(), QStringLiteral("two.example"));
            QCOMPARE(target(id).value("tabGroupColor").toInt(), 2);
        }
        QCOMPARE(sessions.groupBrowserTabsBySite(a), 0);
        QCOMPARE(sessions.revision(), revision + 1);
        QCOMPARE(sessions.groupBrowserTabsBySite(hidden), 1);
        QCOMPARE(target(hiddenPeer).value("tabGroup").toString(), QStringLiteral("one.example"));
        QCOMPARE(sessions.groupBrowserTabsBySite(detached, "desktop:2"), 1);
        QCOMPARE(target(peer).value("tabGroup").toString(), QStringLiteral("one.example"));
        QCOMPARE(sessions.activeId(), c);
        sessions.setBrowserProfile("another");
        QCOMPARE(sessions.groupBrowserTabsBySite(a), -1);
    }
    void desktopSelectionPreservesMainTab() {
        SessionStore sessions;
        sessions.setBrowserProfile(QStringLiteral("fixture"));
        const QVariantMap tab{{"providerId", "browser"}, {"url", "https://example.com/"}};
        const auto main = sessions.openBrowser(tab, true);
        const auto second = sessions.openBrowser(tab, true, false, false);
        QVERIFY(!sessions.noteDesktopTabUse(sessions.browserIdentity(main)));
        const auto lease = sessions.setBrowserHost(sessions.browserIdentity(second), QStringLiteral("desktop:2"));
        QVERIFY(sessions.noteDesktopTabUse(lease));
        QCOMPARE(sessions.activeId(), main);
        const auto order = [&](const QString &id) { return sessions.get(id).value("browserUseOrder").toULongLong(); };
        QVERIFY(order(second) > order(main));
        const auto last = order(second);
        const auto fresh = sessions.advanceBrowserDocument(second);
        QVERIFY(!sessions.noteDesktopTabUse(lease));
        QCOMPARE(order(second), last);
        QVERIFY(sessions.noteDesktopTabUse(fresh));
        QVERIFY(order(second) > last);
        sessions.setBrowserHost(fresh, QStringLiteral("embedded"));
        QVERIFY(!sessions.noteDesktopTabUse(fresh));
        QCOMPARE(sessions.activeId(), main);
    }
    void browserIdentityAndMru() {
        SessionStore sessions;
        // Invocation keeps the baseline compilable: absent production support
        // fails the contract assertion before checking its behavior.
        QVERIFY(sessions.metaObject()->indexOfMethod("openBrowser(QVariantMap,bool)") >= 0);
        QVERIFY(QMetaObject::invokeMethod(&sessions, "setBrowserProfile",
                                         Q_ARG(QString, QStringLiteral("fixture-profile"))));
        auto open = [&](const QString &url, bool fresh) {
            QString id;
            const QVariantMap desc{{"providerId", "mangaplus"}, {"title", "MANGA Plus"},
                {"logo", "fixture.svg"}, {"url", url}, {"mode", "read"}};
            const bool invoked = QMetaObject::invokeMethod(&sessions, "openBrowser",
                Q_RETURN_ARG(QString, id), Q_ARG(QVariantMap, desc), Q_ARG(bool, fresh));
            return invoked ? id : QString();
        };
        const QString a = open("https://example.invalid/a", false);
        QVERIFY(!a.isEmpty());
        const QString b = open("https://example.invalid/a", true);
        QVERIFY(!b.isEmpty()); QVERIFY(a != b);
        QCOMPARE(open("https://example.invalid/home", false), b);
        sessions.switchTo(a);
        QCOMPARE(open("https://example.invalid/home", false), a);
        QVERIFY(QMetaObject::invokeMethod(&sessions, "updateBrowser",
            Q_ARG(QString, a), Q_ARG(QString, QStringLiteral("https://example.invalid/next")),
            Q_ARG(QString, QStringLiteral("New title"))));
        QCOMPARE(open("https://example.invalid/home", false), a);
        QCOMPARE(sessions.list().size(), 2);
        QCOMPARE(sessions.get(a).value("target").toMap().value("url").toString(),
                 QStringLiteral("https://example.invalid/next"));
        const QString navigated = sessions.openBrowser({{"providerId", "mangaplus"},
            {"url", "https://example.invalid/title"}, {"title", "Explicit title"},
            {"titleId", "title-61"}, {"visitContext", QVariantMap{{"cover", "cover.jpg"}}}}, false, true);
        QCOMPARE(navigated, a);
        QCOMPARE(sessions.get(a).value("target").toMap().value("titleId").toString(), QStringLiteral("title-61"));
        QCOMPARE(open("https://example.invalid/home", false), a);
        QCOMPARE(sessions.get(a).value("target").toMap().value("titleId").toString(), QStringLiteral("title-61"));
        QCOMPARE(sessions.groups().size(), 1);
        QCOMPARE(sessions.groups().first().toMap().value("icon").toString(), QStringLiteral("fixture.svg"));
        sessions.close(a);
        QVERIFY(sessions.activeId().isEmpty());
        QVERIFY(!sessions.get(b).isEmpty());
        const QString book = sessions.openOrSwitch({{"appType", "biblio"}, {"contentKind", "book"},
            {"title", "Local book"}, {"target", QVariantMap{{"path", "fixture.epub"}}}});
        QVERIFY(QMetaObject::invokeMethod(&sessions, "setBrowserProfile",
                                         Q_ARG(QString, QStringLiteral("second-profile"))));
        QVERIFY(sessions.get(b).isEmpty());
        QVERIFY(!sessions.get(book).isEmpty());
    }
    void browserNavigationBoundary() {
        SessionStore sessions;
        sessions.setBrowserProfile(QStringLiteral("fixture"));
        for (const QString &url : {QStringLiteral("file:///private.txt"), QStringLiteral("javascript:alert(1)"),
             QStringLiteral("data:text/html,hello"), QStringLiteral("https:///"), QString()})
            QVERIFY(sessions.openBrowser({{"providerId", "fixture"}, {"url", url}}, true).isEmpty());
        QVERIFY(!sessions.openBrowser({{"providerId", "fixture"}, {"url", "about:blank"}}, true).isEmpty());
    }
    void liveProfilePreventsCookieCleanup() {
        QTemporaryDir temp; QVERIFY(temp.isValid());
        FeriaBrowserPolicy policy;
        policy.setStorageRoot(temp.path());
        QVERIFY(policy.metaObject()->indexOfMethod("registerRuntimeProfile(QObject*)") >= 0);
        auto *profile = new QObject;
        QVERIFY(QMetaObject::invokeMethod(&policy, "registerRuntimeProfile", Q_ARG(QObject*, profile)));
        QCOMPARE(policy.property("runtimeProfileCount").toInt(), 1);
        QSignalSpy replies(&policy, &FeriaBrowserPolicy::cookiesCleared);
        const int request = policy.clearQtCookies(temp.path(), {QStringLiteral("example.invalid")});
        QTest::qWait(180);
        QCOMPARE(replies.count(), 0); // No SQLite operation while a context is alive.
        delete profile;
        QCOMPARE(policy.property("runtimeProfileCount").toInt(), 0);
        QTRY_COMPARE(replies.count(), 1);
        QCOMPARE(replies.first().at(0).toInt(), request);
        QVERIFY(replies.first().at(1).toBool());
        auto *old = new QObject;
        QVERIFY(QMetaObject::invokeMethod(&policy, "registerRuntimeProfile", Q_ARG(QObject*, old)));
        replies.clear();
        policy.clearQtCookies(temp.path(), {QStringLiteral("example.invalid")});
        policy.setStorageRoot(temp.filePath("next"));
        delete old;
        QTRY_COMPARE(replies.count(), 1);
        QVERIFY(!replies.first().at(1).toBool()); // Superseded cleanup does no file work.
    }
    void independentVisitsRejectStaleTokens() {
        QTemporaryDir temp; QVERIFY(temp.isValid());
        FeriaAccountStore store; store.setStoragePath(temp.filePath("account.json"));
        QVERIFY(store.metaObject()->indexOfMethod("beginSessionVisit(QString,QVariantMap)") >= 0);
        auto begin = [&](const QString &id, const QString &provider) {
            QString token;
            const QVariantMap context{{"pk", provider}};
            QMetaObject::invokeMethod(&store, "beginSessionVisit", Q_RETURN_ARG(QString, token),
                Q_ARG(QString, id), Q_ARG(QVariantMap, context));
            return token;
        };
        auto observe = [&](const QString &id, const QString &token, const QVariantMap &sample) {
            bool ok = false;
            QMetaObject::invokeMethod(&store, "observeSession", Q_RETURN_ARG(bool, ok),
                Q_ARG(QString, id), Q_ARG(QString, token), Q_ARG(QVariantMap, sample));
            return ok;
        };
        const QString music = begin("music", "ytmusic");
        const QString manga = begin("manga", "mangaplus");
        QVERIFY(!music.isEmpty()); QVERIFY(!manga.isEmpty()); QVERIFY(music != manga);
        const QVariantMap audio{{"href", "https://music.youtube.com/watch?v=abcdefghijk"},
            {"title", "Music"}, {"providerMediaId", "abcdefghijk"}, {"kind", "audio"},
            {"position", 15.0}, {"duration", 100.0}, {"paused", false}};
        const QVariantMap page{{"href", "https://mangaplus.shueisha.co.jp/viewer/123"},
            {"title", "Chapter"}, {"kind", "book"}, {"locator", QVariantMap{{"type", "url"}}}};
        QVERIFY(observe("music", music, audio));
        QVERIFY(observe("manga", manga, page));
        QVERIFY(!observe("manga", music, audio));
        QCOMPARE(store.sessions().size(), 2);
        QHash<QString, QString> titles;
        for (const QVariant &row : store.sessions())
            titles.insert(row.toMap().value("pk").toString(), row.toMap().value("title").toString());
        QCOMPARE(titles.value("ytmusic"), QStringLiteral("Music"));
        QCOMPARE(titles.value("mangaplus"), QStringLiteral("Chapter"));
        store.setMediaCaptureBlocked(true, music);
        QVERIFY(!observe("music", music, audio));
        QVERIFY(observe("manga", manga, page));
        store.setMediaCaptureBlocked(false, music);
        QVERIFY(store.setRecording(false));
        QVERIFY(!observe("music", music, audio));
        QVERIFY(store.setRecording(true));
        const QString replacement = begin("music", "ytmusic");
        QVERIFY(!observe("music", music, audio));
        QVERIFY(observe("music", replacement, audio));
        QVERIFY(QMetaObject::invokeMethod(&store, "endSessionVisit", Q_ARG(QString, QStringLiteral("manga"))));
        QVERIFY(!observe("manga", manga, page));
        store.setStoragePath(temp.filePath("other.json"));
        QVERIFY(!observe("music", replacement, audio));
        QVERIFY(store.sessions().isEmpty());
    }
};
QTEST_GUILESS_MAIN(FeriaSessionOwnershipTest)
#include "feria_session_ownership_test.moc"
