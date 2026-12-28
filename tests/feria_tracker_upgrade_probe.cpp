#include "feria/FeriaAccountStore.h"
#include "feria/FeriaBrowserPolicy.h"
#include "feria/FeriaRequestRules.h"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QTextStream>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    if (argc != 5) return 2;
    const QString mode = QString::fromLocal8Bit(argv[1]);
    const QString root = QString::fromLocal8Bit(argv[2]);
    const QString present = QString::fromLocal8Bit(argv[3]);
    const QString absent = QString::fromLocal8Bit(argv[4]);
    const auto &baseline = FeriaRequestRules::trackerBaseline();
    if (baseline.size() != FeriaRequestRules::trackerBaselineExpectedCount()
        || !baseline.contains(present) || baseline.contains(absent)) return 3;
    if (!QDir().mkpath(root)) return 4;
    FeriaAccountStore account;
    account.setStoragePath(QDir(root).filePath("account.json"));
    FeriaBrowserPolicy policy;
    policy.setStorageRoot(QDir(root).filePath("browser"));
    const QUrl source = QUrl::fromLocalFile(QDir(root).filePath("import.txt"));
    const QString origin = "https://reading.example";
    if (mode == "seed") {
        if (!account.setBrowserPreference("blockTrackers", false)
            || !account.setBrowserPreference("blockedHosts", "manual.example")
            || !account.setBrowserSite(account.browserGeneration(), origin, {{"allowedHostRules", "imported.example"}})
            || !account.setBrowserSite(account.browserGeneration(), "https://other.example", {{"allowTrackers", true}})) return 5;
        QFile input(source.toLocalFile());
        if (!input.open(QIODevice::WriteOnly) || input.write("imported.example\n") != 17) return 6;
        input.close();
        const auto token = policy.reviewHostList(source).value("token").toString();
        if (token.isEmpty() || !policy.applyHostList(token)) return 7;
    } else if (mode != "check") return 8;
    const auto prefs = account.browserPreferences();
    const auto sites = account.browserSites();
    QFile imported(QDir(policy.storageRoot()).filePath("blocked-hosts.txt"));
    if (prefs.value("blockTrackers") != false || prefs.value("blockedHosts") != "manual.example"
        || sites.value(origin).toMap().value("allowedHostRules") != "imported.example"
        || sites.value("https://other.example").toMap().value("allowTrackers") != true
        || policy.hostListInfo().value("count").toInt() != 1 || !imported.open(QIODevice::ReadOnly)
        || imported.readAll() != "imported.example") return 9;
    QTextStream(stdout) << mode << " snapshot " << present << " count " << baseline.size()
        << " explicit off, manual/imported rules and both exceptions intact" << Qt::endl;
    return 0;
}
