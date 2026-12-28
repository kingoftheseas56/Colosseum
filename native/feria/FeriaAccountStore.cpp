#include "FeriaAccountStore.h"
#include "FeriaBrowserAddress.h"
#include "FeriaBookmarkHtml.h"
#include "FeriaSearchEngines.h"
#include "FeriaRequestRules.h"
#include "FeriaWorkspace.h"
#include "app-state/PorticoAppStateBridge.h"
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QUrl>
#include <QUrlQuery>
#include <QUuid>
#include <QSet>
#include <QRegularExpression>
#include <cmath>
#include <algorithm>

namespace {
using FeriaAddress::browserUrl;

// Accepts an address typed without a scheme, as a bookmark editor receives it.
QString typedBrowserUrl(const QString &value) {
    const QString text = value.trimmed();
    if (text.isEmpty() || text.size() > 8192) return {};
    // Without a scheme, "mailto:a@example.com" would otherwise read as a host
    // with credentials and be saved as that host.
    if (!text.contains("://") && text.section('/', 0, 0).contains('@')) return {};
    const QString url = browserUrl(text.contains("://") ? text : "https://" + text, false);
    return url.size() > 8192 ? QString() : url;
}

// A saved site can use a compact origin bar. Keep the regular address bar
// for insecure pages and sign-in routes. Loopback is useful for local apps.
bool windowAddress(const QString &address) {
    const auto text = address.trimmed();
    const QString full = text.contains("://") ? text : "https://" + text;
    const QUrl url(full);
    return !text.isEmpty() && text.size() <= 8192 && !url.authority().contains('@')
        && !browserUrl(full, true).isEmpty()
        && (url.scheme() == "https" || url.host() == "localhost"
            || url.host() == "127.0.0.1" || url.host() == "::1");
}

QVariantList matchingBrowserRows(const QVariantList &rows, const QString &query, int limit = 0,
                                 bool includeNotes = false) {
    const auto terms = query.simplified().split(' ', Qt::SkipEmptyParts);
    if (terms.isEmpty()) return limit > 0 ? rows.mid(0, limit) : rows;
    QVariantList result;
    for (const auto &value : rows) {
        const auto row = value.toMap();
        const QString url = row.value("url").toString();
        // The address is searched as stored and as a person reads it.
        QString text = row.value("title").toString() + '\n' + row.value("folder").toString() + '\n' + url + '\n'
            + QUrl::fromPercentEncoding(url.toUtf8());
        if (includeNotes) text += '\n' + row.value("note").toString();
        if (std::all_of(terms.cbegin(), terms.cend(), [&text](const QString &term) {
                return text.contains(term, Qt::CaseInsensitive); })) {
            result.append(value);
            if (limit > 0 && result.size() == limit) break;
        }
    }
    return result;
}

struct HostQuery {
    QString host, scheme;
};
HostQuery addressHostQuery(const QString &query, bool enabled) {
    if (!enabled || query.size() > 260
        || std::any_of(query.cbegin(), query.cend(), [](QChar c) { return c.unicode() > 127; })) return {};
    static const QRegularExpression syntax(QStringLiteral("^(?:(https?)://)?([a-z0-9][a-z0-9.-]+)$"),
        QRegularExpression::CaseInsensitiveOption);
    const auto m = syntax.match(query);
    if (!m.hasMatch() || m.capturedLength() != query.size()) return {};
    return {m.captured(2).toLower(), m.captured(1).toLower()};
}

bool safeAddressSuggestion(const QUrl &url) {
    if (!url.isValid() || url.isEmpty() || !url.userInfo().isEmpty() || url.authority().contains(u'@')) return false;
    // Persisted rows should already be sanitized. Open tabs and legacy rows
    // may still carry credentials; don't reveal them in the suggestion UI.
    for (const auto &section : {url.query(QUrl::FullyEncoded), url.fragment(QUrl::FullyEncoded)}) {
        for (const auto &part : QUrlQuery(section).queryItems())
            if (FeriaAddress::sensitiveBrowserKey(part.first)) return false;
    }
    return true;
}

int addressRank(const HostQuery &query, const QString &host, const QString &scheme) {
    if (query.host.isEmpty()) return 2;
    if (!query.scheme.isEmpty() && scheme != query.scheme) return -1;
    if (scheme != "https" && scheme != "http") return 2;
    if (host == query.host) return 0;
    if (host.startsWith(query.host)) return 1;
    return 2;
}

// One row per address, newest first: files written before visits were merged
// by address can repeat one.
QVariantList uniqueBrowserHistory(const QVariantList &rows) {
    QVariantList result;
    QSet<QString> seen;
    for (const auto &value : rows) {
        const QString url = value.toMap().value("url").toString();
        if (url.isEmpty() || seen.contains(url)) continue;
        seen.insert(url);
        result.append(value);
    }
    return result;
}

bool knownBrowserProvider(const QString &provider) {
    // The independent browser uses the same private/history/restore fences,
    // but is never a media provider or a discovery catalogue.
    return provider == "browser" || PorticoAppStateBridge::currentPorticoProviderIds().contains(provider);
}

QString siteOrigin(const QString &address) {
    return FeriaRequestRules::siteOrigin(FeriaAddress::fromDisplayedUrl(address));
}

bool validSiteOptions(const QVariantMap &options) {
    for (auto it = options.cbegin(); it != options.cend(); ++it) {
        if (it.key() == "zoom") {
            const auto type = it->metaType().id();
            const double zoom = it->toDouble();
            if ((type != QMetaType::Int && type != QMetaType::LongLong && type != QMetaType::Double)
                || !(zoom >= 0.25 && zoom <= 5.0)) return false;
        } else if (it.key() == "allowedHostRules") {
            if (it->metaType().id() != QMetaType::QString
                || !FeriaRequestRules::validAllowedHostRules(it->toString())) return false;
        } else if (!QStringList{"dark", "noImages", "noScripts", "pauseAutoplay", "blockPopups",
                               "hideLocalIPs", "noAnimation", "noPdf", "keepAwake", "allowTrackers",
                               "noCanvasRead", "muteSite", "allowMultipleDownloads", "blockThirdPartyCookies"}.contains(it.key())
                   || it->metaType().id() != QMetaType::Bool) {
            return false;
        }
    }
    return true;
}

QVariantMap validatedBrowserSites(const QVariantMap &stored) {
    QVariantMap result;
    for (auto it = stored.cbegin(); it != stored.cend() && result.size() < 500; ++it) {
        const QString key = siteOrigin(it.key());
        const auto options = it->toMap();
        if (!key.isEmpty() && !options.isEmpty() && validSiteOptions(options)) result.insert(key, options);
    }
    return result;
}

bool validPreference(const QString &key, const QVariant &value) {
    const auto type = value.metaType().id();
    if (QStringList{"restoreTabs", "freezeBackground", "bookmarksBar", "blockThirdPartyCookies",
                    "smoothScroll", "mouseGestures", "readerSerif", "alwaysShowTabs", "verticalTabs",
                    "tabImages", "tabMemory", "compactPins", "recentTabCycle",
                    "suggestTabs", "suggestHistory", "suggestBookmarks", "completeHost",
                    "askDownloadLocation", "blockTrackers", "securePages",
                    "arrowNavigation", "stillImages", "muteSites", "historyCache",
                    "dark", "noScripts", "noImages", "blockPopups", "pauseAutoplay",
                    "noPdf", "hideLocalIPs", "noCanvasRead"}.contains(key))
        return type == QMetaType::Bool;
    if (type == QMetaType::QString) {
        const auto text = value.toString();
        if (key == "searchEngine") return FeriaSearch::find(text) != nullptr;
        if (key == "newTabShortcuts") return text == "saved" || text == "frequent" || text == "none";
        if (key == "browserStartup")
            return text == "blank" || text == "home" || text == "continue"
                || (text.startsWith("group:") && text.size() <= 44 && !QUuid(text.mid(6)).isNull());
        if (key == "blockedHosts")
            return text.size() <= 4096 && FeriaRequestRules::valid(text.split(' ', Qt::SkipEmptyParts));
        if (key == "readerTheme") return QStringList{"paper", "sepia", "night"}.contains(text);
        if (key == "siteLanguages") {
            // A preference list, never a free-form HTTP header.
            static const QRegularExpression tags(QStringLiteral(
                R"(\A[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8}){0,3}(?:,[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8}){0,3}){0,5}\z)"));
            return text.isEmpty() || (text.size() <= 150 && tags.match(text).hasMatch());
        }
        if (key == "spellLanguage") {
            static const QRegularExpression language("^[A-Za-z]{2,3}([_-][A-Za-z0-9]{2,8})*$");
            return text.isEmpty() || (text.size() <= 40 && language.match(text).hasMatch());
        }
        if (key == "homePage")
            return text.isEmpty() || (text.size() <= 8192 && browserUrl(text, true) == text);
        if (key == "downloadFolder")
            return text.isEmpty() || (QDir::isAbsolutePath(text) && !text.startsWith("//") && !text.contains('\\'));
        return false;
    }
    if (type != QMetaType::Int && type != QMetaType::LongLong && type != QMetaType::Double) return false;
    const double number = value.toDouble();
    if (!std::isfinite(number)) return false;
    if (key == "defaultZoom") return number >= 0.5 && number <= 3;
    if (key == "freezeDelay") return QList<double>{30, 60, 180, 300, 900, 1800}.contains(number);
    if (key == "discardDelay") return QList<double>{0, 300, 900, 1800, 3600}.contains(number);
    if (key == "readerSize") return number >= 14 && number <= 40 && std::floor(number) == number;
    if (key == "readerWidth") return QList<double>{540, 680, 800, 960}.contains(number);
    return false;
}

bool availableStartup(const QString &option, const QVariantList &groups) {
    if (!option.startsWith("group:")) return true;
    const auto id = option.mid(6);
    for (const auto &group : groups)
        if (group.toMap().value("id").toString() == id) return true;
    return false;
}

QVariantMap validatedBrowserPreferences(const QVariantMap &stored, const QVariantList &groups) {
    QVariantMap result{{"restoreTabs", false}, {"freezeBackground", true},
                       {"suggestTabs", true}, {"suggestHistory", true}, {"suggestBookmarks", true}, {"completeHost", true},
                       {"alwaysShowTabs", true}, {"tabMemory", true}, {"compactPins", true},
                       {"searchEngine", "duckduckgo"}};
    for (auto it = stored.cbegin(); it != stored.cend(); ++it)
        if (validPreference(it.key(), it.value())) result.insert(it.key(), it.value());
    if (!availableStartup(result.value("browserStartup").toString(), groups)) result.remove("browserStartup");
    QVariantMap shortcuts;
    const auto saved = stored.value("siteSearches").toMap();
    for (auto it = saved.cbegin(); it != saved.cend() && shortcuts.size() < 24; ++it)
        if (FeriaSearch::validShortcut(it.key(), it.value().toMap())) shortcuts.insert(it.key(), it.value());
    if (!shortcuts.isEmpty()) {
        result.insert("siteSearches", shortcuts);
        const auto engine = stored.value("searchEngine").toString();
        if (shortcuts.contains(engine)) result.insert("searchEngine", engine);
    }
    return result;
}

void copyGroupColor(const QVariantMap &source, QVariantMap &destination) {
    const auto shade = source.value("tabGroupColor");
    const auto type = shade.metaType().id();
    if ((type == QMetaType::Int || type == QMetaType::Double || type == QMetaType::LongLong)
        && shade.toDouble() >= 1 && shade.toDouble() <= 8 && shade.toInt() == shade.toDouble())
        destination.insert("tabGroupColor", shade.toInt());
}

// A window number is local to one startup snapshot. Never persist the live
// presentation ID, host lease or a screen name. Extra windows open as tabs.
void copyStartupWindow(const QVariantMap &source, QVariantMap &row) {
    const auto number = source.value("restoreWindow");
    const auto numeric = [](const QVariant &value) {
        const auto type = value.metaType().id();
        return type == QMetaType::Int || type == QMetaType::Double || type == QMetaType::LongLong;
    };
    if (!numeric(number) || !(number.toDouble() >= 1 && number.toDouble() <= 8)
        || number.toInt() != number.toDouble()) return;
    row.insert("restoreWindow", number.toInt());
    const auto active = source.value("windowSelected");
    if (active.metaType().id() != QMetaType::Bool || !active.toBool()) return;
    row.insert("windowSelected", true);
    const auto rect = source.value("windowRect").toList();
    if (rect.size() != 4) return;
    QVariantList bounds;
    for (const auto &value : rect) {
        const bool size = bounds.size() >= 2;
        if (!numeric(value) || !(value.toDouble() >= (size ? 1 : -65536) && value.toDouble() <= 65536)
            || value.toInt() != value.toDouble()) return;
        bounds.append(value.toInt());
    }
    row.insert("windowRect", bounds);
}

constexpr int maxBrowserTabs = 50;
QVariantList validatedBrowserDescriptors(const QVariantList &descriptors) {
    QVariantList rows;
    QSet<QString> ids;
    for (const auto &value : descriptors) {
        if (value.metaType().id() != QMetaType::QVariantMap) continue;
        const auto descriptor = value.toMap();
        const auto inputUrl = descriptor.value("url"), provider = descriptor.value("providerId");
        if (inputUrl.metaType().id() != QMetaType::QString || inputUrl.toString().size() > 8192
            || provider.metaType().id() != QMetaType::QString || !knownBrowserProvider(provider.toString())) continue;
        if (descriptor.contains("privateBrowsing")
            && (descriptor.value("privateBrowsing").metaType().id() != QMetaType::Bool
                || descriptor.value("privateBrowsing").toBool())) continue;
        const auto url = browserUrl(inputUrl.toString(), true);
        if (url.isEmpty() || url.size() > 8192) continue;
        QVariantMap row{{"url", url}, {"providerId", provider}};
        FeriaWorkspace::apply(row, FeriaWorkspace::fromTab(descriptor));
        // Eligibility is opt-in, distinct from a manual restore offer. Older
        // snapshots lack the form and navigation checks, so require a gesture.
        const auto eligible = descriptor.value("resumeOnOpen");
        if (provider.toString() == "browser" && eligible.metaType().id() == QMetaType::Bool
            && eligible.toBool() && QUrl(inputUrl.toString()).userInfo().isEmpty()) {
            row.insert("resumeOnOpen", true);
            copyStartupWindow(descriptor, row);
            const auto selected = descriptor.value("selected");
            if (selected.metaType().id() == QMetaType::Bool && selected.toBool()) row.insert("selected", true);
        }
        const auto pinned = descriptor.value("pinned");
        if (pinned.metaType().id() == QMetaType::Bool && pinned.toBool()) row.insert("pinned", true);
        const auto group = descriptor.value("tabGroup");
        if (group.metaType().id() == QMetaType::QString && !group.toString().simplified().isEmpty()) {
            row.insert("tabGroup", group.toString().simplified().left(64));
            copyGroupColor(descriptor, row);
        }
        bool valid = true;
        for (const auto &key : {"providerName", "title", "mode", "launchMode", "titleId", "logo", "restoreId"}) {
            if (!descriptor.contains(key)) continue;
            auto text = descriptor.value(key);
            // The shell resolves a provider's logo to a url value; a tab that
            // carries one is still a tab to restore.
            if (text.metaType().id() == QMetaType::QUrl) text = text.toUrl().toString();
            if (text.metaType().id() != QMetaType::QString || text.toString().size() > (QString(key) == "restoreId" ? 100 : 2048)) {
                valid = false; break;
            }
            row.insert(key, text);
        }
        if (!valid) continue;
        QString id = row.value("restoreId").toString();
        if (id.isEmpty()) id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        if (ids.contains(id)) continue;
        ids.insert(id); row.insert("restoreId", id);
        rows.append(row);
        if (rows.size() == maxBrowserTabs) break;
    }
    return rows;
}

// A saved group is an explicit snapshot of ordinary Web tabs. Never retain
// runtime IDs, provider identities, restore offers, playback or form state.
constexpr int maxSavedGroups = 32;
constexpr int maxGroupTabs = 50;
QVariantList groupPages(const QVariantList &tabs) {
    QVariantList result;
    for (const auto &item : tabs) {
        const auto tab = item.toMap();
        const auto url = tab.value("url");
        const auto privacy = tab.value("privateBrowsing", false);
        if (privacy.metaType().id() != QMetaType::Bool || privacy.toBool()
                || tab.value("providerId").toString() != "browser"
                || url.metaType().id() != QMetaType::QString || url.toString().size() > 8192
                || !QUrl(url.toString()).userInfo().isEmpty()) continue;
        const auto address = browserUrl(url.toString(), true);
        if (address.isEmpty() || address.size() > 8192) continue;
        const auto title = tab.value("title").toString().simplified().left(300);
        QVariantMap page{{"providerId", "browser"}, {"url", address},
                         {"title", title.isEmpty() ? address.left(300) : title}};
        copyGroupColor(tab, page);
        result.append(page);
        if (result.size() > maxGroupTabs) break;
    }
    return result;
}

QVariantList validatedGroups(const QVariantList &groups) {
    QVariantList result;
    QSet<QString> names, ids;
    for (const auto &item : groups) {
        const auto group = item.toMap();
        const auto id = group.value("id").toString();
        const auto name = group.value("name").toString().simplified();
        if (QUuid(id).isNull() || ids.contains(id) || name.isEmpty()
                || name.size() > 64 || names.contains(name.toCaseFolded())) continue;
        const auto tabs = groupPages(group.value("tabs").toList());
        if (tabs.isEmpty() || tabs.size() > maxGroupTabs) continue;
        ids.insert(id);
        names.insert(name.toCaseFolded());
        result.append(QVariantMap{{"id", id}, {"name", name}, {"tabs", tabs}});
        if (result.size() == maxSavedGroups) break;
    }
    return result;
}

// Only a provider-specific rule can qualify an external media ID. Context comes
// from beginVisit(), never from the page payload. Other providers remain legacy.
QString youtubeMusicId(const QString &href) {
    const QUrl url(href);
    const auto ids = QUrlQuery(url).allQueryItemValues("v");
    if (url.scheme() != "https" || url.host() != "music.youtube.com"
        || (url.port(-1) != -1 && url.port() != 443) || url.path() != "/watch" || !url.userInfo().isEmpty() || ids.size() != 1) return {};
    static const QRegularExpression valid("^[A-Za-z0-9_-]{11}$");
    return valid.match(ids.first()).hasMatch() ? ids.first() : QString();
}
QString qualifiedIdentity(const QString &pk, const QString &id) {
    return "provider-media-v1\n" + pk + "\nyoutube-video\n" + id;
}
QString continueIdentity(const QVariantMap &row) {
    if (row.value("kind") == "book") {
        const auto url = FeriaAccountStore::safeUrl(row.value("url").toString());
        if (!url.isEmpty()) return "book\n" + row.value("pk").toString() + "\n" + url;
    }
    if (row.value("pk") == "ytmusic") {
        const auto provenId = youtubeMusicId(row.value("url").toString());
        const auto declaredId = row.value("providerMediaId").toString();
        if (!provenId.isEmpty() && (declaredId.isEmpty() || declaredId == provenId))
            return qualifiedIdentity("ytmusic", provenId);
    }
    return "media\n" + row.value("id").toString();
}
}

