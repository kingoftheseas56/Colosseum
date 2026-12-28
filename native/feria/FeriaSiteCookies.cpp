#include "FeriaBrowserPolicy.h"

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QSqlError>
#include <QTimeZone>
#include <QUuid>
#include <QNetworkCookie>
#include <QPointer>
#include <QTimer>
#include <QtWebEngineCore/QWebEngineCookieStore>
#include <QtWebEngineQuick/QQuickWebEngineProfile>

namespace {
// The Qt 6.11.1 store does not replay already-loaded cookies when the
// review opens. Listen before the first visit. Keep only identifiers in
// memory, owned by the corresponding profile (including private profiles).
// Neither the account database nor QML receives cookie names or values.
class CookieIdentifiers final : public QObject
{
    Q_OBJECT
public:
    CookieIdentifiers(QQuickWebEngineProfile *profile, const QString &root) : QObject(profile)
    {
        if (!profile->isOffTheRecord()) {
            const auto folder = QDir(root).filePath("qtwebengine");
            // Before the first visit, read only the identifiers in this
            // account's Feria store. Never open another browser's profile.
            m_previous = !root.isEmpty() && profile->storageName() == "feria"
                && QDir(profile->persistentStoragePath()) == QDir(folder) && readPrevious(folder);
        }
        auto *store = profile->cookieStore();
        connect(store, &QWebEngineCookieStore::cookieAdded, this,
                [this](const QNetworkCookie &cookie) { record(cookie, true); });
        connect(store, &QWebEngineCookieStore::cookieRemoved, this,
                [this](const QNetworkCookie &cookie) { record(cookie, false); });
        store->loadAllCookies();
    }
    const auto &keys() const { return m_keys; }
    qint64 revision(const QString &domain) const { return m_revisions.value(domain); }
    bool previousAvailable() const { return m_previous; }
signals:
    void updated(const QNetworkCookie &entry, bool added);
private:
    bool readPrevious(const QString &folder)
    {
        // Qt WebEngine 6.11 emits live changes but does not enumerate
        // previously loaded cookies. A changed schema, inaccessible file or
        // lock leaves the live view usable with a visible limitation. No
        // value fields, schema changes, cookie copies to disk or SQL writes.
        const QFileInfo directory(folder);
        if (!directory.exists()) return true;
        if (!directory.isDir() || directory.isSymLink() || directory.isJunction()) return false;
        for (const auto &suffix : {"/Cookies", "/Network/Cookies"}) {
            const QFileInfo file(folder + suffix);
            if (!file.exists()) continue;
            if (!file.isFile() || file.isSymLink()
                    || file.canonicalFilePath() != directory.canonicalFilePath() + suffix) return false;
            const auto connection = QStringLiteral("feria-cookie-ids-") + QUuid::createUuid().toString();
            bool ok = false;
            {
                auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
                db.setDatabaseName(file.absoluteFilePath());
                db.setConnectOptions(QStringLiteral("QSQLITE_OPEN_READONLY;QSQLITE_BUSY_TIMEOUT=0"));
                if (db.open()) {
                    QSqlQuery query(db);
                    query.setForwardOnly(true);
                    // Partitioned cookies cannot be addressed using a Qt
                    // name, domain and path. Retain only ordinary entries.
                    if (query.prepare(QStringLiteral(
                            "SELECT host_key, name, path, is_secure, is_httponly FROM cookies "
                            "WHERE top_frame_site_key='' AND (has_expires=0 OR expires_utc > ?) LIMIT 4097"))) {
                        const QDateTime epoch(QDate(1601, 1, 1), QTime(0, 0), QTimeZone::UTC);
                        query.addBindValue(epoch.msecsTo(QDateTime::currentDateTimeUtc()) * 1000);
                        ok = query.exec();
                        int rows = 0;
                        while (ok && query.next()) {
                            if (++rows > 4096) { ok = false; break; }
                            QNetworkCookie key(query.value(1).toByteArray());
                            key.setDomain(query.value(0).toString());
                            key.setPath(query.value(2).toString());
                            key.setSecure(query.value(3).toBool());
                            key.setHttpOnly(query.value(4).toBool());
                            record(key, true);
                        }
                        if (query.lastError().isValid()) ok = false;
                    }
                }
            }
            QSqlDatabase::removeDatabase(connection);
            return ok;
        }
        return true;
    }

