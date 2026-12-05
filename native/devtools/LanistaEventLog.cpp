#include "devtools/LanistaEventLog.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QSet>

LanistaEventLog::LanistaEventLog(const QString& path) : m_path(path)
{
    m_clock.start();
    if (!path.isEmpty())
        QDir().mkpath(QFileInfo(path).absolutePath());
}

LanistaEventLog& LanistaEventLog::diary()
{
    // The Qt warning handler can still run during static teardown.
    // Keep this bounded diagnostic allocation alive until process exit.
    static auto* instance = new LanistaEventLog;
    return *instance;
}

QJsonObject LanistaEventLog::safeFields(const QJsonObject& fields)
{
    // No typed text, title, URL, file path, auth value, or raw error message.
    static const auto* allowed = new QSet<QString>{
        QStringLiteral("world"), QStringLiteral("surface"), QStringLiteral("target"),
        QStringLiteral("action"), QStringLiteral("state"), QStringLiteral("category"),
        QStringLiteral("fingerprint"), QStringLiteral("errorCode"),
        QStringLiteral("provider"), QStringLiteral("mediaKind"),
        QStringLiteral("positionMs"), QStringLiteral("durationMs"),
        QStringLiteral("from"), QStringLiteral("to"), QStringLiteral("button"),
        QStringLiteral("count"), QStringLiteral("source"), QStringLiteral("mode"),
        QStringLiteral("attemptId"), QStringLiteral("startMs"), QStringLiteral("eventType"),
        QStringLiteral("operation"), QStringLiteral("innerTarget"), QStringLiteral("innerEventType"),
        QStringLiteral("innerDurationMs"), QStringLiteral("thresholdMs")};
    QJsonObject safe;
    for (auto it = fields.begin(); it != fields.end(); ++it) {
        if (!allowed->contains(it.key()))
            continue;
        if (it.value().isBool() || it.value().isDouble()) {
            safe.insert(it.key(), it.value());
        } else if (it.value().isString()) {
            const QString value = it.value().toString();
            if (value.size() <= 128 && !value.contains(QLatin1Char('/'))
                && !value.contains(QLatin1Char('\\')) && !value.contains(QLatin1Char('@'))
                && !value.contains(QLatin1Char('\n')) && !value.contains(QLatin1Char('\r')))
                safe.insert(it.key(), value);
        }
    }
    return safe;
}

void LanistaEventLog::expire(qint64 now) const
{
    while (m_size > 0
           && m_ring[m_head].value(QStringLiteral("atMs")).toInteger() < now - kWindowMs) {
        m_ring[m_head] = {};
        m_head = (m_head + 1) % kCapacity;
        --m_size;
        ++m_dropped;
    }
}

void LanistaEventLog::record(const QString& kind, const QJsonObject& fields)
{
    if (kind.isEmpty() || kind.size() > 48)
        return;
    for (QChar c : kind)
        if (!(c.isLetterOrNumber() || c == QLatin1Char('-') || c == QLatin1Char('_')))
            return;
    const QJsonObject safe = safeFields(fields);
    QMutexLocker<QMutex> lock(&m_mutex);
    const qint64 now = m_clock.elapsed();
    expire(now);
    if (m_size == kCapacity) {
        m_ring[m_head] = {};
        m_head = (m_head + 1) % kCapacity;
        --m_size;
        ++m_dropped;
    }
    m_ring[(m_head + m_size) % kCapacity] = {
        {QStringLiteral("seq"), qint64(m_nextSequence++)},
        {QStringLiteral("atMs"), now},
        {QStringLiteral("kind"), kind},
        {QStringLiteral("fields"), safe}};
    ++m_size;
}

QJsonArray LanistaEventLog::snapshot(qint64 sinceMs, int limit) const
{
    QMutexLocker<QMutex> lock(&m_mutex);
    expire(m_clock.elapsed());
    limit = qBound(0, limit, kCapacity);
    QJsonArray events;
    for (int i = qMax(0, m_size - limit); i < m_size; ++i) {
        const QJsonObject& event = m_ring[(m_head + i) % kCapacity];
        if (event.value(QStringLiteral("atMs")).toInteger() >= sinceMs)
            events.append(event);
    }
    return events;
}

QJsonObject LanistaEventLog::statistics() const
{
    QMutexLocker<QMutex> lock(&m_mutex);
    expire(m_clock.elapsed());
    return {{QStringLiteral("capacity"), kCapacity},
            {QStringLiteral("windowMs"), kWindowMs},
            {QStringLiteral("count"), m_size},
            {QStringLiteral("dropped"), qint64(m_dropped)},
            {QStringLiteral("oldestMs"), m_size
                ? m_ring[m_head].value(QStringLiteral("atMs")) : QJsonValue()},
            {QStringLiteral("newestSeq"), qint64(m_nextSequence - 1)}};
}

QString LanistaEventLog::text(qint64 sinceMs, qint64 relativeToMs) const
{
    const QJsonArray events = snapshot(sinceMs);
    QStringList lines;
    for (const QJsonValue& value : events) {
        const QJsonObject event = value.toObject();
        const qint64 ms = event.value(QStringLiteral("atMs")).toInteger()
            - (relativeToMs < 0 ? 0 : relativeToMs);
        lines.append(QStringLiteral("%1s  %2  %3")
            .arg(ms / 1000.0, 0, 'f', 3)
            .arg(event.value(QStringLiteral("kind")).toString(),
                 QString::fromUtf8(QJsonDocument(event.value(QStringLiteral("fields")).toObject())
                                       .toJson(QJsonDocument::Compact))));
    }
    return lines.join(QLatin1Char('\n')) + (lines.isEmpty() ? QString() : QStringLiteral("\n"));
}

void LanistaEventLog::append(QJsonObject event)
{
    if (m_path.isEmpty()) {
        record(event.value(QStringLiteral("type")).toString(QStringLiteral("mark")), event);
        return;
    }
    event.insert(QStringLiteral("at"),
                 QDateTime::currentDateTime().toString(Qt::ISODateWithMs));
    QFile f(m_path);
    if (f.size() > kRotateBytes) {
        QFile::remove(m_path + QStringLiteral(".1"));
        QFile::rename(m_path, m_path + QStringLiteral(".1"));
    }
    if (f.open(QIODevice::Append))
        f.write(QJsonDocument(event).toJson(QJsonDocument::Compact) + "\n");
}

QStringList LanistaEventLog::tail(int limit) const
{
    if (m_path.isEmpty()) {
        QStringList lines;
        for (const QJsonValue& event : snapshot(-1, limit))
            lines.append(QString::fromUtf8(QJsonDocument(event.toObject()).toJson(QJsonDocument::Compact)));
        return lines;
    }
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly)) return {};
    QStringList lines;
    while (!f.atEnd()) lines.append(QString::fromUtf8(f.readLine()).trimmed());
    return lines.mid(qMax(0, int(lines.size()) - limit));
}