FeriaAccountStore::FeriaAccountStore(QObject *parent) : QObject(parent) {}

void FeriaAccountStore::setStoragePath(const QString &path) {
    ++m_generation;
    ++m_bookmarkRevision;
    m_undoBookmarks.clear();
    m_restoreCaptured = false;
    m_writeFailed = false;
    m_visits.clear();
    m_downloadAuthorizations.clear();
    m_legacyToken.clear();
    m_path = path;
    m_state = {};
    m_error.clear();
    QFile file(path);
    if (!path.isEmpty() && file.exists()) {
        if (!file.open(QIODevice::ReadOnly)) m_error = "Could not read Feria account data.";
        else {
            const auto doc = QJsonDocument::fromJson(file.readAll());
            if (!doc.isObject() || doc.object().value("version").toInt() != 1)
                m_error = "Feria account data could not be loaded. The saved file has been preserved.";
            else {
                m_state = doc.object().toVariantMap();
                m_state.insert("browserTabs", validatedBrowserDescriptors(m_state.value("browserTabs").toList()));
                m_state.insert("savedBrowserGroups", validatedGroups(m_state.value("savedBrowserGroups").toList()));
                m_state.insert("browserRestoreOffers", validatedBrowserDescriptors(m_state.value("browserRestoreOffers").toList()));
                m_state.insert("browserPreferences", validatedBrowserPreferences(
                    m_state.value("browserPreferences").toMap(), savedBrowserGroups()));
                m_state.insert("browserSites", validatedBrowserSites(m_state.value("browserSites").toMap()));
                m_state.insert("browserHistory", uniqueBrowserHistory(m_state.value("browserHistory").toList()));
            }
        }
    }
    // Profile observers may immediately save restore offers. Release our read
    // handle before their atomic replacement of this file, especially on Windows.
    file.close();
    m_addressBookmarks = addressRows(browserBookmarks(), true);
    m_addressHistory = addressRows(browserHistory(), false);
    emit browserBookmarksChanged();
    emit savedBrowserGroupsChanged();
    emit browserPreferencesChanged();
    emit browserSitesChanged();
    emit browserMostVisitedChanged();
    emit changed();
    emit profileChanged();
}

