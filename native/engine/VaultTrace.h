#pragma once

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLockFile>
#include <QUrl>
#include <QUuid>
#include <QVariantMap>

#include <condition_variable>
#include <deque>
#include <mutex>
#include <system_error>
#include <thread>

// Local, opt-in diagnostics. Call sites guard field construction with enabled().
// The writer uses a separate thread so trace I/O does not stall the Vault owner.
namespace VaultTrace {
namespace Detail {

inline constexpr size_t maxQueued = 4096;
inline constexpr qint64 maxFileBytes = 64 * 1024 * 1024;
// Keep space for scan boundaries even when per-file artwork traffic is continuous.
inline constexpr qint64 detailLimitBytes = maxFileBytes * 7 / 8;
inline constexpr size_t milestoneQueueReserve = 128;
inline constexpr qsizetype maxEventBytes = 16 * 1024;
inline constexpr qint64 endRecordReserve = 512;

inline const QString& outputPath()
{
    static const QString path = [] {
        const QString configured = QDir::fromNativeSeparators(
            qEnvironmentVariable("COLOSSEUM_VAULT_TRACE_FILE"));
        if (!QFileInfo(configured).isAbsolute() || configured.startsWith(QLatin1String("//"))
            || configured.startsWith(QLatin1Char(':')))
            return QString();
        return QDir::cleanPath(configured);
    }();
    return path;
}

inline bool identifier(const QString& name, qsizetype maxSize)
{
    if (name.isEmpty() || name.size() > maxSize)
        return false;
    for (const QChar c : name) {
        const ushort ch = c.unicode();
        if (!(ch >= 'A' && ch <= 'Z') && !(ch >= 'a' && ch <= 'z')
            && !(ch >= '0' && ch <= '9') && ch != '.' && ch != '_' && ch != '-')
            return false;
    }
    return true;
}

inline QJsonObject safeFields(const QVariantMap& input)
{
    QJsonObject result;
    for (auto it = input.cbegin(); it != input.cend() && result.size() < 32; ++it) {
        const QString& key = it.key();
        if (!identifier(key, 48))
            continue;
        const auto lower = key.toLower();
        if (lower.contains(QLatin1String("token")) || lower.contains(QLatin1String("secret"))
            || lower.contains(QLatin1String("password")) || lower.contains(QLatin1String("cookie"))
            || lower.contains(QLatin1String("credential")) || lower.contains(QLatin1String("authorization"))
            || lower.contains(QLatin1String("apikey")) || lower.contains(QLatin1String("api_key"))
            || lower.endsWith(QLatin1String("url")) || lower.endsWith(QLatin1String("uri")))
            continue;

        switch (it.value().typeId()) {
        case QMetaType::QString: {
            QString value = it.value().toString();
            if (value.startsWith(QLatin1String("file:"), Qt::CaseInsensitive))
                value = QUrl(value).toLocalFile();
            if (value.contains(QLatin1String("://")) || value.contains(QLatin1String("Bearer "), Qt::CaseInsensitive))
                value = QStringLiteral("[redacted]");
            result.insert(key, value.left(4096));
            break;
        }
        case QMetaType::Bool:
        case QMetaType::Int:
        case QMetaType::UInt:
        case QMetaType::LongLong:
        case QMetaType::ULongLong:
        case QMetaType::Double:
        case QMetaType::Float:
            result.insert(key, QJsonValue::fromVariant(it.value()));
            break;
        default:
            break;
        }
    }
    return result;
}

inline bool milestone(const QString& name)
{
    return name.startsWith(QLatin1String("scan.root_"))
        || name == QLatin1String("scan.census_started") || name == QLatin1String("scan.census_finished")
        || name == QLatin1String("scan.publish_started") || name == QLatin1String("scan.publish_finished")
        || name == QLatin1String("library.scanning") || name == QLatin1String("library.publication_finished")
        || name == QLatin1String("library.folder_selection_confirmed")
        || name == QLatin1String("artwork.thumbnail_backend");
}

class Sink
{
public:
    Sink() { m_clock.start(); }

    ~Sink()
    {
        {
            const std::lock_guard lock(m_mutex);
            m_stopping = true;
        }
        m_ready.notify_one();
        if (m_writer.joinable())
            m_writer.join();
    }

