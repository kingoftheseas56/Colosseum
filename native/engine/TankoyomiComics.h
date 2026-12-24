#pragma once

#include "ComicDownloader.h"
#include "ExtensionsStore.h"
#include "MangaDownloader.h"
#include "TankoyomiScriptProvider.h"
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>

// Issue identity comes from the catalogue. Only this optional addon chooses a
// page provider. Use one provider per issue, including when the first fails.
namespace TankoyomiComics {
inline void resolve(QObject *scope, QNetworkAccessManager *nam, const QVariantMap &issue,
                    QVariantList providers, MangaDownloader::ComicResult done)
{
    if (providers.isEmpty()) {
        done({}, QObject::tr("No matching issue found in the selected comic sources."));
        return;
    }
    const auto entry = providers.takeFirst().toMap();
    const auto selected = issue.value("provider").toString();
    if (!selected.isEmpty() && selected != "auto" && selected != entry.value("id").toString()) {
        resolve(scope, nam, issue, providers, done);
        return;
    }
    const auto name = entry.value("name").toString();
    const auto host = entry.value("imageHost").toString();
    auto *provider = new TankoyomiScriptProvider(entry.value("id").toString(), "en",
        ":/tankoyomi-comics/" + entry.value("entry").toString(),
        entry.value("allowedHosts").toStringList(), nam, scope);
    auto next = [=] {
        provider->deleteLater();
        QTimer::singleShot(0, scope, [=] { resolve(scope, nam, issue, providers, done); });
    };
    if (!provider->isReady()) { next(); return; }
    QObject::connect(provider, &TankoyomiScriptProvider::failed, scope,
        [next](const QString&, const QString&) { next(); });
    QObject::connect(provider, &TankoyomiScriptProvider::resolved, scope,
        [=](const QString&, const QVariant &value) {
            const auto pages = value.toList();
            if (pages.isEmpty() || pages.size() > 1000) { next(); return; }
            int index = 0;
            for (const auto &row : pages) {
                const auto page = row.toMap();
                const QUrl url(page.value("url").toString());
                if (page.value("index", -1).toInt() != index++ || url.scheme() != "https"
                    || url.host() != host || !url.userInfo().isEmpty() || url.port(443) != 443) {
                    next();
                    return;
                }
            }
            qInfo() << "[tankoyomi-comics]" << name << pages.size() << "pages";
            done(pages, {});
        });
    provider->getPages(QStringLiteral("issue"), issue);
}

inline void bind(MangaDownloader *downloads, ComicDownloader *comics,
                 ExtensionsStore *registry, QNetworkAccessManager *nam)
{
    QObject::connect(downloads, &MangaDownloader::comicStaged, comics,
        [comics](const QString &id, const QString &series, const QString &title,
                 const QString &label, const QString &directory, const QStringList &files) {
            comics->ingestAssembledEdition(id, series, title, label, directory, files, {});
        });
    downloads->setComicResolver([registry, nam](QObject *scope, const QVariantMap &issue,
                                               MangaDownloader::ComicResult done) {
        QVariantList providers;
        for (const auto &item : registry->installed()) {
            const auto row = item.toMap();
            if (row.value("id").toString() != "colosseum.well.tankoyomi-comics"
                || !row.value("enabled").toBool()) continue;
            QFile manifest(":/tankoyomi-comics/manifest.json");
            if (manifest.open(QIODevice::ReadOnly))
                providers = QJsonDocument::fromJson(manifest.readAll()).object().value("providers").toVariant().toList();
            break;
        }
        QTimer::singleShot(0, scope, [=] {
            if (providers.isEmpty()) { done({}, QObject::tr("Enable Tankoyomi Comics to read issues.")); return; }
            resolve(scope, nam, issue, providers, done);
        });
    });
}
}
