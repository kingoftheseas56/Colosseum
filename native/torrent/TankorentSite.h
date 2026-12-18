#pragma once

#include "TorrentResult.h"

#include <QHash>
#include <QJsonValue>
#include <QList>
#include <QString>
#include <QStringList>
#include <QUrl>

// Tankorent site file, format v1 (docs/tankorent/site-format.md).
//
// A site file describes how to search one site and where each result field
// sits. No site lives in app code: files arrive with the Tankorent add-on and
// are read from TankorentSiteCatalog::defaultDirectory(). The engine reads
// them on the user's device, so searches leave from the user's own address.
//
// The reference behaviour is tankorent/tools/check_site.py; this C++ must
// produce the same rows for the same response.

struct TankorentSiteField {
    QString from;   // JSON dot path, RSS element name (prefix:name ok), or CSS selector
    QString attr;   // optional attribute to read instead of text
    QString parse;  // "" | size | count | date | flag | magnet | url | credits
    QString label;  // html: the value sits in the element after the one with this text
    bool all = false; // html: every match, joined with ", "
};

// The second stage: one detail page, fetched for the one result picked.
struct TankorentSiteResolve {
    bool present = false;
    QStringList prefer; // direct mirror labels, best first
    QString path;       // template; {detailsUrl} is the row's details link
    QString idPath;     // optional: the same page from the site's own file id ({id}), for retries
    QString response;   // "html" | "json"
    QHash<QString, TankorentSiteField> fields;
};

struct TankorentSite {
    QString id;
    QString name;
    QString version;
    QString links;            // "torrent" | "direct"
    QString response;         // "json" | "rss" | "html"
    QString rows;             // rows path / element / selector
    QString method;           // GET | POST
    QString path;             // request path template
    bool lowercaseQuery = false; // the site redirects or misreads capitals
    QJsonValue body;          // optional POST body template
    QHash<QString, QString> headers;
    QStringList mirrors;
    int minIntervalMs = 1000;
    QHash<QString, TankorentSiteField> fields;
    QHash<QString, QString> searchCategories;          // media type or world -> site category
    QHash<QString, QString> categoryWorld;             // site category -> world
    QHash<QString, QString> categoryKind;              // site category -> kind
    bool keepRequestedCategory = false;                // site ignores its own category filter
    QStringList rejectExtensions;
    QStringList rejectWords;
    QHash<QString, QString> switchDefaults;            // placeholder -> default value
    QStringList hosts;                                 // host fence
    TankorentSiteResolve resolve;

    // Parse and validate one site file. Returns false and fills *error when
    // the file is not a usable format-1 site.
    static bool fromJson(const QByteArray &json, TankorentSite &out, QString *error = nullptr);

    // True when the engine can run this site today.
    bool engineSupports() const;

    bool hostAllowed(const QUrl &url) const;

    // Site category for a Colosseum media type ("books", "audiobooks", ...).
    QString categoryFor(const QString &mediaType) const { return searchCategories.value(mediaType); }
};

namespace TankorentSiteParse {
qint64 size(const QString &text);
qint64 count(const QString &text);
QDateTime date(const QString &text);
bool flag(const QString &text);

// Fill {placeholders}. URL templates percent-encode values.
QString fillTemplate(const QString &templ, const QHash<QString, QString> &values, bool urlEncode);
QJsonValue fillBody(const QJsonValue &body, const QHash<QString, QString> &values);

// Turn one response into results, applying the site's signals and the
// engine-wide rules (no empty or all-zero hash, adult hidden by default).
QList<TorrentResult> rows(const TankorentSite &site, const QByteArray &payload,
                          const QUrl &baseUrl, QString *error = nullptr);

// Direct links stay separate so commas and percent escapes in signed URLs survive.
QStringList directLinks(const TankorentSite &site, const QByteArray &payload, const QUrl &baseUrl);

// The resolve stage's values from one detail page, each through its parser
// (size and count as plain numbers, date as ISO, url fenced). infoHash is
// canonical and magnet is filled from it when the page gives only a hash.
// Empty with *error set when the page has neither.
QHash<QString, QString> resolveDetail(const TankorentSite &site, const QByteArray &payload,
                                      const QUrl &baseUrl, QString *error = nullptr);

// For sites that accept a category but ignore it (categories.keepOnly): drop
// rows outside the asked category. Other sites, or no category asked: unchanged.
void keepRequestedCategory(const TankorentSite &site, QList<TorrentResult> &results,
                           const QString &asked);
}

class TankorentSiteCatalog
{
public:
    // <AppData>/tankorent/sites, or COLOSSEUM_TANKORENT_SITES_DIR when set.
    static QString defaultDirectory();

    // Every valid site file in dir, by id. Invalid files are skipped and
    // reported in *errors.
    static QHash<QString, TankorentSite> load(const QString &dir, QStringList *errors = nullptr);
};
