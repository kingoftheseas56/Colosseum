#pragma once

#include <QJsonObject>
#include <QString>
#include <functional>

class QQuickItem;
class QQuickWindow;

namespace RuntimeDirector {
using Resolver = std::function<QQuickItem*(const QString&)>;
using Success = std::function<void(const QJsonObject&)>;
using Failure = std::function<void(const QString&, const QString&)>;

// The caller registers hold/glide as Drive commands. Nothing starts a process,
// focuses a window, moves the OS pointer, or writes a file here.
void execute(const QString& command, const QJsonObject& payload,
             QQuickWindow* window, const Resolver& resolve,
             const Success& success, const Failure& failure);
}
