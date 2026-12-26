#pragma once

#include <QString>
#include <QVariantList>

// Plain Netscape bookmark exchange. The account owner handles URL policy,
// duplicate detection, limits and the single atomic account commit.
namespace FeriaBookmarkHtml {
constexpr int maxBookmarks = 10000;
QString folderPath(const QString &value);
QVariantList decode(const QByteArray &input, bool *valid);
QByteArray encode(QVariantList rows);
}
