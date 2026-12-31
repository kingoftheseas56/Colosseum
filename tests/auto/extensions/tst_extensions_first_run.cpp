// tst_extensions_first_run — Living Guide Task 11 (product prerequisite). Proves the fresh-profile
// acquisition-source consent contract, the Stremio model the locked product rule requires:
//   - core catalogues are seeded ENABLED;
//   - every removable acquisition/playback WELL — a non-core extension that provides `stream` sources —
//     is seeded INSTALLED BUT DISABLED until the user turns it on;
//   - non-fetching capabilities (catalog/meta/subtitles/universe) are never disabled by the gate.
// The decision is derived from manifest resources + `core`, never by string-matching a name. GUILESS;
// isolated AppData via QStandardPaths test mode + a wiped index per test.

#include "engine/ExtensionsStore.h"

#include <QCoreApplication>
#include <QFile>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkProxy>
#include <QPointer>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QStringList>
#include <QTemporaryDir>
#include <QTcpServer>
#include <QTcpSocket>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <QtTest>

#include <functional>
#include <type_traits>

template <typename Store, typename = void>
struct CanApplyTheatreRows : std::false_type {};

template <typename Store>
struct CanApplyTheatreRows<
    Store,
    std::void_t<decltype(std::declval<Store &>().applyTheatreRows(
        std::declval<QVariantList>(),
        std::function<void(bool, const QString &)>{}))>> : std::true_type {};

template <typename Store>
bool applyTheatreRows(
    Store &store,
    const QVariantList &rows,
    std::function<void(bool, const QString &)> completion)
{
    if constexpr (CanApplyTheatreRows<Store>::value)
        return store.applyTheatreRows(rows, std::move(completion));
    Q_UNUSED(store);
    Q_UNUSED(rows);
    Q_UNUSED(completion);
    return false;
}

class ManifestFixture final : public QObject
{
public:
    explicit ManifestFixture(QObject *parent = nullptr)
        : QObject(parent)
    {
        connect(&m_server, &QTcpServer::newConnection, this, [this] {
            while (m_server.hasPendingConnections()) {
                QTcpSocket *socket = m_server.nextPendingConnection();
                connect(socket, &QTcpSocket::readyRead, this, [this, socket] {
                    socket->readAll();
                    if (socket->property("fixtureRequestHandled").toBool())
                        return;
                    socket->setProperty("fixtureRequestHandled", true);
                    if (m_holdResponses) {
                        m_heldResponses.append(socket);
                        return;
                    }
                    respond(socket);
                });
                connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            }
        });
    }

    bool listen()
    {
        return m_server.listen(QHostAddress::LocalHost);
    }

    QString configuredUrl(const QString &pathAndQuery) const
    {
        return QStringLiteral("http://127.0.0.1:%1%2")
            .arg(m_server.serverPort())
            .arg(pathAndQuery);
    }

    void holdResponses(bool hold) { m_holdResponses = hold; }
    void setBody(const QByteArray &body) { m_body = body; }
    int heldRequestCount() const { return m_heldResponses.size(); }
    void releaseHeldResponses()
    {
        m_holdResponses = false;
        const QList<QPointer<QTcpSocket>> held = m_heldResponses;
        m_heldResponses.clear();
        for (const QPointer<QTcpSocket> &socket : held)
            respond(socket.data());
    }

private:
    void respond(QTcpSocket *socket) const
    {
        if (!socket)
            return;
        const QByteArray body = m_body;
        socket->write(QByteArrayLiteral("HTTP/1.1 200 OK\r\n"
                                         "Content-Type: application/json\r\n"
                                         "Content-Length: ")
                      + QByteArray::number(body.size())
                      + QByteArrayLiteral("\r\nConnection: close\r\n\r\n")
                      + body);
        socket->disconnectFromHost();
    }

    QTcpServer m_server;
    QByteArray m_body = QByteArrayLiteral(
        "{\"id\":\"fixture.same-manifest\",\"name\":\"Fixture addon\","
        "\"resources\":[\"catalog\"],\"types\":[\"movie\"]}");
    bool m_holdResponses = false;
    QList<QPointer<QTcpSocket>> m_heldResponses;
};

class tst_extensions_first_run : public QObject
{
    Q_OBJECT

    static void wipeIndex()
    {
        const QString base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        QFile::remove(base + QStringLiteral("/extensions/installed.json"));
    }
    static bool providesStream(const QVariantMap& e)
    {
        return e.value(QStringLiteral("manifest")).toMap()
                .value(QStringLiteral("resources")).toStringList()
                .contains(QStringLiteral("stream"));
    }
    static bool isRemovableWell(const QVariantMap& e)
    {
        return !e.value(QStringLiteral("core")).toBool() && providesStream(e);
    }
    static QVariantMap findById(const QVariantList& items, const QString& id)
    {
        for (const QVariant& v : items)
            if (v.toMap().value(QStringLiteral("id")).toString() == id)
                return v.toMap();
        return {};
    }
    static QVariantMap findByTransportUrl(const QVariantList& items, const QString& transportUrl)
    {
        for (const QVariant& value : items) {
            const QVariantMap row = value.toMap();
            if (row.value(QStringLiteral("transportUrl")).toString() == transportUrl)
                return row;
        }
        return {};
    }
    static int indexOfTransportUrl(const QVariantList& items, const QString& transportUrl)
    {
        for (int index = 0; index < items.size(); ++index) {
            if (items.at(index).toMap().value(QStringLiteral("transportUrl")).toString()
                == transportUrl) {
                return index;
            }
        }
        return -1;
    }
    static QVariantMap theatreFixture(const QString &transportUrl)
    {
        return QVariantMap{
            {QStringLiteral("id"), QStringLiteral("fixture.profile.theatre")},
            {QStringLiteral("transportUrl"), transportUrl},
            {QStringLiteral("installedAt"), qint64(1)},
            {QStringLiteral("enabled"), true},
            {QStringLiteral("core"), false},
            {QStringLiteral("manifest"), QVariantMap{
                {QStringLiteral("id"), QStringLiteral("fixture.profile.theatre")},
                {QStringLiteral("name"), QStringLiteral("Profile Theatre fixture")},
                {QStringLiteral("types"), QStringList{QStringLiteral("movie")}},
                {QStringLiteral("resources"), QStringList{QStringLiteral("catalog")}}}}};
    }
    static QVariantMap theatreFixture(const QString &transportUrl,
                                      const QString &id)
    {
        QVariantMap row = theatreFixture(transportUrl);
        row.insert(QStringLiteral("id"), id);
        QVariantMap manifest = row.value(QStringLiteral("manifest")).toMap();
        manifest.insert(QStringLiteral("id"), id);
        row.insert(QStringLiteral("manifest"), manifest);
        return row;
    }
    static QJsonObject legacyMangaWell(const QString &id, const QString &url)
    {
        QJsonObject row = QJsonObject::fromVariantMap(theatreFixture(url, id));
        QJsonObject manifest = row.value(QStringLiteral("manifest")).toObject();
        manifest.insert(QStringLiteral("types"), QJsonArray{QStringLiteral("manga")});
        manifest.insert(QStringLiteral("resources"), QJsonArray{QStringLiteral("stream")});
        row.insert(QStringLiteral("manifest"), manifest);
        return row;
    }
    static bool activateProfile(ExtensionsStore *store,
                                const QString &profileId,
                                const QString &path)
    {
        bool activated = false;
        return QMetaObject::invokeMethod(store, "activateProfile",
                                         Q_RETURN_ARG(bool, activated),
                                         Q_ARG(QString, profileId),
                                         Q_ARG(QString, path))
            && activated;
    }

private slots:
    void initTestCase()
    {
        QCoreApplication::setOrganizationName(QStringLiteral("ColosseumFirstRunTest"));
        QCoreApplication::setApplicationName(QStringLiteral("colosseum_first_run_test"));
        QStandardPaths::setTestModeEnabled(true);
    }
    void init() { wipeIndex(); }

