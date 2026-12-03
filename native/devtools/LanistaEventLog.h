#pragma once
// Explicit Lanista marks retain their file sink. The ordinary runtime diary
// uses diary(), whose empty path never creates directories or writes to disk.
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonObject>
#include <QMutex>
#include <QString>
#include <QStringList>
#include <array>

class LanistaEventLog
{
public:
    explicit LanistaEventLog(const QString& path = {});
    void append(QJsonObject event);
    QStringList tail(int limit) const;
    QString path() const { return m_path; }

    static LanistaEventLog& diary();
    void record(const QString& kind, const QJsonObject& fields = {});
    QJsonArray snapshot(qint64 sinceMs = -1, int limit = 2048) const;
    QJsonObject statistics() const;
    QString text(qint64 sinceMs = -1, qint64 relativeToMs = -1) const;
    qint64 nowMs() const { return m_clock.elapsed(); }

private:
    static QJsonObject safeFields(const QJsonObject& fields);
    void expire(qint64 now) const;
    QString m_path;
    QElapsedTimer m_clock;
    mutable QMutex m_mutex;
    static constexpr int kCapacity = 2048;
    static constexpr qint64 kWindowMs = 5 * 60 * 1000;
    static constexpr qint64 kRotateBytes = 5 * 1024 * 1024;
    mutable std::array<QJsonObject, kCapacity> m_ring;
    mutable int m_head = 0;
    mutable int m_size = 0;
    mutable quint64 m_dropped = 0;
    quint64 m_nextSequence = 1;
};
