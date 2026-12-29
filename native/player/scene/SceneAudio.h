#pragma once

#include <QObject>
#include <QVariantMap>

#include <atomic>
#include <memory>

class SceneAudio final : public QObject
{
    Q_OBJECT
public:
    explicit SceneAudio(QObject *parent = nullptr);
    ~SceneAudio() override;

    // audioTrack is the one-based internal audio ordinal (0 selects first, -1 disables).
    // The caller must verify an exact Stream.streamUrl match before trusting a URL.
    void identify(quint64 generation, qint64 positionMs, const QString &mediaSource,
                  int audioTrack, const QVariantList &references, bool trustedLocalStream);
    void cancel();

Q_SIGNALS:
    void result(quint64 generation, qint64 positionMs, const QVariantMap &payload);

private:
    std::shared_ptr<std::atomic_bool> m_cancelled;
};
