#pragma once

#include "FeriaBrowserPolicy.h"
#include <QClipboard>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSaveFile>

namespace FeriaPageImage {
inline bool currentPage(const QQuickItem *item)
{
    return item && item->isVisible() && item->window() && item->window()->isVisible()
        && item->property("documentReady").toBool() && !item->property("loading").toBool()
        && !item->property("replacementLoadPending").toBool() && !item->property("secondaryPane").toBool()
        && !item->property("closingSession").toBool() && !item->property("rendererLost").toBool();
}

inline bool copy(const QImage &image)
{
#ifndef QT_NO_CLIPBOARD
    if (!image.isNull() && QGuiApplication::clipboard()) {
        QGuiApplication::clipboard()->setImage(image);
        return true;
    }
#else
    Q_UNUSED(image)
#endif
    return false;
}

inline bool save(const FeriaBrowserPolicy *policy, const QUrl &url, const QImage &image)
{
    if (!policy || image.isNull() || !url.isLocalFile() || !url.authority().isEmpty()
        || url.hasQuery() || url.hasFragment()) return false;
    const auto path = QDir::fromNativeSeparators(url.toLocalFile());
    if (!path.endsWith(".png", Qt::CaseInsensitive) || !policy->canOpenDownload(path)
        || QFileInfo(path).isSymLink()) return false;
    QSaveFile target(path);
    return target.open(QIODevice::WriteOnly) && image.save(&target, "PNG") && target.commit();
}
} // namespace FeriaPageImage