QVariantList FeriaAccountStore::sessions() const { return m_state.value("sessions").toList(); }
bool FeriaAccountStore::recording() const { return m_state.value("recording", true).toBool() && !m_path.isEmpty() && m_error.isEmpty(); }

QVariantList FeriaAccountStore::browserBookmarks() const { return m_state.value("browserBookmarks").toList(); }
QVariantList FeriaAccountStore::browserHistory() const { return m_state.value("browserHistory").toList(); }
QVariantList FeriaAccountStore::browserTabs() const { return m_state.value("browserTabs").toList(); }
QVariantList FeriaAccountStore::savedBrowserGroups() const { return m_state.value("savedBrowserGroups").toList(); }

QVariantMap FeriaAccountStore::saveBrowserGroup(int generation, const QString &id, const QString &label,
                                                const QVariantList &tabs) {
    const auto fail = [](const char *reason) {
        return QVariantMap{{"ok", false}, {"reason", QString::fromLatin1(reason)}};
    };
    if (generation != m_generation) return fail("stale-account");
    const auto name = label.simplified();
    if (name.isEmpty() || name.size() > 64) return fail("invalid-name");
    auto groups = savedBrowserGroups();
    int replacing = -1;
    for (int i = 0; i < groups.size(); ++i) {
        const auto group = groups.at(i).toMap();
        if (group.value("id") == id) replacing = i;
        else if (group.value("name").toString().compare(name, Qt::CaseInsensitive) == 0)
            return fail("name-in-use");
    }
    if (!id.isEmpty() && replacing < 0) return fail("unknown-group");
    if (replacing < 0 && groups.size() >= maxSavedGroups) return fail("group-limit");
    const auto selected = groupPages(tabs);
    if (selected.isEmpty()) return fail("empty-group");
    if (selected.size() > maxGroupTabs) return fail("tab-limit");
    if (replacing >= 0) groups.removeAt(replacing);
    const auto key = id.isEmpty() ? QUuid::createUuid().toString(QUuid::WithoutBraces) : id;
    groups.prepend(QVariantMap{{"id", key}, {"name", name}, {"tabs", selected}});
    auto state = m_state;
    state.insert("savedBrowserGroups", groups);
    if (!commit(state)) return fail("save-failed");
    return {{"ok", true}, {"id", key}, {"saved", selected.size()}, {"skipped", tabs.size() - selected.size()}};
}

bool FeriaAccountStore::removeBrowserGroup(int generation, const QString &id) {
    if (generation != m_generation || id.isEmpty()) return false;
    auto groups = savedBrowserGroups();
    if (!groups.removeIf([&id](const QVariant &item) { return item.toMap().value("id") == id; })) return false;
    auto state = m_state;
    state.insert("savedBrowserGroups", groups);
    auto preferences = browserPreferences();
    if (preferences.value("browserStartup").toString() == "group:" + id) {
        preferences.remove("browserStartup");
        state.insert("browserPreferences", preferences);
    }
    return commit(state);
}
QVariantList FeriaAccountStore::browserRestoreOffers() const { return m_state.value("browserRestoreOffers").toList(); }
QVariantList FeriaAccountStore::browserDownloadHistory() const { return m_state.value("browserDownloadHistory").toList(); }
QVariantMap FeriaAccountStore::browserPreferences() const {
    return validatedBrowserPreferences(m_state.value("browserPreferences").toMap(), savedBrowserGroups());
}

QVariantList FeriaAccountStore::searchBrowserBookmarks(const QString &query, int limit, bool includeNotes) const {
    auto rows = matchingBrowserRows(browserBookmarks(), query, limit, includeNotes);
    // Notes participate only in an explicit regular Bookmarks search.
    // The address bar and side panel receive no note text.
    if (!includeNotes) {
        for (auto &value : rows) {
            auto row = value.toMap();
            if (!row.contains("note")) continue;
            row.remove("note");
            value = row;
        }
    }
    return rows;
}
QVariantList FeriaAccountStore::searchBrowserHistory(const QString &query) const {
    return matchingBrowserRows(browserHistory(), query);
}
QList<FeriaAccountStore::AddressRow> FeriaAccountStore::addressRows(const QVariantList &values, bool bookmarks)
{
    QList<AddressRow> result;
    result.reserve(values.size());
    for (const auto &value : values) {
        auto row = value.toMap();
        const auto address = row.value("url").toString();
        const QUrl url = FeriaAddress::fromDisplayedUrl(address);
        if (!safeAddressSuggestion(url)) continue;
        const auto host = QString::fromLatin1(QUrl::toAce(url.host())).toLower();
        if (bookmarks) row.remove("note");
        const auto text = row.value("title").toString() + u'\n' + row.value("folder").toString() + u'\n'
            + address + u'\n' + QUrl::fromPercentEncoding(address.toUtf8());
        result.append(AddressRow{row, address, host, url.scheme().toLower(), text, row.value("reading").toBool()});
    }
    return result;
}

int FeriaAccountStore::addressSuggestionRank(const QString &query, const QString &address, bool rankHost) const
{
    const auto url = FeriaAddress::fromDisplayedUrl(address);
    if (!safeAddressSuggestion(url)) return -1;
    return addressRank(addressHostQuery(query, rankHost), QString::fromLatin1(QUrl::toAce(url.host())).toLower(),
                       url.scheme().toLower());
}

QVariantList FeriaAccountStore::localAddressSuggestions(const QString &source, const QString &query,
    int limit, const QStringList &excluded, bool rankHost, bool privateTab) const
{
    if (limit <= 0 || limit > 6 || (source != "bookmarks" && source != "reading" && source != "history")
        || (source == "history" && privateTab)) return {};
    const auto &candidates = source == "history" ? m_addressHistory : m_addressBookmarks;
    const auto hostQuery = addressHostQuery(query, rankHost);
    const auto terms = query.simplified().split(u' ', Qt::SkipEmptyParts);
    const QSet<QString> exclusions(excluded.cbegin(), excluded.cend());
    QVariantList buckets[3];
    QSet<QString> selected;
    // At most six rows per rank. Once the exact bucket fills, no lower
    // ranked candidate can displace it. Stable encounter order within ties.
    for (const auto &row : candidates) {
        if ((!row.reading && source == "reading") || exclusions.contains(row.url)) continue;
        const int rank = addressRank(hostQuery, row.host, row.scheme);
        if (rank < 0 || buckets[rank].size() >= limit || selected.contains(row.url)) continue;
        if (!std::all_of(terms.cbegin(), terms.cend(), [&row](const QString &term) {
                return row.searchable.contains(term, Qt::CaseInsensitive); })) continue;
        selected.insert(row.url);
        buckets[rank].append(row.value);
        if (buckets[0].size() == limit || (hostQuery.host.isEmpty() && buckets[2].size() == limit)) break;
    }
    QVariantList result;
    result.reserve(limit);
    QSet<QString> seen = exclusions;
    for (const auto &bucket : buckets) {
        for (const auto &value : bucket) {
            const auto url = value.toMap().value("url").toString();
            if (seen.contains(url)) continue;
            seen.insert(url);
            result.append(value);
            if (result.size() == limit) return result;
        }
    }
    return result;
}

bool FeriaAccountStore::isBrowserBookmarked(const QString &value) const {
    return !browserBookmark(value).isEmpty();
}

QVariantMap FeriaAccountStore::browserBookmark(const QString &value) const {
    const QString url = browserUrl(value, false);
    if (!url.isEmpty()) {
        for (const auto &row : browserBookmarks())
            if (row.toMap().value("url").toString() == url) return row.toMap();
    }
    return {};
}

QVariantMap FeriaAccountStore::browserSiteWindow(int generation, const QString &value) const {
    if (generation != m_generation || !windowAddress(value)) return {};
    const auto row = browserBookmark(value);
    const auto flag = [&row](const char *key) {
        const auto option = row.value(QLatin1String(key));
        return option.metaType().id() == QMetaType::Bool && option.toBool();
    };
    if (row.value("url").toString() != value || !flag("shortcut") || !flag("siteWindow")) return {};
    const auto origin = siteOrigin(value);
    if (origin.isEmpty()) return {};
    const QString start = browserWindowDestination(origin, row.value("windowStart").toString());
    return {{"url", value}, {"origin", origin}, {"title", row.value("title").toString().simplified().left(100)},
            {"startUrl", start.isEmpty() ? value : start}};
}

QString FeriaAccountStore::browserWindowDestination(const QString &origin, const QString &address) const {
    if (origin.isEmpty() || !windowAddress(address) || siteOrigin(address) != origin) return {};
    const QString target = browserUrl(address, true);
    return target.size() <= 8192 && siteOrigin(target) == origin ? target : QString{};
}

