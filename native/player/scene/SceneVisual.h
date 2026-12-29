#pragma once

#include <QImage>
#include <QObject>
#include <QVariant>
#include <memory>

class SceneVisual final : public QObject
{
    Q_OBJECT
public:
    explicit SceneVisual(QObject *parent = nullptr);
    ~SceneVisual() override;

    // Empty disables disk reuse. Changing profiles cancels the current session.
    void setCacheRoot(const QString &absoluteProfileCacheRoot);
    // Call on the owner thread with a fresh generation for every title or seek.
    void begin(quint64 generation, const QVariantList &credits, bool animated);
    void submit(quint64 generation, qint64 positionMs, const QImage &frame);
    void cancel();

signals:
    // Position -1 describes gallery setup. Only matched frames carry people.
    void result(quint64 generation, qint64 positionMs, const QVariantMap &payload);

private:
    struct State;
    std::unique_ptr<State> d;
};
