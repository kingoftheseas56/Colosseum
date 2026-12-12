#pragma once

#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

struct TankoyomiSeriesQuery {
    QString title;
    QString discoveryTitle;
    QStringList aliases;
    QStringList requiredTitleMarkers;
    QString catalogueEnglishTitle;
};
struct TankoyomiSeriesMatch {
    QVariantMap row;
    QString reason;
    bool accepted = false;
};
namespace TankoyomiSeriesMatcher {
QString foldTitle(const QString &title);
int catalogueMalId(const QString &seriesId);
TankoyomiSeriesQuery withCatalogueTitles(TankoyomiSeriesQuery query, const QVariantMap &manga);
QString weebSearchTitle(const TankoyomiSeriesQuery &query);
TankoyomiSeriesMatch match(const TankoyomiSeriesQuery &query,
                          const QVariantList &rows,
                          const QStringList &titleDecorators = {});
}