bool FeriaAccountStore::setBrowserWindowStart(int generation, int revision, const QString &bookmark,
                                               const QString &address) {
    if (revision != m_bookmarkRevision) return false;
    const auto app = browserSiteWindow(generation, bookmark);
    const QString target = browserWindowDestination(app.value("origin").toString(), address);
    if (target.isEmpty()) return false;
    auto rows = browserBookmarks();
    for (auto &value : rows) {
        auto row = value.toMap();
        if (row.value("url").toString() != bookmark) continue;
        if (target == bookmark) row.remove("windowStart");
        else row.insert("windowStart", target);
        if (row == value.toMap()) return true;
        value = row;
        auto state = m_state;
        state.insert("browserBookmarks", rows);
        return commit(state);
    }
    return false;
}

QVariantMap FeriaAccountStore::bookmarkBrowserTabs(int generation, const QVariantList &tabs, const QString &folder) {
    if (generation != m_generation) return {{"ok", false}, {"reason", "stale-account"}};
    return mergeBrowserBookmarks(tabs, true, folder);
}

QVariantMap FeriaAccountStore::mergeBrowserBookmarks(const QVariantList &candidates, bool fromTabs,
                                                      const QString &folder) {
    auto existing = browserBookmarks();
    QSet<QString> seen;
    for (const auto &item : existing) seen.insert(item.toMap().value("url").toString());
    QVariantList added;
    const auto now = QDateTime::currentMSecsSinceEpoch();
    bool full = false;
    for (const auto &candidate : candidates) {
        const auto data = candidate.toMap();
        if (data.value("privateBrowsing").toBool()) continue;
        const auto input = data.value("url").toString();
        const auto url = browserUrl(input, true);
        if (url.isEmpty() || url.size() > 8192 || seen.contains(url)) continue;
        if (existing.size() + added.size() >= FeriaBookmarkHtml::maxBookmarks) { full = true; break; }
        const auto title = data.value("title").toString().trimmed();
        QVariantMap row{{"url", url}, {"title", title == input ? url : title.left(300)}, {"at", now}};
        const auto path = FeriaBookmarkHtml::folderPath(fromTabs ? folder : data.value("folder").toString());
        if (!path.isEmpty()) row.insert("folder", path);
        const auto reading = data.value("reading").toString();
        if (!fromTabs && (reading == "unread" || reading == "read")) row.insert("reading", reading);
        added.append(row);
        seen.insert(url);
    }
    if (!added.isEmpty()) {
        auto state = m_state;
        state.insert("browserBookmarks", added + existing);
        if (!commit(state)) return {{"ok", false}, {"reason", "save-failed"}};
    }
    return {{"ok", true}, {"added", added.size()}, {"skipped", candidates.size() - added.size()}, {"full", full}};
}

static bool localBookmarkFile(const QUrl &file) {
    if (!file.isValid() || !file.isLocalFile() || !file.authority().isEmpty()
            || file.hasQuery() || file.hasFragment()) return false;
    const QString path = QDir::fromNativeSeparators(file.toLocalFile());
    if (path.contains(QChar::Null) || path.startsWith("//") || !QDir::isAbsolutePath(path)
            || !(path.endsWith(".html", Qt::CaseInsensitive) || path.endsWith(".htm", Qt::CaseInsensitive)))
        return false;
#ifdef Q_OS_WIN
    if (path.size() < 3 || !path.at(0).isLetter() || path.mid(1, 2) != ":/"
            || path.indexOf(':', 2) >= 0) return false;
#endif
    return !QFileInfo(path).isSymLink();
}

QVariantMap FeriaAccountStore::importBrowserBookmarks(int generation, const QUrl &file) {
    if (generation != m_generation) return {{"ok", false}, {"reason", "stale-account"}};
    QFile input(file.toLocalFile());
    if (!localBookmarkFile(file) || !QFileInfo(input).isFile() || !input.open(QIODevice::ReadOnly))
        return {{"ok", false}, {"reason", "read-failed"}};
    constexpr qint64 maxFile = 32 * 1024 * 1024;
    if (input.size() > maxFile) return {{"ok", false}, {"reason", "too-large"}};
    const QByteArray html = input.read(maxFile + 1);
    if (html.size() > maxFile || input.error() != QFileDevice::NoError)
        return {{"ok", false}, {"reason", "read-failed"}};
    bool valid = false;
    const auto rows = FeriaBookmarkHtml::decode(html, &valid);
    if (!valid) return {{"ok", false}, {"reason", "invalid-format"}};
    return mergeBrowserBookmarks(rows, false, {});
}

bool FeriaAccountStore::exportBrowserBookmarks(int generation, const QUrl &file) const {
    if (generation != m_generation || !localBookmarkFile(file) || m_path.isEmpty()) return false;
    QVariantList rows;
    for (const auto &value : browserBookmarks()) {
        auto row = value.toMap();
        const auto url = browserUrl(row.value("url").toString(), false);
        if (url.isEmpty() || url.size() > 8192) continue;
        row.insert("url", url);
        rows.append(row);
    }
    if (rows.isEmpty()) return false;
    const auto bytes = FeriaBookmarkHtml::encode(rows);
    QSaveFile output(file.toLocalFile());
    return output.open(QIODevice::WriteOnly) && output.write(bytes) == bytes.size() && output.commit();
}

bool FeriaAccountStore::setBrowserBookmark(const QString &value, const QString &title, bool saved,
                                          int generation) {
    if (generation && generation != m_generation) return false;
    const QString url = browserUrl(value, false);
    if (url.isEmpty()) return false;
    auto rows = browserBookmarks();
    for (qsizetype i = rows.size(); i-- > 0;)
        if (rows.at(i).toMap().value("url").toString() == url) rows.removeAt(i);
    if (saved) {
        // An explicit bookmark must never silently evict an older one.
        if (url.size() > 8192 || rows.size() >= FeriaBookmarkHtml::maxBookmarks) return false;
        auto row = browserBookmark(value);
        row.insert("url", url);
        row.insert("title", title.trimmed() == value.trimmed() ? url : title.trimmed().left(300));
        row.insert("at", QDateTime::currentMSecsSinceEpoch());
        rows.prepend(row);
    }
    auto state = m_state; state.insert("browserBookmarks", rows); return commit(state);
}

// Service pins are explicit saved addresses, independent of the lifetime,
// pin state or navigation of an open tab. One bookmark can serve several apps.
bool FeriaAccountStore::setBrowserSpacePin(int generation, int revision, const QString &provider,
                                           const QString &value, const QString &title, bool pinned) {
    if (generation != m_generation || revision != m_bookmarkRevision
        || provider == "browser" || !knownBrowserProvider(provider)) return false;
    const QString url = browserUrl(value, true);
    if (url.isEmpty() || url.size() > 8192 || QUrl(value).authority().contains('@')) return false;
    auto rows = browserBookmarks();
    qsizetype index = 0;
    while (index < rows.size() && rows.at(index).toMap().value("url").toString() != url) ++index;
    QVariantMap row;
    if (index == rows.size()) {
        if (!pinned || rows.size() >= FeriaBookmarkHtml::maxBookmarks) return false;
        row = {{"url", url}, {"title", title.trimmed().left(300)}, {"at", QDateTime::currentMSecsSinceEpoch()}};
    } else {
        row = rows.at(index).toMap();
    }
    auto pins = row.value("spacePins").toList();
    if (pins.contains(provider) == pinned) return true;
    if (pinned) pins.append(provider);
    else pins.removeAll(provider);
    if (pins.isEmpty()) row.remove("spacePins");
    else row.insert("spacePins", pins);
    if (index == rows.size()) rows.prepend(row);
    else rows[index] = row;
    auto state = m_state;
    state.insert("browserBookmarks", rows);
    return commit(state);
}

QVariantMap FeriaAccountStore::editBrowserBookmark(int generation, const QString &value,
                                                  const QString &newValue, const QString &newTitle,
                                                  const QVariantMap &options) {
    const auto refused = [](const char *reason) {
        return QVariantMap{{"ok", false}, {"reason", QLatin1String(reason)}};
    };
    if (generation != m_generation) return refused("stale-account");
    auto rows = browserBookmarks();
    qsizetype index = 0;
    while (index < rows.size() && rows.at(index).toMap().value("url").toString() != value) ++index;
    // A selected passage starts as a draft. Save both fields in a single
    // commit so cancelling or rejecting a note never leaves a bookmark.
    const auto create = options.value("create");
    const bool creating = value.isEmpty() && create.metaType().id() == QMetaType::Bool
        && create.toBool() && options.contains("note");
    if (!creating && index == rows.size()) return refused("not-found");
    if (creating && rows.size() >= FeriaBookmarkHtml::maxBookmarks) return refused("full");
    const QString url = typedBrowserUrl(newValue);
    if (url.isEmpty()) return refused("invalid-url");
    // Addresses are unique. An edit never replaces or merges another bookmark.
    for (qsizetype i = 0; i < rows.size(); ++i)
        if (i != index && rows.at(i).toMap().value("url").toString() == url) return refused("duplicate");
    auto row = creating ? QVariantMap{{"at", QDateTime::currentMSecsSinceEpoch()}} : rows.at(index).toMap();
    if (options.contains("note")) {
        const auto note = options.value("note");
        if (note.metaType().id() != QMetaType::QString || note.toString().size() > 4000
            || note.toString().contains(QChar::Null)) return refused("invalid-note");
        if (row.value("note").toString() != options.value("previousNote").toString())
            return refused("note-changed");
        if (creating && note.toString().trimmed().isEmpty()) return refused("invalid-note");
        if (note.toString().trimmed().isEmpty()) row.remove("note");
        else row.insert("note", note.toString());
    }
    const QString title = newTitle.trimmed() == newValue.trimmed() ? url.left(300) : newTitle.trimmed().left(300);
    const QVariantMap done{{"ok", true}, {"reason", QString()}, {"url", url}, {"title", title}};
    if (options.contains("folder")) {
        const auto folder = FeriaBookmarkHtml::folderPath(options.value("folder").toString());
        if (folder.isEmpty()) row.remove("folder");
        else row.insert("folder", folder);
    }
    if (options.contains("reading")) {
        const auto reading = options.value("reading").toString();
        if (reading.isEmpty()) row.remove("reading");
        else if (reading == "unread" || reading == "read") row.insert("reading", reading);
        else return refused("invalid-reading-state");
    }
    // New-tab shortcuts are a view of explicit bookmarks. Removing a
    // shortcut never removes history, a folder or reading-list membership.
    if (options.contains("shortcut")) {
        const auto shortcut = options.value("shortcut");
        if (shortcut.metaType().id() != QMetaType::Bool) return refused("invalid-shortcut");
        if (shortcut.toBool()) row.insert("shortcut", true);
        else { row.remove("shortcut"); row.remove("siteWindow"); }
    }
    if (options.contains("siteWindow")) {
        const auto window = options.value("siteWindow");
        if (window.metaType().id() != QMetaType::Bool) return refused("invalid-window");
        if (window.toBool()) row.insert("siteWindow", true);
        else row.remove("siteWindow");
    }
    if (row.value("siteWindow").toBool()
        && (!row.value("shortcut").toBool() || !windowAddress(newValue) || !windowAddress(url)))
        return refused("invalid-window");
    // A pin represents the address the user chose. Editing the title or
    // folder keeps it. Replacing the address requires a new explicit pin.
    if (url != value) row.remove("spacePins");
    if (url != value || !row.value("siteWindow").toBool()) row.remove("windowStart");
    row.insert("url", url); row.insert("title", title);
    if (creating) rows.prepend(row);
    else {
        if (row == rows.at(index).toMap()) return done;
        rows[index] = row;
    }
    auto state = m_state; state.insert("browserBookmarks", rows);
    return commit(state) ? done : refused("save-failed");
}

