#pragma once

#include <QObject>
#include <QVariantMap>
#include <atomic>
#include <memory>

namespace Colosseum::Player {
// Inputs are already available, decoded SRT/WebVTT text, never URLs.
// delayMs is the absolute mpv sub-delay, positive for a late presentation.
QVariantMap referenceDelay(const QString &reference, const QString &external,
                           const std::atomic_bool &cancelled);

class ReferenceSync : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    ~ReferenceSync() override { cancel(); }
    Q_INVOKABLE void preview(const QString &reference, const QString &external);
    Q_INVOKABLE void cancel();

Q_SIGNALS:
    void finished(const QVariantMap &result);

private:
    std::shared_ptr<std::atomic_bool> m_cancelled;
};
}
