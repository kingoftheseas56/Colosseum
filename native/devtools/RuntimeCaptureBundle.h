#pragma once

#include <QImage>
#include <QJsonArray>
#include <QJsonObject>
#include <QString>
#include <QVariantMap>

class QQuickWindow;

namespace RuntimeCaptureBundle {
// GUI thread only. The snapshot is a description of this capture instant, not an
// assertion that the view has finished loading.
bool allowMode(const QString &mode, QString *error = nullptr, QQuickWindow *window = nullptr);
QJsonObject manifest(QQuickWindow *window, const QVariantMap &context,
                     const QString &kind, const QString &mode);
QJsonObject safeContext(const QVariantMap &context);
QString diaryText(const QJsonArray &events, qint64 relativeToMs);
QImage labeledImage(const QImage &image, const QJsonObject &scene);

struct SavedPaths {
    QString media;
    QString manifest;
    QString diary;

    // GUI thread only, after the bundle has been published.
    void copyToClipboard() const;
};

// These functions own only their newly generated paths and run off the GUI thread.
// A manifest is published last and acts as the complete-bundle marker.
SavedPaths saveScreenshot(const QImage &image, QJsonObject metadata,
                          const QString &picturesDirectory);
SavedPaths saveVideo(const QString &temporaryVideo, const QString &destination,
                     QJsonObject metadata, QString *error = nullptr);
}
