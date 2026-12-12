#pragma once

#include "DownloadMediaPaths.h"

#include <QDir>
#include <QFile>
#include <QString>
#include <QVariantMap>
#include <functional>

namespace DownloadFileOps {

struct Result {
    bool success = false;
    QString message;
};

using Remover = std::function<bool(const QString &)>;

inline Result removeFile(
    const QString &path,
    const Remover &remove = [](const QString &p) { return QFile::remove(p); })
{
    if (path.isEmpty() || !QFile::exists(path))
        return {true, QString()};
    if (!remove(path) || QFile::exists(path))
        return {false, QStringLiteral("Colosseum could not delete the local file.")};
    return {true, QString()};
}

inline Result removeTree(
    const QString &path,
    const Remover &remove = [](const QString &p) {
        return QDir(p).removeRecursively();
    })
{
    if (path.isEmpty() || !QDir(path).exists())
        return {true, QString()};
    if (!remove(path) || QDir(path).exists())
        return {false, QStringLiteral("Colosseum could not delete the local folder.")};
    return {true, QString()};
}

// Validate the confirmation against the current entry and mounted location.
inline Result checkMissingDismissal(const QString &path, const QString &expectedPath,
                                    qint64 addedAt, qint64 expectedAddedAt,
                                    const QString &firstPage = {})
{
    if (path != expectedPath || addedAt != expectedAddedAt)
        return {false, QStringLiteral("This download changed. Choose an action from the updated entry.")};
    if (DownloadMediaPaths::moving() || DownloadMediaPaths::waitingForDrive(path))
        return {false, QStringLiteral("The download location is unavailable.")};
    if (QFile::exists(firstPage.isEmpty() ? path : firstPage))
        return {false, QStringLiteral("A file is now present at this download location.")};
    return {true, {}};
}

inline QVariantMap toMap(const Result &result)
{
    return {{QStringLiteral("success"), result.success},
            {QStringLiteral("message"), result.message}};
}

} // namespace DownloadFileOps
