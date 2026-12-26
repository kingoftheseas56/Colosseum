#pragma once

#include <QString>

class QGuiApplication;
class QQmlApplicationEngine;
class QQuickWindow;

namespace Colosseum::Platform {

bool bootstrapAndroidStartup(const QString &instanceAppData,
                             QString *startupManifestPathOverride);

void installAndroidEngineBindings(QQmlApplicationEngine *engine,
                                  QGuiApplication *app);

void attachAndroidRootWindow(QQuickWindow *rootWindow);

} // namespace Colosseum::Platform