    void record(const QString& name, const QJsonObject& fields)
    {
        {
            const std::lock_guard lock(m_mutex);
            if (m_stopping || m_failed)
                return;
            const bool firstMovieShelf = !m_movieOnShelf && name == QLatin1String("ui.shelf.publication")
                && fields.value(QStringLiteral("movies")).toInt() > 0;
            const bool firstMovieSlide = !m_movieInCarousel && name == QLatin1String("ui.carousel.selection")
                && fields.value(QStringLiteral("kind")).toString() == QLatin1String("movie");
            const bool keep = firstMovieShelf || firstMovieSlide || milestone(name);
            if (!keep && m_detailsLimited)
                return;
            if (m_queue.size() >= (keep ? maxQueued : maxQueued - milestoneQueueReserve)) {
                ++m_dropped;
                return;
            }
            if (!m_writer.joinable()) {
                m_bytesAccepted = QFileInfo(outputPath()).size();
                enqueue(line(QStringLiteral("session.start"),
                    {{QStringLiteral("maxFileBytes"), maxFileBytes},
                     {QStringLiteral("maxQueued"), static_cast<qint64>(maxQueued)}}));
                try {
                    m_writer = std::thread([this] { write(); });
                } catch (const std::system_error&) {
                    m_queue.clear();
                    m_failed = true;
                    return;
                }
            }
            if (!keep && m_bytesAccepted >= detailLimitBytes) {
                m_detailsLimited = true;
                enqueue(line(QStringLiteral("trace.detail_limit"), {{"detailLimitBytes", detailLimitBytes}}));
            } else {
                enqueue(line(name, fields));
                if (name == QLatin1String("scan.census_started")) {
                    m_movieOnShelf = false;
                    m_movieInCarousel = false;
                }
                m_movieOnShelf |= firstMovieShelf;
                m_movieInCarousel |= firstMovieSlide;
            }
        }
        m_ready.notify_one();
    }

private:
    // Called under m_mutex. Account for records already queued for the writer.
    void enqueue(QByteArray data)
    {
        m_bytesAccepted += data.size();
        m_queue.push_back(std::move(data));
    }

    QByteArray line(const QString& name, const QJsonObject& fields)
    {
        QJsonObject entry{
            {"schema", "colosseum.vault.trace.v1"},
            {"event", name},
            {"session", m_session},
            {"seq", ++m_sequence},
            {"epochMs", QDateTime::currentMSecsSinceEpoch()},
            {"elapsedMs", m_clock.elapsed()},
            {"pid", QCoreApplication::applicationPid()},
            {"fields", fields}
        };
        QByteArray data = QJsonDocument(entry).toJson(QJsonDocument::Compact);
        if (data.size() >= maxEventBytes) {
            entry.insert(QStringLiteral("fields"), QJsonObject{{"fieldsTruncated", true}});
            data = QJsonDocument(entry).toJson(QJsonDocument::Compact);
        }
        data.append('\n');
        return data;
    }

    void fail(const char* reason)
    {
        {
            const std::lock_guard lock(m_mutex);
            m_failed = true;
            m_queue.clear();
        }
        qWarning() << "Vault trace:" << reason;
    }

    void write()
    {
        const QString& path = outputPath();
        QLockFile fileLock(path + QStringLiteral(".lock"));
        if (!fileLock.tryLock(0)) {
            fail("could not lock trace destination");
            return;
        }
        QFile file(path);
        if (!file.open(QIODevice::WriteOnly | QIODevice::Append)) {
            fail("could not open trace destination");
            return;
        }
        auto bytes = file.size();
        if (bytes > maxFileBytes - endRecordReserve) {
            fail("trace destination already at file limit");
            return;
        }
        for (;;) {
            std::deque<QByteArray> batch;
            QByteArray dropped;
            {
                std::unique_lock lock(m_mutex);
                m_ready.wait(lock, [this] { return m_stopping || !m_queue.empty(); });
                if (m_queue.empty() && m_stopping)
                    return;
                batch.swap(m_queue);
                if (m_dropped > 0) {
                    dropped = line(QStringLiteral("trace.dropped"), {{"count", m_dropped}});
                    m_bytesAccepted += dropped.size();
                    m_dropped = 0;
                }
            }
            if (!dropped.isEmpty())
                batch.push_back(dropped);
            for (const QByteArray& data : batch) {
                if (bytes + data.size() + endRecordReserve > maxFileBytes) {
                    QByteArray marker;
                    {
                        const std::lock_guard lock(m_mutex);
                        m_failed = true;
                        m_queue.clear();
                        marker = line(QStringLiteral("trace.file_limit"), {{"maxFileBytes", maxFileBytes}});
                    }
                    if (bytes + marker.size() <= maxFileBytes) {
                        file.write(marker);
                        file.flush();
                    }
                    return;
                }
                if (file.write(data) != data.size()) {
                    fail("could not write trace event");
                    return;
                }
                bytes += data.size();
            }
            if (!file.flush()) {
                fail("could not flush trace events");
                return;
            }
        }
    }

    const QString m_session = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QElapsedTimer m_clock;
    std::mutex m_mutex;
    std::condition_variable m_ready;
    std::deque<QByteArray> m_queue;
    std::thread m_writer;
    qint64 m_bytesAccepted = 0;
    bool m_detailsLimited = false;
    bool m_movieOnShelf = false;
    bool m_movieInCarousel = false;
    qint64 m_sequence = 0;
    qint64 m_dropped = 0;
    bool m_stopping = false;
    bool m_failed = false;
};

} // namespace Detail

inline bool enabled()
{
    return !Detail::outputPath().isEmpty();
}

inline void event(const QString& name, const QVariantMap& fields = {})
{
    if (!enabled() || !Detail::identifier(name, 80))
        return;
    static Detail::Sink sink;
    sink.record(name, Detail::safeFields(fields));
}
} // namespace VaultTrace
