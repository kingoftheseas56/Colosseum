#pragma once
#include <QJsonObject>
#include <QPointF>
#include <QRectF>
#include <QString>
#include <functional>

class QQuickItem;
class QQuickWindow;

namespace RuntimeIntrospection {
constexpr int kVisualTreeDepthLimit = 256;
using Visitor = std::function<bool(QQuickItem*, int)>;
using HandleFor = std::function<QString(QQuickItem*)>;

// One traversal primitive for existing Lanista readers, captures and Director.
// Returning true stops the entire traversal.
bool walkVisual(QQuickItem* item, int depth, const Visitor& visitor);
QJsonObject sourceFor(QQuickItem* item);
QRectF visibleRect(QQuickItem* item);
QJsonObject buildIdentity();
QJsonObject buildFileHashes();
QString sessionId();
qint64 nowMs();
QJsonObject snapshot(QQuickWindow* window, int maxElements = 2048,
                     const HandleFor& handleFor = {});
QJsonObject ownerAt(QQuickWindow* window, const QPointF& logicalPoint);
}