    bool m_previous = true;
    void record(const QNetworkCookie &cookie, bool added)
    {
        if (cookie.domain().isEmpty() || cookie.name().isEmpty() || !cookie.path().startsWith('/')) return;
        QNetworkCookie key(cookie.name());
        key.setDomain(cookie.domain());
        key.setPath(cookie.path());
        key.setSecure(cookie.isSecure());
        key.setHttpOnly(cookie.isHttpOnly());
        auto &entries = m_keys[key.domain()];
        entries.removeIf([&key](const auto &other) { return other.hasSameIdentifier(key); });
        if (added) entries.append(key);
        if (entries.isEmpty()) {
            m_keys.remove(key.domain());
            m_revisions.remove(key.domain());
        } else {
            m_revisions.insert(key.domain(), ++m_serial);
        }
        emit updated(key, added);
    }
    QHash<QString, QList<QNetworkCookie>> m_keys;
    QHash<QString, qint64> m_revisions;
    qint64 m_serial = 0;
};

CookieIdentifiers *identifiers(QQuickWebEngineProfile *profile)
{
    return profile->findChild<CookieIdentifiers *>(Qt::FindDirectChildrenOnly);
}

class SiteCookies final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(bool previousAvailable READ previousAvailable CONSTANT)
    Q_PROPERTY(int shared READ shared NOTIFY changed)
    Q_PROPERTY(int pending READ pending NOTIFY changed)
    Q_PROPERTY(bool delayed READ delayed NOTIFY changed)
    Q_PROPERTY(int removed READ removed NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
public:
    SiteCookies(QObject *view, FeriaBrowserRuntime *runtime, qint64 work,
                QQuickWebEngineProfile *profile, const QUrl &origin)
        : QObject(view), m_runtime(runtime), m_work(work), m_store(profile->cookieStore()),
          m_identifiers(identifiers(profile)), m_origin(origin),
          m_host(origin.host(QUrl::FullyEncoded).toLower())
    {
        // Qt reports cookie events individually, with no "all loaded" signal.
        // Coalesce UI updates and report only what the engine has observed.
        m_quiet.setInterval(350);
        m_quiet.setSingleShot(true);
        m_confirmation.setSingleShot(true);
        m_confirmation.setInterval(5000);
        connect(&m_confirmation, &QTimer::timeout, this, &SiteCookies::changed);
        connect(&m_quiet, &QTimer::timeout, this, &SiteCookies::changed);
        connect(m_identifiers, &CookieIdentifiers::updated, this, &SiteCookies::observe);
        m_quiet.start();
        if (!m_origin.isEmpty()) {
            for (const auto &bucket : m_identifiers->keys())
                if (!bucket.isEmpty() && applies(bucket.first().domain())) m_records += bucket;
        }
    }
    ~SiteCookies() override { release(); }
    bool previousAvailable() const { return m_identifiers && m_identifiers->previousAvailable(); }
    int count() const { return int(m_records.size()); }
    int pending() const { return int(m_requested.size()); }
    bool delayed() const { return pending() && !m_confirmation.isActive(); }
    int removed() const { return m_removed; }
    bool busy() const { return m_quiet.isActive(); }
    int shared() const
    {
        int result = 0;
        for (const auto &entry : m_records)
            if (entry.domain().startsWith('.')) ++result;
        return result;
    }

    // Settings may review a closed site. Expose only domain, scope and
    // count. A replacement, even at the same count, invalidates consent.
    Q_INVOKABLE QVariantList domains() const
    {
        QVariantList result;
        if (!m_origin.isEmpty() || !live()) return result;
        const auto &keys = m_identifiers->keys();
        for (auto it = keys.cbegin(); it != keys.cend(); ++it) {
            const QString &domain = it.key();
            result.append(QVariantMap{{"domain", domain}, {"count", int(it->size())},
                                      {"revision", m_identifiers->revision(domain)}});
        }
        return result;
    }
    Q_INVOKABLE bool eraseDomain(const QString &domain, qint64 revision)
    {
        if (!m_origin.isEmpty() || !live() || pending() || revision <= 0
            || m_identifiers->revision(domain) != revision) return false;
        // A leading dot is a distinct shared bucket. Never expand the
        // selection to parent domains, subdomains or host-only siblings.
        QUrl origin;
        origin.setScheme(QStringLiteral("https"));
        origin.setHost(domain.startsWith('.') ? domain.mid(1) : domain);
        if (!origin.isValid() || origin.host().isEmpty()) return false;
        m_requested = m_identifiers->keys().value(domain);
        return expire(origin);
    }
    Q_INVOKABLE bool erase(bool sharedDomains)
    {
        if (m_origin.isEmpty() || !live() || busy() || pending() || !count()) return false;
        for (const auto &entry : m_records)
            if (sharedDomains || !entry.domain().startsWith('.')) m_requested.append(entry);
        return expire(m_origin);
    }
    Q_INVOKABLE void discard()
    {
        release();
        deleteLater();
    }
signals:
    void changed();
private:
    bool expire(const QUrl &source)
    {
        if (m_requested.isEmpty()) return false;
        m_removed = 0;
        m_confirmation.start();
        const auto selected = m_requested;
        // Qt 6.11 deleteCookie matches a URL and name. That can also remove
        // a parent-domain cookie of the same name. Expire the specific
        // domain/path tuple instead and count only confirmed removal events.
        for (auto entry : selected) {
            if (!entry.domain().startsWith('.')) entry.setDomain({});
            entry.setExpirationDate(QDateTime::fromSecsSinceEpoch(1, QTimeZone::UTC));
            auto origin = source;
            if (entry.isSecure()) origin.setScheme(QStringLiteral("https"));
            m_store->setCookie(entry, origin);
        }
        emit changed();
        return true;
    }
    bool live() const
    {
        return m_work && m_store && m_identifiers && m_runtime && m_runtime->ownsRequest(parent(), m_work)
            && (m_origin.isEmpty() || parent()->property("siteOrigin").toString() == m_origin.toString(QUrl::FullyEncoded))
            && parent()->property("visible").toBool() && !parent()->property("closingSession").toBool();
    }
    bool applies(const QString &domain) const
    {
        const bool shared = domain.startsWith('.');
        return shared ? domain.size() >= 2 && (m_host == domain.mid(1) || m_host.endsWith(domain))
                      : domain == m_host;
    }
    void observe(const QNetworkCookie &incoming, bool added)
    {
        if ((!m_origin.isEmpty() && !applies(incoming.domain())) || !live()) return;
        const auto matches = [&incoming](const QNetworkCookie &entry) {
            return entry.hasSameIdentifier(incoming);
        };
        if (!m_origin.isEmpty()) {
            m_records.removeIf(matches);
            if (added) m_records.append(incoming);
        }
        if (!added && m_requested.removeIf(matches)) {
            ++m_removed;
            if (m_requested.isEmpty()) m_confirmation.stop();
        }
        if (!busy()) {
            m_quiet.start();
            emit changed();
        }
    }
    void release()
    {
        m_quiet.stop();
        m_confirmation.stop();
        if (m_identifiers) m_identifiers->disconnect(this);
        m_records.clear();
        m_requested.clear();
        if (m_runtime && m_work) m_runtime->releaseWork(m_work);
        m_work = 0;
    }
    QPointer<FeriaBrowserRuntime> m_runtime;
    qint64 m_work;
    QPointer<QWebEngineCookieStore> m_store;
    QPointer<CookieIdentifiers> m_identifiers;
    const QUrl m_origin;
    const QString m_host;
    QList<QNetworkCookie> m_records;
    QList<QNetworkCookie> m_requested;
    QTimer m_quiet;
    QTimer m_confirmation;
    int m_removed = 0;
};
}

