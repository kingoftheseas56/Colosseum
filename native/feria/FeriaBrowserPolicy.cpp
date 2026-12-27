#include "FeriaBrowserPolicy.h"
#include "FeriaBrowserAddress.h"
#include "FeriaSearchEngines.h"
#include <QDir>
#include <QLibraryInfo>
#include <QtWebEngineQuick/QQuickWebEngineProfile>
#include <QtWebEngineCore/QWebEngineCookieStore>
#include <QtWebEngineCore/QWebEngineLoadingInfo>
#include <QtWebEngineCore/qtwebenginecoreglobal.h>
#include <QThread>
#include <QFileInfo>
#include <chrono>
#ifdef Q_OS_WIN
#include <QtCore/qt_windows.h>
#include <psapi.h>
#endif
#include <QRegularExpression>
#include <QUrlQuery>
#include <QGuiApplication>
#include <QScreen>
#include <QWindow>
#include <algorithm>

namespace {
bool invalidAddressInput(const QString &text) {
    if (text.size() > 8192) return true;
    for (const QChar c : text)
        if (c.category() == QChar::Other_Control) return true;
    return false;
}
bool hostWithPort(const QString &text) {
    static const QRegularExpression hostPort(
        QStringLiteral(R"(^(?:localhost|[^\s/:]+\.[^\s/:]+|\[[0-9a-fA-F:]+\]):[0-9]+(?:[/?#]|$))"),
        QRegularExpression::CaseInsensitiveOption);
    return hostPort.match(text).hasMatch();
}
}

FeriaBrowserPolicy::FeriaBrowserPolicy(QObject *parent)
    : QObject(parent), m_runtime(new FeriaBrowserRuntime(this))
{
    connect(m_runtime, &FeriaBrowserRuntime::viewCountChanged,
            this, &FeriaBrowserPolicy::runtimeViewCountChanged);
    connect(m_runtime, &FeriaBrowserRuntime::profileCountChanged,
            this, &FeriaBrowserPolicy::runtimeProfileCountChanged);
}

QVariantMap FeriaBrowserPolicy::engineVersions() const
{
    return {{"webEngine", QString::fromLatin1(qWebEngineVersion())},
            {"chromium", QString::fromLatin1(qWebEngineChromiumVersion())},
            {"securityPatch", QString::fromLatin1(qWebEngineChromiumSecurityPatchVersion())}};
}

QVariantMap FeriaBrowserPolicy::rendererSample(QObject *view) const
{
    // Only sample the renderer reported by a registered WebEngine view.
    // Renderers can be shared, so these are process values, never per-tab
    // allocations. No process handle, timer or history survives the call.
    if (!view || !m_runtime->hasView(view)) return {};
    const qint64 pid = view->property("renderProcessPid").toLongLong();
    if (pid <= 0) return {};
    QVariantMap sample{{"pid", pid}};
#ifdef Q_OS_WIN
    if (pid > MAXDWORD) return sample;
    const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, DWORD(pid));
    if (!process) return sample;
    wchar_t image[1024];
    DWORD length = DWORD(std::size(image));
    if (QueryFullProcessImageNameW(process, 0, image, &length)) {
        const QString name = QFileInfo(QString::fromWCharArray(image, int(length))).completeBaseName();
        const QString expected = QFileInfo(QString::fromLatin1(qWebEngineProcessName())).completeBaseName();
        if (name.compare(expected, Qt::CaseInsensitive) == 0) {
            PROCESS_MEMORY_COUNTERS counters{};
            if (GetProcessMemoryInfo(process, &counters, sizeof(counters)))
                sample.insert("workingSet", qulonglong(counters.WorkingSetSize));
            FILETIME start{}, end{}, kernel{}, user{};
            if (GetProcessTimes(process, &start, &end, &kernel, &user)) {
                const auto ticks = [](const FILETIME &time) -> quint64 {
                    return (quint64(time.dwHighDateTime) << 32) | time.dwLowDateTime;
                };
                using namespace std::chrono;
                sample.insert("started", QString::number(ticks(start)));
                sample.insert("sampleMs", qint64(duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count()));
                sample.insert("cpuMs", double(ticks(kernel) + ticks(user)) / 10000.0);
                sample.insert("processors", std::max(1, QThread::idealThreadCount()));
            }
        }
    }
    CloseHandle(process);
#endif
    return sample;
}

