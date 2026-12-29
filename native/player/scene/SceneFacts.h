#pragma once

#include <QJsonArray>
#include <QObject>
#include <QVariantMap>

class QFutureWatcherBase;

class SceneFacts final : public QObject
{
    Q_OBJECT

public:
    explicit SceneFacts(QObject *parent = nullptr);
    void begin(quint64 generation, const QString &mediaId, const QString &mediaSource,
               const QVariantMap &metadata, const QString &profileCache = {}, int audioTrack = -1);
    void rememberMusic(quint64 generation, qint64 positionMs, const QVariantMap &track);
    void update(quint64 generation, qint64 positionMs);
    void cancel();

Q_SIGNALS:
    void result(quint64 generation, qint64 positionMs, const QVariantMap &payload);

private:
    quint64 m_generation = 0;
    qint64 m_position = -1;
    bool m_active = false;
    QFutureWatcherBase *m_loading = nullptr;
    QVariantList m_title;
    QVariantList m_cues;
    QVariantList m_segments;
    QVariantList m_localCast;
    QString m_musicPath;
    QJsonArray m_observations;
    QString m_error;
};