    void retired_audiobook_source_is_removed_without_reseeding()
    {
        const auto row = [](const QString &id, const QString &url, bool enabled) {
            return QJsonObject{{"id", id}, {"transportUrl", url}, {"enabled", enabled},
                               {"installedAt", 123}, {"manifest", QJsonObject{{"id", id}}}};
        };
        const auto abb = row("colosseum.well.audiobookbay", "colosseum://well/audiobookbay", true);
        const auto retired = row("colosseum.well.librivox", "colosseum://well/librivox", true);
        const auto tankorent = row("colosseum.well.indexers", "https://example.test/custom/manifest.json", false);
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/extensions";
        QVERIFY(QDir().mkpath(dir));
        QFile file(dir + "/installed.json");
        QVERIFY(file.open(QIODevice::WriteOnly));
        QVERIFY(file.write(QJsonDocument(QJsonObject{{"defaultsVersion", 22},
            {"extensions", QJsonArray{abb, retired, tankorent}}}).toJson()) > 0);
        file.close();

        ExtensionsStore store(nullptr);
        const auto expected = store.installed();
        QCOMPARE(expected.size(), 1);
        QCOMPARE(expected.first().toMap().value("id").toString(), QStringLiteral("colosseum.well.indexers"));
        QVERIFY(store.tankorentAbbSelected());
        store.install("colosseum://well/audiobookbay");
        QVERIFY(!store.isInstalled(QStringLiteral("colosseum.well.audiobookbay")));
        QVERIFY(store.tankorentNyaaSelected());
        QVERIFY(!store.tankorentAbbEnabled());
        QVERIFY(store.setTankorentAbbSelected(false));
        QCOMPARE(store.installed(), expected);
        QSignalSpy previewFailure(&store, &ExtensionsStore::previewFailed);
        QSignalSpy installFailure(&store, &ExtensionsStore::installFailed);
        store.preview("colosseum://well/librivox");
        store.install("colosseum://well/librivox");
        QCOMPARE(previewFailure.size(), 1);
        QCOMPARE(installFailure.size(), 1);
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto saved = QJsonDocument::fromJson(file.readAll()).object();
        QCOMPARE(saved.value("extensions").toArray(), QJsonArray::fromVariantList(expected));
        QCOMPARE(saved.value("defaultsVersion").toInt(), 26);
        file.close();
        ExtensionsStore restarted(nullptr);
        QCOMPARE(QJsonArray::fromVariantList(restarted.installed()), QJsonArray::fromVariantList(expected));
        QVERIFY(!restarted.tankorentAbbSelected());
    }
    void cleanup() { wipeIndex(); }

    void tankorent_requires_explicit_installation()
    {
        ExtensionsStore store(nullptr);
        QVERIFY(!store.isInstalled(QStringLiteral("colosseum.well.indexers")));
        QVERIFY(!store.tankorentMangaEnabled());
        QSignalSpy retired(&store, &ExtensionsStore::installFailed);
        store.install(QStringLiteral("colosseum://well/nyaa"));
        QCOMPARE(retired.count(), 1);
        QVERIFY(!store.isInstalled(QStringLiteral("colosseum.well.nyaa")));
        ExtensionsStore reopened(nullptr);
        QVERIFY(!reopened.isInstalled(QStringLiteral("colosseum.well.indexers")));
    }

    void migrate_getcomics_data()
    {
        QTest::addColumn<bool>("enabled");
        QTest::newRow("enabled") << true;
        QTest::newRow("disabled") << false;
    }

    void migrate_getcomics()
    {
        QFETCH(bool, enabled);
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/extensions";
        QVERIFY(QDir().mkpath(dir));
        QFile file(dir + "/installed.json");
        QVERIFY(file.open(QIODevice::WriteOnly));
        const QString legacy = "colosseum.well.getcomics.issues";
        const QJsonObject gc{{"id", legacy}, {"transportUrl", "colosseum://well/getcomics.issues"},
            {"enabled", enabled}, {"manifest", QJsonObject{{"id", legacy}}}};
        const QJsonObject addon{{"id", "colosseum.well.indexers"}, {"enabled", true},
            {"transportUrl", "https://example.test/manifest.json"},
            {"manifest", QJsonObject{{"id", "colosseum.well.indexers"}}}};
        QVERIFY(file.write(QJsonDocument(QJsonObject{{"defaultsVersion", 23},
            {"tankorentAbbSelected", true}, {"extensions", QJsonArray{gc, addon}}}).toJson()) > 0);
        file.close();
        ExtensionsStore store(nullptr);
        QVERIFY(!store.isInstalled(legacy));
        QVERIFY(store.tankorentAbbEnabled());
        QCOMPARE(store.tankorentGetComicsEnabled(), enabled);
        QVERIFY(store.setTankorentGetComicsSelected(!enabled));
        ExtensionsStore restarted(nullptr);
        QCOMPARE(restarted.tankorentGetComicsEnabled(), !enabled);
        QVERIFY(restarted.tankorentAbbEnabled());
    }

    void migrate_libgen_data()
    {
        QTest::addColumn<bool>("enabled");
        QTest::newRow("enabled") << true;
        QTest::newRow("disabled") << false;
    }

    // LibGen's own row folds into Tankorent (generation 25), carrying its switch.
    void migrate_libgen()
    {
        QFETCH(bool, enabled);
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/extensions";
        QVERIFY(QDir().mkpath(dir));
        QFile file(dir + "/installed.json");
        QVERIFY(file.open(QIODevice::WriteOnly));
        const QString legacy = "colosseum.well.libgen";
        const QJsonObject lg{{"id", legacy}, {"transportUrl", "colosseum://well/libgen"},
            {"enabled", enabled}, {"manifest", QJsonObject{{"id", legacy}}}};
        const QJsonObject addon{{"id", "colosseum.well.indexers"}, {"enabled", true},
            {"transportUrl", "https://example.test/manifest.json"},
            {"manifest", QJsonObject{{"id", "colosseum.well.indexers"}}}};
        QVERIFY(file.write(QJsonDocument(QJsonObject{{"defaultsVersion", 24},
            {"tankorentGetComicsSelected", false}, {"extensions", QJsonArray{lg, addon}}}).toJson()) > 0);
        file.close();
        ExtensionsStore store(nullptr);
        QVERIFY(!store.isInstalled(legacy));
        QCOMPARE(store.tankorentLibgenEnabled(), enabled);
        // An earlier generation's choice is not re-read from a missing row.
        QVERIFY(!store.tankorentGetComicsSelected());
        QVERIFY(store.setTankorentLibgenSelected(!enabled));
        ExtensionsStore restarted(nullptr);
        QCOMPARE(restarted.tankorentLibgenEnabled(), !enabled);
        // The old address no longer installs a separate LibGen.
        restarted.install("colosseum://well/libgen");
        QVERIFY(!restarted.isInstalled(legacy));
    }

    void defaults_upgrade_does_not_reinstall_tankorent()
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        { ExtensionsStore seeded(nullptr); seeded.remove(QStringLiteral("colosseum.well.indexers")); }
        QFile input(path);
        QVERIFY(input.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(input.readAll()).object();
        input.close();
        root.insert(QStringLiteral("defaultsVersion"), 1);
        QFile output(path);
        QVERIFY(output.open(QIODevice::WriteOnly | QIODevice::Truncate));
        output.write(QJsonDocument(root).toJson());
        output.close();
        ExtensionsStore migrated(nullptr);
        QVERIFY(!migrated.isInstalled(QStringLiteral("colosseum.well.indexers")));
    }

    void rebrand_preserves_disabled_sources_and_order()
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        const QStringList ids{"colosseum.well.tankoyomi-comics", "colosseum.well.indexers",
                              "colosseum.well.tankoyomi"};
        const QStringList oldNames{"Tankoyomi Comics", "Tankorent", "Tankoyomi"};
        const QStringList names{"Mosaic", "Portus", "Folio"};
        QJsonArray rows;
        for (int i = 0; i < ids.size(); ++i) {
            auto row = legacyMangaWell(ids.at(i), QStringLiteral("https://example.org/%1/manifest.json").arg(i));
            row.insert("enabled", false);
            auto manifest = row.value("manifest").toObject();
            manifest.insert("name", oldNames.at(i));
            manifest.insert("logo", "https://example.org/obsolete.png");
            manifest.insert("description", oldNames.at(i) + " sources");
            row.insert("manifest", manifest);
            rows.append(row);
        }
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile out(path);
        QVERIFY(out.open(QIODevice::WriteOnly | QIODevice::Truncate));
        out.write(QJsonDocument(QJsonObject{{"defaultsVersion", 25}, {"extensions", rows},
                                            {"tankorentNyaaSelected", false}}).toJson());
        out.close();