bool FeriaBrowserPolicy::windowAtPoint(QObject *object, const QPointF &global) const
{
    const auto *window = qobject_cast<QWindow *>(object);
    if (!window || !window->isVisible() || window->visibility() == QWindow::Minimized
        || !qIsFinite(global.x()) || !qIsFinite(global.y())
        || !QRectF(window->geometry()).contains(global)) return false;
    // A covered strip can have the right screen coordinates. Only accept
    // the Qt window actually under the pointer, in logical screen pixels.
    return QGuiApplication::topLevelAt(global.toPoint()) == window;
}

QRect FeriaBrowserPolicy::windowWorkArea(QObject *object) const
{
    const auto *window = qobject_cast<QWindow *>(object);
    const QScreen *screen = window ? window->screen() : QGuiApplication::primaryScreen();
    return screen ? screen->availableGeometry() : QRect{};
}

QRect FeriaBrowserPolicy::boundedWindowGeometry(const QRect &requested, QObject *object) const
{
    const auto *window = qobject_cast<QWindow *>(object);
    return clampWindowGeometry(requested, windowWorkArea(object),
                               window ? window->frameMargins() : QMargins{});
}

QRect FeriaBrowserPolicy::clampWindowGeometry(const QRect &requested, const QRect &area,
                                             const QMargins &frame) const
{
    if (area.isEmpty()) return {};
    // Wide arithmetic prevents overflow for hostile window.open feature values.
    const qint64 left = std::max(0, frame.left()), top = std::max(0, frame.top());
    const qint64 right = std::max(0, frame.right()), bottom = std::max(0, frame.bottom());
    const qint64 availableWidth = qint64(area.width()) - left - right;
    const qint64 availableHeight = qint64(area.height()) - top - bottom;
    if (availableWidth < 1 || availableHeight < 1) return {};
    const qint64 width = std::clamp<qint64>(requested.width() > 0 ? requested.width() : 960,
                                          std::min<qint64>(320, availableWidth), availableWidth);
    const qint64 height = std::clamp<qint64>(requested.height() > 0 ? requested.height() : 720,
                                           std::min<qint64>(240, availableHeight), availableHeight);
    const qint64 x = std::clamp<qint64>(requested.x(), qint64(area.x()) + left,
                                       qint64(area.x()) + area.width() - right - width);
    const qint64 y = std::clamp<qint64>(requested.y(), qint64(area.y()) + top,
                                       qint64(area.y()) + area.height() - bottom - height);
    return QRect(int(x), int(y), int(width), int(height));
}

QString FeriaBrowserPolicy::linkPreview(const QUrl &url) const
{
    if (url.isEmpty() || !url.isValid()) return {};
    const auto scheme = url.scheme();
    if (scheme == "javascript") return QStringLiteral("Page script");
    if (scheme == "mailto") return QStringLiteral("Email link");
    if (scheme == "tel") return QStringLiteral("Phone link");
    if (scheme == "blob") return QStringLiteral("Page attachment");
    if (scheme == "data") return QStringLiteral("Embedded data");
    if ((scheme != "http" && scheme != "https") || url.host().isEmpty()) return {};
    // Keep the real destination at the beginning. Never show a username as
    // a host, decode direction controls, or reveal a recognized sign-in link.
    const auto encoded = url.toEncoded(QUrl::RemoveUserInfo | QUrl::FullyEncoded);
    if (encoded.size() > 8192 || !canReloadAutomatically(url)) {
        const auto origin = url.adjusted(QUrl::RemoveUserInfo | QUrl::RemovePath | QUrl::RemoveQuery | QUrl::RemoveFragment);
        return QString::fromLatin1(origin.toEncoded()) + QStringLiteral("/…");
    }
    return QString::fromLatin1(encoded);
}

