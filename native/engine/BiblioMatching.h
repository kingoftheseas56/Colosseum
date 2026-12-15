#pragma once

#include <QJsonObject>
#include <QStringList>
#include <QUrl>

namespace BiblioMatching {
struct Series {
    QString name, position;
};

struct Work {
    QString title;
    QStringList authors;
    QStringList descriptions;
    QList<Series> series;
    QString openLibraryWork;
    QStringList aliases;
};

enum class Match { None, TitleAuthor, SeriesPosition, Description, Alias };
Match compare(const Work &book, const Work &audio);

// The caller supplies credentials via request headers and owns network/cache policy.
QUrl googleSearch(const Work &book);
QUrl wikidataSearch(const Work &book);
int addGoogleBooks(Work &book, const QJsonObject &response);
// Pass the entities map from wbgetentities, including author and series labels.
int addWikidata(Work &work, const QJsonObject &search, const QJsonObject &entities);
}