bool FeriaAccountStore::organizeBrowserBookmarks(int generation, int revision, const QStringList &urls,
                                                const QString &action, const QString &destination) {
    if (generation != m_generation || revision != m_bookmarkRevision || urls.isEmpty()
        || urls.size() > FeriaBookmarkHtml::maxBookmarks) return false;
    const bool relative = action == "before" || action == "after";
    const bool move = relative || action == "first" || action == "last";
    if (!move && action != "folder" && action != "remove"
        && action != "read" && action != "unread" && action != "unlist") return false;
    const QSet<QString> selected(urls.cbegin(), urls.cend());
    if (selected.size() != urls.size() || selected.contains(QString())
        || (relative && (destination.isEmpty() || selected.contains(destination)))) return false;
    const QString folder = action == "folder" ? FeriaBookmarkHtml::folderPath(destination) : QString();
    if (action == "folder" && folder.isEmpty() && !destination.trimmed().isEmpty()) return false;

    // Preserve stored order inside the selection, including when the user
    // picked rows from a sorted search. Resolve every URL before one write.
    const auto before = browserBookmarks();
    QVariantList next, picked;
    QSet<QString> found;
    qsizetype insertion = -1;
    next.reserve(before.size());
    for (const auto &value : before) {
        auto row = value.toMap();
        const auto url = row.value("url").toString();
        if (!selected.contains(url)) {
            if (relative && url == destination) {
                if (insertion >= 0) return false;
                insertion = next.size() + (action == "after" ? 1 : 0);
            }
            next.push_back(value);
            continue;
        }
        if (found.contains(url)) return false;
        found.insert(url);
        if (move) {
            picked.push_back(value);
            continue;
        }
        if (action == "remove") continue;
        if (action == "folder") {
            if (folder.isEmpty()) row.remove("folder");
            else row.insert("folder", folder);
        } else if (action == "unlist") row.remove("reading");
        else row.insert("reading", action);
        next.push_back(row);
    }
    if (found.size() != selected.size() || (relative && insertion < 0)) return false;
    if (move) {
        if (!relative) insertion = action == "first" ? 0 : next.size();
        next = next.sliced(0, insertion) + picked + next.sliced(insertion);
    }
    if (next == before) return true;
    auto state = m_state;
    state.insert("browserBookmarks", next);
    return commit(state, true);
}

bool FeriaAccountStore::undoBrowserBookmarks(int generation, int revision) {
    if (generation != m_generation || revision != m_bookmarkRevision || m_undoBookmarks.isEmpty()) return false;
    auto state = m_state;
    state.insert("browserBookmarks", m_undoBookmarks);
    return commit(state);
}

bool FeriaAccountStore::removeBrowserBookmark(int generation, const QString &value) {
    if (generation != m_generation) return false;
    const QString url = browserUrl(value, false);
    auto rows = browserBookmarks();
    const auto before = rows.size();
    for (qsizetype i = rows.size(); i-- > 0;) {
        const QString stored = rows.at(i).toMap().value("url").toString();
        if (stored == value || (!url.isEmpty() && stored == url)) rows.removeAt(i);
    }
    if (rows.size() == before) return false;
    auto state = m_state; state.insert("browserBookmarks", rows); return commit(state);
}

// Rank only the active account's retained browser history. A suggestion
// always points to the site root, never to a page title, path or query.
QVariantMap FeriaAccountStore::browserMostVisited() const {
    if (browserPreferences().value("newTabShortcuts") != "frequent") return {};
    QHash<QString, int> counts;
    QSet<QString> hidden;
    QStringList recent;
    for (const auto &value : browserHistory()) {
        const auto row = value.toMap();
        if (row.value("pk") != "browser") continue;
        const auto origin = siteOrigin(browserUrl(row.value("url").toString(), true));
        if (origin.isEmpty()) continue;
        if (row.value("hiddenShortcut").toBool()) hidden.insert(origin);
        if (!counts.contains(origin)) recent.append(origin);
        counts[origin] += std::clamp(row.value("visits").toInt(), 1, 10000);
    }
    // Rows already run from newest to oldest. Preserve recency on ties.
    std::stable_sort(recent.begin(), recent.end(), [&](const QString &a, const QString &b) {
        return counts.value(a) > counts.value(b);
    });
    QVariantList result;
    for (const auto &origin : recent) {
        if (hidden.contains(origin)) continue;
        result.append(QVariantMap{{"url", origin}, {"title", origin.section("://", 1)}});
        if (result.size() == 10) break;
    }
    return {{"sites", result}, {"hidden", hidden.size()}};
}

bool FeriaAccountStore::hideFrequentSite(int generation, const QString &origin) {
    return !origin.isEmpty() && siteOrigin(origin) == origin && changeFrequentSites(generation, origin);
}

bool FeriaAccountStore::restoreFrequentSites(int generation) {
    return changeFrequentSites(generation, {});
}

bool FeriaAccountStore::changeFrequentSites(int generation, const QString &hideOrigin) {
    if (generation != m_generation || browserPreferences().value("newTabShortcuts") != "frequent") return false;
    auto history = browserHistory();
    bool edited = false;
    for (auto &value : history) {
        auto row = value.toMap();
        if (hideOrigin.isEmpty()) {
            if (!row.remove("hiddenShortcut")) continue;
        } else {
            if (row.value("pk") != "browser" || siteOrigin(row.value("url").toString()) != hideOrigin) continue;
            row.insert("hiddenShortcut", true);
        }
        value = row;
        edited = true;
    }
    if (!edited) return false;
    auto state = m_state;
    state.insert("browserHistory", history);
    return commit(state);
}

bool FeriaAccountStore::recordBrowserVisit(const QString &sessionId, const QString &token,
                                          const QString &value, const QString &title,
                                          qint64 document) {
    Visit *visit = visitFor(sessionId, token);
    const QString url = browserUrl(value, true);
    if (!visit || visit->privateBrowsing || !recording() || url.isEmpty()
        || document < visit->historyDocument
        || !knownBrowserProvider(visit->context.value("pk").toString())) return false;
    auto rows = browserHistory();
    // A reload, Back, Forward or a later visit from any tab refreshes the
    // address's one row and moves it to the top; it never adds a second.
    QString id;
    QVariantMap previous;
    for (qsizetype i = rows.size(); i-- > 0;) {
        const auto row = rows.at(i).toMap();
        if (row.value("url").toString() != url) continue;
        id = row.value("id").toString();
        previous = row;
        rows.removeAt(i);
    }
    if (id.isEmpty()) id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QVariantMap current{{"id", id},
        {"sessionId", sessionId}, {"url", url}, {"title", title.trimmed().left(300)},
        {"pk", visit->context.value("pk")}, {"at", QDateTime::currentMSecsSinceEpoch()}};
    // Store no second list of origins. Forgetting a visit also forgets
    // its contribution to the ranking and its dismissal.
    if (previous.value("hiddenShortcut").toBool()) current.insert("hiddenShortcut", true);
    if (current.value("pk") == "browser" && previous.value("pk") == "browser"
        && browserPreferences().value("newTabShortcuts") == "frequent") {
        const int count = std::clamp(previous.value("visits").toInt(), 1, 10000);
        const bool same = visit->historyDocument == document && visit->historyUrl == url;
        current.insert("visits", same ? count : std::min(10000, count + 1));
    }
    rows.prepend(current);
    while (rows.size() > 1000) rows.removeLast();
    auto state = m_state; state.insert("browserHistory", rows);
    if (!commit(state)) return false;
    visit->historyUrl = url;
    visit->historyDocument = document;
    return true;
}

bool FeriaAccountStore::updateBrowserVisitTitle(const QString &sessionId, const QString &token,
                                               qint64 document, const QString &value) {
    const Visit *visit = visitFor(sessionId, token);
    const QString title = value.trimmed().left(300);
    if (!visit || visit->privateBrowsing || !recording() || title.isEmpty()
        || visit->historyUrl.isEmpty() || visit->historyDocument != document) return false;
    auto rows = browserHistory();
    for (qsizetype i = 0; i < rows.size(); ++i) {
        auto row = rows.at(i).toMap();
        if (row.value("url").toString() != visit->historyUrl) continue;
        // Another tab has visited the address since; the row is that visit's.
        if (row.value("sessionId").toString() != sessionId) return false;
        if (row.value("title").toString() == title) return true;
        row.insert("title", title);
        rows[i] = row;
        auto state = m_state; state.insert("browserHistory", rows); return commit(state);
    }
    return false; // removed or cleared: a late title does not bring it back
}