QVariantMap FeriaBrowserPolicy::documentResponse(const QVariant &loadingInfo) const
{
    // Site information belongs to the document that actually loaded.
    // Do not probe the server again or pass response headers to browser UI.
    if (!loadingInfo.canConvert<QWebEngineLoadingInfo>()) return {};
    const auto info = loadingInfo.value<QWebEngineLoadingInfo>();
    if (info.status() != QWebEngineLoadingInfo::LoadSucceededStatus || info.isErrorPage()
        || (info.url().scheme() != "http" && info.url().scheme() != "https")) return {};
    QVariantMap result;
    if (info.errorDomain() == QWebEngineLoadingInfo::HttpStatusCodeDomain
        && info.errorCode() >= 100 && info.errorCode() < 600) result.insert("status", info.errorCode());
    const auto headers = info.responseHeaders();
    for (auto it = headers.cbegin(); it != headers.cend(); ++it) {
        if (it.key().compare("content-type", Qt::CaseInsensitive)) continue;
        const auto type = QString::fromLatin1(it.value().left(128)).section(';', 0, 0).trimmed().toLower();
        static const QRegularExpression mediaType(QStringLiteral("^[a-z0-9.+_-]{1,30}/[a-z0-9.+_-]{1,64}$"));
        if (mediaType.match(type).hasMatch()) result.insert("type", type);
        break;
    }
    return result;
}

bool FeriaBrowserPolicy::canReloadAutomatically(const QUrl &url) const
{
    return url.userInfo().isEmpty()
        && !FeriaAddress::browserUrl(url.toString(QUrl::FullyEncoded), true).isEmpty();
}

QUrl FeriaBrowserPolicy::navigationUrl(const QString &text) const
{
    if (invalidAddressInput(text)) return {};
    const QString input = text.trimmed();
    if (input.isEmpty() || input.startsWith('/') || input.startsWith('\\')) return {};
    // Qt parsing, with no QFileInfo/fromLocalFile shortcut from the examples.
    // Host:port must be classified before a generic scheme (localhost:8123).
    const QUrl url = QUrl::fromUserInput(hostWithPort(input)
        ? QStringLiteral("http://") + input : input);
    const QString scheme = url.scheme().toLower();
    return (scheme == "http" || scheme == "https") && allows(url)
        && url.userInfo().isEmpty() ? url : QUrl{};
}

QUrl FeriaBrowserPolicy::omniboxUrl(const QString &text, const QString &searchEngine, const QVariantMap &shortcuts) const
{
    if (invalidAddressInput(text)) return {};
    const QString input = text.trimmed();
    if (input.isEmpty() || input.startsWith('/') || input.startsWith('\\')) return {};
    // Browser commands and calculator input are local, even if incomplete.
    if (input.startsWith('>') || input.startsWith('=')) return {};
    // Ctrl+K enters explicit search mode, including for domain-shaped terms.
    const bool forceSearch = input.startsWith('?');
    const QString term = forceSearch ? input.mid(1).trimmed() : input;
    if (term.isEmpty()) return {};
    if (!forceSearch && input.startsWith('@')) {
        const auto key = input.section(' ', 0, 0).mid(1).toLower();
        if (FeriaSearch::find(key) || shortcuts.contains(key))
            return FeriaSearch::search(key, input.mid(key.size() + 1).trimmed(), shortcuts);
        if (QStringList{"tabs", "history", "bookmarks", "reading"}.contains(key)) return {};
    }
    static const QRegularExpression scheme(QStringLiteral("^[a-zA-Z][a-zA-Z0-9+.-]*:"));
    if (!forceSearch && (hostWithPort(input) || scheme.match(input).hasMatch())) return navigationUrl(input);
    static const QRegularExpression localhost(QStringLiteral("^localhost(?=$|[/?#])"),
        QRegularExpression::CaseInsensitiveOption);
    if (!forceSearch && !input.contains(QRegularExpression(QStringLiteral("\\s")))
        && (input.contains('.') || localhost.match(input).hasMatch()
            || input.startsWith('['))) {
        const QUrl address = navigationUrl(input);
        if (address.isValid() && !address.isEmpty()) {
            // Prefer TLS for bare public domain names. Explicit HTTP, local
            // servers, IP literals and host:port keep their requested scheme.
            if (address.scheme() == "http" && address.host().contains('.')
                && !address.host().endsWith(".localhost")
                && !address.host().endsWith(".local")
                && !QRegularExpression(QStringLiteral("^[0-9.]+$")).match(address.host()).hasMatch()) {
                QUrl secure = address;
                secure.setScheme(QStringLiteral("https"));
                return secure;
            }
            return address;
        }
        // Do not send a rejected address with embedded credentials to search.
        if (input.contains('@')) return {};
    }
    return FeriaSearch::search(FeriaSearch::find(searchEngine) || shortcuts.contains(searchEngine)
        ? searchEngine : QStringLiteral("duckduckgo"), term, shortcuts);
}

