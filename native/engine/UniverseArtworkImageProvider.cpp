
#include "UniverseArtworkImageProvider.h"
#include "SourceContentStore.h"

#include <QFutureWatcher>
#include <QImage>
#include <QImageReader>
#include <QMutex>
#include <QMutexLocker>
#include <QTimer>
#include <QtConcurrentRun>
#include <atomic>

namespace {
class ArtworkResponse final : public QQuickImageResponse
{
public:
    explicit ArtworkResponse(QSize size) : m_size(size) {}

    void setFile(const QUrl& file)
    {
        if (!file.isLocalFile() || m_cancelled) {
            QTimer::singleShot(0, this, [this] { finish(); });
            return;
        }
        auto* decoder = new QFutureWatcher<QImage>(this);
        connect(decoder, &QFutureWatcher<QImage>::finished, this, [this, decoder] {
            {
                QMutexLocker lock(&m_mutex);
                if (!m_cancelled) m_image = decoder->result();
            }
            decoder->deleteLater();
            finish();
        });
        decoder->setFuture(QtConcurrent::run([path = file.toLocalFile(), size = m_size] {
            QImageReader reader(path);
            reader.setAutoTransform(true);
            const QSize dimensions = reader.size();
            if (!dimensions.isEmpty() && (size.width() > 0 || size.height() > 0)) {
                QSize bounds = size;
                if (bounds.width() <= 0)
                    bounds.setWidth(qMax(1, qRound(qreal(bounds.height()) * dimensions.width() / dimensions.height())));
                if (bounds.height() <= 0)
                    bounds.setHeight(qMax(1, qRound(qreal(bounds.width()) * dimensions.height() / dimensions.width())));
                const QSize scaled = dimensions.scaled(bounds, Qt::KeepAspectRatio);
                if (!scaled.isEmpty()) reader.setScaledSize(scaled);
            }
            return reader.read();
        }));
    }

    QQuickTextureFactory* textureFactory() const override
    {
        QMutexLocker lock(&m_mutex);
        return m_image.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    QString errorString() const override
    {
        QMutexLocker lock(&m_mutex);
        return m_image.isNull() ? QStringLiteral("Artwork is unavailable.") : QString{};
    }

    void cancel() override
    {
        m_cancelled = true;
        QMetaObject::invokeMethod(this, [this] { finish(); }, Qt::QueuedConnection);
    }

private:
    void finish()
    {
        if (!m_finished.exchange(true)) emit finished();
    }

    const QSize m_size;
    mutable QMutex m_mutex;
    QImage m_image;
    std::atomic_bool m_cancelled{false};
    std::atomic_bool m_finished{false};
};
}

UniverseArtworkImageProvider::UniverseArtworkImageProvider(SourceContentStore* content)
    : m_content(content)
{
}

QQuickImageResponse* UniverseArtworkImageProvider::requestImageResponse(const QString& id,
                                                                       const QSize& requestedSize)
{
    auto* response = new ArtworkResponse(requestedSize);
    const QPointer<ArtworkResponse> target(response);
    const auto encoded = id.section(QLatin1Char('/'), 0, 0).toLatin1();
    const QString key = QString::fromUtf8(QByteArray::fromBase64(encoded, QByteArray::Base64UrlEncoding));
    const QPointer<SourceContentStore> content(m_content);
    auto complete = [target](const QUrl& path) {
        if (!target) return;
        QMetaObject::invokeMethod(target.data(), [target, path] {
            if (target) target->setFile(path);
        }, Qt::QueuedConnection);
    };
    if (!content || !QMetaObject::invokeMethod(content.data(), [content, key, complete] {
        if (content) content->resolveArtwork(key, complete);
        else complete({});
    }, Qt::QueuedConnection)) {
        complete({});
    }
    return response;
}
