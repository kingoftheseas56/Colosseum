#include "FeriaAccountStore.h"
#include "FeriaBrowserPolicy.h"
#include <QCoreApplication>
#include <QTemporaryDir>
#include <QThread>
#include <QFile>
#include <QDir>
#include <QDebug>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrl>
#include <cmath>

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    QTemporaryDir temp;
    int checks = 0;
    auto check = [&](bool ok, const char *message) { ++checks; if (!ok) { qCritical() << message; std::exit(1); } };
    bool regressionsPass = true;
    auto regression = [&](bool ok, const char *message) {
        ++checks;
        if (!ok) { regressionsPass = false; qCritical() << "REGRESSION:" << message; }
    };
    {
        // Legacy/synthetic records deliberately include raw credentials to
        // exercise the address-only projection without altering manager order.
        const QString path = temp.filePath("address-ranking.json");
        const QString exact = "https://docs.example/";
        const QString port = "https://docs.example:8443/";
        const QString prefix = "https://docs.example.org/";
        const QString other = "https://other.example/docs.example";
        const QString http = "http://docs.example/";
        const QString credential = "https://demo:synthetic@docs.example/";
        const QString signedUrl = "https://docs.example/?access_token=synthetic";
        QVariantList rows;
        for (const auto &url : QStringList{other, prefix, port, exact, http, credential, signedUrl})
            rows.append(QVariantMap{{"url",url},{"title","Documentation"},{"note","Hidden note"}});
        QFile fixture(path);
        check(fixture.open(QIODevice::WriteOnly), "Address ranking fixture opened");
        fixture.write(QJsonDocument::fromVariant(QVariantMap{{"version",1},{"browserBookmarks",rows},
            {"browserHistory",rows}}).toJson()); fixture.close();
        FeriaAccountStore addressStore;
        addressStore.setStoragePath(path);
        auto urlsOf = [](const QVariantList &values) {
            QStringList result;
            for (const auto &value : values) result.append(value.toMap().value("url").toString());
            return result;
        };
        auto suggestions = [&](const QString &query, const QString &source = "bookmarks",
                               const QStringList &exclude = {}, bool rank = true, bool privateTab = false) {
            return urlsOf(addressStore.localAddressSuggestions(source,query,6,exclude,rank,privateTab));
        };
        check(suggestions("DOCS.EXAMPLE") == QStringList({port,exact,http,prefix,other}), "Exact host including port, then prefix, stable ties; no credentials");
        check(suggestions("https://docs.example") == QStringList({port,exact,prefix})
              && suggestions("http://docs.example") == QStringList({http}), "Explicit scheme restricts candidates and uses actual host");
        check(suggestions("docs.example","bookmarks",{port,exact}) == QStringList({http,prefix,other}), "Earlier source URL exclusions refill the bounded projection");
        check(suggestions("docs.example","bookmarks",{},false) == QStringList({other,prefix,port,exact,http}), "Scoped searches preserve manager order");
        check(suggestions("docs.example","history",{},true,true).isEmpty(), "Private history suggestions inaccessible");
        check(suggestions("docs.example","bookmarks",{},true,true).size() == 5, "Private bookmarks remain eligible");
        check(addressStore.searchBrowserBookmarks("docs.example").first().toMap().value("url") == other, "Bookmark manager ordering unchanged");
        check(!addressStore.localAddressSuggestions("bookmarks","docs.example",6,{},true,false).first().toMap().contains("note"), "No notes in suggestion projection");
        check(addressStore.addressSuggestionRank("docs.example",credential,true) < 0
              && addressStore.addressSuggestionRank("docs.example",signedUrl,true) < 0
              && addressStore.addressSuggestionRank("https://docs.example",http,true) < 0, "Tab ranking fences credentials and explicit scheme");
        check(addressStore.addressSuggestionRank("docs.example",port,true) == 0
              && addressStore.addressSuggestionRank("docs.example",prefix,true) == 1
              && addressStore.addressSuggestionRank("docs.example",other,true) == 2
              && addressStore.addressSuggestionRank(QString::fromUtf8("d\xc3\xb6" "cs.example"), exact,true) == 2
              && addressStore.addressSuggestionRank("docs example",exact,true) == 2, "Tab ranks mirror persisted source; non-ASCII and multiword queries stay unranked");
        addressStore.setStoragePath(temp.filePath("address-ranking-other.json"));
        check(suggestions("docs.example").isEmpty(), "Profile switch clears cached suggestion rows");
    }
    {
        FeriaAccountStore notes;
        const auto source = temp.filePath("notes.json");
        notes.setStoragePath(source);
        const int owner = notes.browserGeneration();
        const QString url = "https://example.org/walk";
        const QString excerpt = "<b>Sunset</b>\nEast shore";
        const auto revision = notes.browserBookmarkRevision();
        auto draft = [&](const QVariant &text) {
            return notes.editBrowserBookmark(owner, {}, url, "A walk",
                {{"note", text}, {"create", true}, {"folder", "Travel"}, {"shortcut", true}});
        };
        check(draft(123).value("reason") == "invalid-note"
              && draft("   ").value("reason") == "invalid-note"
              && draft(QString(4001, 'w')).value("reason") == "invalid-note"
              && notes.browserBookmarks().isEmpty() && notes.browserBookmarkRevision() == revision,
              "Invalid notes leave no draft bookmark or revision");
        check(draft(excerpt).value("ok").toBool() && notes.browserBookmarkRevision() == revision + 1
              && draft("collision").value("reason") == "duplicate"
              && notes.browserBookmark(url).value("note") == excerpt,
              "Save a note and bookmark once without overwriting another tab");
        check(notes.searchBrowserBookmarks("travel SUNSET walk", 0, true).size() == 1
              && notes.searchBrowserBookmarks("shore").isEmpty()
              && !notes.searchBrowserBookmarks("walk").first().toMap().contains("note"),
              "A bookmark note can be found from the manager without exposing it to suggestions");
        const auto exportUrl = QUrl::fromLocalFile(temp.filePath("notes.html"));
        QFile html(exportUrl.toLocalFile());
        check(notes.exportBrowserBookmarks(owner, exportUrl) && html.open(QIODevice::ReadOnly)
              && !html.readAll().contains("Sunset"), "Bookmark HTML never includes notes");
        notes.setStoragePath(temp.filePath("other-owner.json"));
        check(notes.browserBookmarks().isEmpty() && draft("wrong profile").value("reason") == "stale-account",
              "Notes follow the original account");
        notes.setStoragePath(source);
        const int current = notes.browserGeneration();
        check(notes.editBrowserBookmark(current, url, url, "On foot", {{"reading","read"}}).value("ok").toBool()
              && notes.browserBookmark(url).value("note") == excerpt && notes.browserBookmark(url).value("shortcut").toBool(),
              "Reload and unrelated bookmark edits keep the original plain text");
        check(notes.editBrowserBookmark(current, url, url, "On foot",
                 {{"note", "Elsewhere"}, {"previousNote", "older"}}).value("reason") == "note-changed"
              && notes.browserBookmark(url).value("note") == excerpt,
              "A stale editor cannot overwrite another window's note");
        check(notes.editBrowserBookmark(current, url, url, "On foot",
                {{"note", ""}, {"previousNote", excerpt}}).value("ok").toBool()
              && !notes.browserBookmark(url).contains("note") && notes.browserBookmark(url).value("folder") == "Travel",
              "Clearing a note keeps the bookmark and folder");
    }
    {
        FeriaAccountStore library;
        const QString path = temp.filePath("groups.json");
        library.setStoragePath(path);
        const int generation = library.browserGeneration();
        const QVariantMap page{{"providerId", "browser"}, {"url", "https://example.org/read"},
                              {"title", "Article"}, {"restoreId", "not-saved"}, {"position", 60}};
        QVariantList candidates{page};
        for (const auto &value : QVariantList{
                QVariantMap{{"privateBrowsing", true}}, QVariantMap{{"privateBrowsing", "false"}},
                QVariantMap{{"providerId", "youtube"}}, QVariantMap{{"url", "about:blank"}},
                QVariantMap{{"url", "https://example.org/read#access_token=secret"}},
                QVariantMap{{"url", "https://example.org/sign-in"}}, QVariantMap{{"url", "https://id@example.org/"}}}) {
            auto changed = page;
            changed.insert(value.toMap());
            candidates.append(changed);
        }
        auto result = library.saveBrowserGroup(generation, {}, "  Read  this  ", candidates);
        const auto id = result.value("id").toString();
        check(!id.isEmpty() && result.value("saved") == 1 && result.value("skipped") == candidates.size() - 1,
              "Only regular web pages may enter named snapshots");
        check(!library.saveBrowserGroup(generation, {}, "read THIS", {page}).value("ok").toBool()
              && !library.saveBrowserGroup(generation, "other", "Title", {page}).value("ok").toBool()
              && !library.saveBrowserGroup(generation, id, "Empty", {}).value("ok").toBool()
              && !library.saveBrowserGroup(generation, id, "Big", QVariantList(51, page)).value("ok").toBool(),
              "No accidental replacement or silent truncation of a saved group");
        auto row = library.savedBrowserGroups().constFirst().toMap();
        const auto tabs = row.value("tabs").toList();
        check(row.value("name") == "Read this" && tabs.constFirst().toMap().size() == 3
              && tabs.constFirst().toMap().value("title") == "Article" && library.browserBookmarks().isEmpty(),
              "No runtime handles, progress or duplicate bookmarks");
        auto colored = page;
        colored.insert("tabGroupColor", 5);
        auto invalid = page;
        invalid.insert("tabGroupColor", 1.5);
        check(library.saveBrowserGroup(generation, id, "Evenings", {colored, invalid}).value("saved") == 2,
              "An explicit update can preserve duplicate tabs");
        check(!library.setBrowserPreference("browserStartup", true)
              && !library.setBrowserPreference("browserStartup", "https://a.example/")
              && !library.setBrowserPreference("browserStartup", "group:5102bc49-9ef4-4c22-b660-13da08497b70")
              && library.setBrowserPreference("browserStartup", "group:" + id),
              "Startup can only reference this account's saved group");
        library.setStoragePath(temp.filePath("other-groups.json"));
        check(!library.browserPreferences().contains("browserStartup")
              && !library.setBrowserPreference("browserStartup", "group:" + id),
              "Startup settings stay with the selected account");
        check(library.savedBrowserGroups().isEmpty()
              && !library.saveBrowserGroup(generation, {}, "Wrong account", {page}).value("ok").toBool(),
              "Profile switch isolates saved groups and rejects late writes");
        library.setStoragePath(path);
        check(library.savedBrowserGroups().size() == 1
              && library.savedBrowserGroups().constFirst().toMap().value("name") == "Evenings"
              && library.savedBrowserGroups().constFirst().toMap().value("tabs").toList().size() == 2,
              "Named snapshots survive reopening the profile");
        const auto restored = library.savedBrowserGroups().constFirst().toMap().value("tabs").toList();
        check(restored.size() == 2 && restored.first().toMap().value("tabGroupColor") == 5
              && !restored.last().toMap().contains("tabGroupColor"), "Keep supported colors only");
        check(!library.removeBrowserGroup(generation, id)
              && library.browserPreferences().value("browserStartup").toString() == "group:" + id
              && library.removeBrowserGroup(library.browserGeneration(), id)
              && library.savedBrowserGroups().isEmpty(), "Only the current profile can remove its saved group");
        check(!library.browserPreferences().contains("browserStartup"), "Removing a group clears its startup choice");
    }
    {
        FeriaAccountStore library;
        library.setStoragePath(temp.filePath("bookmark-transfer.json"));
        check(library.setBrowserPreference("discardDelay", 900)
              && !library.setBrowserPreference("discardDelay", 1)
              && !library.setBrowserPreference("discardDelay", "never")
              && library.browserPreferences().value("discardDelay") == 900
              && library.setBrowserPreference("discardDelay", 0), "Validate the optional memory saver delay");
        const int generation = library.browserGeneration();
        const QString original = "https://example.com/?q=A&sort=2";
        const QString second = "https://example.com/read";
        const QString saved = "https://example.com/first";
        const auto imported = QUrl::fromLocalFile(temp.filePath("sample bookmarks.html"));
        const auto exported = QUrl::fromLocalFile(temp.filePath("export bookmarks.html"));
        QFile html(imported.toLocalFile());
        check(html.open(QIODevice::WriteOnly), "Create browser bookmarks HTML");
        html.write(R"HTML(<!DOCTYPE NETSCAPE-Bookmark-file-1>
<TITLE>Bookmarks</TITLE><DL><p>
<DT><H3>Music &amp; reading</H3><DL><p>
<DT><A HREF="https://example.com/?q=A&amp;sort=2" ADD_DATE="100" ICON="data:ignored">&#x41; &amp; &lt;B&gt;</A>
<DT><H3>Long reads</H3><DL><p>
<DT><a href='https://example.com/read'>An &#39;article&#39;</a>
<DT><A HREF="javascript:alert(1)">Script</A>
<DT><A HREF="file:///C:/private">Local</A>
<DT><A HREF="https://example.com/login?token=x">Signin</A>
</DL><p></DL><p>
<DT><A HREF="https://example.com/first">Do not replace</A>
</DL><p>)HTML");
        html.close();
        check(library.setBrowserBookmark(saved, "My title", true), "Save an existing bookmark");
        auto result = library.importBrowserBookmarks(generation, imported);
        check(result.value("ok").toBool() && result.value("added") == 2 && result.value("skipped") == 4,
              "Import safe web links only, append once, count duplicates and refused records");
        check(library.browserBookmark(saved).value("title") == "My title"
              && library.browserBookmark(original).value("title") == "A & <B>"
              && library.browserBookmark(second).value("folder") == "Music & reading/Long reads"
              && library.searchBrowserBookmarks("article music").size() == 1, "Preserve names, folders and entities");
        check(library.importBrowserBookmarks(generation, imported).value("added") == 0, "Idempotent import");
        check(!library.importBrowserBookmarks(generation, QUrl("https://example.com/links.html")).value("ok").toBool()
              && !library.exportBrowserBookmarks(generation, QUrl::fromLocalFile(temp.filePath("out.exe"))),
              "Transfer only local bookmark HTML");
        check(!library.importBrowserBookmarks(generation, QUrl("file://example.org/share/b.html")).value("ok").toBool()
              && !library.exportBrowserBookmarks(generation, QUrl("file:relative.html"))
              && !library.exportBrowserBookmarks(generation, QUrl(imported.toString() + "?format=.html")),
              "Reject remote, relative and ambiguous paths before opening a bookmark file");
#ifdef Q_OS_WIN
        check(!library.exportBrowserBookmarks(generation, QUrl::fromLocalFile(temp.filePath("bookmarks.txt:notes.html"))),
              "Only regular files on Windows");
#endif
        check(library.editBrowserBookmark(generation, second, second, "A <book>",
              {{"reading", "unread"}, {"folder", " Books  /  Essays / "}}).value("ok").toBool()
              && library.browserBookmark(second).value("folder") == "Books/Essays",
              "Organize and mark for later in one commit");
        check(library.setBrowserBookmark(second, "A <book>", true)
              && library.browserBookmark(second).value("reading") == "unread", "Resaving preserves reading state");
        check(library.editBrowserBookmark(generation, second, second, "A <book>",
              {{"shortcut", true}}).value("ok").toBool()
              && library.browserBookmark(second).value("shortcut").toBool()
              && library.browserBookmark(second).value("folder") == "Books/Essays", "Pin a bookmark to new tabs");
        check(library.browserSiteWindow(generation, second).isEmpty()
              && !library.editBrowserBookmark(generation, second, second, "A", {{"siteWindow", 1}}).value("ok").toBool(),
              "Plain shortcuts and non-boolean flags are not site windows");
        for (const QString &bad : QStringList{"http://insecure.example/", "https://example.com/login",
                 "https://user@example.com/", "https://example.com/?token=fake"}) {
            check(library.editBrowserBookmark(generation, second, bad, "A", {{"siteWindow", true}})
                      .value("reason") == "invalid-window", "Decline insecure and sensitive site windows");
        }
        check(library.editBrowserBookmark(generation, second, second, "A <book>", {{"siteWindow", true}})
                  .value("ok").toBool()
              && library.browserSiteWindow(generation, second).value("origin") == "https://example.com"
              && library.browserSiteWindow(generation - 1, second).isEmpty(), "Scope window launches by account");
        const QString start = "https://example.com/news/Today%20Only";
        const auto changeStart = [&](const QString &target) {
            return library.setBrowserWindowStart(generation, library.browserBookmarkRevision(), second, target);
        };
        const int beforeStart = library.browserBookmarkRevision();
        for (const auto &bad : QStringList{"https://example.com:8080/", "https://example.com.other.test/",
                 "https://a.example.com/", "https://example.com@other.test/", "http://example.com/",
                 "https://person@example.com/", "https://example.com/login", "https://example.com/#token=private",
                 "file:///page", "about:blank", "/local", ""})
            check(!changeStart(bad), "Refuse non-site or sensitive starts");
        check(!library.setBrowserWindowStart(generation - 1, beforeStart, second, start)
              && !library.setBrowserWindowStart(generation, beforeStart, saved, start)
              && library.browserBookmarkRevision() == beforeStart
              && library.browserSiteWindow(generation, second).value("startUrl") == second
              && changeStart("https://example.com/news/Today Only")
              && !library.setBrowserWindowStart(generation, beforeStart, second, second)
              && library.browserBookmark(second).value("windowStart") == start
              && library.browserBookmark(second).value("title") == "A <book>",
              "Only a fresh review can change a window start, independently of its bookmark");
        FeriaAccountStore reopened;
        reopened.setStoragePath(temp.filePath("bookmark-transfer.json"));
        const auto app = reopened.browserSiteWindow(reopened.browserGeneration(), second);
        check(app.value("url") == second && app.value("startUrl") == start,
              "Site launch preference survives reload");
        const QString moved = "https://example.com/moved";
        check(changeStart(second) && !library.browserBookmark(second).contains("windowStart")
              && changeStart(start)
              && library.editBrowserBookmark(generation, second, second, "A <book>", {{"siteWindow", false}}).value("ok").toBool()
              && !library.browserBookmark(second).contains("windowStart")
              && library.editBrowserBookmark(generation, second, second, "A <book>", {{"siteWindow", true}}).value("ok").toBool()
              && changeStart(start)
              && library.editBrowserBookmark(generation, second, moved, "A <book>").value("ok").toBool()
              && !library.browserBookmark(moved).contains("windowStart")
              && library.editBrowserBookmark(generation, moved, second, "A <book>").value("ok").toBool()
              && changeStart(start), "Reset, disable and retarget clear the old start");
        check(!library.editBrowserBookmark(generation, second, second, "A <book>",
              {{"shortcut", "true"}}).value("ok").toBool()
              && library.editBrowserBookmark(generation, second, second, "A <book>",
              {{"shortcut", false}}).value("ok").toBool()
              && !library.browserBookmark(second).contains("shortcut")
              && library.browserSiteWindow(generation, second).isEmpty()
              && !library.browserBookmark(second).contains("siteWindow")
              && !library.browserBookmark(second).contains("windowStart")
              && library.browserBookmark(second).value("reading") == "unread", "Removing a shortcut preserves the bookmark");
        const QVariantList tabs{
            QVariantMap{{"url", saved}}, QVariantMap{{"url", "about:blank"}},
            QVariantMap{{"url", "https://example.com/keep"}, {"title", "Keep"}},
            QVariantMap{{"url", "https://example.com/private"}, {"privateBrowsing", true}},
            QVariantMap{{"url", "https://example.com/auth?token=123"}}};
        result = library.bookmarkBrowserTabs(generation, tabs, "Research");
        check(result.value("added") == 1 && result.value("skipped") == 4
              && library.searchBrowserBookmarks("research keep").size() == 1, "Bulk save excludes private, login and duplicates");
        check(library.exportBrowserBookmarks(generation, exported), "Export browser-compatible HTML");
        QFile output(exported.toLocalFile());
        check(output.open(QIODevice::ReadOnly), "Open export");
        const auto bytes = output.readAll();
        check(bytes.contains("NETSCAPE-Bookmark-file-1") && bytes.contains("A &lt;book&gt;")
              && !bytes.contains("private") && !bytes.contains("token") && !bytes.contains("javascript:"),
              "HTML export is escaped and contains only the saved web addresses");
        output.close();
        library.setStoragePath(temp.filePath("bookmark-transfer-two.json"));
        check(!library.exportBrowserBookmarks(generation, exported)
              && !library.importBrowserBookmarks(generation, imported).value("ok").toBool()
              && !library.bookmarkBrowserTabs(generation, tabs, "").value("ok").toBool(), "Block stale pickers and batch actions");
        check(library.importBrowserBookmarks(library.browserGeneration(), exported).value("added") == 4
              && library.browserBookmark(second).value("reading") == "unread"
              && library.browserBookmark(second).value("title") == "A <book>"
              && library.browserBookmark(original).value("folder") == "Music & reading", "Reimport retains metadata");
    }
    {
        FeriaAccountStore settings;
        const auto path = temp.filePath("searches/account.json");
        settings.setStoragePath(path);
        const auto generation = settings.browserGeneration();
        const QString pattern = "https://library.example.org/search?term=%s";
        check(!settings.setBrowserShortcut(generation + 1, "lib", "Books", pattern)
              && !settings.setBrowserShortcut(generation, "tabs", "Books", pattern)
              && !settings.setBrowserShortcut(generation, "google", "Books", pattern)
              && !settings.setBrowserShortcut(generation, "lib", "Books", "https://%s.example.org/")
              && !settings.setBrowserPreference("searchEngine", "lib"),
              "Reject stale, reserved and malformed site searches");
        check(settings.setBrowserShortcut(generation, "Lib", "Books", pattern)
              && settings.setBrowserPreference("searchEngine", "lib"), "Choose a custom search");
        settings.setStoragePath(path);
        check(settings.browserPreferences().value("searchEngine") == "lib"
              && settings.browserSearchEngines().last().toMap().value("key") == "lib"
              && !settings.setBrowserShortcut(generation, "lib", "", ""), "Restore shortcuts for the same profile");
        check(settings.setBrowserShortcut(settings.browserGeneration(), "lib", "", "")
              && settings.browserPreferences().value("searchEngine") == "duckduckgo"
              && !settings.browserPreferences().contains("siteSearches"), "Removing the default restores built-in search");
    }
    {
        FeriaAccountStore settings;
        const auto path = temp.filePath("preferences/account.json");
        settings.setStoragePath(path);
        const int generation = settings.browserGeneration();
        check(settings.setBrowserPreference("homePage", "example.org/home") &&
              settings.browserPreferences().value("homePage") == "https://example.org/home" &&
              !settings.setBrowserPreference("homePage", "javascript:alert(1)") &&
              !settings.setBrowserPreference("homePage", "file:///secret"), "Validate home addresses");
        check(settings.setBrowserPreference("searchEngine", "brave") &&
              settings.setBrowserPreference("blockThirdPartyCookies", true) &&
              settings.setBrowserPreference("securePages", true) &&
              settings.setBrowserPreference("arrowNavigation", true) &&
              settings.setBrowserPreference("stillImages", true) &&
              settings.setBrowserPreference("siteLanguages", "te-IN, hi, en-US,te-in") &&
              !settings.setBrowserPreference("siteLanguages", "en\r\nOther: demo") &&
              !settings.setBrowserPreference("siteLanguages", "en;test") &&
              !settings.setBrowserPreference("siteLanguages", "en,fr,te,hi,zh,es,de") &&
              !settings.setBrowserPreference("securePages", "false") &&
              settings.setBrowserPreference("freezeDelay", 300) &&
              settings.setBrowserPreference("historyCache", true) &&
              !settings.setBrowserPreference("historyCache", "true") &&
              settings.setBrowserPreference("verticalTabs", true) &&
              !settings.setBrowserPreference("verticalTabs", "false") &&
              settings.setBrowserPreference("recentTabCycle", true) &&
              !settings.setBrowserPreference("recentTabCycle", 1) &&
              settings.setBrowserPreference("mouseGestures", true) &&
              !settings.setBrowserPreference("mouseGestures", "true") &&
              settings.setBrowserPreference("tabImages", true) &&
              settings.setBrowserPreference("tabMemory", false) &&
              settings.setBrowserPreference("compactPins", false) &&
              !settings.setBrowserPreference("compactPins", "true") &&
              !settings.setBrowserPreference("tabImages", "true") &&
              !settings.setBrowserPreference("freezeDelay", "30") &&
              settings.setBrowserPreference("defaultZoom", 1.25) &&
              !settings.setBrowserPreference("defaultZoom", 0.1) &&
              !settings.setBrowserPreference("spellLanguage", "../private"), "Validate profile options");
        check(settings.setBrowserPreference("blockTrackers", true)
              && settings.setBrowserPreference("blockedHosts", "Events.Example.org,   events.example.org")
              && settings.browserPreferences().value("blockedHosts") == "events.example.org"
              && !settings.setBrowserPreference("blockedHosts", "https://example.org/x")
              && !settings.setBrowserPreference("blockedHosts", "*.example.org")
              && !settings.setBrowserPreference("blockedHosts", "com"), "Resource filters use whole hostnames");
        check(settings.setBrowserDownloadFolder(generation, QUrl::fromLocalFile(temp.path())) &&
              !settings.setBrowserDownloadFolder(generation, QUrl("https://example.org/downloads")) &&
              !settings.setBrowserPreference("downloadFolder", temp.path()), "Download folder from local picker only");
        const QString address = "https://user@EXAMPLE.org:443/book?token=secret#detail";
        const QString origin = "https://example.org";
        check(settings.browserOrigin(address) == origin, "normalizes site origin");
        check(settings.browserOrigin("file:///x").isEmpty(), "no local settings origin");
        check(settings.browserOrigin("http://localhost:3030/a") == "http://localhost:3030", "retains ports");
        check(settings.browserOrigin("https://EXAMPLE.org:443/a b?term=a b#part 2") == origin
              && settings.browserOrigin("https://example.org?term=a b") == origin
              && settings.browserOrigin("https://example.org#part 2") == origin,
              "Display spaces in paths, queries and fragments preserve site origin");
        check(settings.browserOrigin("https://example .org/path").isEmpty()
              && settings.browserOrigin("https://a b@example.org/path").isEmpty()
              && settings.browserOrigin("https://example.org/a b?bad=%ZZ").isEmpty()
              && settings.browserOrigin("https://example.org/\t").isEmpty(),
              "Malformed addresses remain invalid even with displayed spaces");
        for (const QString &key : QStringList{"dark", "noScripts", "noImages", "blockPopups",
                                             "pauseAutoplay", "noPdf", "hideLocalIPs", "noCanvasRead"}) {
            check(settings.setBrowserPreference(key, true) && !settings.setBrowserPreference(key, 1),
                  "Website defaults require booleans");
        }
        check(!settings.setBrowserPreference("allowMultipleDownloads", true)
              && !settings.setBrowserPreference("allowTrackers", true),
              "Origin-only opt-ins cannot be made global");
        check(settings.setBrowserPreference("muteSites", true)
              && !settings.setBrowserPreference("muteSites", 1), "Typed sound preference");
        check(settings.setBrowserSite(generation, address, {{"dark", true}, {"zoom", 1.25},
              {"noImages", false}, {"muteSite", false}, {"blockThirdPartyCookies", false}}), "set options");
        check(!settings.setBrowserSite(generation, address, {{"blockThirdPartyCookies", "false"}}),
              "cookie choices are boolean");
        check(!settings.setBrowserSite(generation, address, {{"muteSite", "false"}}), "No text in an audio rule");
        check(!settings.setBrowserSite(generation, address, {{"dark", "true"}}), "typed options only");
        check(!settings.setBrowserSite(generation, address, {{"unknown", true}}), "no arbitrary fields");
        check(!settings.setBrowserSite(generation, address, {{"zoom", 11.0}}), "rejects invalid zoom");
        QFile stored(path);
        check(stored.open(QIODevice::ReadOnly) && !stored.readAll().contains("secret"), "no secret in site key");
        stored.close();
        settings.setStoragePath(path);
        check(settings.browserSites().value(origin).toMap().value("zoom").toDouble() == 1.25, "persist zoom");
        check(settings.browserSites().value(origin).toMap().value("blockThirdPartyCookies") == false
              && settings.browserPreferences().value("blockThirdPartyCookies") == true,
              "cookie allowance overrides the browser default for one site");
        check(settings.browserPreferences().value("noImages") == true
              && settings.browserPreferences().value("noScripts") == true
              && settings.browserSites().value(origin).toMap().contains("noImages")
              && settings.browserSites().value(origin).toMap().value("noImages") == false,
              "Website defaults and an explicit exception survive restart");
        check(settings.browserPreferences().value("muteSites") == true
              && settings.browserSites().value(origin).toMap().contains("muteSite")
              && settings.browserSites().value(origin).toMap().value("muteSite") == false,
              "Persist explicit sound permission even when the default is muted");
        check(!settings.setBrowserSite(generation, address, {}), "reject write from stale UI");
        check(settings.browserPreferences().value("downloadFolder") == temp.path() &&
              settings.browserPreferences().value("freezeDelay") == 300 &&
              settings.browserPreferences().value("historyCache") == true &&
              settings.browserPreferences().value("verticalTabs") == true &&
              settings.browserPreferences().value("recentTabCycle") == true &&
              settings.browserPreferences().value("mouseGestures") == true &&
              settings.browserPreferences().value("tabImages") == true &&
              settings.browserPreferences().value("tabMemory") == false &&
              settings.browserPreferences().value("compactPins") == false &&
              settings.browserPreferences().value("homePage") == "https://example.org/home" &&
              settings.browserPreferences().value("blockThirdPartyCookies") == true &&
              settings.browserPreferences().value("securePages") == true &&
              settings.browserPreferences().value("arrowNavigation") == true &&
              settings.browserPreferences().value("stillImages") == true &&
              settings.browserPreferences().value("siteLanguages") == "te-IN,hi,en-US" &&
              !settings.setBrowserDownloadFolder(generation, QUrl()) &&
              settings.setBrowserDownloadFolder(settings.browserGeneration(), QUrl()), "Preferences survive reload with generation guard");
        int pruned = 0;
        QObject::connect(&settings, &FeriaAccountStore::browserDataRemoved, &settings, [&pruned] { ++pruned; });
        check(!settings.clearBrowsingData(generation, 0, true, true, true), "reject stale clear");
        const auto current = settings.browserGeneration();
        const auto token = settings.beginSessionVisit("tab", {{"pk", "browser"}});
        check(settings.recordBrowserVisit("tab", token, origin, "Browser", 1), "record regular web visit");
        check(settings.setBrowserBookmark(origin, "Saved", true), "add bookmark");
        check(!settings.clearBrowsingData(current, 1, false, false, true), "no untimed data on timed clear");
        check(settings.clearBrowsingData(current, 0, false, true, false) && !pruned,
              "No reset of resource counts on a failed clear or a download list change");
        check(settings.clearBrowsingData(current, 1, true, false, false) && pruned == 1, "clear last hour");
        check(settings.browserHistory().isEmpty() && settings.browserSites().size() == 1, "only history cleared");
        check(settings.clearBrowsingData(current, 0, false, false, true) && pruned == 2, "reset sites");
        check(settings.browserSites().isEmpty() && settings.isBrowserBookmarked(origin), "preserve bookmarks");
    }
    FeriaAccountStore recovery;
    const auto recoveryPath = temp.filePath("restore/account.json");
    recovery.setStoragePath(recoveryPath);
    const QVariantMap firstOffer{{"providerId", "youtube"}, {"url", "https://example.com/same"}, {"restoreId", "first"}};
    auto secondOffer = firstOffer; secondOffer.insert("restoreId", "second");
    const auto capture = [&](FeriaAccountStore &owner) {
        bool captured = false;
        return QMetaObject::invokeMethod(&owner, "captureBrowserRestoreOffers", Q_RETURN_ARG(bool, captured)) && captured;
    };
    const auto saveOffers = [&](FeriaAccountStore &owner, const QVariantList &rows) {
        bool saved = false;
        return QMetaObject::invokeMethod(&owner, "saveBrowserRestoreOffers", Q_RETURN_ARG(bool, saved), Q_ARG(QVariantList, rows)) && saved;
    };
    regression(recovery.saveBrowserTabs({firstOffer, secondOffer}) && capture(recovery)
        && recovery.property("browserRestoreOffers").toList().size() == 2,
        "Distinct same-URL restore offers must be durable and individually identified");
    regression(saveOffers(recovery, {secondOffer}) && recovery.saveBrowserTabs({firstOffer}) && capture(recovery)
        && recovery.property("browserRestoreOffers").toList().size() == 1,
        "Current-session snapshots cannot replace pending restore offers or recapture within the loaded account");
    FeriaAccountStore restartedRecovery; restartedRecovery.setStoragePath(recoveryPath);
    regression(capture(restartedRecovery) && restartedRecovery.property("browserRestoreOffers").toList().size() == 2,
        "A changed latest snapshot merges with previous pending offers on next process load");
    regression(saveOffers(restartedRecovery, {}) && capture(restartedRecovery), "Dismiss durable restore offers");
    FeriaAccountStore dismissedRecovery; dismissedRecovery.setStoragePath(recoveryPath);
    regression(capture(dismissedRecovery) && dismissedRecovery.property("browserRestoreOffers").toList().isEmpty(),
        "An identical captured snapshot cannot resurrect dismissed offers after restart");
    auto newerOffer = firstOffer; newerOffer.insert("restoreId", "newer"); newerOffer.insert("url", "https://example.com/newer");
    regression(dismissedRecovery.saveBrowserTabs({newerOffer}), "Save a new current session snapshot");
    FeriaAccountStore newerRecovery; newerRecovery.setStoragePath(recoveryPath);
    regression(capture(newerRecovery) && newerRecovery.property("browserRestoreOffers").toList().size() == 1
        && newerRecovery.property("browserRestoreOffers").toList().first().toMap().value("restoreId") == "newer",
        "A newly changed snapshot becomes offered at the next account load");
    regression(saveOffers(newerRecovery, {}) && newerRecovery.saveBrowserTabs({secondOffer}),
        "Save a changed snapshot before leaving account A");
    newerRecovery.setStoragePath(temp.filePath("restore-b/account.json"));
    regression(capture(newerRecovery) && newerRecovery.property("browserRestoreOffers").toList().isEmpty(),
        "Account B must not inherit account A restore offers");
    newerRecovery.setStoragePath(recoveryPath);
    regression(capture(newerRecovery) && newerRecovery.property("browserRestoreOffers").toList().size() == 1
        && newerRecovery.property("browserRestoreOffers").toList().first().toMap().value("restoreId") == "second",
        "Returning A to B to A captures A's newly changed snapshot");
    for (int pendingCount : {49, 50}) {
        const auto path = temp.filePath(QString("restore-cap-%1.json").arg(pendingCount));
        FeriaAccountStore seed;
        seed.setStoragePath(path);
        QVariantList pending;
        for (int i = 0; i < pendingCount; ++i)
            pending.append(QVariantMap{{"providerId", "browser"}, {"url", "https://example.org/same"},
                                       {"restoreId", QString("pending-%1").arg(i)}});
        auto updated = pending[46].toMap();
        updated.insert("resumeOnOpen", true);
        updated.insert("restoreWindow", 2);
        updated.insert("windowSelected", true);
        auto fresh = updated;
        fresh.insert("restoreId", "fresh");
        fresh.remove("windowSelected");
        auto hidden = fresh;
        hidden.insert("restoreId", "private");
        hidden.insert("privateBrowsing", true);
        check(seed.saveBrowserRestoreOffers(pending) && seed.saveBrowserTabs({fresh, hidden, updated}),
              "Seed a crowded restore list and a changed window with duplicate URLs");
        FeriaAccountStore reopened;
        reopened.setStoragePath(path);
        check(reopened.captureBrowserRestoreOffers(), "Capture the latest snapshot at capacity");
        pending.removeAt(46);
        if (pendingCount == 50) pending.removeFirst();
        regression(reopened.browserRestoreOffers() == pending + QVariantList{fresh, updated},
                   "Keep latest window order and selection, displacing only the oldest excess offer");
        check(reopened.saveBrowserRestoreOffers({}), "Dismiss a crowded restore list");
        FeriaAccountStore dismissed;
        dismissed.setStoragePath(path);
        regression(dismissed.captureBrowserRestoreOffers() && dismissed.browserRestoreOffers().isEmpty(),
                   "Restart must not resurrect a dismissed snapshot after eviction");
    }
    const auto validationPath = temp.filePath("browser-validation.json");
    QFile validationFile(validationPath);
    auto privateOffer = firstOffer; privateOffer.insert("privateBrowsing", true);
    auto authOffer = firstOffer; authOffer.insert("url", "https://example.com/login");
    auto unknownOffer = firstOffer; unknownOffer.insert("providerId", "unknown-provider");
    auto oversizedOffer = firstOffer; oversizedOffer.insert("title", QString(2049, 'x'));
    auto malformedOffer = firstOffer; malformedOffer.insert("url", QVariantList{"https://example.com/a"});
    auto hiddenStateOffer = firstOffer; hiddenStateOffer.insert("opener", "secret"); hiddenStateOffer.insert("pageGeneration", 55);
    const QVariantList invalidOffers{privateOffer, authOffer, unknownOffer, oversizedOffer, malformedOffer, 17};
    auto allOffers = invalidOffers; allOffers.append(hiddenStateOffer);
    regression(validationFile.open(QIODevice::WriteOnly), "Open persisted validation fixture");
    validationFile.write(QJsonDocument::fromVariant(QVariantMap{{"version", 1}, {"browserTabs", allOffers},
        {"browserRestoreOffers", allOffers}, {"browserPreferences", QVariantMap{{"restoreTabs", "true"},
        {"suggestTabs", 0}, {"suggestHistory", false}, {"suggestBookmarks", "false"}, {"completeHost", QVariantList{1}},
        {"tabImages", "false"}, {"tabMemory", QVariantList{1}},
        {"compactPins", 0}, {"historyCache", 1},
        {"muteSites", "false"},
        {"freezeBackground", 0}, {"searchEngine", "unapproved"}, {"unknown", "ignored"}}}}).toJson());
    validationFile.close();
    FeriaAccountStore validated; validated.setStoragePath(validationPath);
    const auto cleanTabs = validated.browserTabs();
    regression(cleanTabs.size() == 1 && !cleanTabs.first().toMap().contains("opener")
        && !cleanTabs.first().toMap().contains("pageGeneration"),
        "Persisted tabs reject private/auth/unknown/oversized/malformed records and strip live state");
    regression(validated.browserPreferences() == QVariantMap{{"restoreTabs", false}, {"freezeBackground", true},
        {"suggestTabs", true}, {"suggestHistory", false}, {"suggestBookmarks", true}, {"completeHost", true},
        {"alwaysShowTabs", true}, {"tabMemory", true}, {"compactPins", true}, {"searchEngine", "duckduckgo"}},
        "Loaded preferences must enforce the same typed allowlist as writes");
    regression(validated.property("browserRestoreOffers").toList().size() == 1, "Loaded offers use the same descriptor validation");
    regression(validated.saveBrowserTabs(allOffers) && validated.browserTabs().size() == 1,
        "Written descriptors reject malformed and oversized rows as well as loaded descriptors");
    regression(!validated.recordBrowserDownload({{"url", "https://example.com/file"}})
        && validated.browserDownloadHistory().isEmpty(), "Tokenless native download metadata must be rejected");
    auto legacyOffer = firstOffer; legacyOffer.remove("restoreId");
    regression(validationFile.open(QIODevice::WriteOnly), "Open legacy persisted descriptor fixture");
    validationFile.write(QJsonDocument::fromVariant(QVariantMap{{"version", 1},
        {"browserTabs", QVariantList{legacyOffer, legacyOffer}}}).toJson());
    validationFile.close();
    validated.setStoragePath(validationPath);
    regression(capture(validated)
        && validated.browserTabs().size() == 2
        && !validated.browserTabs().first().toMap().value("restoreId").toString().isEmpty()
        && validated.browserTabs()[0].toMap().value("restoreId") != validated.browserTabs()[1].toMap().value("restoreId"),
        "Legacy duplicate URLs receive separate stable IDs when captured");
    FeriaAccountStore legacyRestart; legacyRestart.setStoragePath(validationPath);
    regression(legacyRestart.browserTabs() == validated.browserTabs(), "Legacy IDs survive restart without regeneration");
    check(regressionsPass, "Browser native validation and restore regressions must pass");
    const auto interruptedPath = temp.filePath("interrupted/account.json");
    FeriaAccountStore seed; seed.setStoragePath(interruptedPath);
    check(seed.saveBrowserTabs({firstOffer, secondOffer}), "Seed previous snapshot before capture obstruction");
    const auto announcementPath = temp.filePath("announcement/account.json");
    FeriaAccountStore publisherSeed; publisherSeed.setStoragePath(announcementPath);
    check(publisherSeed.saveBrowserTabs({firstOffer}), "Seed an account whose profile signal captures restore offers");
    FeriaAccountStore published;
    bool capturedOnProfile = false;
    QObject::connect(&published, &FeriaAccountStore::profileChanged, &published, [&] {
        capturedOnProfile = capture(published);
    });
    published.setStoragePath(announcementPath);
    regression(capturedOnProfile && published.error().isEmpty() && published.browserRestoreOffers().size() == 1,
        "Profile observers must be able to atomically capture the loaded account without its read handle blocking replacement");
    FeriaAccountStore interrupted; interrupted.setStoragePath(interruptedPath);
    check(QFile::rename(interruptedPath, interruptedPath + ".snapshot") && QDir().mkpath(interruptedPath),
        "Obstruct capture after loading the original snapshot");
    check(!capture(interrupted) && interrupted.browserRestoreOffers().isEmpty()
        && interrupted.browserTabs().size() == 2, "Failed capture must retain the loaded snapshot for retry");
    const auto blockedVisit = interrupted.beginSessionVisit("blocked-write", {{"pk", "youtube"}});
    regression(!blockedVisit.isEmpty(), "A transient metadata write failure must not prevent volatile browser admission");
    const auto blockedGrant = interrupted.authorizeBrowserDownload("blocked-write", blockedVisit);
    regression(!blockedGrant.isEmpty(), "Transient write failure must retain provenance for a new download's later retry");
    check(!interrupted.recording(), "Metadata recording remains disabled while its write failure is unresolved");
    const auto blockedPrivate = interrupted.beginSessionVisit("blocked-private", {{"pk", "youtube"}, {"privateBrowsing", true}});
    check(!blockedPrivate.isEmpty() && interrupted.authorizeBrowserDownload("blocked-private", blockedPrivate).isEmpty(),
        "Transient write failure does not authorize private download history");
    check(QDir().rmdir(interruptedPath) && QFile::rename(interruptedPath + ".snapshot", interruptedPath),
        "Remove obstruction and restore the original file");
    check(capture(interrupted) && interrupted.browserRestoreOffers().size() == 2 && interrupted.error().isEmpty(),
        "Capture retries successfully without replacing the previous snapshot");
    FeriaAccountStore capturedRestart; capturedRestart.setStoragePath(interruptedPath);
    check(capturedRestart.browserRestoreOffers() == interrupted.browserRestoreOffers(),
        "Retried offer capture is durable after disk reload");
    FeriaAccountStore store;
    const auto path = temp.filePath("a/account.json");
    store.setStoragePath(path);
    check(store.sessions().isEmpty(), "Empty history must not contain samples");
    check(FeriaAccountStore::safeUrl("https://youtube.com/watch?v=abc&access_token=secret#token=secret") == "https://youtube.com/watch?v=abc", "Strip sensitive query and fragment");
    check(FeriaAccountStore::safeUrl("https://example.com/oauth/callback?code=secret").isEmpty(), "Reject sign-in callback");
    check(FeriaAccountStore::safeUrl("file:///private").isEmpty(), "Reject local URL");
    check(FeriaAccountStore::safeUrl("https://read.amazon.com/?asin=ABC").contains("asin=ABC"), "Keep reader identity");
    store.beginVisit({{"pk", "youtube"}});
    QVariantMap sample{{"href", "https://youtube.com/watch?v=abc"}, {"title", "An actual video"},
        {"position", 10.0}, {"duration", 100.0}, {"paused", false}, {"rate", 1.0}};
    auto ad = sample; ad.insert("ad", true);
    check(!store.observe(ad) && store.sessions().isEmpty(), "Ads excluded");
    check(store.observe(sample), "Record playing media");
    check(store.sessions().size() == 1 && store.continueItems().size() == 1, "One history and Continue item");
    QThread::msleep(80); sample.insert("position", 10.08);
    check(store.observe(sample), "Record playback delta");
    double time = store.sessions().first().toMap().value("mins").toDouble();
    check(time > 0 && time < 0.01, "Only elapsed playback counted");
    sample.insert("position", 80.0); store.observe(sample);
    check(store.sessions().first().toMap().value("mins").toDouble() == time, "Seek must not count as watching");
    sample.insert("paused", true); store.observe(sample);
    QThread::msleep(80); store.observe(sample);
    check(store.sessions().first().toMap().value("mins").toDouble() == time, "Pause must not count");
    sample.insert("ended", true); sample.insert("position", 100.0); store.observe(sample);
    check(store.continueItems().isEmpty(), "Completed media leaves Continue");
    store.beginVisit({{"pk", "kindle"}});
    check(store.saveReadingPlace("https://read.amazon.com/?asin=BOOK", "My book"), "Explicit reading bookmark");
    check(store.continueItems().size() == 1, "Reading place available");
    check(store.continueItems().first().toMap().value("mins").toDouble() == 0, "Do not invent reading time");
    FeriaAccountStore reopened; reopened.setStoragePath(path);
    check(reopened.sessions().size() == 2, "Persist across restart");
    check(reopened.dismissContinue(reopened.continueItems().first().toMap().value("id").toString()), "Dismiss Continue");
    check(reopened.continueItems().isEmpty() && reopened.sessions().size() == 2, "Dismiss preserves history");
    reopened.setRecording(false); reopened.beginVisit({{"pk", "kindle"}});
    check(!reopened.saveReadingPlace("https://example.com/book", "Paused"), "Recording preference enforced");
    reopened.setStoragePath(temp.filePath("b/account.json"));
    check(reopened.sessions().isEmpty(), "Profiles isolated");
    reopened.setStoragePath({});
    check(!reopened.recording() && !reopened.setRecording(true), "Sealed profile cannot persist");
    store.clearHistory();
    check(store.sessions().isEmpty() && store.continueItems().isEmpty(), "Clear removes history and Continue");
    store.beginVisit({{"pk", "webtoon"}});
    QVariantMap reading{{"href", "https://www.webtoons.com/en/reader?episode_no=12"}, {"title", "Chapter 12"},
        {"kind", "book"}, {"paused", false}, {"locator", QVariantMap{{"type", "scroll"}, {"selector", "#reader"}, {"fraction", 0.4}}}};
    check(store.observe(reading), "Automatic reading place");
    auto saved = store.continueItems().first().toMap();
    check(saved.value("position").toDouble() == 40 && saved.value("duration").toDouble() == 100, "Reading percentage stored");
    check(saved.value("locator").toMap().value("selector") == "#reader", "Nested reader locator retained");
    QThread::msleep(80); store.observe(reading);
    check(store.sessions().first().toMap().value("mins").toDouble() > 0, "Active reading time counted");
    reading.insert("paused", true); store.observe(reading);
    time = store.sessions().first().toMap().value("mins").toDouble();
    QThread::msleep(80); store.observe(reading);
    check(store.sessions().first().toMap().value("mins").toDouble() == time, "Idle reading excluded");
    check(store.saveReadingPlace(reading.value("href").toString(), reading.value("title").toString()), "Save automatic reading place manually");
    check(store.continueItems().first().toMap().value("position").toDouble() == 40, "Manual save preserves automatic position");
    reopened.setStoragePath(path);
    check(reopened.continueItems().first().toMap().value("locator").toMap().value("fraction").toDouble() == 0.4, "Reading locator persists across restart");
    reading.insert("locator", QVariantMap{{"type", "scroll"}, {"fraction", 0.99}});
    check(store.observe(reading) && store.continueItems().isEmpty(), "Completed reading leaves Continue");
    reading.insert("locator", QVariantMap{{"type", "scroll"}, {"fraction", std::nan("")}});
    check(!store.observe(reading), "Invalid reading locator rejected");
    store.beginVisit({{"pk", "netflix"}});
    check(!store.observe(reading), "A video provider cannot submit reading observations");
    FeriaBrowserPolicy policy;
    policy.setStorageRoot(temp.filePath("browser-a"));
    policy.rememberOrigin("netflix", QUrl("https://user:secret@player.netflix.com/watch/1?token=secret#secret"));
    const auto scope = policy.sessionScope("netflix");
    check(scope.value("origins").toStringList().contains("https://player.netflix.com"), "Visited provider origin retained without credentials");
    check(!scope.value("origins").toStringList().join(',').contains("secret"), "Session scope excludes credentials");
    check(FeriaBrowserPolicy::cookieInScope(".netflix.com", scope.value("domains").toStringList()), "Parent provider cookie matched");
    check(!FeriaBrowserPolicy::cookieInScope("evilnetflix.com", scope.value("domains").toStringList()), "Domain suffix boundary enforced");
    check(policy.sessionScope("unknown").isEmpty(), "Unknown provider scope rejected");
    policy.setStorageRoot(temp.filePath("browser-b"));
    check(!policy.sessionScope("netflix").value("origins").toStringList().contains("https://player.netflix.com"), "Origin history isolated by profile");
    policy.setStorageRoot({});
    check(policy.sessionScope("netflix").isEmpty(), "Sealed profile cannot clear another browser profile");
    QFile broken(temp.filePath("broken.json")); check(broken.open(QIODevice::WriteOnly), "Create corrupt fixture"); broken.write("broken"); broken.close();
    reopened.setStoragePath(broken.fileName());
    check(!reopened.error().isEmpty() && !reopened.clearHistory(), "Preserve unreadable store");
    check(!reopened.saveBrowserTabs({firstOffer}) && broken.open(QIODevice::ReadOnly)
        && broken.readAll() == QByteArray("broken"), "Malformed loaded data remains sealed against retry writes");
    broken.close();
    FeriaAccountStore hotstar;
    hotstar.setStoragePath(temp.filePath("hotstar.json"));
    hotstar.beginVisit({{"pk", "hotstar"}});
    check(hotstar.observe({{"href", "https://www.hotstar.com/in/shows/example/1260000001/watch"},
        {"title", "JioHotstar episode"}, {"position", 42}, {"duration", 1200}, {"paused", false}}),
        "JioHotstar playback accepted by provider registry");
    check(hotstar.continueItems().first().toMap().value("pk") == "hotstar",
        "JioHotstar Continue retains its own provider");
    policy.setStorageRoot(temp.filePath("browser-hotstar"));
    check(FeriaBrowserPolicy::cookieInScope(".hotstar.com", policy.sessionScope("hotstar").value("domains").toStringList()),
        "JioHotstar sign-out scope includes its service domain");
    FeriaAccountStore privacy;
    const auto privacyPath = temp.filePath("privacy/account.json");
    privacy.setStoragePath(privacyPath);
    privacy.beginVisit({{"pk", "webtoon"}});
    reading.insert("locator", QVariantMap{{"type", "scroll"}, {"fraction", 0.4}, {"selector", "#reader"}});
    reading.insert("paused", false);
    check(privacy.observe(reading), "Create saved reading place for clear regression");
    privacy.beginVisit({{"pk", "youtube"}});
    sample.insert("position", 20.0); sample.insert("paused", false); sample.insert("ended", false);
    check(privacy.observe(sample), "Create playback place for clear regression");
    QThread::msleep(80); sample.insert("position", 20.08); privacy.observe(sample);
    const auto continuing = privacy.continueItems();
    const auto videoId = continuing.first().toMap().value("id").toString();
    check(continuing.size() == 2 && privacy.clearActivity() && privacy.sessions().isEmpty(),
          "Feria activity clear removes only activity sessions");
    const auto retained = privacy.continueItems();
    check(retained.size() == 2
          && retained.first().toMap().value("position") == continuing.first().toMap().value("position")
          && retained.last().toMap().value("locator") == continuing.last().toMap().value("locator"),
          "Clear preserves video position and reading locator");
    check(!retained.first().toMap().contains("mins") && !retained.first().toMap().contains("sessionId"),
          "Retained progress does not preserve cleared activity measurements");
    FeriaAccountStore privacyReopened;
    privacyReopened.setStoragePath(privacyPath);
    check(privacyReopened.sessions().isEmpty()
          && QJsonDocument::fromVariant(privacyReopened.continueItems()).toJson()
              == QJsonDocument::fromVariant(retained).toJson(),
          "Clear survives restart without restoring activity");
    check(privacyReopened.dismissContinue(videoId), "Dismiss retained playback place");
    FeriaAccountStore afterDismiss;
    afterDismiss.setStoragePath(privacyPath);
    check(afterDismiss.continueItems().size() == 1, "Retained dismissal survives restart");
    sample.insert("position", 21.0);
    check(privacy.observe(sample) && privacy.sessions().first().toMap().value("mins").toDouble() == 0,
          "Existing host can record after clear without inheriting old activity time");
    QThread::msleep(80); sample.insert("position", 21.08); privacy.observe(sample);
    check(privacy.sessions().first().toMap().value("mins").toDouble() > 0,
          "New playback time is recorded after clearing");
    check(!reopened.clearActivity(), "Unreadable activity store rejects clear");
    QFile preserved(broken.fileName());
    check(preserved.open(QIODevice::ReadOnly), "Read rejected clear source file");
    check(preserved.readAll() == "broken", "Rejected clear preserves unreadable source file");
    FeriaAccountStore failedClear;
    const auto blockedPath = temp.filePath("write-failure/account.json");
    failedClear.setStoragePath(blockedPath);
    failedClear.beginVisit({{"pk", "youtube"}});
    check(failedClear.observe(sample), "Create activity before write-failure clear");
    const auto beforeFailedClear = failedClear.sessions();
    const auto backupPath = blockedPath + ".preserved";
    check(QFile::rename(blockedPath, backupPath) && QDir().mkdir(blockedPath), "Block atomic save with a directory");
    check(!failedClear.clearActivity() && failedClear.sessions() == beforeFailedClear,
          "Failed save leaves activity and Continue available");
    FeriaAccountStore preservedActivity;
    preservedActivity.setStoragePath(backupPath);
    check(QJsonDocument::fromVariant(preservedActivity.sessions()).toJson()
              == QJsonDocument::fromVariant(beforeFailedClear).toJson(),
          "Failed clear preserves persisted activity");
    check(privacyReopened.clearHistory() && privacyReopened.continueItems().isEmpty(),
          "Internal full-reset API can still reset isolated fixtures");
    FeriaAccountStore manga;
    const auto mangaPath = temp.filePath("manga.json");
    manga.setStoragePath(mangaPath);
    manga.beginVisit({{"pk", "mangaplus"}});
    QVariantMap chapter{{"href", "https://mangaplus.shueisha.co.jp/viewer/1000486"},
        {"title", "MANGA Plus by SHUEISHA"}, {"kind", "book"}, {"paused", true},
        {"locator", QVariantMap{{"type", "url"}}}};
    check(manga.observe(chapter), "Record chapter while its title loads");
    const auto chapterId = manga.continueItems().first().toMap().value("id");
    chapter.insert("title", "[#001] One Piece | MANGA Plus");
    check(manga.observe(chapter) && manga.continueItems().size() == 1
          && manga.continueItems().first().toMap().value("id") == chapterId
          && manga.sessions().size() == 1,
          "Loading title changes must not duplicate a chapter or split its session");
    const QVariantMap pagePlace{{"type", "mangaplus-page"}, {"page", 3}, {"offset", 0.5}, {"total", 58}};
    chapter.insert("locator", pagePlace);
    check(manga.observe(chapter), "Accept MANGA Plus page position");
    FeriaAccountStore mangaReopened;
    mangaReopened.setStoragePath(mangaPath);
    check(mangaReopened.continueItems().first().toMap().value("locator").toMap() == pagePlace,
          "MANGA Plus page and within-page offset survive restart");
    check(std::abs(mangaReopened.continueItems().first().toMap().value("position").toDouble()
          - 100.0 * 3.5 / 58) < 0.0001, "Page progress uses chapter length, not lazy scroll extent");
    check(manga.saveReadingPlace(chapter.value("href").toString(), "One Piece")
          && manga.continueItems().first().toMap().value("locator").toMap() == pagePlace,
          "Manual save preserves the captured MANGA Plus page");
    for (const QVariantMap &bad : {
            QVariantMap{{"type", "mangaplus-page"}, {"page", 3.5}, {"offset", 0.5}, {"total", 58}},
            QVariantMap{{"type", "mangaplus-page"}, {"page", 58}, {"offset", 0.5}, {"total", 58}},
            QVariantMap{{"type", "mangaplus-page"}, {"page", 3}, {"offset", std::nan("")}, {"total", 58}},
            QVariantMap{{"type", "mangaplus-page"}, {"page", 3}, {"offset", 0.5}, {"total", 0}}}) {
        chapter.insert("locator", bad);
        check(!manga.observe(chapter), "Reject malformed MANGA Plus page position");
    }
    chapter.insert("locator", pagePlace);
    chapter.insert("href", "https://example.com/viewer/1000486");
    check(!manga.observe(chapter), "MANGA Plus locator is scoped to its reader origin");
    chapter.insert("href", "https://mangaplus.shueisha.co.jp/viewer/1000486");
    manga.beginVisit({{"pk", "webtoon"}});
    check(!manga.observe(chapter), "Other providers cannot submit a MANGA Plus locator");
    manga.beginVisit({{"pk", "mangaplus"}});
    chapter.insert("href", "https://mangaplus.shueisha.co.jp/viewer/1000487");
    check(manga.observe(chapter) && manga.continueItems().size() == 2, "Distinct chapters retain separate Continue entries");

    // Existing title-derived IDs must deduplicate without erasing activity history.
    QVariantMap oldChapter{{"pk", "mangaplus"}, {"url", "https://mangaplus.shueisha.co.jp/viewer/1000486"},
        {"kind", "book"}, {"id", "old-title"}, {"title", "Loading"}, {"locator", QVariantMap{{"type", "url"}}}};
    auto latestChapter = oldChapter;
    latestChapter.insert("id", "final-title"); latestChapter.insert("title", "One Piece");
    latestChapter.insert("locator", pagePlace);
    QFile legacyFile(temp.filePath("legacy-manga.json"));
    auto writeLegacy = [&](bool completed, bool dismissed) {
        latestChapter.insert("completed", completed); latestChapter.insert("dismissed", dismissed);
        check(legacyFile.open(QIODevice::WriteOnly | QIODevice::Truncate), "Open legacy reading fixture");
        legacyFile.write(QJsonDocument::fromVariant(QVariantMap{{"version", 1},
            {"sessions", QVariantList{latestChapter, oldChapter}}, {"retainedContinue", QVariantList{oldChapter}}}).toJson());
        legacyFile.close();
    };
    writeLegacy(false, false);
    mangaReopened.setStoragePath(legacyFile.fileName());
    check(mangaReopened.continueItems().size() == 1 && mangaReopened.sessions().size() == 2
          && mangaReopened.continueItems().first().toMap().value("locator").toMap() == pagePlace,
          "Legacy duplicate chapters show the newest place and preserve history");
    check(mangaReopened.dismissContinue("final-title") && mangaReopened.continueItems().isEmpty(),
          "Dismissing a legacy chapter must not reveal another title copy");
    mangaReopened.setStoragePath(legacyFile.fileName());
    check(mangaReopened.continueItems().isEmpty(), "Legacy chapter dismissal survives restart");
    writeLegacy(true, false); mangaReopened.setStoragePath(legacyFile.fileName());
    check(mangaReopened.continueItems().isEmpty(), "Completed latest chapter hides old title copies");
    writeLegacy(false, true); mangaReopened.setStoragePath(legacyFile.fileName());
    check(mangaReopened.continueItems().isEmpty(), "Dismissed latest chapter hides old title copies");
    FeriaAccountStore browser;
    const auto browserPath = temp.filePath("browser-account.json");
    browser.setStoragePath(browserPath);
    check(browser.metaObject()->indexOfProperty("browserBookmarks") >= 0,
          "Browser persistence API must exist");
    auto bookmark = [&](const QString &url, const QString &title, bool saved) {
        bool result = false;
        return QMetaObject::invokeMethod(&browser, "setBrowserBookmark", Q_RETURN_ARG(bool, result),
            Q_ARG(QString, url), Q_ARG(QString, title), Q_ARG(bool, saved)) && result;
    };
    auto visit = [&](const QString &id, const QString &token, const QString &url) {
        bool result = false;
        return QMetaObject::invokeMethod(&browser, "recordBrowserVisit", Q_RETURN_ARG(bool, result),
            Q_ARG(QString, id), Q_ARG(QString, token), Q_ARG(QString, url), Q_ARG(QString, QStringLiteral("Page"))) && result;
    };
    auto preference = [&](const QString &key, const QVariant &value) {
        bool result = false;
        return QMetaObject::invokeMethod(&browser, "setBrowserPreference", Q_RETURN_ARG(bool, result),
            Q_ARG(QString, key), Q_ARG(QVariant, value)) && result;
    };
    auto tabs = [&](const QVariantList &descriptors) {
        bool result = false;
        return QMetaObject::invokeMethod(&browser, "saveBrowserTabs", Q_RETURN_ARG(bool, result),
            Q_ARG(QVariantList, descriptors)) && result;
    };
    auto download = [&](const QVariantMap &descriptor) {
        bool result = false;
        return QMetaObject::invokeMethod(&browser, "recordBrowserDownload", Q_RETURN_ARG(bool, result),
            Q_ARG(QVariantMap, descriptor)) && result;
    };
    const QString webUrl = "https://example.com/search?q=Beacon#results";
    check(bookmark("https://user:password@example.com/search?q=Beacon#results", "Beacon", true),
          "Bookmark preserves ordinary query and fragment and strips credentials");
    check(browser.property("browserBookmarks").toList().first().toMap().value("url") == webUrl,
          "Bookmark URL is sanitized without collapsing web search identity");
    check(bookmark(webUrl, "Renamed", true) && browser.property("browserBookmarks").toList().size() == 1,
          "Repeated bookmark updates instead of duplicating");
    check(!bookmark("javascript:alert(1)", "Bad", true), "Bookmark rejects executable scheme");
    const auto normalToken = browser.beginSessionVisit("normal", {{"pk", "youtube"}});
    const auto privateToken = browser.beginSessionVisit("private", {{"pk", "youtube"}, {"privateBrowsing", true}});
    check(!normalToken.isEmpty() && !privateToken.isEmpty(), "Private service views receive loader tokens");
    check(visit("normal", normalToken, webUrl), "Record ordinary successful browser visit");
    check(!visit("private", privateToken, webUrl) && !browser.observeSession("private", privateToken, sample)
          && !browser.saveSessionReadingPlace("private", privateToken, webUrl, "Private"),
          "Private token rejects browser, media, and explicit reading capture");
    check(!visit("normal", privateToken, webUrl) && !visit("normal", normalToken, "https://example.com/oauth/callback?code=secret")
          && !visit("normal", normalToken, "https://example.com/?access_token=secret")
          && !visit("normal", normalToken, "https://example.com/#access_token=secret"),
          "History rejects wrong tokens and authentication destinations");
    check(browser.property("browserHistory").toList().size() == 1 && browser.sessions().isEmpty(),
          "Browser history stays separate from media activity and Continue");
    check(preference("restoreTabs", true) && preference("freezeBackground", false)
          && preference("searchEngine", QStringLiteral("bing")), "Persist validated browser preferences");
    check(!preference("restoreTabs", QStringLiteral("false")) && !preference("searchEngine", QStringLiteral("unknown"))
          && !preference("unknown", true), "Reject malformed and unknown preferences");
    QVariantMap regularTab{{"providerId", "youtube"}, {"url", webUrl}, {"title", "Beacon"}};
    auto privateTab = regularTab; privateTab.insert("privateBrowsing", true);
    auto authTab = regularTab; authTab.insert("url", "https://example.com/login");
    auto localTab = regularTab; localTab.insert("url", "file:///secret.txt");
    check(tabs({regularTab, privateTab, authTab, localTab}) && browser.property("browserTabs").toList().size() == 1,
          "Restore snapshots exclude private, authentication, and local pages");
    check(download({{"id", "download-1"}, {"url", webUrl}, {"fileName", "beacon.txt"}, {"state", "completed"},
                    {"sessionId", "normal"}, {"visitToken", normalToken}})
          && !download({{"id", "private-download"}, {"url", webUrl}, {"privateBrowsing", true}}),
          "Download history excludes private transfers");
    FeriaAccountStore browserReopened; browserReopened.setStoragePath(browserPath);
    for (const char *property : {"browserBookmarks", "browserHistory", "browserTabs", "browserPreferences", "browserDownloadHistory"})
        check(browserReopened.property(property) == browser.property(property), "Browser state survives restart");
    check(bookmark(webUrl, "", false) && browser.property("browserBookmarks").toList().isEmpty(),
          "Remove bookmark independently from history");
    const auto replacementToken = browser.beginSessionVisit("normal", {{"pk", "youtube"}});
    check(!visit("normal", normalToken, webUrl) && visit("normal", replacementToken, webUrl),
          "Replaced browser token cannot append history");
    browser.setStoragePath(temp.filePath("browser-other.json"));
    check(!visit("normal", replacementToken, webUrl) && browser.property("browserHistory").toList().isEmpty()
          && browser.property("browserBookmarks").toList().isEmpty()
          && browser.property("browserPreferences").toMap().value("restoreTabs") == false,
          "Profile switch fences old callbacks and resets browser preferences");
    browser.setStoragePath({});
    check(!bookmark(webUrl, "Sealed", true) && !preference("restoreTabs", true), "Sealed profile cannot persist browser state");
    browser.setStoragePath(broken.fileName());
    check(!bookmark(webUrl, "Corrupt", true), "Corrupt browser state is preserved without writes");
    QFile capsFile(temp.filePath("browser-caps.json"));
    QVariantList manyBookmarks, manyHistory, manyDownloads, manyTabs;
    for (int i = 0; i < 1100; ++i) {
        const QVariantMap row{{"url", QStringLiteral("https://example.com/%1").arg(i)}, {"id", QString::number(i)}};
        manyBookmarks.append(row); manyHistory.append(row); manyDownloads.append(row);
        manyTabs.append(regularTab);
    }
    {
        QFile full(temp.filePath("full-bookmarks.json"));
        auto bookmarks = manyBookmarks;
        for (int i = 1100; i < 10000; ++i)
            bookmarks.append(QVariantMap{{"url", QStringLiteral("https://example.com/%1").arg(i)}});
        check(full.open(QIODevice::WriteOnly), "Create full bookmark library");
        full.write(QJsonDocument::fromVariant(QVariantMap{{"version", 1}, {"browserBookmarks", bookmarks}}).toJson());
        full.close();
        browser.setStoragePath(full.fileName());
        check(!bookmark(webUrl, "No evictions", true) && browser.browserBookmarks().size() == 10000
              && browser.isBrowserBookmarked("https://example.com/9999"), "Refuse to silently evict at capacity");
    }
    check(capsFile.open(QIODevice::WriteOnly), "Create bounded persistence fixture");
    capsFile.write(QJsonDocument::fromVariant(QVariantMap{{"version", 1}, {"browserBookmarks", manyBookmarks},
        {"browserHistory", manyHistory}, {"browserDownloadHistory", manyDownloads}}).toJson());
    capsFile.close(); browser.setStoragePath(capsFile.fileName());
    const auto cappedToken = browser.beginSessionVisit("cap", {{"pk", "youtube"}});
    check(bookmark(webUrl, "Beyond 500", true) && browser.browserBookmarks().size() == 1101
          && browser.isBrowserBookmarked("https://example.com/1099"), "Larger folders keep earlier bookmarks");
    check(browser.searchBrowserBookmarks("example", 6).size() == 6
          && browser.searchBrowserBookmarks("", 6).size() == 6, "Bound the address bar projection of larger libraries");
    check(visit("cap", cappedToken, webUrl) && browser.property("browserHistory").toList().size() == 1000,
          "Browser history is capped at 1000");
    check(tabs(manyTabs) && browser.property("browserTabs").toList().size() == 50, "Restored tabs are capped at 50");
    check(download({{"id", "latest"}, {"url", webUrl}, {"sessionId", "cap"}, {"visitToken", cappedToken}})
          && browser.property("browserDownloadHistory").toList().size() == 100, "Downloads are capped at 100");
    check(download({{"id", "latest"}, {"url", webUrl}, {"state", "completed"}, {"sessionId", "cap"}, {"visitToken", cappedToken}})
          && browser.property("browserDownloadHistory").toList().size() == 100,
          "Download progress updates one record rather than creating duplicates");
    check(!browser.removeBrowserDownload(browser.browserGeneration() - 1, "latest")
          && !browser.removeBrowserDownload(browser.browserGeneration(), "")
          && browser.removeBrowserDownload(browser.browserGeneration(), "latest")
          && browser.browserDownloadHistory().size() == 99
          && !browser.removeBrowserDownload(browser.browserGeneration(), "latest"),
          "Delete one download receipt only in the correct profile");
    check(!download({{"url", webUrl}, {"sessionId", "cap"}, {"visitToken", "stale"}}),
          "Download callbacks with stale tokens cannot write");
    const auto bookmarksBeforeClear = browser.property("browserBookmarks");
    bool cleared = false;
    check(QMetaObject::invokeMethod(&browser, "clearBrowserHistory", Q_RETURN_ARG(bool, cleared)) && cleared
          && browser.property("browserHistory").toList().isEmpty()
          && browser.property("browserBookmarks") == bookmarksBeforeClear,
          "Clearing browser history preserves bookmarks");
    cleared = false;
    check(QMetaObject::invokeMethod(&browser, "clearBrowserDownloads", Q_RETURN_ARG(bool, cleared)) && cleared
          && browser.property("browserDownloadHistory").toList().isEmpty(), "Clear download records independently");
    const auto beforeFailedBookmark = browser.property("browserBookmarks");
    const auto bookmarkBackup = capsFile.fileName() + ".preserved";
    check(QFile::rename(capsFile.fileName(), bookmarkBackup) && QDir().mkdir(capsFile.fileName()),
          "Block browser atomic write with directory");
    check(!bookmark("https://example.com/new", "Failed", true)
          && browser.property("browserBookmarks") == beforeFailedBookmark,
          "Failed browser write preserves in-memory bookmarks");
    FeriaAccountStore preservedBookmarks; preservedBookmarks.setStoragePath(bookmarkBackup);
    check(preservedBookmarks.property("browserBookmarks") == beforeFailedBookmark,
          "Failed browser write preserves persisted bookmarks");
    FeriaAccountStore transfers;
    transfers.setStoragePath(temp.filePath("transfer-account.json"));
    check(transfers.metaObject()->indexOfMethod("authorizeBrowserDownload(QString,QString)") >= 0,
          "Transient download authorization API must exist");
    auto authorize = [&](const QString &id, const QString &visitToken) {
        QString token;
        QMetaObject::invokeMethod(&transfers, "authorizeBrowserDownload", Q_RETURN_ARG(QString, token),
            Q_ARG(QString, id), Q_ARG(QString, visitToken));
        return token;
    };
    auto complete = [&](const QVariantMap &descriptor) {
        bool result = false;
        return QMetaObject::invokeMethod(&transfers, "recordBrowserDownload", Q_RETURN_ARG(bool, result),
            Q_ARG(QVariantMap, descriptor)) && result;
    };
    const auto sourceVisit = transfers.beginSessionVisit("source", {{"pk", "youtube"}});
    const auto transferToken = authorize("source", sourceVisit);
    check(!transferToken.isEmpty(), "Normal accepted download receives authorization");
    transfers.endSessionVisit("source");
    const QVariantMap closedCompletion{{"downloadToken", transferToken}, {"sessionId", "source"},
        {"visitToken", sourceVisit}, {"url", webUrl}, {"state", "completed"}};
    check(complete(closedCompletion) && transfers.browserDownloadHistory().size() == 1,
          "Accepted download completion remains authorized after its source tab closes");
    check(!complete(closedCompletion), "Successful download authorization is consumed once");
    const auto completedRow = transfers.browserDownloadHistory().first().toMap();
    check(completedRow.value("providerId") == "youtube" && !completedRow.contains("downloadToken")
          && !completedRow.contains("visitToken"), "Download authorization stays transient with captured provider identity");
    const auto beforeNavigation = transfers.beginSessionVisit("source", {{"pk", "youtube"}});
    const auto navigationToken = authorize("source", beforeNavigation);
    transfers.beginSessionVisit("source", {{"pk", "youtube"}});
    check(authorize("source", beforeNavigation).isEmpty(), "Stale source Visit cannot mint authorization");
    check(complete({{"downloadToken", navigationToken}, {"url", webUrl}, {"state", "completed"}}),
          "Accepted download completion remains authorized after source navigation replaces its Visit");
    const auto privateVisit = transfers.beginSessionVisit("private", {{"pk", "youtube"}, {"privateBrowsing", true}});
    check(authorize("private", privateVisit).isEmpty() && authorize("missing", sourceVisit).isEmpty(),
          "Private and unknown visits cannot authorize persistence");
    check(!complete({{"downloadToken", "stale"}, {"url", webUrl}}), "Unknown download authorization is rejected");
    const auto currentVisit = transfers.beginSessionVisit("source", {{"pk", "youtube"}});
    check(!complete({{"downloadToken", QString()}, {"sessionId", "source"}, {"visitToken", currentVisit}, {"url", webUrl}}),
          "An empty authorization cannot fall back to current Visit validation");
    const auto privateMarked = authorize("source", currentVisit);
    check(!complete({{"downloadToken", privateMarked}, {"url", webUrl}, {"privateBrowsing", true}}),
          "Private-marked completion cannot use a normal download authorization");
    check(!complete({{"downloadToken", privateMarked}, {"url", webUrl}, {"receivedBytes", -1}})
          && !complete({{"downloadToken", privateMarked}, {"url", webUrl}, {"providerId", "netflix"}})
          && complete({{"downloadToken", privateMarked}, {"url", webUrl}}),
          "Failed completion validation does not consume authorization");
    const auto reentrantToken = authorize("source", currentVisit);
    const QVariantMap reentrantCompletion{{"downloadToken", reentrantToken}, {"url", webUrl}};
    bool reentrantRejected = false;
    const auto changedConnection = QObject::connect(&transfers, &FeriaAccountStore::changed, &transfers, [&] {
        reentrantRejected = !complete(reentrantCompletion);
    });
    check(complete(reentrantCompletion) && reentrantRejected, "Synchronous changed callbacks cannot replay a committing authorization");
    QObject::disconnect(changedConnection);
    const auto cancelled = authorize("source", currentVisit);
    bool cancelledResult = false;
    check(QMetaObject::invokeMethod(&transfers, "cancelBrowserDownload", Q_RETURN_ARG(bool, cancelledResult),
            Q_ARG(QString, cancelled)) && cancelledResult
          && !complete({{"downloadToken", cancelled}, {"url", webUrl}}),
          "Cancelled download authorization cannot be reused");
    const auto oldProfileToken = authorize("source", currentVisit);
    transfers.setStoragePath(temp.filePath("transfer-other.json"));
    check(!complete({{"downloadToken", oldProfileToken}, {"url", webUrl}})
          && transfers.browserDownloadHistory().isEmpty(), "Profile switch rejects old download completions");
    const auto switchedVisit = transfers.beginSessionVisit("source", {{"pk", "youtube"}});
    const auto switchedToken = authorize("source", switchedVisit);
    transfers.setStoragePath({});
    check(!complete({{"downloadToken", switchedToken}, {"url", webUrl}})
          && authorize("source", switchedVisit).isEmpty(), "Signout clears grants and prevents new authorizations");
    const auto failedTransferPath = temp.filePath("failed-transfer/account.json");
    transfers.setStoragePath(failedTransferPath);
    const auto failedVisit = transfers.beginSessionVisit("source", {{"pk", "youtube"}});
    const auto failedTransferToken = authorize("source", failedVisit);
    check(QDir().mkpath(failedTransferPath), "Block download metadata save with directory");
    check(!complete({{"downloadToken", failedTransferToken}, {"url", webUrl}})
          && transfers.browserDownloadHistory().isEmpty(), "Failed metadata commit preserves download history");
    check(!transfers.error().isEmpty() && QDir().rmdir(failedTransferPath), "Unblock transient metadata save failure");
    regression(complete({{"downloadToken", failedTransferToken}, {"url", webUrl}})
        && transfers.browserDownloadHistory().size() == 1 && transfers.error().isEmpty(),
        "Unblocked metadata save must retry successfully with the same unconsumed grant");
    regression(!complete({{"downloadToken", failedTransferToken}, {"url", webUrl}}),
        "Successful metadata retry consumes its grant once");
    auto encodedOversizedOffer = firstOffer;
    encodedOversizedOffer.insert("url", QString("https://example.com/") + QString(3000, QChar(0x4e00)));
    regression(validated.saveBrowserTabs({encodedOversizedOffer}) && validated.browserTabs().isEmpty(),
        "Descriptor size bound applies to the canonical encoded URL written to disk");
    // ---- Browser set 2: history and bookmark management.
    {
        FeriaAccountStore manage;
        const auto managePath = temp.filePath("manage/account.json");
        manage.setStoragePath(managePath);
        const int generation = manage.browserGeneration();
        const auto urls = [](const QVariantList &rows) {
            QStringList result;
            for (const auto &row : rows) result.append(row.toMap().value("url").toString());
            return result;
        };
        const auto titles = [](const QVariantList &rows) {
            QStringList result;
            for (const auto &row : rows) result.append(row.toMap().value("title").toString());
            return result;
        };
        const QString a = "https://example.com/a", b = "https://example.com/b", c = "https://reader.example.org/caf%C3%A9";
        const auto tab = manage.beginSessionVisit("tab", {{"pk", "youtube"}});
        const auto other = manage.beginSessionVisit("other", {{"pk", "youtube"}});
        const auto hidden = manage.beginSessionVisit("hidden", {{"pk", "youtube"}, {"privateBrowsing", true}});

        // Recording: one row per address, newest visit first.
        check(manage.recordBrowserVisit("tab", tab, a, "Alpha", 1) && manage.recordBrowserVisit("tab", tab, b, "Beta", 2)
              && urls(manage.browserHistory()) == QStringList({b, a}), "Visits are listed newest first");
        const auto idOfA = manage.browserHistory().at(1).toMap().value("id").toString();
        const auto timeOfA = manage.browserHistory().at(1).toMap().value("at").toLongLong();
        QThread::msleep(5);
        check(manage.recordBrowserVisit("tab", tab, b, "Beta", 3) && urls(manage.browserHistory()) == QStringList({b, a}),
              "A reload refreshes its row instead of adding one");
        check(manage.recordBrowserVisit("tab", tab, a, "Alpha", 4) && urls(manage.browserHistory()) == QStringList({a, b})
              && manage.browserHistory().first().toMap().value("id").toString() == idOfA
              && manage.browserHistory().first().toMap().value("at").toLongLong() > timeOfA,
              "Back to an earlier page moves its one row to the top with a new time");
        check(manage.recordBrowserVisit("other", other, b, "Beta", 1) && urls(manage.browserHistory()) == QStringList({b, a}),
              "A second tab visiting the same address does not duplicate it");
        check(!manage.recordBrowserVisit("tab", tab, c, "Stale", 3) && manage.browserHistory().size() == 2,
              "An observation older than the tab's recorded document is refused");
        check(!manage.recordBrowserVisit("hidden", hidden, c, "Private", 1)
              && !manage.updateBrowserVisitTitle("hidden", hidden, 1, "Private") && manage.browserHistory().size() == 2,
              "Private tabs record no visit and no title");

        // Late titles amend only the visit their document recorded.
        check(manage.recordBrowserVisit("tab", tab, c, "", 5) && titles(manage.browserHistory()).first().isEmpty()
              && manage.updateBrowserVisitTitle("tab", tab, 5, " Cafe reading ")
              && titles(manage.browserHistory()) == QStringList({"Cafe reading", "Beta", "Alpha"})
              && urls(manage.browserHistory()) == QStringList({c, b, a}),
              "A title arriving after the load names its own visit and adds no row");
        check(!manage.updateBrowserVisitTitle("tab", tab, 4, "Old document")
              && !manage.updateBrowserVisitTitle("tab", tab, 6, "Next document")
              && !manage.updateBrowserVisitTitle("tab", other, 5, "Wrong token")
              && !manage.updateBrowserVisitTitle("tab", tab, 5, "  ")
              && titles(manage.browserHistory()).first() == "Cafe reading",
              "Titles from another document, another visit or with no text are refused");
        check(!manage.updateBrowserVisitTitle("tab", tab, 4, "Alpha late")
              && manage.recordBrowserVisit("other", other, c, "Cafe twin", 2)
              && !manage.updateBrowserVisitTitle("tab", tab, 5, "Lost race")
              && titles(manage.browserHistory()).first() == "Cafe twin",
              "A title cannot rename a row a later visit now owns");

        // Search by title or address.
        check(urls(manage.searchBrowserHistory("")) == QStringList({c, b, a})
              && urls(manage.searchBrowserHistory("   ")) == QStringList({c, b, a}), "An empty search lists everything");
        check(urls(manage.searchBrowserHistory("BETA")) == QStringList({b})
              && urls(manage.searchBrowserHistory("reader.example")) == QStringList({c})
              && urls(manage.searchBrowserHistory(QString::fromUtf8("caf\xc3\xa9"))) == QStringList({c})
              && urls(manage.searchBrowserHistory("caf%C3%A9")) == QStringList({c}),
              "History search matches title or address, in either case and as read or as stored");
        check(urls(manage.searchBrowserHistory("example alpha")) == QStringList({a})
              && manage.searchBrowserHistory("alpha beta").isEmpty() && manage.searchBrowserHistory("zebra").isEmpty(),
              "Every word must match; no match is an empty list");

        // Bookmarks: save, search, edit, duplicates, delete.
        check(manage.setBrowserBookmark(a, "Alpha", true, generation) && manage.setBrowserBookmark(b, "Beta", true, generation)
              && manage.setBrowserBookmark(c, "Cafe", true, generation)
              && urls(manage.browserBookmarks()) == QStringList({c, b, a}), "Save three bookmarks");
        check(urls(manage.searchBrowserBookmarks("be")) == QStringList({b})
              && urls(manage.searchBrowserBookmarks("example.com")) == QStringList({b, a})
              && manage.searchBrowserBookmarks("zebra").isEmpty(), "Bookmark search matches title or address");
        check(manage.isBrowserBookmarked(a) && manage.isBrowserBookmarked("https://user:pw@example.com/a")
              && !manage.isBrowserBookmarked("https://example.com/none") && !manage.isBrowserBookmarked("javascript:1"),
              "Bookmarked state is read against the stored address form");
        const auto savedAt = manage.browserBookmarks().at(1).toMap().value("at");
        auto edit = manage.editBrowserBookmark(generation, b, b, "  Beta renamed  ");
        check(edit.value("ok").toBool() && titles(manage.browserBookmarks()) == QStringList({"Cafe", "Beta renamed", "Alpha"})
              && manage.browserBookmarks().at(1).toMap().value("at") == savedAt,
              "Renaming a bookmark keeps its place and saved time");
        edit = manage.editBrowserBookmark(generation, b, "example.com/moved?q=1#top", "Beta renamed");
        check(edit.value("ok").toBool() && edit.value("url").toString() == "https://example.com/moved?q=1#top"
              && urls(manage.browserBookmarks()) == QStringList({c, "https://example.com/moved?q=1#top", a}),
              "Editing an address accepts one typed without a scheme and keeps the place");
        const QString moved = "https://example.com/moved?q=1#top";
        const auto beforeRefusals = manage.browserBookmarks();
        check(manage.editBrowserBookmark(generation, moved, a, "Clash").value("reason").toString() == "duplicate"
              && manage.editBrowserBookmark(generation, moved, "https://user:pw@example.com/a", "Clash").value("reason").toString() == "duplicate"
              && manage.editBrowserBookmark(generation, moved, "javascript:alert(1)", "Bad").value("reason").toString() == "invalid-url"
              && manage.editBrowserBookmark(generation, moved, "file:///secret.txt", "Bad").value("reason").toString() == "invalid-url"
              && manage.editBrowserBookmark(generation, moved, "not a web address", "Bad").value("reason").toString() == "invalid-url"
              && manage.editBrowserBookmark(generation, moved, "   ", "Bad").value("reason").toString() == "invalid-url"
              && manage.editBrowserBookmark(generation, moved, "mailto:someone@example.com", "Bad").value("reason").toString() == "invalid-url"
              && manage.editBrowserBookmark(generation, b, a, "Gone").value("reason").toString() == "not-found"
              && manage.browserBookmarks() == beforeRefusals,
              "A duplicate, invalid or missing bookmark edit is refused and changes nothing");
        check(manage.editBrowserBookmark(generation, moved, moved, "Beta renamed").value("ok").toBool()
              && manage.browserBookmarks() == beforeRefusals, "An unchanged edit succeeds without rewriting");
        check(manage.setBrowserBookmark(a, "Alpha again", true, generation)
              && urls(manage.browserBookmarks()) == QStringList({a, c, moved}),
              "Saving an address that is already bookmarked renames and lifts the one bookmark");
        check(manage.removeBrowserBookmark(generation, c) && urls(manage.browserBookmarks()) == QStringList({a, moved})
              && !manage.removeBrowserBookmark(generation, c) && !manage.removeBrowserBookmark(generation, "javascript:1"),
              "A bookmark is removed once; a second removal reports nothing removed");
        check(manage.removeBrowserHistoryEntry(generation, b) && urls(manage.browserHistory()) == QStringList({c, a})
              && !manage.removeBrowserHistoryEntry(generation, b) && !manage.removeBrowserHistoryEntry(generation, QString())
              && urls(manage.browserBookmarks()) == QStringList({a, moved}),
              "One history entry is removed without touching the rest or the bookmarks");
        check(manage.removeBrowserHistoryEntry(generation, c) && !manage.updateBrowserVisitTitle("other", other, 2, "Back again")
              && urls(manage.browserHistory()) == QStringList({a}),
              "A late title cannot bring back a removed history entry");

        // Restart: a new store over the same file.
        {
            FeriaAccountStore restarted; restarted.setStoragePath(managePath);
            check(restarted.browserBookmarks() == manage.browserBookmarks()
                  && restarted.browserHistory() == manage.browserHistory()
                  && urls(restarted.searchBrowserBookmarks("moved")) == QStringList({moved}),
                  "Edits and removals survive a restart");
            check(!restarted.recordBrowserVisit("tab", tab, b, "Beta", 9) && !restarted.updateBrowserVisitTitle("tab", tab, 5, "X"),
                  "Visit tokens do not survive a restart");
        }

        // Account isolation: everything captured under the first account is
        // refused once another is active, and the first is untouched on return.
        const auto firstBookmarks = manage.browserBookmarks();
        const auto firstHistory = manage.browserHistory();
        const auto secondPath = temp.filePath("manage-second/account.json");
        manage.setStoragePath(secondPath);
        const int second = manage.browserGeneration();
        check(second != generation && manage.browserBookmarks().isEmpty() && manage.browserHistory().isEmpty()
              && manage.searchBrowserBookmarks("alpha").isEmpty() && !manage.isBrowserBookmarked(a),
              "A new account starts with its own empty lists");
        const auto secondTab = manage.beginSessionVisit("tab", {{"pk", "youtube"}});
        check(manage.setBrowserBookmark(a, "Second account", true, second) && manage.recordBrowserVisit("tab", secondTab, a, "Second", 1),
              "The new account records its own rows");
        const auto secondBookmarks = manage.browserBookmarks();
        const auto secondHistory = manage.browserHistory();
        check(manage.editBrowserBookmark(generation, a, b, "Stale edit").value("reason").toString() == "stale-account"
              && !manage.removeBrowserBookmark(generation, a) && !manage.setBrowserBookmark(a, "Stale save", true, generation)
              && !manage.setBrowserBookmark(a, "", false, generation)
              && !manage.removeBrowserHistoryEntry(generation, a) && !manage.clearBrowserHistory(generation)
              && !manage.recordBrowserVisit("tab", tab, b, "Stale visit", 9)
              && !manage.updateBrowserVisitTitle("tab", tab, 5, "Stale title")
              && manage.browserBookmarks() == secondBookmarks && manage.browserHistory() == secondHistory,
              "Actions that began in the old account cannot change the new one");
        manage.setStoragePath(managePath);
        check(manage.browserGeneration() != generation && manage.browserGeneration() != second
              && manage.browserBookmarks() == firstBookmarks && manage.browserHistory() == firstHistory,
              "Returning to the first account finds it as it was left");
        check(!manage.removeBrowserBookmark(second, a) && !manage.clearBrowserHistory(second)
              && manage.clearBrowserHistory(manage.browserGeneration()) && manage.browserHistory().isEmpty()
              && manage.browserBookmarks() == firstBookmarks,
              "Clearing history is guarded the same way and leaves bookmarks alone");

        manage.setStoragePath(temp.filePath("frequent-history.json"));
        const auto owner = manage.browserGeneration();
        const auto openTab = manage.beginSessionVisit("web", {{"pk", "browser"}});
        const auto frequent = [&] { return manage.browserMostVisited().value("sites").toList(); };
        check(!manage.setBrowserPreference("newTabShortcuts", "invalid")
              && manage.recordBrowserVisit("web", openTab, a, "Private title", 1)
              && manage.recordBrowserVisit("web", openTab, a, "Private title", 2)
              && frequent().isEmpty() && !manage.browserHistory().first().toMap().contains("visits"),
              "Only count repeat visits when Most visited is enabled");
        const QString first = "https://example.com", reader = "https://reader.example.org";
        const auto service = manage.beginSessionVisit("video", {{"pk", "youtube"}});
        check(manage.setBrowserPreference("newTabShortcuts", "frequent")
              && manage.recordBrowserVisit("web", openTab, a, "Another visit", 3)
              && manage.recordBrowserVisit("web", openTab, c, "Newest", 4)
              && manage.recordBrowserVisit("video", service, "https://video.example/watch", "Video", 1)
              && !manage.recordBrowserVisit("web", openTab, b + "?code=private", "Sign in", 5)
              && urls(frequent()) == QStringList({first, reader})
              && titles(frequent()) == QStringList({"example.com", "reader.example.org"}),
              "Rank browser visits only, never return a page path, query or title");
        check(manage.recordBrowserVisit("web", openTab, c, "Same document", 4)
              && urls(frequent()) == QStringList({first, reader})
              && manage.recordBrowserVisit("web", openTab, c, "Newer on tie", 5)
              && urls(frequent()) == QStringList({reader, first})
              && manage.recordBrowserVisit("web", openTab, b, "Same site", 6)
              && urls(frequent()) == QStringList({first, reader}), "Coalesce sites and use recency on a tie");
        check(!manage.hideFrequentSite(generation, first) && !manage.hideFrequentSite(owner, a)
              && manage.hideFrequentSite(owner, first)
              && manage.recordBrowserVisit("web", openTab, a, "Revisit", 7)
              && urls(frequent()) == QStringList({reader}) && manage.browserHistory().size() == 4,
              "Hiding an origin requires the current account and leaves ordinary history alone");
        manage.setStoragePath(temp.filePath("different-landing-page.json"));
        check(frequent().isEmpty() && !manage.restoreFrequentSites(owner), "No cross-account suggestions");
        manage.setStoragePath(temp.filePath("frequent-history.json"));
        const int restoredOwner = manage.browserGeneration();
        check(urls(frequent()) == QStringList({reader}) && !manage.restoreFrequentSites(owner)
              && manage.restoreFrequentSites(restoredOwner) && urls(frequent()) == QStringList({first, reader})
              && manage.removeBrowserHistoryEntry(restoredOwner, a) && urls(frequent()) == QStringList({reader, first}),
              "Dismissals survive restart and a deleted visit takes its count with it");
        check(manage.setBrowserPreference("newTabShortcuts", "none") && frequent().isEmpty()
              && manage.setBrowserPreference("newTabShortcuts", "frequent")
              && urls(frequent()) == QStringList({first, reader}), "Disabling Most visited clears repeat counts");
        const auto newVisit = manage.beginSessionVisit("new", {{"pk", "browser"}});
        for (int i = 0; i < 13; ++i)
            check(manage.recordBrowserVisit("new", newVisit, QString("https://host%1.example/news").arg(i),
                                            "Story", i + 1), "Save local history sample");
        check(frequent().size() == 10 && manage.clearBrowserHistory(restoredOwner)
              && frequent().isEmpty() && manage.browserMostVisited().value("hidden").toInt() == 0,
              "Cap suggestions and remove them with history");

        manage.setStoragePath(temp.filePath("selected-history.json"));
        const int batch = manage.browserGeneration();
        const auto session = manage.beginSessionVisit("one", {{"pk", "browser"}});
        const auto another = manage.beginSessionVisit("two", {{"pk", "browser"}});
        check(manage.recordBrowserVisit("one", session, a, "Alpha", 1)
              && manage.recordBrowserVisit("one", session, b, "Beta", 2)
              && manage.recordBrowserVisit("one", session, c, "Gamma", 3), "Record web history for selection");
        const auto initial = manage.browserHistory();
        check(initial.size() == 3, "Three regular visits");
        if (initial.size() == 3) {
            check(!manage.removeBrowserHistoryEntries(batch, {})
                  && !manage.removeBrowserHistoryEntries(batch - 1, initial)
                  && !manage.removeBrowserHistoryEntries(batch, {initial[0], initial[0]})
                  && manage.browserHistory() == initial, "Reject empty, duplicate or foreign selections");
            check(manage.recordBrowserVisit("two", another, a, "New visit", 1)
                  && !manage.removeBrowserHistoryEntries(batch, {initial[0], initial[2]})
                  && urls(manage.browserHistory()) == QStringList({a, c, b}),
                  "A replaced visit prevents a partial history delete");
            check(manage.removeBrowserHistoryEntries(batch, {initial[0],initial[1]})
                  && urls(manage.browserHistory()) == QStringList({a})
                  && !manage.updateBrowserVisitTitle("one", session, 3, "Late title"),
                  "Remove exactly the selected visits in one save");
        }

        // Files written before visits were merged by address.
        QFile legacy(temp.filePath("manage-legacy.json"));
        check(legacy.open(QIODevice::WriteOnly), "Create repeated-address history fixture");
        legacy.write(QJsonDocument::fromVariant(QVariantMap{{"version", 1}, {"browserHistory", QVariantList{
            QVariantMap{{"id", "3"}, {"url", a}, {"title", "Newest A"}}, QVariantMap{{"id", "2"}, {"url", b}, {"title", "B"}},
            QVariantMap{{"id", "1"}, {"url", a}, {"title", "Oldest A"}}, QVariantMap{{"id", "0"}, {"title", "No address"}}}}}).toJson());
        legacy.close();
        manage.setStoragePath(legacy.fileName());
        check(titles(manage.browserHistory()) == QStringList({"Newest A", "B"}),
              "A stored history with repeated addresses loads as one row each, newest kept");
        check(manage.removeBrowserHistoryEntry(manage.browserGeneration(), a) && titles(manage.browserHistory()) == QStringList({"B"}),
              "Removing a page from such a history leaves no older copy behind");

        // Failed writes change nothing.
        const auto blockedPath = temp.filePath("manage-blocked/account.json");
        manage.setStoragePath(blockedPath);
        const int blocked = manage.browserGeneration();
        check(manage.setBrowserBookmark(a, "Alpha", true, blocked), "Save before blocking writes");
        const auto beforeBlock = manage.browserBookmarks();
        check(QFile::rename(blockedPath, blockedPath + ".kept") && QDir().mkpath(blockedPath), "Block management writes with a directory");
        check(manage.editBrowserBookmark(blocked, a, b, "Moved").value("reason").toString() == "save-failed"
              && !manage.organizeBrowserBookmarks(blocked, manage.browserBookmarkRevision(), {a}, "remove")
              && !manage.browserBookmarkUndoAvailable()
              && !manage.removeBrowserBookmark(blocked, a) && manage.browserBookmarks() == beforeBlock,
              "A failed save reports the failure and keeps the bookmarks in memory");
    }
    {
        const auto path = temp.filePath("spaces/account.json");
        const QString a = "https://example.com/list", b = "https://example.com/movie";
        FeriaAccountStore saved;
        saved.setStoragePath(path);
        const int profile = saved.browserGeneration();
        const auto pin = [&](const QString &service, const QString &url, bool keep = true) {
            return saved.setBrowserSpacePin(profile, saved.browserBookmarkRevision(), service, url, "Imported", keep);
        };
        check(!pin("browser", a) && !pin("unknown", a) && !pin("youtube", "file:///home")
              && !pin("youtube", "https://user@example.com/movie")
              && !pin("youtube", a + "?token=private") && !pin("youtube", "https://example.com/login")
              && !pin("youtube", a, false) && saved.browserBookmarks().isEmpty(),
              "Sidebar pins reject unknown providers, secrets, missing records and non-web addresses");
        check(saved.setBrowserBookmark(a, "My shelf", true)
              && saved.editBrowserBookmark(profile, a, a, "My shelf",
                     {{"folder", "Films"}, {"reading", "unread"}}).value("ok").toBool(),
              "Prepare a bookmark with independent library metadata");
        const auto before = saved.browserBookmark(a);
        const int revision = saved.browserBookmarkRevision();
        check(pin("youtube", a) && !saved.setBrowserSpacePin(profile, revision, "youtube", a, "", false)
              && pin("netflix", a) && pin("youtube", a) && pin("netflix", b)
              && saved.browserBookmarks().size() == 2, "Pin an address once per service under the current revision");
        FeriaAccountStore fresh;
        fresh.setStoragePath(path);
        const QVariantList both{QStringLiteral("youtube"), QStringLiteral("netflix")};
        check(fresh.browserBookmark(a).value("spacePins").toList() == both
              && fresh.browserBookmark(b).value("title") == "Imported",
              "Fresh store recovers pins on existing and newly saved addresses");
        check(pin("netflix", a, false) && saved.browserBookmark(a).value("spacePins").toList().size() == 1
              && pin("youtube", a, false) && saved.browserBookmark(a) == before,
              "Unpinning keeps other services and all original bookmark metadata");
        check(saved.editBrowserBookmark(profile, b, b, "New title").value("ok").toBool()
              && saved.browserBookmark(b).contains("spacePins")
              && saved.editBrowserBookmark(profile, b, b + "/changed", "New page").value("ok").toBool()
              && !saved.browserBookmark(b + "/changed").contains("spacePins"),
              "Only the explicitly pinned address keeps the shortcut");
        saved.setStoragePath(temp.filePath("spaces/other.json"));
        check(!pin("youtube", a) && saved.browserBookmarks().isEmpty(), "No pin writes across accounts");
    }
    {
        const auto path = temp.filePath("organize/account.json");
        const QString a = "https://example.com/a", b = "https://example.com/b", c = "https://example.com/c";
        FeriaAccountStore store;
        store.setStoragePath(path);
        const int profile = store.browserGeneration();
        check(store.setBrowserBookmark(a, "Alpha", true) && store.setBrowserBookmark(b, "Beta", true)
              && store.setBrowserBookmark(c, "Gamma", true)
              && store.editBrowserBookmark(profile, a, a, "Alpha",
                  {{"folder","Letters"}, {"reading","read"}, {"shortcut",true}, {"siteWindow",true}})
                  .value("ok").toBool(), "Prepare bookmarks with folder and window metadata");
        const auto before = store.browserBookmarks();
        const auto version = store.browserBookmarkRevision();
        const auto change = [&](const QStringList &urls, const QString &op, const QString &dest = {}) {
            return store.organizeBrowserBookmarks(profile, store.browserBookmarkRevision(), urls, op, dest);
        };
        check(!change({}, "remove") && !change({b,b}, "remove")
              && !change({a, a + "x"}, "folder", "Travel") && !change({a}, "folder", "//")
              && !change({a}, "after", a) && !change({b}, "before", b + "x")
              && !change({a}, "invented") && store.browserBookmarkRevision() == version
              && !store.browserBookmarkUndoAvailable() && store.browserBookmarks() == before,
              "An invalid or partially stale selection cannot make any changes");
        check(change({a,c}, "folder", " Research / Evening ") && store.browserBookmarkUndoAvailable()
              && store.browserBookmark(c).value("folder") == QString("Research/Evening")
              && store.browserBookmark(a).value("siteWindow").toBool()
              && store.browserBookmark(a).value("reading") == QString("read")
              && !store.browserBookmark(b).contains("folder"), "Move only selected pages and keep metadata");
        check(!store.organizeBrowserBookmarks(profile, version, {a}, "remove")
              && !store.undoBrowserBookmarks(profile, version), "Old selections cannot change a newer list");
        const auto movedRevision = store.browserBookmarkRevision();
        check(store.setBrowserPreference("bookmarksBar", true)
              && store.undoBrowserBookmarks(profile, movedRevision)
              && store.browserBookmarks() == before && store.browserPreferences().value("bookmarksBar").toBool()
              && !store.undoBrowserBookmarks(profile, store.browserBookmarkRevision()),
              "Undo restores exactly the bookmarks once and keeps new preferences");
        check(change({a,b}, "first") && store.browserBookmarks() == QVariantList({before[1],before[2],before[0]})
              && change({a,b}, "last") && store.browserBookmarks() == before
              && change({a}, "before", b) && store.browserBookmarks() == QVariantList({before[0],before[2],before[1]})
              && change({c}, "after", a) && store.browserBookmarks() == QVariantList({before[2],before[0],before[1]}),
              "Bar and selection moves preserve order and all metadata");
        check(change({b,c}, "unread") && change({a,b}, "read") && change({c}, "unlist")
              && !store.browserBookmark(c).contains("reading") && store.browserBookmark(b).value("reading").toString() == "read"
              && change({a}, "folder") && !store.browserBookmark(a).contains("folder")
              && change({c,a}, "remove") && store.browserBookmarks().size() == 1,
              "Set or remove reading states and folders and delete selected bookmarks");
        FeriaAccountStore restarted;
        restarted.setStoragePath(path);
        check(restarted.browserBookmarks() == store.browserBookmarks() && !restarted.browserBookmarkUndoAvailable(),
              "The new list survives restart and deleted bookmarks are absent from undo");
        check(store.setBrowserBookmark(a, "New", true) && !store.browserBookmarkUndoAvailable(),
              "A later independent edit retires the previous batch");
        check(change({a,b}, "remove") && store.browserBookmarks().isEmpty(), "Remove all");
        const auto stamp = store.browserBookmarkRevision();
        store.setStoragePath(temp.filePath("organize/second.json"));
        check(!store.browserBookmarkUndoAvailable() && !store.undoBrowserBookmarks(profile, stamp)
              && !store.undoBrowserBookmarks(store.browserGeneration(), store.browserBookmarkRevision())
              && !change({a}, "read") && store.browserBookmarks().isEmpty(),
              "Switching profiles retires both the selection and undo");
    }
    {
        const auto path = temp.filePath("workspaces/account.json");
        FeriaAccountStore tabs;
        tabs.setStoragePath(path);
        QVariantMap page{{"providerId", "browser"}, {"url", "https://example.org/meeting"},
                         {"workspace", "  Field   notes "}, {"resumeOnOpen", true}};
        auto bad = page, provider = page, hidden = page;
        bad.insert("workspace", QVariantList{1});
        provider.insert("providerId", "youtube");
        hidden.insert("privateBrowsing", true);
        check(tabs.saveBrowserTabs({page, bad, provider, hidden}), "Persist regular tabs with optional workspace labels");
        FeriaAccountStore restart;
        restart.setStoragePath(path);
        const auto group = restart.browserTabs();
        check(group.size() == 3 && group.first().toMap().value("workspace") == "Field notes"
              && !group[1].toMap().contains("workspace") && !group[2].toMap().contains("workspace"),
              "Retain normalized workspaces on browser restore only");
    }
    {
        const auto path = temp.filePath("window-restore/account.json");
        FeriaAccountStore tabs;
        tabs.setStoragePath(path);
        const QVariantList rect{-22, 8, 720, 530};
        const QVariantMap original{{"providerId", "browser"}, {"url", "https://example.org/read"},
            {"resumeOnOpen", true}, {"restoreWindow", 2}, {"windowSelected", true}, {"windowRect", rect}};
        auto changed = [&](const QString &name, const QVariant &value) {
            auto copy = original;
            copy.insert(name, value);
            return copy;
        };
        check(tabs.saveBrowserTabs({original, changed("windowSelected", "true"), changed("windowRect", QVariantList{0, 0, -1, 50}),
              changed("restoreWindow", 1.5), changed("restoreWindow", "2"), changed("restoreWindow", 9),
              changed("providerId", "youtube"), changed("resumeOnOpen", false), changed("privateBrowsing", true)}),
              "Persist a window layout with optional malformed metadata");
        FeriaAccountStore restart;
        restart.setStoragePath(path);
        const auto rows = restart.browserTabs();
        check(rows.size() == 8 && rows[0].toMap().value("windowRect").toList() == rect
              && rows[0].toMap().value("restoreWindow").toInt() == 2 && rows[0].toMap().value("windowSelected").toBool(),
              "Only regular tabs and normalized startup window coordinates survive restart");
        check(rows.size() == 8 && !rows[1].toMap().contains("windowSelected") && !rows[1].toMap().contains("windowRect")
              && !rows[2].toMap().contains("windowRect") && rows[2].toMap().value("windowSelected").toBool(),
              "Incomplete and invalid geometry cannot influence window bounds");
        for (qsizetype i = 3; i < rows.size(); ++i)
            check(!rows[i].toMap().contains("restoreWindow") && !rows[i].toMap().contains("windowRect")
                  && !rows[i].toMap().contains("windowSelected"), "Ignore invalid or ineligible window hints");
    }
    // The shell's own descriptor: its logo arrives as a url value, not text.
    {
        FeriaAccountStore shellTabs;
        shellTabs.setStoragePath(temp.filePath("shell-tabs/account.json"));
        const QVariantMap shellTab{{"providerId", "mangaplus"}, {"providerName", "MANGA Plus"},
            {"title", "MANGA Plus"}, {"url", "https://mangaplus.shueisha.co.jp/updates"}, {"mode", "read"},
            {"titleId", ""}, {"launchMode", "home"}, {"position", 0}, {"locator", QVariant()},
            {"logo", QUrl("qrc:/assets/providers/mangaplus.png")}, {"restoreId", "shell-tab"}};
        auto privateShellTab = shellTab;
        privateShellTab.insert("privateBrowsing", true); privateShellTab.insert("restoreId", "private-tab");
        check(shellTabs.saveBrowserTabs({shellTab, privateShellTab}) && shellTabs.browserTabs().size() == 1
              && shellTabs.browserTabs().first().toMap().value("restoreId") == "shell-tab"
              && shellTabs.browserTabs().first().toMap().value("logo") == "qrc:/assets/providers/mangaplus.png",
              "A tab opened by the shell is saved for restore; its private twin is not");
        FeriaAccountStore shellRestart; shellRestart.setStoragePath(temp.filePath("shell-tabs/account.json"));
        bool captured = false;
        check(QMetaObject::invokeMethod(&shellRestart, "captureBrowserRestoreOffers", Q_RETURN_ARG(bool, captured)) && captured
              && shellRestart.browserRestoreOffers().size() == 1
              && shellRestart.browserRestoreOffers().first().toMap().value("url") == "https://mangaplus.shueisha.co.jp/updates",
              "After a restart that tab is offered for restore");
    }
    check(regressionsPass, "Native retry and encoded descriptor regressions must pass");
    qInfo() << "FERIA_ACCOUNT_STORE_PASS" << checks;
}