bool FeriaBrowserPolicy::setThirdPartyCookieBlocking(QObject *object, bool blocked)
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile)) return false;
    auto *store = profile->cookieStore();
    if (!store) return false;
    // Chromium invokes this on its IO thread. Never touch QML or the account
    // store here. The engine classifies the request relative to the top site.
    store->setCookieFilter([blocked](const QWebEngineCookieStore::FilterRequest &request) {
        return !blocked || !request.thirdParty;
    });
    return true;
}

bool FeriaBrowserPolicy::requestCookieDeletion(QObject *object)
{
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (!profile || !m_runtime->hasProfile(profile) || profile->isOffTheRecord()) return false;
    auto *store = profile->cookieStore();
    if (!store) return false;
    store->deleteAllCookies(); // Asynchronous, Qt has no "all removed" callback.
    return true;
}

QStringList FeriaBrowserPolicy::spellDictionaries() const
{
    const auto overridePath = qEnvironmentVariable("QTWEBENGINE_DICTIONARIES_PATH");
    const QStringList locations = overridePath.isEmpty()
        ? QStringList{QCoreApplication::applicationDirPath() + "/qtwebengine_dictionaries",
                      QLibraryInfo::path(QLibraryInfo::DataPath) + "/qtwebengine_dictionaries"}
        : QStringList{overridePath};
    static const QRegularExpression language(QStringLiteral("^[A-Za-z]{2,3}([_-][A-Za-z0-9]{2,8})*$"));
    for (const auto &location : locations) {
        QStringList available;
        const auto entries = QDir(location).entryInfoList({"*.bdic"}, QDir::Files | QDir::Readable, QDir::Name);
        for (const auto &entry : entries)
            if (entry.size() > 0 && language.match(entry.completeBaseName()).hasMatch())
                available.append(entry.completeBaseName());
        if (!available.isEmpty()) return available;
    }
    return {};
}

#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QTimer>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QUuid>
#include <memory>

namespace {
const QMap<QString, QStringList> sessionDomains{
    {"netflix", {"netflix.com"}}, {"prime", {"primevideo.com", "amazon.com", "amazon.in"}},
    {"hbomax", {"hbomax.com", "max.com"}}, {"disney", {"disneyplus.com", "disney.com", "bamgrid.com"}},
    {"hotstar", {"hotstar.com", "jiohotstar.com"}},
    {"appletv", {"apple.com"}}, {"applemusic", {"apple.com"}},
    {"crunchyroll", {"crunchyroll.com"}}, {"youtube", {"youtube.com", "google.com"}},
    {"ytmusic", {"youtube.com", "google.com"}}, {"hulu", {"hulu.com"}}, {"mubi", {"mubi.com"}},
    {"spotify", {"spotify.com"}}, {"kindle", {"amazon.com", "amazon.in", "primevideo.com"}},
    {"playbooks", {"google.com", "youtube.com"}}, {"mangaplus", {"mangaplus.shueisha.co.jp"}},
    {"viz", {"viz.com"}}, {"webtoon", {"webtoons.com"}},
    {"dcui", {"dcuniverseinfinite.com"}}, {"marvel", {"marvel.com"}}
};
QVariantMap originHistory(const QString &root) {
    QFile file(root + "/origins.json");
    if (root.isEmpty() || !file.open(QIODevice::ReadOnly)) return {};
    return QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
}
}


void FeriaBrowserPolicy::rememberOrigin(const QString &provider, const QUrl &url) {
    if (m_storageRoot.isEmpty() || !sessionDomains.contains(provider) || !allows(url)
        || (url.scheme() != "http" && url.scheme() != "https")) return;
    const QString origin = url.adjusted(QUrl::RemoveUserInfo | QUrl::RemovePath | QUrl::RemoveQuery | QUrl::RemoveFragment).toString();
    auto history = originHistory(m_storageRoot);
    auto origins = history.value(provider).toStringList();
    if (origins.contains(origin)) return;
    origins.append(origin);
    while (origins.size() > 64) origins.removeFirst();
    history.insert(provider, origins);
    QDir().mkpath(m_storageRoot);
    QSaveFile file(m_storageRoot + "/origins.json");
    const QByteArray data = QJsonDocument(QJsonObject::fromVariantMap(history)).toJson(QJsonDocument::Compact);
    if (file.open(QIODevice::WriteOnly) && file.write(data) == data.size()) file.commit();
}

