#include "DockScreenshot.h"
#include <QFutureWatcher>
#include <QCoreApplication>
#include <QSettings>
#include <QStandardPaths>
#include <QtConcurrentRun>

namespace { constexpr QLatin1StringView ShowCameraSetting("DeveloperTools/showCameraOnDock"); }

DockScreenshot::DockScreenshot(bool showByDefault, QObject *parent)
    : QObject(parent), m_showOnDock(QSettings().value(ShowCameraSetting, showByDefault).toBool()) {
    setObjectName(QStringLiteral("runtimeDockScreenshot"));
    connect(QCoreApplication::instance(),&QCoreApplication::aboutToQuit,this,[this] { m_future.waitForFinished(); });
}
DockScreenshot::~DockScreenshot() { m_future.waitForFinished(); }
void DockScreenshot::setShowOnDock(bool show) {
    if (m_showOnDock == show) return;
    QSettings settings;
    settings.setValue(ShowCameraSetting, show);
    settings.sync();
    m_showOnDock = show;
    emit showOnDockChanged();
}
QJsonObject DockScreenshot::status() const {
    return {{QStringLiteral("pending"),m_pending},{QStringLiteral("captureId"),m_captureId},
        {QStringLiteral("mode"),m_mode},{QStringLiteral("capturePath"),m_lastPath},
        {QStringLiteral("error"),m_error}};
}
bool DockScreenshot::capture(QQuickWindow *window, const QVariantMap &context) {
    return capture(window, context, QStringLiteral("bug"), true);
}
bool DockScreenshot::capture(QQuickWindow *window, const QVariantMap &context, const QString &mode) {
    return capture(window, context, mode, false);
}
bool DockScreenshot::capture(QQuickWindow *window, const QVariantMap &context, const QString &mode, bool copyPaths) {
    if (m_pending) return false;
    m_error.clear();
    if (!RuntimeCaptureBundle::allowMode(mode,&m_error,window) || !window || !window->isExposed()) {
        if (m_error.isEmpty()) m_error = tr("Could not capture the Colosseum window");
        emit captureStateChanged(); emit finished(false); return false;
    }
    // Snapshot and grab on the GUI thread. Encoding, annotation, hashing and all
    // disk writes run on the worker. There is no timer or work when idle.
    auto metadata = RuntimeCaptureBundle::manifest(window,context,QStringLiteral("screenshot"),mode);
    const QImage image = window->grabWindow();
    const QString pictures = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (image.isNull() || pictures.isEmpty()) {
        m_error = tr("Could not read the Colosseum window or Pictures folder");
        emit captureStateChanged(); emit finished(false); return false;
    }
    m_captureId = metadata.value(QStringLiteral("captureId")).toString();
    m_mode = mode; m_pending = true; m_lastPath.clear();
    emit captureStateChanged();
    auto *watcher = new QFutureWatcher<RuntimeCaptureBundle::SavedPaths>(this);
    connect(watcher,&QFutureWatcherBase::finished,this,[this,watcher,copyPaths] {
        const auto paths = watcher->result();
        m_lastPath = paths.manifest;
        watcher->deleteLater();
        const bool saved = !m_lastPath.isEmpty();
        if (!saved) m_error = tr("Could not save the capture bundle");
        else if (copyPaths) paths.copyToClipboard();
        m_pending = false;
        emit captureStateChanged(); emit finished(saved);
    });
    m_future = QtConcurrent::run([image,metadata,pictures] {
        return RuntimeCaptureBundle::saveScreenshot(image,metadata,pictures);
    });
    watcher->setFuture(m_future);
    return true;
}