bool FeriaAccountStore::removeBrowserHistoryEntry(int generation, const QString &url) {
    if (generation != m_generation || url.isEmpty()) return false;
    auto rows = browserHistory();
    const auto before = rows.size();
    for (qsizetype i = rows.size(); i-- > 0;)
        if (rows.at(i).toMap().value("url").toString() == url) rows.removeAt(i);
    if (rows.size() == before) return false;
    auto state = m_state;
    state.insert("browserHistory", rows);
    if (!commit(state)) return false;
    emit browserDataRemoved();
    return true;
}

bool FeriaAccountStore::removeBrowserHistoryEntries(int generation, const QVariantList &selection) {
    // Compare the displayed visits, not just their URLs. A revisit by another
    // tab while the selection is open must not be silently deleted.
    if (generation != m_generation || selection.isEmpty() || selection.size() > 1000) return false;
    QHash<QString, QVariantMap> pending;
    for (const auto &value : selection) {
        const auto item = value.toMap();
        const QString url = item.value("url").toString();
        if (url.isEmpty() || pending.contains(url)) return false;
        pending.insert(url, item);
    }
    QVariantList kept;
    const auto rows = browserHistory();
    for (const auto &value : rows) {
        const auto row = value.toMap();
        const QString url = row.value("url").toString();
        if (!pending.contains(url)) { kept.append(value); continue; }
        const auto selected = pending.take(url);
        if (row.value("id").toString() != selected.value("id").toString()
            || row.value("at").toLongLong() != selected.value("at").toLongLong()
            || row.value("sessionId").toString() != selected.value("sessionId").toString())
            return false;
    }
    if (!pending.isEmpty()) return false;
    auto state = m_state;
    state.insert("browserHistory", kept);
    if (!commit(state)) return false;
    emit browserDataRemoved();
    return true;
}

bool FeriaAccountStore::clearBrowserHistory(int generation) {
    if (generation && generation != m_generation) return false;
    return clearBrowsingData(m_generation, 0, true, false, false);
}

QVariantList FeriaAccountStore::browserSearchEngines() const {
    QVariantList result;
    for (const auto &engine : FeriaSearch::engines)
        result.append(QVariantMap{{"key", QString::fromLatin1(engine.id)}, {"label", QString::fromLatin1(engine.name)}});
    const auto shortcuts = browserPreferences().value("siteSearches").toMap();
    for (auto it = shortcuts.cbegin(); it != shortcuts.cend(); ++it)
        result.append(QVariantMap{{"key", it.key()}, {"label", it.value().toMap().value("label").toString()
            + "  (@" + it.key() + ")"}, {"custom", true}});
    return result;
}

bool FeriaAccountStore::setBrowserShortcut(int generation, const QString &keyword, const QString &label,
                                            const QString &pattern) {
    if (generation != m_generation) return false;
    auto preferences = browserPreferences();
    auto shortcuts = preferences.value("siteSearches").toMap();
    const auto key = keyword.trimmed().toLower();
    if (label.isEmpty() && pattern.isEmpty()) {
        if (!shortcuts.remove(key)) return false;
        if (preferences.value("searchEngine") == key) preferences.insert("searchEngine", "duckduckgo");
    } else {
        const QVariantMap row{{"label", label.simplified()}, {"pattern", pattern.trimmed()}};
        if (!FeriaSearch::validShortcut(key, row) || (shortcuts.size() >= 24 && !shortcuts.contains(key)))
            return false;
        shortcuts.insert(key, row);
    }
    if (shortcuts.isEmpty()) preferences.remove("siteSearches");
    else preferences.insert("siteSearches", shortcuts);
    auto state = m_state; state.insert("browserPreferences", preferences); return commit(state);
}

bool FeriaAccountStore::setBrowserPreference(const QString &key, const QVariant &value) {
    if (key == "downloadFolder") return false; // only the generation-bound folder picker
    if (key == "browserStartup" && !availableStartup(value.toString(), savedBrowserGroups())) return false;
    auto next = value;
    if (key == "siteLanguages" && value.metaType().id() == QMetaType::QString) {
        if (value.toString().size() > 160 || value.toString().contains(QRegularExpression("[\\x00-\\x1f\\x7f]")))
            return false;
        QStringList languages;
        for (const auto &part : value.toString().split(',')) {
            const auto tag = part.trimmed();
            if (!tag.isEmpty() && !languages.contains(tag, Qt::CaseInsensitive)) languages.append(tag);
        }
        next = languages.join(',');
    }
    if (key == "blockedHosts" && value.metaType().id() == QMetaType::QString) {
        if (value.toString().size() > 4096) return false;
        auto hosts = value.toString().toLower().replace(',', ' ').simplified().split(' ', Qt::SkipEmptyParts);
        hosts.removeDuplicates();
        next = hosts.join(' ');
    }
    if (key == "homePage" && value.metaType().id() == QMetaType::QString) {
        const QString text = value.toString().trimmed();
        if (text.isEmpty()) next = QString();
        else {
            const auto url = typedBrowserUrl(text);
            if (url.isEmpty()) return false;
            next = url;
        }
    }
    auto preferences = browserPreferences();
    if (!validPreference(key, next) && !(key == "searchEngine" && next.metaType().id() == QMetaType::QString
        && preferences.value("siteSearches").toMap().contains(next.toString()))) return false;
    if (preferences.value(key) == next) return true;
    preferences.insert(key, next);
    auto state = m_state;
    if (key == "newTabShortcuts" && next != "frequent") {
        // Opting out stops counting. Keep deliberate dismissals on their
        // history entries so switching back cannot reveal a hidden site.
        auto rows = browserHistory();
        for (auto &value : rows) {
            auto row = value.toMap();
            if (row.remove("visits")) value = row;
        }
        state.insert("browserHistory", rows);
    }
    state.insert("browserPreferences", preferences);
    return commit(state);
}

bool FeriaAccountStore::setBrowserDownloadFolder(int generation, const QUrl &folder) {
    if (generation != m_generation) return false;
    auto preferences = browserPreferences();
    if (folder.isEmpty()) preferences.remove("downloadFolder");
    else {
        if (!folder.isLocalFile() || !folder.host().isEmpty() || folder.hasQuery() || folder.hasFragment()) return false;
        const auto path = QDir::fromNativeSeparators(folder.toLocalFile());
        if (!validPreference("downloadFolder", path)) return false;
        const QFileInfo info(path);
        if (!info.isDir() || !info.isWritable()) return false;
        preferences.insert("downloadFolder", info.absoluteFilePath());
    }
    auto state = m_state; state.insert("browserPreferences", preferences); return commit(state);
}

QVariantMap FeriaAccountStore::browserSites() const { return m_state.value("browserSites").toMap(); }
QString FeriaAccountStore::browserOrigin(const QString &address) const { return siteOrigin(address); }

bool FeriaAccountStore::setBrowserSite(int generation, const QString &address, const QVariantMap &settings) {
    if (generation != m_generation || !validSiteOptions(settings)) return false;
    const auto origin = siteOrigin(address);
    if (origin.isEmpty()) return false;
    auto sites = browserSites();
    if (settings.isEmpty()) sites.remove(origin);
    else {
        if (!sites.contains(origin) && sites.size() >= 500) return false;
        sites.insert(origin, settings);
    }
    auto state = m_state;
    state.insert("browserSites", sites);
    if (!commit(state)) return false;
    emit browserSitesChanged();
    return true;
}

bool FeriaAccountStore::clearBrowsingData(int generation, int hours, bool history, bool downloads, bool sites) {
    if (generation != m_generation || !(history || downloads || sites)
        || !QList<int>{0, 1, 24, 168, 672}.contains(hours) || (sites && hours)) return false;
    auto state = m_state;
    const auto cutoff = QDateTime::currentMSecsSinceEpoch() - qint64(hours) * 3600000;
    auto clearRows = [&](const QString &key) {
        auto rows = state.value(key).toList();
        rows.removeIf([&](const QVariant &row) {
            return !hours || row.toMap().value("at").toLongLong() >= cutoff;
        });
        state.insert(key, rows);
    };
    if (history) clearRows("browserHistory");
    if (downloads) clearRows("browserDownloadHistory");
    if (sites) state.remove("browserSites");
    if (!commit(state)) return false;
    if (sites) emit browserSitesChanged();
    if (history || sites) emit browserDataRemoved();
    return true;
}

bool FeriaAccountStore::saveBrowserTabs(const QVariantList &descriptors) {
    auto state = m_state; state.insert("browserTabs", validatedBrowserDescriptors(descriptors)); return commit(state);
}

bool FeriaAccountStore::saveBrowserRestoreOffers(const QVariantList &descriptors) {
    auto state = m_state; state.insert("browserRestoreOffers", validatedBrowserDescriptors(descriptors)); return commit(state);
}

bool FeriaAccountStore::captureBrowserRestoreOffers() {
    if (m_path.isEmpty() || (!m_error.isEmpty() && !m_writeFailed)) return false;
    if (m_restoreCaptured) return true;
    const auto tabs = browserTabs();
    const auto digest = QString::fromLatin1(QCryptographicHash::hash(
        QJsonDocument::fromVariant(tabs).toJson(QJsonDocument::Compact), QCryptographicHash::Sha256).toHex());
    m_restoreCaptured = true; // changed() can synchronously re-enter this method.
    if (m_state.value("browserRestoreSnapshotDigest").toString() == digest) return true;
    // Continue resolves the latest snapshot by ID from these offers. Keep it
    // intact in tab order, evicting only the oldest unrelated offers.
    QSet<QString> currentIds;
    for (const auto &value : tabs) currentIds.insert(value.toMap().value("restoreId").toString());
    auto offers = browserRestoreOffers();
    offers.removeIf([&](const QVariant &row) {
        return currentIds.contains(row.toMap().value("restoreId").toString());
    });
    offers.append(tabs);
    while (offers.size() > maxBrowserTabs) offers.removeFirst();
    auto state = m_state;
    state.insert("browserTabs", tabs); // Persist the IDs assigned to legacy descriptors on read.
    state.insert("browserRestoreOffers", offers);
    state.insert("browserRestoreSnapshotDigest", digest);
    if (commit(state)) return true;
    m_restoreCaptured = false;
    return false;
}