QVariantMap FeriaBrowserPolicy::sessionScope(const QString &provider) const {
    if (m_storageRoot.isEmpty() || !sessionDomains.contains(provider)) return {};
    QStringList domains = sessionDomains.value(provider), origins;
    for (const auto &domain : domains) {
        origins << "https://" + domain << "https://www." + domain;
    }
    // Common sign-in and player origins, including shared provider SSO.
    for (const QString &origin : {"https://accounts.google.com", "https://play.google.com", "https://music.youtube.com",
         "https://read.amazon.com", "https://tv.apple.com", "https://music.apple.com", "https://appleid.apple.com",
         "https://idmsa.apple.com", "https://open.spotify.com", "https://accounts.spotify.com", "https://play.hbomax.com", "https://play.max.com", "https://read.marvel.com"})
        if (cookieInScope(QUrl(origin).host(), domains)) origins.append(origin);
    const auto history = originHistory(m_storageRoot);
    for (const auto &origin : history.value(provider).toStringList()) {
        const QUrl url(origin);
        if (url.scheme() != "http" && url.scheme() != "https") continue;
        origins.append(origin); domains.append(url.host());
    }
    // Clear visited subdomains of the same SSO family as well.
    for (const auto &value : history)
        for (const auto &origin : value.toStringList())
            if (cookieInScope(QUrl(origin).host(), domains)) origins.append(origin);
    domains.removeDuplicates(); origins.removeDuplicates();
    return {{"domains", domains}, {"origins", origins}};
}

int FeriaBrowserPolicy::clearQtCookies(const QString &profilePath, const QStringList &domains) {
    const int request = ++m_cookieRequest;
    // Called before a Qt browser context is created, after the provider view has
    // closed. Qt 6.11's public enumeration drops its callback, so remove only
    // matching host records from this app-owned, closed profile transactionally.
    // No cookie values or encrypted credentials are selected or exposed.
    auto *retry = new QTimer(this);
    retry->setInterval(150);
    auto attempts = std::make_shared<int>(0);
    const quint64 generation = m_storageGeneration;
    const auto attempt = [this, retry, attempts, request, profilePath, domains, generation] {
        if (generation != m_storageGeneration || profilePath != m_storageRoot) {
            retry->stop(); retry->deleteLater(); emit cookiesCleared(request, false); return;
        }
        // A retained WebEngine profile owns a live cookie database. Wait for
        // QObject destruction, not merely a hidden or parked browser surface.
        if (m_runtime->profileCount() > 0 || m_runtime->viewCount() > 0) {
            if (++*attempts >= 60) {
                retry->stop(); retry->deleteLater(); emit cookiesCleared(request, false);
            }
            return;
        }
        bool ok = !profilePath.isEmpty() && !domains.isEmpty();
        QString cookieFile;
        for (const auto &relative : {"/qtwebengine/Cookies", "/qtwebengine/Network/Cookies"}) {
            const auto candidate = profilePath + relative;
            if (QFile::exists(candidate)) { cookieFile = candidate; break; }
        }
        if (ok && !cookieFile.isEmpty()) {
            const QString connection = "feria-signout-" + QUuid::createUuid().toString(QUuid::WithoutBraces);
            {
                auto db = QSqlDatabase::addDatabase("QSQLITE", connection);
                db.setDatabaseName(cookieFile); db.setConnectOptions("QSQLITE_BUSY_TIMEOUT=100");
                ok = db.open() && db.transaction();
                if (ok) {
                    QStringList hosts;
                    {
                        QSqlQuery query(db);
                        ok = query.exec("SELECT DISTINCT host_key FROM cookies");
                        while (ok && query.next())
                            if (cookieInScope(query.value(0).toString(), domains)) hosts.append(query.value(0).toString());
                    }
                    if (ok) {
                        QSqlQuery query(db);
                        ok = query.prepare("DELETE FROM cookies WHERE host_key = :host");
                        for (const auto &host : hosts) {
                            if (!ok) break;
                            query.bindValue(":host", host); ok = query.exec();
                        }
                    }
                    if (ok) ok = db.commit();
                    else db.rollback();
                }
                db.close();
            }
            QSqlDatabase::removeDatabase(connection);
        }
        if (ok || ++*attempts >= 60 || profilePath.isEmpty() || domains.isEmpty()) {
            retry->stop(); retry->deleteLater(); emit cookiesCleared(request, ok);
        }
    };
    connect(retry, &QTimer::timeout, retry, attempt);
    retry->start();
    return request;
}

