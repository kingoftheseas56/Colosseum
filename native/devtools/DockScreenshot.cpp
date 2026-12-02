#include "DockScreenshot.h"

#include <QDateTime>
#include <QDir>
#include <QFutureWatcher>
#include <QImage>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <QtConcurrentRun>

void DockScreenshot::capture(QQuickWindow *window)
{
    // Read the whole rendered window at its native pixel size on the GUI thread.
    const QImage image = window ? window->grabWindow() : QImage();
    if (image.isNull()) {
        emit finished(false);
        return;
    }

    const QString pictures = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (pictures.isEmpty()) {
        emit finished(false);
        return;
    }

    const QDir directory(QDir(pictures).filePath(QStringLiteral("Colosseum")));
    const QString fileName = QStringLiteral("Colosseum_%1_%2.png")
        .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd_HH-mm-ss-zzz")),
             QUuid::createUuid().toString(QUuid::WithoutBraces));

    auto *watcher = new QFutureWatcher<bool>(this);
    connect(watcher, &QFutureWatcher<bool>::finished, this, [this, watcher] {
        const bool saved = watcher->result();
        watcher->deleteLater();
        emit finished(saved);
    });
    watcher->setFuture(QtConcurrent::run([image, directory, fileName] {
        if (!directory.mkpath(QStringLiteral(".")))
            return false;

        QSaveFile file(directory.filePath(fileName));
        return file.open(QIODevice::WriteOnly) && image.save(&file, "PNG") && file.commit();
    }));
}