QString FeriaAccountStore::authorizeBrowserDownload(const QString &sessionId, const QString &visitToken) {
    const Visit *visit = visitFor(sessionId, visitToken);
    if (!visit || visit->privateBrowsing || m_path.isEmpty() || (!m_error.isEmpty() && !m_writeFailed)) return {};
    const QString token = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_downloadAuthorizations.insert(token, {m_path, visit->context.value("pk").toString()});
    return token;
}

bool FeriaAccountStore::cancelBrowserDownload(const QString &downloadToken) {
    return m_downloadAuthorizations.remove(downloadToken);
}

bool FeriaAccountStore::recordBrowserDownload(const QVariantMap &descriptor) {
    if (descriptor.value("privateBrowsing").toBool()) return false;
    const bool authorized = descriptor.contains("downloadToken");
    const QString downloadToken = descriptor.value("downloadToken").toString();
    QString authorizedProvider;
    if (authorized) {
        const auto grant = m_downloadAuthorizations.constFind(downloadToken);
        if (grant == m_downloadAuthorizations.cend() || grant->profilePath != m_path || grant->committing) return false;
        authorizedProvider = grant->providerId;
        if (descriptor.contains("providerId") && descriptor.value("providerId").toString() != authorizedProvider) return false;
    } else if (descriptor.contains("sessionId") || descriptor.contains("visitToken")) {
        const Visit *visit = visitFor(descriptor.value("sessionId").toString(), descriptor.value("visitToken").toString());
        if (!visit || visit->privateBrowsing) return false;
    } else return false;
    const QString url = browserUrl(descriptor.value("url").toString(), true);
    if (url.isEmpty()) return false;
    QString id = descriptor.value("id").toString().left(100);
    if (id.isEmpty()) id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QVariantMap row{{"id", id}, {"url", url}, {"at", QDateTime::currentMSecsSinceEpoch()}};
    for (const auto &key : {"title", "fileName", "path", "state", "providerId", "mimeType"})
        if (descriptor.contains(key)) row.insert(key, descriptor.value(key).toString().left(2048));
    if (authorized) row.insert("providerId", authorizedProvider);
    for (const auto &key : {"receivedBytes", "totalBytes"})
        if (descriptor.contains(key)) {
            bool ok = false;
            const qint64 bytes = descriptor.value(key).toLongLong(&ok);
            if (!ok || bytes < 0) return false;
            row.insert(key, bytes);
        }
    auto rows = browserDownloadHistory();
    for (qsizetype i = rows.size(); i-- > 0;)
        if (rows.at(i).toMap().value("id").toString() == id) rows.removeAt(i);
    rows.prepend(row);
    while (rows.size() > 100) rows.removeLast();
    auto state = m_state; state.insert("browserDownloadHistory", rows);
    // changed() is synchronous; reserve the grant before commit so callbacks cannot replay it.
    if (authorized) m_downloadAuthorizations[downloadToken].committing = true;
    const bool saved = commit(state);
    if (authorized) {
        const auto grant = m_downloadAuthorizations.find(downloadToken);
        if (grant != m_downloadAuthorizations.end()) {
            if (saved) m_downloadAuthorizations.erase(grant);
            else grant->committing = false;
        }
    }
    return saved;
}

bool FeriaAccountStore::removeBrowserDownload(int generation, const QString &id) {
    if (generation != m_generation || id.isEmpty()) return false;
    auto rows = browserDownloadHistory();
    if (!rows.removeIf([&](const QVariant &entry) { return entry.toMap().value("id").toString() == id; }))
        return false;
    auto state = m_state;
    state.insert("browserDownloadHistory", rows);
    return commit(state);
}

bool FeriaAccountStore::clearBrowserDownloads() {
    auto state = m_state; state.insert("browserDownloadHistory", QVariantList{}); return commit(state);
}

QVariantList FeriaAccountStore::continueItems() const {
    QVariantList result;
    QSet<QString> seen;
    auto rows = sessions();
    rows.append(m_state.value("retainedContinue").toList());
    // Retained rows can be newer than history aliases. One O(n log n) ordering
    // and a set lookup per row; never scan all history separately for each alias.
    std::stable_sort(rows.begin(), rows.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("at").toLongLong() > b.toMap().value("at").toLongLong();
    });
    for (const auto &value : rows) {
        const auto row = value.toMap();
        // Title-derived IDs in existing files refer to the same chapter. The
        // newest row wins, including completion/dismissal, without deleting history.
        const auto id = continueIdentity(row);
        if (seen.contains(id)) continue;
        seen.insert(id);
        if (!row.value("completed").toBool() && !row.value("dismissed").toBool()) result.append(row);
    }
    return result;
}

QString FeriaAccountStore::safeUrl(const QString &value) {
    QUrl url(value);
    if (!url.isValid() || (url.scheme() != "https" && url.scheme() != "http") || url.host().isEmpty()) return {};
    const auto path = url.path().toLower();
    for (const auto &part : {"oauth", "authorize", "callback", "signin", "login", "checkout", "account"})
        if (path.contains(QLatin1String(part))) return {};
    url.setUserInfo({});
    const auto fragment = url.fragment();
    url.setFragment(fragment.startsWith('/') && !fragment.contains('?') && !fragment.contains('=') ? fragment : QString());
    QUrlQuery kept;
    for (const auto &pair : QUrlQuery(url).queryItems())
        if (QStringList{"v", "id", "chapter", "episode", "page", "book", "volume", "asin", "title_no", "episode_no", "pg", "loc", "cfi"}.contains(pair.first)) kept.addQueryItem(pair.first, pair.second);
    url.setQuery(kept);
    return url.toString();
}

bool FeriaAccountStore::commit(const QVariantMap &state, bool rememberBookmarks) {
    if (m_path.isEmpty() || (!m_error.isEmpty() && !m_writeFailed)) return false;
    auto next = state;
    next.insert("version", 1);
    QSaveFile file(m_path);
    const auto data = QJsonDocument(QJsonObject::fromVariantMap(next)).toJson(QJsonDocument::Compact);
    if (!QDir().mkpath(QFileInfo(m_path).absolutePath()) || !file.open(QIODevice::WriteOnly)
        || file.write(data) != data.size() || !file.commit()) {
        m_writeFailed = true;
        m_error = "Could not save Feria account data. Check available disk space and retry.";
        emit changed();
        return false;
    }
    const bool preferencesChanged = m_state.value("browserPreferences") != next.value("browserPreferences");
    const bool historyChanged = m_state.value("browserHistory") != next.value("browserHistory");
    const bool suggestionsChanged = historyChanged
        || (preferencesChanged && browserPreferences().value("newTabShortcuts")
            != next.value("browserPreferences").toMap().value("newTabShortcuts"));
    const bool groupsChanged = m_state.value("savedBrowserGroups") != next.value("savedBrowserGroups");
    const bool bookmarksChanged = m_state.value("browserBookmarks") != next.value("browserBookmarks");
    if (bookmarksChanged) {
        // Unrelated account activity need not invalidate a selection or undo.
        // Never persist the previous bookmark list or use it across profiles.
        if (rememberBookmarks) m_undoBookmarks = browserBookmarks();
        else m_undoBookmarks.clear();
        ++m_bookmarkRevision;
    }
    m_state = next;
    if (bookmarksChanged) m_addressBookmarks = addressRows(browserBookmarks(), true);
    if (historyChanged) m_addressHistory = addressRows(browserHistory(), false);
    m_writeFailed = false;
    m_error.clear();
    if (bookmarksChanged) emit browserBookmarksChanged();
    if (groupsChanged) emit savedBrowserGroupsChanged();
    if (preferencesChanged) emit browserPreferencesChanged();
    if (suggestionsChanged) emit browserMostVisitedChanged();
    emit changed();
    return true;
}