void FeriaBrowserPolicy::registerRuntimeProfile(QObject *object)
{
    m_runtime->registerProfile(object);
    auto *profile = qobject_cast<QQuickWebEngineProfile *>(object);
    if (profile && m_runtime->hasProfile(profile) && profile->cookieStore() && !identifiers(profile))
        new CookieIdentifiers(profile, m_storageRoot);
}

QObject *FeriaBrowserPolicy::reviewSiteCookies(QObject *view) const
{
    if (!view || !m_runtime->hasView(view) || !view->property("visible").toBool()
        || view->property("secondaryPane").toBool() || !view->property("documentReady").toBool()
        || view->property("closingSession").toBool() || view->property("rendererLost").toBool()) return nullptr;
    auto *profile = view->property("profile").value<QQuickWebEngineProfile *>();
    if (!profile || !m_runtime->hasProfile(profile) || !profile->cookieStore() || !identifiers(profile)) return nullptr;
    const QUrl origin(view->property("siteOrigin").toString());
    const QUrl actual = view->property("url").toUrl();
    if (!origin.isValid() || origin.host().isEmpty() || origin.host() != actual.host()
        || (origin.scheme() != "http" && origin.scheme() != "https")
        || origin.scheme() != actual.scheme()) return nullptr;
    const auto work = m_runtime->admitWork(view, QStringLiteral("request"));
    return work ? new SiteCookies(view, m_runtime, work, profile, origin) : nullptr;
}

QObject *FeriaBrowserPolicy::reviewProfileCookies(QObject *view) const
{
    if (!view || !m_runtime->hasView(view) || !view->property("visible").toBool()
        || view->property("secondaryPane").toBool() || view->property("closingSession").toBool()
        || view->property("rendererLost").toBool()) return nullptr;
    auto *profile = view->property("profile").value<QQuickWebEngineProfile *>();
    if (!profile || !m_runtime->hasProfile(profile) || !identifiers(profile)) return nullptr;
    const auto work = m_runtime->admitWork(view, QStringLiteral("request"));
    return work ? new SiteCookies(view, m_runtime, work, profile, {}) : nullptr;
}

#include "FeriaSiteCookies.moc"