        for (int pass = 0; pass < 2; ++pass) {
            ExtensionsStore store(nullptr);
            const QVariantList installed = store.installed();
            QCOMPARE(installed.size(), ids.size());
            QVERIFY(!store.tankorentNyaaSelected());
            for (int i = 0; i < ids.size(); ++i) {
                const auto row = installed.at(i).toMap();
                QCOMPARE(row.value("id").toString(), ids.at(i));
                QCOMPARE(row.value("enabled").toBool(), false);
                QCOMPARE(row.value("transportUrl").toString(), rows.at(i).toObject().value("transportUrl").toString());
                const auto manifest = row.value("manifest").toMap();
                QCOMPARE(manifest.value("name").toString(), names.at(i));
                QCOMPARE(manifest.value("description").toString(), names.at(i) + " sources");
                QVERIFY(!manifest.contains("logo"));
            }
        }
    }

    void explicit_tankorent_install_survives_restart()
    {
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        fixture.setBody(QByteArrayLiteral(
            "{\"id\":\"colosseum.well.indexers\",\"name\":\"Tankorent\","
            "\"resources\":[\"stream\"],\"types\":[\"comic\",\"book\",\"audiobook\"]}"));
        QNetworkAccessManager nam;
        const QString url = fixture.configuredUrl(QStringLiteral("/manifest.json"));
        {
            ExtensionsStore store(&nam);
            QVERIFY(!store.isInstalled(QStringLiteral("colosseum.well.indexers")));
            QSignalSpy installed(&store, &ExtensionsStore::installFinished);
            store.install(url);
            QTRY_COMPARE(installed.count(), 1);
            QCOMPARE(installed.first().at(1).toString(), QStringLiteral("Portus"));
            QVERIFY(store.tankorentMangaEnabled());
            QVERIFY(findById(store.installed(), QStringLiteral("colosseum.well.indexers"))
                        .value(QStringLiteral("enabled")).toBool());
            QVERIFY(store.setTankorentNyaaSelected(false));
            QVERIFY(!store.tankorentMangaEnabled());
        }
        ExtensionsStore reopened(nullptr);
        const auto row = findById(reopened.installed(), QStringLiteral("colosseum.well.indexers"));
        QCOMPARE(row.value(QStringLiteral("transportUrl")).toString(), url);
        QVERIFY(row.value(QStringLiteral("enabled")).toBool());
        QCOMPARE(row.value(QStringLiteral("manifest")).toMap().value(QStringLiteral("types")).toStringList(),
                 QStringList({"comic", "book", "audiobook", "manga"}));
        QVERIFY(!reopened.tankorentMangaEnabled());
        QVERIFY(reopened.setTankorentNyaaSelected(true));
        QVERIFY(reopened.tankorentMangaEnabled());
        reopened.setEnabled(QStringLiteral("colosseum.well.indexers"), false);
        QVERIFY(!reopened.tankorentMangaEnabled());
    }

    // A fresh profile seeds core catalogues enabled, but every removable acquisition/playback well disabled.
    void fresh_profile_requires_consent_for_removable_wells()
    {
        ExtensionsStore store(nullptr);
        const QVariantList items = store.installed();
        QVERIFY(!items.isEmpty());

        int wells = 0, coreCatalogues = 0;
        for (const QVariant& v : items) {
            const QVariantMap e = v.toMap();
            const QString id = e.value(QStringLiteral("id")).toString();
            if (e.value(QStringLiteral("core")).toBool()) {
                ++coreCatalogues;
                QVERIFY2(e.value(QStringLiteral("enabled")).toBool(),
                         qPrintable(QStringLiteral("core catalogue seeded disabled: ") + id));
            }
            if (isRemovableWell(e)) {
                ++wells;
                QVERIFY2(!e.value(QStringLiteral("enabled")).toBool(),
                         qPrintable(QStringLiteral("removable acquisition/playback well seeded ENABLED (no consent): ") + id));
            }
        }
        QVERIFY2(coreCatalogues >= 1, "expected at least one core catalogue in the seed");
        QVERIFY2(wells >= 1, "expected at least one removable acquisition/playback well in the seed");
    }

    void dexter_tribute_is_enabled_on_new_and_existing_profiles()
    {
        const QString id = QStringLiteral("com.colosseum.universe.dexter");
        const auto dexter = [&id](const ExtensionsStore& store) {
            for (const QVariant& row : store.installed()) {
                const auto entry = row.toMap();
                if (entry.value(QStringLiteral("id")).toString() == id)
                    return entry;
            }
            return QVariantMap{};
        };
        {
            const ExtensionsStore fresh(nullptr);
            const auto row = dexter(fresh);
            QVERIFY(row.value(QStringLiteral("enabled")).toBool());
            QCOMPARE(row.value(QStringLiteral("manifest")).toMap().value(QStringLiteral("name")).toString(),
                     QStringLiteral("Dexter"));
        }

        QFile index(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                    + QStringLiteral("/extensions/installed.json"));
        QVERIFY(index.open(QIODevice::ReadOnly));
        auto profile = QJsonDocument::fromJson(index.readAll()).object();
        index.close();
        auto rows = profile.value(QStringLiteral("extensions")).toArray();
        for (int i = 0; i < rows.size(); ++i) {
            if (rows.at(i).toObject().value(QStringLiteral("id")).toString() == id) {
                rows.removeAt(i);
                break;
            }
        }
        profile.insert(QStringLiteral("extensions"), rows);
        profile.insert(QStringLiteral("defaultsVersion"), 19);
        QVERIFY(index.open(QIODevice::WriteOnly | QIODevice::Truncate));
        index.write(QJsonDocument(profile).toJson());
        index.close();
        const ExtensionsStore upgraded(nullptr);
        QVERIFY(dexter(upgraded).value(QStringLiteral("enabled")).toBool());
    }

    // Derivation is by resources + core, NOT string-matching: non-core capabilities that do not provide
    // streams (catalog / meta / subtitles / universe) must stay enabled.
    void non_fetching_capabilities_stay_enabled()
    {
        ExtensionsStore store(nullptr);
        for (const QVariant& v : store.installed()) {
            const QVariantMap e = v.toMap();
            if (e.value(QStringLiteral("core")).toBool()) continue;
            if (providesStream(e)) continue;   // a well — covered above
            const QString id = e.value(QStringLiteral("id")).toString();
            QVERIFY2(e.value(QStringLiteral("enabled")).toBool(),
                     qPrintable(QStringLiteral("non-well capability wrongly disabled by the consent gate: ") + id));
        }
    }

    // Consent is real: enabling a seeded-disabled well is honored.
    void enabling_a_well_is_honored()
    {
        ExtensionsStore store(nullptr);
        QString wellId;
        for (const QVariant& v : store.installed()) {
            const QVariantMap e = v.toMap();
            if (isRemovableWell(e) && !e.value(QStringLiteral("enabled")).toBool()) {
                wellId = e.value(QStringLiteral("id")).toString();
                break;
            }
        }
        QVERIFY2(!wellId.isEmpty(), "expected a seeded-disabled removable well");
        store.setEnabled(wellId, true);
        QVERIFY2(findById(store.installed(), wellId).value(QStringLiteral("enabled")).toBool(),
                 "setEnabled(well, true) was not honored");
    }

    // Existing profile (Preflight #6 hardening): a user's explicit enable of a seeded-disabled well
    // SURVIVES store reconstruction — the new fresh-install default never rewrites a persisted choice
    // (no defaults-version bump, and an existing profile is not re-seeded).
    void enabled_choice_survives_store_reconstruction()
    {
        QString wellId;
        {
            ExtensionsStore store(nullptr);            // fresh profile (init() wiped the index)
            for (const QVariant& v : store.installed()) {
                const QVariantMap e = v.toMap();
                if (isRemovableWell(e) && !e.value(QStringLiteral("enabled")).toBool()) {
                    wellId = e.value(QStringLiteral("id")).toString();
                    break;
                }
            }
            QVERIFY(!wellId.isEmpty());
            store.setEnabled(wellId, true);            // persists the choice to installed.json
        }
        ExtensionsStore reopened(nullptr);             // reconstruct WITHOUT wiping — an existing profile
        QVERIFY2(findById(reopened.installed(), wellId).value(QStringLiteral("enabled")).toBool(),
                 "a persisted enable choice was reset on store reconstruction");
    }

    void optional_essentials_require_explicit_install_data()
    {
        QTest::addColumn<QString>("id");
        QTest::newRow("torrentio") << QStringLiteral("com.stremio.torrentio.addon");
        QTest::newRow("tankoyomi") << QStringLiteral("colosseum.well.tankoyomi");
        QTest::newRow("opensubtitles") << QStringLiteral("org.stremio.opensubtitlesv3");
        QTest::newRow("nyaa") << QStringLiteral("colosseum.well.nyaa");
        QTest::newRow("libgen") << QStringLiteral("colosseum.well.libgen");
    }

    void optional_essentials_require_explicit_install()
    {
        QFETCH(QString, id);
        ExtensionsStore store(nullptr);
        QVERIFY(!store.isInstalled(id));
        QVERIFY(!ExtensionsStore(nullptr).isInstalled(id));
    }

    void existing_theatre_choices_do_not_become_fresh_profile_defaults()
    {
        const QString torrentioId = QStringLiteral("com.stremio.torrentio.addon");
        const QString subtitleId = QStringLiteral("org.stremio.opensubtitlesv3");
        auto torrentio = theatreFixture(QStringLiteral("https://torrentio.strem.fun/manifest.json"), torrentioId);
        torrentio.insert(QStringLiteral("enabled"), false);
        const auto subtitles = theatreFixture(
            QStringLiteral("https://opensubtitles-v3.strem.io/manifest.json"), subtitleId);
        const QJsonArray rows{QJsonObject::fromVariantMap(torrentio), QJsonObject::fromVariantMap(subtitles)};
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        QVERIFY(QDir().mkpath(QFileInfo(path).absolutePath()));
        QFile index(path);
        QVERIFY(index.open(QIODevice::WriteOnly | QIODevice::Truncate));
        const QJsonObject oldIndex{
            {QStringLiteral("defaultsVersion"), 21},
            {QStringLiteral("extensions"), rows},
            {QStringLiteral("theatreDefaults"), rows}};
        QVERIFY(index.write(QJsonDocument(oldIndex).toJson()) > 0);
        index.close();

        QTemporaryDir profiles;
        QVERIFY(profiles.isValid());
        const QString existing = profiles.filePath(QStringLiteral("existing/extensions.json"));
        const QString fresh = profiles.filePath(QStringLiteral("fresh/extensions.json"));
        ExtensionsStore store(nullptr);
        QVERIFY(activateProfile(&store, QStringLiteral("existing"), existing));
        QCOMPARE(store.installed(), rows.toVariantList());
        QVERIFY(activateProfile(&store, QStringLiteral("fresh"), fresh));
        QVERIFY(!store.isInstalled(torrentioId));
        QVERIFY(!store.isInstalled(subtitleId));
        QVERIFY(activateProfile(&store, QStringLiteral("existing"), existing));
        QCOMPARE(store.installed(), rows.toVariantList());
    }

    void legacy_weebcentral_well_migrates_in_place_to_tankoyomi()
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        constexpr int originalIndex = 1;
        { ExtensionsStore seeded(nullptr); }

        QFile in(path);
        QVERIFY(in.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(in.readAll()).object();
        in.close();
        QJsonArray rows = root.value(QStringLiteral("extensions")).toArray();
        rows.insert(originalIndex, legacyMangaWell(
            QStringLiteral("colosseum.well.weebcentral.pages"), QStringLiteral("colosseum://well/weebcentral.pages")));
        root.insert(QStringLiteral("defaultsVersion"), 11);
        root.insert(QStringLiteral("extensions"), rows);
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile out(path);
        QVERIFY(out.open(QIODevice::WriteOnly | QIODevice::Truncate));
        out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        out.close();

        ExtensionsStore migrated(nullptr);
        const QVariantList after = migrated.installed();
        QCOMPARE(after.at(originalIndex).toMap().value(QStringLiteral("id")).toString(),
                 QStringLiteral("colosseum.well.tankoyomi"));

        QVERIFY(after.at(originalIndex).toMap().value(QStringLiteral("enabled")).toBool());
        QVERIFY(findById(after, QStringLiteral("colosseum.well.weebcentral.pages")).isEmpty());
        const QVariantMap tankoyomi = findById(after, QStringLiteral("colosseum.well.tankoyomi"));
        QVERIFY(!tankoyomi.isEmpty());
        QCOMPARE(tankoyomi.value(QStringLiteral("transportUrl")).toString(),
                 QStringLiteral("https://colosseum-tankoyomi.colosseum-watchparty-relay.workers.dev/manifest.json"));
        QCOMPARE(tankoyomi.value(QStringLiteral("manifest")).toMap()
                     .value(QStringLiteral("name")).toString(),
                 QStringLiteral("Folio"));
    }

    void existing_tankoyomi_row_refreshes_configuration_metadata()
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        constexpr int originalIndex = 1;
        { ExtensionsStore seeded(nullptr); }

        QFile in(path);
        QVERIFY(in.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(in.readAll()).object();
        in.close();
        QJsonArray rows = root.value(QStringLiteral("extensions")).toArray();
        rows.insert(originalIndex, legacyMangaWell(
            QStringLiteral("colosseum.well.tankoyomi"), QStringLiteral("colosseum://well/tankoyomi")));
        QStringList originalOrder;
        for (const QJsonValue &value : rows)
            originalOrder.append(value.toObject().value(QStringLiteral("id")).toString());
        root.insert(QStringLiteral("defaultsVersion"), 12);
        root.insert(QStringLiteral("extensions"), rows);
        QFile out(path);
        QVERIFY(out.open(QIODevice::WriteOnly | QIODevice::Truncate));
        out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        out.close();

        ExtensionsStore migrated(nullptr);
        const QVariantList after = migrated.installed();
        QCOMPARE(after.size(), originalOrder.size());
        for (int i = 0; i < after.size(); ++i) {
            QCOMPARE(after.at(i).toMap().value(QStringLiteral("id")).toString(), originalOrder.at(i));
        }

        const QVariantMap tankoyomi = after.at(originalIndex).toMap();
        QCOMPARE(tankoyomi.value(QStringLiteral("id")).toString(),
                 QStringLiteral("colosseum.well.tankoyomi"));
        QVERIFY(tankoyomi.value(QStringLiteral("enabled")).toBool());
        QVERIFY(tankoyomi.value(QStringLiteral("manifest")).toMap()
                    .value(QStringLiteral("behaviorHints")).toMap()
                    .value(QStringLiteral("configurable")).toBool());

        QFile verify(path);
        QVERIFY(verify.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(verify.readAll()).object()
                     .value(QStringLiteral("defaultsVersion")).toInt(), 26);
    }

    void generation_14_worker_migration_preserves_tankoyomi_user_state()
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        constexpr int tankoyomiIndex = 1;
        { ExtensionsStore seeded(nullptr); }

        QFile in(path);
        QVERIFY(in.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(in.readAll()).object();
        in.close();
        QJsonArray rows = root.value(QStringLiteral("extensions")).toArray();
        QJsonObject tankoyomi = legacyMangaWell(
            QStringLiteral("colosseum.well.tankoyomi"), QStringLiteral("colosseum://well/tankoyomi"));
        tankoyomi.insert(QStringLiteral("installedAt"), qint64(1700000001));
        rows.insert(tankoyomiIndex, tankoyomi);

        // Generation 14 profiles stored the external add-on in the same ordered index.
        const QString customUrl = QStringLiteral("https://custom.example/addon/manifest.json");
        const QVariantMap custom = theatreFixture(customUrl, QStringLiteral("fixture.custom.external"));
        rows.append(QJsonObject::fromVariantMap(custom));

        QStringList expectedOrder;
        for (const QJsonValue &value : rows)
            expectedOrder.append(value.toObject().value(QStringLiteral("id")).toString());
        root.insert(QStringLiteral("defaultsVersion"), 14);
        root.insert(QStringLiteral("extensions"), rows);
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile out(path);
        QVERIFY(out.open(QIODevice::WriteOnly | QIODevice::Truncate));
        out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        out.close();

        ExtensionsStore migrated(nullptr);
        const QVariantList after = migrated.installed();
        QStringList actualOrder;
        for (const QVariant &value : after)
            actualOrder.append(value.toMap().value(QStringLiteral("id")).toString());
        QCOMPARE(actualOrder, expectedOrder);

        const QVariantMap migratedTankoyomi = after.at(tankoyomiIndex).toMap();
        QCOMPARE(migratedTankoyomi.value(QStringLiteral("id")).toString(),
                 QStringLiteral("colosseum.well.tankoyomi"));
        QCOMPARE(migratedTankoyomi.value(QStringLiteral("transportUrl")).toString(),
                 QStringLiteral("https://colosseum-tankoyomi.colosseum-watchparty-relay.workers.dev/manifest.json"));
        QCOMPARE(migratedTankoyomi.value(QStringLiteral("enabled")).toBool(), true);
        QCOMPARE(migratedTankoyomi.value(QStringLiteral("installedAt")).toLongLong(), qint64(1700000001));

        const QVariantMap migratedCustom = findById(after, QStringLiteral("fixture.custom.external"));
        QVERIFY(!migratedCustom.isEmpty());
        QCOMPARE(migratedCustom.value(QStringLiteral("transportUrl")).toString(), customUrl);
        QCOMPARE(migratedCustom.value(QStringLiteral("enabled")).toBool(), true);
        QCOMPARE(migratedCustom.value(QStringLiteral("installedAt")).toLongLong(), qint64(1));

        QFile verify(path);
        QVERIFY(verify.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(verify.readAll()).object()
                     .value(QStringLiteral("defaultsVersion")).toInt(), 26);
    }

    void generation_14_custom_tankoyomi_url_is_not_overwritten()
    {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        constexpr int tankoyomiIndex = 1;
        { ExtensionsStore seeded(nullptr); }

        QFile in(path);
        QVERIFY(in.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(in.readAll()).object();
        in.close();
        QJsonArray rows = root.value(QStringLiteral("extensions")).toArray();
        const QString customUrl = QStringLiteral("https://reader.example/my-tankoyomi/manifest.json");
        QJsonObject tankoyomi = legacyMangaWell(QStringLiteral("colosseum.well.tankoyomi"), customUrl);
        tankoyomi.insert(QStringLiteral("enabled"), false);
        tankoyomi.insert(QStringLiteral("installedAt"), qint64(1700000002));
        rows.insert(tankoyomiIndex, tankoyomi);
        root.insert(QStringLiteral("defaultsVersion"), 14);
        root.insert(QStringLiteral("extensions"), rows);
        QFile out(path);
        QVERIFY(out.open(QIODevice::WriteOnly | QIODevice::Truncate));
        out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        out.close();

        ExtensionsStore migrated(nullptr);
        const QVariantMap after = findById(migrated.installed(), QStringLiteral("colosseum.well.tankoyomi"));
        QVERIFY(!after.isEmpty());
        QCOMPARE(after.value(QStringLiteral("transportUrl")).toString(), customUrl);
        QCOMPARE(after.value(QStringLiteral("enabled")).toBool(), false);
        QCOMPARE(after.value(QStringLiteral("installedAt")).toLongLong(), qint64(1700000002));
        QCOMPARE(migrated.installed().at(tankoyomiIndex).toMap()
                     .value(QStringLiteral("id")).toString(),
                 QStringLiteral("colosseum.well.tankoyomi"));
    }

    void generation_15_tankorent_worker_migration_data()
    {
        QTest::addColumn<QString>("oldUrl");
        QTest::addColumn<bool>("enabled");
        for (bool enabled : {false, true}) {
            QTest::newRow(enabled ? "builtin-enabled" : "builtin-disabled")
                << QStringLiteral("colosseum://well/indexers") << enabled;
            QTest::newRow(enabled ? "custom-enabled" : "custom-disabled")
                << QStringLiteral("https://custom.example/tankorent/manifest.json") << enabled;
        }
    }

    void generation_15_tankorent_worker_migration()
    {
        QFETCH(QString, oldUrl);
        QFETCH(bool, enabled);
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        { ExtensionsStore seeded(nullptr); }
        QFile input(path);
        QVERIFY(input.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(input.readAll()).object();
        input.close();
        QJsonArray rows = root.value(QStringLiteral("extensions")).toArray();
        // Model the old installed row independently of today's opt-in defaults.
        QJsonObject row{
            {QStringLiteral("id"), QStringLiteral("colosseum.well.indexers")},
            {QStringLiteral("core"), false},
            {QStringLiteral("manifest"), QJsonObject{
                {QStringLiteral("id"), QStringLiteral("colosseum.well.indexers")},
                {QStringLiteral("name"), QStringLiteral("Tankorent")}}}};
        row.insert(QStringLiteral("transportUrl"), oldUrl);
        row.insert(QStringLiteral("enabled"), enabled);
        row.insert(QStringLiteral("installedAt"), qint64(1700000016));
        rows.insert(1, row);
        root.insert(QStringLiteral("extensions"), rows);
        root.insert(QStringLiteral("defaultsVersion"), 15);
        QFile output(path);
        QVERIFY(output.open(QIODevice::WriteOnly | QIODevice::Truncate));
        output.write(QJsonDocument(root).toJson());
        output.close();

        ExtensionsStore migrated(nullptr);
        const auto after = migrated.installed();
        QCOMPARE(after.size(), rows.size());
        for (int i = 0; i < rows.size(); ++i)
            QCOMPARE(after.at(i).toMap().value(QStringLiteral("id")).toString(),
                     rows.at(i).toObject().value(QStringLiteral("id")).toString());
        const auto actual = after.at(1).toMap();
        QCOMPARE(actual.value(QStringLiteral("transportUrl")).toString(),
                 oldUrl.startsWith(QLatin1String("colosseum:"))
                     ? QStringLiteral("https://colosseum-tankorent.colosseum-watchparty-relay.workers.dev/manifest.json")
                     : oldUrl);
        QCOMPARE(actual.value(QStringLiteral("enabled")).toBool(), enabled);
        QCOMPARE(actual.value(QStringLiteral("installedAt")).toLongLong(), qint64(1700000016));
        QVERIFY(!migrated.tankorentNyaaSelected());
        QVERIFY(!migrated.tankorentMangaEnabled());
    }

    void generation_16_17_18_nyaa_native_migration_data()
    {
        QTest::addColumn<int>("generation");
        QTest::addColumn<QString>("oldUrl");
        QTest::addColumn<bool>("enabled");
        for (int generation : {16, 17, 18}) {
            for (bool enabled : {false, true}) {
                const QString suffix = enabled ? QStringLiteral("enabled") : QStringLiteral("disabled");
                const QByteArray generationName = QByteArray("g") + QByteArray::number(generation);
                const QByteArray nativeRow = QByteArray(generationName) + "-builtin-native-" + suffix.toLatin1();
                const QByteArray workerRow = QByteArray(generationName) + "-builtin-worker-" + suffix.toLatin1();
                const QByteArray renderRow = QByteArray(generationName) + "-builtin-render-" + suffix.toLatin1();
                const QByteArray customRow = QByteArray(generationName) + "-custom-" + suffix.toLatin1();
                QTest::newRow(nativeRow.constData())
                    << generation << QStringLiteral("colosseum://well/nyaa") << enabled;
                QTest::newRow(workerRow.constData())
                    << generation
                    << QStringLiteral("https://colosseum-nyaa.colosseum-watchparty-relay.workers.dev/manifest.json")
                    << enabled;
                QTest::newRow(renderRow.constData())
                    << generation
                    << QStringLiteral("https://colosseum-nyaa-metadata.onrender.com/manifest.json")
                    << enabled;
                QTest::newRow(customRow.constData())
                    << generation << QStringLiteral("https://custom.example/nyaa/manifest.json") << enabled;
            }
        }
    }

    void generation_16_17_18_nyaa_native_migration()
    {
        QFETCH(int, generation);
        QFETCH(QString, oldUrl);
        QFETCH(bool, enabled);
        const QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
            + QStringLiteral("/extensions/installed.json");
        { ExtensionsStore seeded(nullptr); }
        QFile input(path);
        QVERIFY(input.open(QIODevice::ReadOnly));
        QJsonObject root = QJsonDocument::fromJson(input.readAll()).object();
        input.close();
        QJsonArray rows = root.value(QStringLiteral("extensions")).toArray();
        QJsonObject row = legacyMangaWell(QStringLiteral("colosseum.well.nyaa"), oldUrl);
        row.insert(QStringLiteral("enabled"), enabled);
        row.insert(QStringLiteral("installedAt"), qint64(1700000017));
        rows.insert(1, row);
        root.insert(QStringLiteral("extensions"), rows);
        root.insert(QStringLiteral("defaultsVersion"), generation);
        QFile output(path);
        QVERIFY(output.open(QIODevice::WriteOnly | QIODevice::Truncate));
        output.write(QJsonDocument(root).toJson());
        output.close();

        ExtensionsStore migrated(nullptr);
        const auto after = migrated.installed();
        rows.removeAt(1);
        QCOMPARE(after.size(), rows.size());
        for (int i = 0; i < rows.size(); ++i)
            QCOMPARE(after.at(i).toMap().value(QStringLiteral("id")).toString(),
                     rows.at(i).toObject().value(QStringLiteral("id")).toString());
        QCOMPARE(migrated.property("tankorentNyaaSelected"), QVariant(enabled));
        QCOMPARE(migrated.property("tankorentMangaEnabled"), QVariant(false));

        QFile migratedIndex(path);
        QVERIFY(migratedIndex.open(QIODevice::ReadOnly));
        const QJsonObject migratedRoot = QJsonDocument::fromJson(migratedIndex.readAll()).object();
        QCOMPARE(migratedRoot.value(QStringLiteral("tankorentNyaaSelected")).toBool(), enabled);
    }

    void configured_manifest_urls_keep_query_before_manifest_suffix()
    {
        ExtensionsStore store(nullptr);
        QCOMPARE(store.normalizeUrl(QStringLiteral("https://example.test/user-state?token=fixture")),
                 QStringLiteral("https://example.test/user-state/manifest.json?token=fixture"));
        QCOMPARE(store.normalizeUrl(QStringLiteral("https://example.test/user-state/manifest.json?token=fixture")),
                 QStringLiteral("https://example.test/user-state/manifest.json?token=fixture"));
        QCOMPARE(store.normalizeUrl(QStringLiteral("https://example.test/user-state#fragment")),
                 QStringLiteral("https://example.test/user-state/manifest.json#fragment"));
        QCOMPARE(store.normalizeUrl(QStringLiteral("colosseum://house/source")),
                 QStringLiteral("colosseum://house/source"));
    }

    // Task 3: a configured Stremio instance is its normalized transport URL,
    // not its manifest id. Reverting finishInstall to id replacement must make
    // this fail by leaving one configured row instead of two.
    void configured_instances_with_same_manifest_id_survive_independently()
    {
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QSignalSpy finished(&store, &ExtensionsStore::installFinished);

        const QString first = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Configured/manifest.json?Token=Alpha")));
        const QString second = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Configured/manifest.json?Token=Beta")));
        QVERIFY(first != second);

        store.install(first);
        QTRY_COMPARE(finished.count(), 1);
        store.install(second);
        QTRY_COMPARE(finished.count(), 2);

        int matchingRows = 0;
        for (const QVariant &value : store.installed()) {
            const QVariantMap row = value.toMap();
            if (row.value(QStringLiteral("id")).toString()
                == QStringLiteral("fixture.same-manifest")) {
                ++matchingRows;
            }
        }
        QCOMPARE(matchingRows, 2);
    }

    // Task 3: the first real profile receives the recoverable legacy Theatre
    // portion once. A later profile receives only house defaults, and changing
    // back restores the original profile-local configured instance.
    void legacy_theatre_configuration_migrates_once_to_its_active_profile()
    {
        QTemporaryDir profiles;
        QVERIFY(profiles.isValid());
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QSignalSpy finished(&store, &ExtensionsStore::installFinished);
        const QString privateInstance = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Private/manifest.json?UserToken=Alpha")));

        store.install(privateInstance);
        QTRY_COMPARE(finished.count(), 1);
        QVERIFY(!findById(store.installed(), QStringLiteral("fixture.same-manifest")).isEmpty());

        const QString profileA = profiles.filePath(QStringLiteral("a/extensions.json"));
        const QString profileB = profiles.filePath(QStringLiteral("b/extensions.json"));
        QVERIFY2(activateProfile(&store, QStringLiteral("profile-a"), profileA),
                 "profile-scoped Theatre activation is missing");
        QVERIFY(!findById(store.installed(), QStringLiteral("fixture.same-manifest")).isEmpty());

        QVERIFY(activateProfile(&store, QStringLiteral("profile-b"), profileB));
        QVERIFY(findById(store.installed(), QStringLiteral("fixture.same-manifest")).isEmpty());

        QVERIFY(activateProfile(&store, QStringLiteral("profile-a"), profileA));
        QVERIFY(!findById(store.installed(), QStringLiteral("fixture.same-manifest")).isEmpty());
    }

    // Task 3: extensions sharing a manifest id are different configured
    // instances. The action must remove the requested transport URL only;
    // swapping back to id-based removal removes the wrong/all instance.
    void configured_instance_removal_targets_its_transport_url()
    {
        QTemporaryDir profiles;
        QVERIFY(profiles.isValid());
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QSignalSpy finished(&store, &ExtensionsStore::installFinished);
        QVERIFY(activateProfile(&store, QStringLiteral("profile-a"),
                                profiles.filePath(QStringLiteral("a/extensions.json"))));
        const QString first = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Remove/manifest.json?Mode=First")));
        const QString second = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Remove/manifest.json?Mode=Second")));

        store.install(first);
        QTRY_COMPARE(finished.count(), 1);
        store.install(second);
        QTRY_COMPARE(finished.count(), 2);

        QVERIFY2(QMetaObject::invokeMethod(&store, "removeInstance",
                                            Q_ARG(QString, first)),
                 "exact configured-instance removal is missing");
        QVERIFY(findByTransportUrl(store.installed(), first).isEmpty());
        QVERIFY(!findByTransportUrl(store.installed(), second).isEmpty());
    }

    // Task 3: reorder has the same identity boundary as removal. A move by
    // manifest id cannot select one configured URL when both share that id.
    void configured_instance_reorder_targets_its_transport_url()
    {
        QTemporaryDir profiles;
        QVERIFY(profiles.isValid());
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QSignalSpy finished(&store, &ExtensionsStore::installFinished);
        QVERIFY(activateProfile(&store, QStringLiteral("profile-a"),
                                profiles.filePath(QStringLiteral("a/extensions.json"))));
        const QString first = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Order/manifest.json?Mode=First")));
        const QString second = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Order/manifest.json?Mode=Second")));

        store.install(first);
        QTRY_COMPARE(finished.count(), 1);
        store.install(second);
        QTRY_COMPARE(finished.count(), 2);
        const int firstIndex = indexOfTransportUrl(store.installed(), first);
        const int secondIndex = indexOfTransportUrl(store.installed(), second);
        QVERIFY(firstIndex >= 0);
        QVERIFY(secondIndex > firstIndex);

        QVERIFY2(QMetaObject::invokeMethod(&store, "moveInstanceTo",
                                            Q_ARG(QString, second),
                                            Q_ARG(int, firstIndex)),
                 "exact configured-instance reorder is missing");
        QCOMPARE(indexOfTransportUrl(store.installed(), second), firstIndex);
        QCOMPARE(indexOfTransportUrl(store.installed(), first), firstIndex + 1);
    }

    // Task 3: a duplicate manifest id must not make the enabled action mutate
    // its sibling configured instance.
    void configured_instance_toggle_targets_its_transport_url()
    {
        QTemporaryDir profiles;
        QVERIFY(profiles.isValid());
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QSignalSpy finished(&store, &ExtensionsStore::installFinished);
        QVERIFY(activateProfile(&store, QStringLiteral("profile-a"),
                                profiles.filePath(QStringLiteral("a/extensions.json"))));
        const QString first = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Toggle/manifest.json?Mode=First")));
        const QString second = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Toggle/manifest.json?Mode=Second")));

        store.install(first);
        QTRY_COMPARE(finished.count(), 1);
        store.install(second);
        QTRY_COMPARE(finished.count(), 2);
        QVERIFY2(QMetaObject::invokeMethod(&store, "setEnabledInstance",
                                            Q_ARG(QString, second), Q_ARG(bool, false)),
                 "exact configured-instance toggle is missing");
        QVERIFY(findByTransportUrl(store.installed(), first).value(QStringLiteral("enabled")).toBool());
        QVERIFY(!findByTransportUrl(store.installed(), second).value(QStringLiteral("enabled")).toBool());
    }
    void profile_theatre_bulk_apply_receipt_follows_durable_commit()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        const QString profileId = QStringLiteral("task3-bulk-profile");
        const QString indexPath = profile.filePath(QStringLiteral("installed.json"));
        const QString transportUrl = QStringLiteral("https://fixture.test/Configured?Case=Alpha");

        ExtensionsStore store(nullptr);
        QVERIFY(activateProfile(&store, profileId, indexPath));
        bool receiptReceived = false;
        bool receiptCommitted = false;
        bool durableAtReceipt = false;
        QVERIFY2(applyTheatreRows(
                     store,
                     QVariantList{theatreFixture(transportUrl)},
                     [&](bool committed, const QString &) {
                         receiptReceived = true;
                         receiptCommitted = committed;
                         ExtensionsStore reopened(nullptr);
                         durableAtReceipt = activateProfile(
                             &reopened, profileId, indexPath)
                             && !findByTransportUrl(reopened.installed(), transportUrl).isEmpty();
                     }),
                 "Task 3 bulk-receipt red: ExtensionsStore has no durable profile apply API.");
        QTRY_VERIFY(receiptReceived);
        QVERIFY(receiptCommitted);
        QVERIFY(durableAtReceipt);
    }
    void failed_profile_theatre_bulk_apply_rolls_back_before_receipt()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        const QString profileId = QStringLiteral("task3-bulk-rollback");
        const QString indexPath = profile.filePath(QStringLiteral("installed.json"));
        const QString originalUrl = QStringLiteral("https://fixture.test/Configured?Case=Original");
        const QString rejectedUrl = QStringLiteral("https://fixture.test/Configured?Case=Rejected");

        ExtensionsStore store(nullptr);
        QVERIFY(activateProfile(&store, profileId, indexPath));
        bool initialReceipt = false;
        QVERIFY(applyTheatreRows(
            store,
            QVariantList{theatreFixture(originalUrl)},
            [&](bool committed, const QString &) { initialReceipt = committed; }));
        QTRY_VERIFY(initialReceipt);

        QVERIFY(QFile::remove(indexPath));
        QVERIFY(QDir().mkpath(indexPath));
        bool receiptReceived = false;
        bool receiptCommitted = true;
        QVERIFY(!applyTheatreRows(
            store,
            QVariantList{theatreFixture(rejectedUrl)},
            [&](bool committed, const QString &) {
                receiptReceived = true;
                receiptCommitted = committed;
            }));
        QTRY_VERIFY(receiptReceived);
        QVERIFY(!receiptCommitted);
        QVERIFY(!findByTransportUrl(store.installed(), originalUrl).isEmpty());
        QVERIFY(findByTransportUrl(store.installed(), rejectedUrl).isEmpty());
    }

    // Task 3: an explicit removal is a local owner mutation only after its
    // profile-local QSaveFile commits. A failed write must retain the row so
    // AccountRuntime cannot relay a removal that Theatre never durably owned.
    void failed_profile_instance_removal_keeps_the_durable_owner_snapshot()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        const QString profileId = QStringLiteral("task3-instance-remove-rollback");
        const QString indexPath = profile.filePath(QStringLiteral("installed.json"));
        const QString transportUrl = QStringLiteral("https://fixture.test/Configured/manifest.json?Case=RemoveRollback");

        ExtensionsStore store(nullptr);
        QVERIFY(activateProfile(&store, profileId, indexPath));
        bool initialReceipt = false;
        QVERIFY(applyTheatreRows(
            store,
            QVariantList{theatreFixture(transportUrl)},
            [&](bool committed, const QString &) { initialReceipt = committed; }));
        QTRY_VERIFY(initialReceipt);
        QSignalSpy changed(&store, &ExtensionsStore::changed);

        QVERIFY(QFile::remove(indexPath));
        QVERIFY(QDir().mkpath(indexPath));
        QVERIFY2(QMetaObject::invokeMethod(&store, "removeInstance",
                                            Q_ARG(QString, transportUrl)),
                 "exact configured-instance removal is missing");

        QVERIFY(!findByTransportUrl(store.installed(), transportUrl).isEmpty());
        QCOMPARE(changed.count(), 0);
    }

    void failed_profile_install_does_not_publish_false_success()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        const QString profileId = QStringLiteral("task3-install-rollback");
        const QString indexPath = profile.filePath(QStringLiteral("installed.json"));
        ExtensionsStore store(&network);
        QVERIFY(activateProfile(&store, profileId, indexPath));
        const QString transportUrl = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Install/manifest.json?Case=Rollback")));
        QVERIFY(QFile::remove(indexPath));
        QVERIFY(QDir().mkpath(indexPath));
        QSignalSpy installed(&store, &ExtensionsStore::installFinished);
        QSignalSpy failed(&store, &ExtensionsStore::installFailed);

        store.install(transportUrl);
        QTRY_COMPARE(failed.count(), 1);
        QCOMPARE(installed.count(), 0);
        QVERIFY(findByTransportUrl(store.installed(), transportUrl).isEmpty());
    }

    // Task 3 red-first contract: provider membership is the managed suffix;
    // omitted rows are explicit removals/order changes, while required local
    // core capability and native/non-Theatre rows remain outside that set.
    void stremio_membership_never_reseeds_core_or_native_rows()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        const QString profileId = QStringLiteral("task3-addon-owner");
        const QString indexPath = profile.filePath(QStringLiteral("installed.json"));
        ExtensionsStore store(nullptr);
        QVERIFY(activateProfile(&store, profileId, indexPath));

        const QVariantMap core = findById(
            store.installed(), QStringLiteral("com.linvo.cinemeta"));
        QVERIFY(!core.isEmpty());
        QVERIFY(core.value(QStringLiteral("core")).toBool());
        const QVariantMap native = findById(
            store.installed(), QStringLiteral("colosseum.catalogue.vault"));
        QVERIFY(!native.isEmpty());

        const QVariantMap a = theatreFixture(
            QStringLiteral("https://remote.test/a/manifest.json"),
            QStringLiteral("fixture.remote.a"));
        const QVariantMap b = theatreFixture(
            QStringLiteral("https://remote.test/b/manifest.json"),
            QStringLiteral("fixture.remote.b"));
        const QVariantMap c = theatreFixture(
            QStringLiteral("https://remote.test/c/manifest.json"),
            QStringLiteral("fixture.remote.c"));
        bool committed = false;
        QVERIFY(applyTheatreRows(
            store, QVariantList{a, b},
            [&](bool ok, const QString &) { committed = ok; }));
        QTRY_VERIFY(committed);
        QCOMPARE(store.stremioRows().size(), 2);
        QCOMPARE(store.stremioRows().at(0).toMap().value(QStringLiteral("id")).toString(),
                 QStringLiteral("fixture.remote.a"));
        QCOMPARE(store.stremioRows().at(1).toMap().value(QStringLiteral("id")).toString(),
                 QStringLiteral("fixture.remote.b"));

        committed = false;
        QVERIFY(applyTheatreRows(
            store, QVariantList{b},
            [&](bool ok, const QString &) { committed = ok; }));
        QTRY_VERIFY(committed);
        QVERIFY(findByTransportUrl(store.installed(),
                                   QStringLiteral("https://remote.test/a/manifest.json"))
                .isEmpty());
        QCOMPARE(store.stremioRows().size(), 1);

        committed = false;
        QVERIFY(applyTheatreRows(
            store, QVariantList{c, b},
            [&](bool ok, const QString &) { committed = ok; }));
        QTRY_VERIFY(committed);
        QCOMPARE(store.stremioRows().at(0).toMap().value(QStringLiteral("id")).toString(),
                 QStringLiteral("fixture.remote.c"));
        QCOMPARE(store.stremioRows().at(1).toMap().value(QStringLiteral("id")).toString(),
                 QStringLiteral("fixture.remote.b"));
        QVERIFY(!findById(store.installed(), QStringLiteral("com.linvo.cinemeta")).isEmpty());
        QVERIFY(!findById(store.installed(), QStringLiteral("colosseum.catalogue.vault")).isEmpty());
        for (const QVariant &value : store.stremioRows())
            QVERIFY(!value.toMap().value(QStringLiteral("core")).toBool());
    }

    // Task 3: a manifest reply is a profile-scoped continuation. A reply that
    // started under A must not publish its configured instance after B owns
    // Theatre, even though both owners use the same native ExtensionsStore.
    void stale_manifest_reply_cannot_publish_into_a_new_profile()
    {
        QTemporaryDir profiles;
        QVERIFY(profiles.isValid());
        ManifestFixture fixture;
        QVERIFY(fixture.listen());
        fixture.holdResponses(true);
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QSignalSpy installed(&store, &ExtensionsStore::installFinished);

        const QString profileA = profiles.filePath(QStringLiteral("a/extensions.json"));
        const QString profileB = profiles.filePath(QStringLiteral("b/extensions.json"));
        const QString instance = store.normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Late/manifest.json?Profile=A")));
        QVERIFY(activateProfile(&store, QStringLiteral("profile-a"), profileA));
        store.install(instance);
        QTRY_COMPARE(fixture.heldRequestCount(), 1);

        QVERIFY(activateProfile(&store, QStringLiteral("profile-b"), profileB));
        fixture.releaseHeldResponses();
        QTest::qWait(40);

        QCOMPARE(installed.count(), 0);
        QVERIFY(findByTransportUrl(store.installed(), instance).isEmpty());
        QVERIFY(activateProfile(&store, QStringLiteral("profile-a"), profileA));
        QVERIFY(findByTransportUrl(store.installed(), instance).isEmpty());
    }

    // Discover's filters read each catalogue's extra `options` (genres, years, languages) and the
    // legacy `genres`. The saved manifest copy used to drop both, so installed addons offered no
    // filter at all (Hemanth, 2026-09-30: The Movie Database's Language with no languages).
    static QByteArray filteredManifest()
    {
        return QByteArrayLiteral(
            "{\"id\":\"fixture.same-manifest\",\"name\":\"Fixture addon\","
            "\"resources\":[\"catalog\"],\"types\":[\"movie\"],"
            "\"catalogs\":[{\"type\":\"movie\",\"id\":\"fx.language\",\"name\":\"Language\","
            "\"extra\":[{\"name\":\"genre\",\"options\":[\"English\",\"French\"],\"optionsLimit\":1},"
            "{\"name\":\"skip\"}],\"genres\":[\"English\",\"French\"]}]}");
    }
    static QVariantMap firstCatalog(const QVariantMap &row)
    {
        return row.value(QStringLiteral("manifest")).toMap()
            .value(QStringLiteral("catalogs")).toList().value(0).toMap();
    }

    void install_keeps_catalogue_filter_options()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        ManifestFixture fixture;
        fixture.setBody(filteredManifest());
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        ExtensionsStore store(&network);
        QVERIFY(activateProfile(&store, QStringLiteral("filters"), profile.filePath(QStringLiteral("installed.json"))));
        const QString transportUrl = store.normalizeUrl(fixture.configuredUrl(QStringLiteral("/Filters/manifest.json")));
        QSignalSpy installed(&store, &ExtensionsStore::installFinished);
        store.install(transportUrl);
        QTRY_COMPARE(installed.count(), 1);

        const QVariantMap cat = firstCatalog(findByTransportUrl(store.installed(), transportUrl));
        const QVariantMap genre = cat.value(QStringLiteral("extra")).toList().value(0).toMap();
        QCOMPARE(genre.value(QStringLiteral("name")).toString(), QStringLiteral("genre"));
        QCOMPARE(genre.value(QStringLiteral("options")).toStringList(),
                 QStringList({QStringLiteral("English"), QStringLiteral("French")}));
        QCOMPARE(genre.value(QStringLiteral("optionsLimit")).toInt(), 1);
        QCOMPARE(cat.value(QStringLiteral("genres")).toStringList(),
                 QStringList({QStringLiteral("English"), QStringLiteral("French")}));
    }

    // A row saved by the old slimming (no options, no slimVersion) is re-fetched once when its
    // profile opens; only the manifest changes, the row keeps its switch and install time.
    void stale_manifest_copy_refreshes_when_the_profile_opens()
    {
        QTemporaryDir profile;
        QVERIFY(profile.isValid());
        ManifestFixture fixture;
        fixture.setBody(filteredManifest());
        QVERIFY(fixture.listen());
        QNetworkAccessManager network;
        network.setProxy(QNetworkProxy::NoProxy);
        const QString indexPath = profile.filePath(QStringLiteral("installed.json"));
        const QString transportUrl = ExtensionsStore(nullptr).normalizeUrl(
            fixture.configuredUrl(QStringLiteral("/Stale/manifest.json")));
        {
            ExtensionsStore seedStore(nullptr);
            QVERIFY(activateProfile(&seedStore, QStringLiteral("stale"), indexPath));
            QVariantMap stale = theatreFixture(transportUrl, QStringLiteral("fixture.same-manifest"));
            stale.insert(QStringLiteral("enabled"), false);
            bool committed = false;
            QVERIFY(applyTheatreRows(seedStore, QVariantList{stale},
                                     [&](bool ok, const QString &) { committed = ok; }));
            QTRY_VERIFY(committed);
        }
        ExtensionsStore store(&network);
        QVERIFY(activateProfile(&store, QStringLiteral("stale"), indexPath));
        QTRY_VERIFY(!firstCatalog(findByTransportUrl(store.installed(), transportUrl)).isEmpty());
        const QVariantMap row = findByTransportUrl(store.installed(), transportUrl);
        QCOMPARE(firstCatalog(row).value(QStringLiteral("extra")).toList().value(0).toMap()
                     .value(QStringLiteral("options")).toStringList().size(), 2);
        QCOMPARE(row.value(QStringLiteral("enabled")).toBool(), false);
        QCOMPARE(row.value(QStringLiteral("installedAt")).toLongLong(), qint64(1));

        ExtensionsStore reopened(nullptr);            // and it was saved, not just held in memory
        QVERIFY(activateProfile(&reopened, QStringLiteral("stale"), indexPath));
        QVERIFY(!firstCatalog(findByTransportUrl(reopened.installed(), transportUrl)).isEmpty());
    }
};

QTEST_GUILESS_MAIN(tst_extensions_first_run)
#include "tst_extensions_first_run.moc"