QString FeriaAccountStore::beginSessionVisit(const QString &sessionId, const QVariantMap &context) {
    endSessionVisit(sessionId);
    if (sessionId.isEmpty() || m_path.isEmpty() || (!m_error.isEmpty() && !m_writeFailed)
        || !knownBrowserProvider(context.value("pk").toString())) return {};
    Visit visit;
    visit.context = context;
    visit.privateBrowsing = context.value("privateBrowsing").toBool();
    visit.mediaCaptureBlocked = context.value("resumePending").toBool();
    visit.sessionId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    visit.token = visit.sessionId;
    visit.clock.start();
    m_visits.insert(sessionId, visit);
    return visit.token;
}
void FeriaAccountStore::endSessionVisit(const QString &sessionId) {
    m_visits.remove(sessionId);
    if (sessionId == QLatin1String("legacy")) m_legacyToken.clear();
}
void FeriaAccountStore::beginVisit(const QVariantMap &context) {
    m_legacyToken = beginSessionVisit(QStringLiteral("legacy"), context);
}
void FeriaAccountStore::endVisit() { endSessionVisit(QStringLiteral("legacy")); }
FeriaAccountStore::Visit *FeriaAccountStore::visitFor(const QString &id, const QString &token) {
    auto it = m_visits.find(id);
    return !token.isEmpty() && it != m_visits.end() && it->token == token ? &it.value() : nullptr;
}
void FeriaAccountStore::setMediaCaptureBlocked(bool blocked, const QString &token) {
    const QString expected = token.isEmpty() ? m_legacyToken : token;
    if (expected.isEmpty()) return;
    for (Visit &visit : m_visits) {
        if (visit.token != expected) continue;
        visit.mediaCaptureBlocked = blocked;
        if (blocked) visit.lastPlaying = false;
        return;
    }
}
bool FeriaAccountStore::observeSession(const QString &id, const QString &token, const QVariantMap &sample) {
    Visit *visit = visitFor(id, token);
    return visit && observeVisit(*visit, sample);
}
bool FeriaAccountStore::observe(const QVariantMap &sample) {
    Visit *visit = visitFor(QStringLiteral("legacy"), m_legacyToken);
    return visit && observeVisit(*visit, sample);
}
bool FeriaAccountStore::observeVisit(Visit &visit, const QVariantMap &sample) {
    if (visit.privateBrowsing || visit.context.value("pk").toString() == "browser") return false;
    if (sample.contains("visitToken") && sample.value("visitToken").toString() != visit.token) return false;
    const bool reading = sample.value("kind").toString() == "book";
    if (reading && !QStringList{"kindle", "playbooks", "mangaplus", "viz", "webtoon", "dcui", "marvel"}.contains(visit.context.value("pk").toString())) return false;
    if (!reading && (visit.mediaCaptureBlocked
        || (sample.contains("connectorOutcome") && sample.value("connectorOutcome") != "observation")
        || (sample.contains("captureState")
        && sample.value("captureState").toString() != "observation"))) return false;
    return record(visit, sample, reading);
}
bool FeriaAccountStore::saveReadingPlace(const QString &url, const QString &title) {
    Visit *visit = visitFor(QStringLiteral("legacy"), m_legacyToken);
    return visit && saveReadingPlace(*visit, url, title);
}
bool FeriaAccountStore::saveSessionReadingPlace(const QString &id, const QString &token,
                                                const QString &url, const QString &title) {
    Visit *visit = visitFor(id, token);
    return visit && saveReadingPlace(*visit, url, title);
}
bool FeriaAccountStore::saveReadingPlace(Visit &visit, const QString &url, const QString &title) {
    if (visit.context.value("pk").toString() == "browser") return false;
    QVariantMap sample{{"href", url}, {"title", title}};
    auto rows = sessions();
    rows.append(m_state.value("retainedContinue").toList());
    for (const auto &value : rows) {
        const auto row = value.toMap();
        if (row.value("pk") == visit.context.value("pk") && row.value("url") == safeUrl(url)
            && row.value("kind") == "book") {
            sample.insert("locator", row.value("locator"));
            break;
        }
    }
    return record(visit, sample, true);
}
bool FeriaAccountStore::record(Visit &visit, const QVariantMap &sample, bool reading) {
    const double elapsed = visit.clock.isValid() ? visit.clock.restart() / 1000.0 : 0;
    if (visit.privateBrowsing || !recording() || visit.context.isEmpty()) { visit.lastPlaying = false; return false; }
    auto url = safeUrl(sample.value("href").toString());
    const auto pk = visit.context.value("pk").toString();
    const auto mediaId = reading ? QString() : sample.value("providerMediaId").toString();
    if (!mediaId.isEmpty()) {
        if (pk != "ytmusic" || mediaId != youtubeMusicId(sample.value("href").toString())
            || (!sample.value("identityProvider").toString().isEmpty()
                && sample.value("identityProvider").toString() != pk)) return false;
        url = "https://music.youtube.com/watch?v=" + mediaId;
    }
    auto locator = sample.value("locator").toMap();
    if (reading && locator.isEmpty()) locator.insert("type", "url");
    const bool scroll = reading && locator.value("type") == "scroll";
    const bool mangaPage = reading && locator.value("type") == "mangaplus-page";
    const double fraction = locator.value("fraction").toDouble();
    if (reading && (locator.value("type") != "url" && !scroll && !mangaPage)) return false;
    if (scroll && (!std::isfinite(fraction) || fraction < 0 || fraction > 1
        || locator.value("selector").toString().size() > 512)) return false;
    double readingFraction = scroll ? fraction : 0;
    if (mangaPage) {
        bool pageOk = false, offsetOk = false, totalOk = false;
        const double page = locator.value("page").toDouble(&pageOk);
        const double offset = locator.value("offset").toDouble(&offsetOk);
        const double total = locator.value("total").toDouble(&totalOk);
        const QUrl readerUrl(url);
        if (visit.context.value("pk") != "mangaplus" || readerUrl.scheme() != "https"
            || readerUrl.host() != "mangaplus.shueisha.co.jp"
            || !QRegularExpression("^/viewer/[0-9]+$").match(readerUrl.path()).hasMatch()
            || !pageOk || !offsetOk || !totalOk || !std::isfinite(page) || !std::isfinite(offset)
            || !std::isfinite(total) || page < 0 || page != std::floor(page) || page >= total
            || total < 1 || total > 10000 || total != std::floor(total) || offset < 0 || offset > 1) return false;
        readingFraction = (page + offset) / total;
        locator = {{"type", "mangaplus-page"}, {"page", int(page)}, {"offset", offset}, {"total", int(total)}};
    } else if (reading) {
        locator = scroll ? QVariantMap{{"type", "scroll"}, {"fraction", fraction}, {"selector", locator.value("selector").toString()}} : QVariantMap{{"type", "url"}};
    }
    const double position = reading ? readingFraction * 100 : sample.value("position").toDouble();
    const double duration = reading ? (scroll || mangaPage ? 100 : 0) : sample.value("duration").toDouble();
    const bool playing = !sample.value("paused", true).toBool() && !sample.value("ended").toBool();
    if (url.isEmpty() || (!reading && (sample.value("ad").toBool() || !std::isfinite(position)
        || !std::isfinite(duration) || duration < 30 || position <= 0 || position > duration))) { visit.lastPlaying = false; return false; }
    QString title = sample.value("title").toString().trimmed().left(300);
    if (title.isEmpty()) title = visit.context.value("title").toString();
    if (title.isEmpty()) title = QUrl(url).host();
    const auto identity = reading ? continueIdentity({{"kind", "book"}, {"pk", pk}, {"url", url}})
                                  : !mediaId.isEmpty() ? qualifiedIdentity(pk, mediaId) : pk + "\n" + url + "\n" + title;
    const auto id = QString::fromLatin1(QCryptographicHash::hash(identity.toUtf8(), QCryptographicHash::Sha256).toHex());
    double active = 0;
    const double delta = position - visit.lastPosition;
    const double rate = sample.value("rate", 1).toDouble();
    if (!reading && visit.lastPlaying && visit.lastItem == id && elapsed > 0 && elapsed <= 6
        && delta > 0 && std::isfinite(rate) && rate > 0 && rate <= 16 && delta <= elapsed * rate + 2)
        active = std::min(elapsed, delta / rate);
    if (reading && playing && visit.lastPlaying && visit.lastItem == id && elapsed > 0 && elapsed <= 6) active = elapsed;
    visit.lastItem = id; visit.lastPosition = position; visit.lastPlaying = playing;
    auto rows = sessions();
    QVariantMap row;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        auto candidate = rows[i].toMap();
        if (candidate.value("sessionId") == visit.sessionId && candidate.value("id") == id
            && QDateTime::fromMSecsSinceEpoch(candidate.value("at").toLongLong()).date() == QDate::currentDate()) {
            row = candidate; rows.removeAt(i); break;
        }
    }
    if (row.isEmpty() && !reading && !playing) return false;
    row.insert("id", id); row.insert("sessionId", visit.sessionId); row.insert("pk", pk);
    row.insert("title", title); row.insert("url", url);
    if (!mediaId.isEmpty()) {
        row.insert("identityVersion", 1);
        row.insert("identityNamespace", "youtube-video");
        row.insert("providerMediaId", mediaId);
        row.insert("artist", sample.value("artist").toString().left(300));
        row.insert("album", sample.value("album").toString().left(300));
        row.insert("artwork", safeUrl(sample.value("artwork").toString()));
    }
    row.insert("kind", reading ? "book" : sample.value("kind", "video").toString());
    row.insert("cover", visit.context.value("cover"));
    row.insert("at", QDateTime::currentMSecsSinceEpoch());
    row.insert("mins", row.value("mins").toDouble() + active / 60.0);
    row.insert("position", std::min(position, duration));
    if (reading) row.insert("locator", locator);
    row.insert("duration", duration);
    row.insert("completed", duration > 0 && (sample.value("ended").toBool() || position >= duration * 0.98));
    row.insert("sample", false); row.insert("dismissed", false);
    rows.prepend(row);
    while (rows.size() > 5000) rows.removeLast();
    auto state = m_state; state.insert("sessions", rows);
    return commit(state);
}
bool FeriaAccountStore::setRecording(bool enabled) {
    for (Visit &visit : m_visits) visit.lastPlaying = false;
    auto state = m_state; state.insert("recording", enabled); return commit(state);
}
bool FeriaAccountStore::clearHistory() {
    m_visits.clear();
    m_legacyToken.clear();
    auto state = m_state;
    state.insert("sessions", QVariantList{});
    state.remove("retainedContinue");
    return commit(state);
}
bool FeriaAccountStore::clearActivity() {
    auto state = m_state;
    auto retained = continueItems();
    for (auto &value : retained) {
        auto row = value.toMap();
        row.remove("mins");
        row.remove("sessionId");
        value = row;
    }
    state.insert("retainedContinue", retained);
    state.insert("sessions", QVariantList{});
    if (!commit(state)) return false;
    for (Visit &visit : m_visits) {
        visit.lastPlaying = false;
        visit.lastItem.clear();
        visit.sessionId = QUuid::createUuid().toString(QUuid::WithoutBraces);
        if (visit.clock.isValid()) visit.clock.restart();
    }
    return true;
}
bool FeriaAccountStore::dismissContinue(const QString &id) {
    auto rows = sessions();
    auto retained = m_state.value("retainedContinue").toList();
    auto all = rows; all.append(retained);
    QString identity;
    for (const auto &value : all) {
        const auto row = value.toMap();
        if (row.value("id") == id) { identity = continueIdentity(row); break; }
    }
    auto dismiss = [&](QVariantList &items) {
        for (auto &value : items) {
            auto row = value.toMap();
            if (!identity.isEmpty() && continueIdentity(row) == identity) { row.insert("dismissed", true); value = row; }
        }
    };
    dismiss(rows); dismiss(retained);
    auto state = m_state; state.insert("sessions", rows); state.insert("retainedContinue", retained); return commit(state);
}
