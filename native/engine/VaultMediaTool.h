#pragma once

#include <QCoreApplication>
#include <QDir>
#include <QStandardPaths>

// The packaged streaming runtime carries its tools and their DLLs together.
namespace VaultMediaTool {
inline QString find(const QString& name)
{
    const QDir app(QCoreApplication::applicationDirPath());
    const QString bundled = QStandardPaths::findExecutable(name,
        {app.absolutePath(), app.filePath(QStringLiteral("tools")),
         app.filePath(QStringLiteral("stream_server"))});
    return bundled.isEmpty() ? QStandardPaths::findExecutable(name) : bundled;
}
}
