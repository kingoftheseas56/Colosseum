#include "FeriaBrowserPolicy.h"

#include "FeriaImagePreview.h"
#include "FeriaPageImage.h"
#include <QPointer>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QtWebEngineQuick/QQuickWebEngineProfile>

namespace {
class PageCapture final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QUrl preview READ preview NOTIFY changed)
    Q_PROPERTY(QSize pixels READ pixels NOTIFY changed)
    Q_PROPERTY(bool failed READ failed NOTIFY changed)
    Q_PROPERTY(bool fullPage READ fullPage NOTIFY changed)

public:
    PageCapture(const FeriaBrowserPolicy *policy, QQuickItem *item, qint64 work, QSize target)
        : QObject(item), m_policy(policy), m_item(item), m_work(work),
          m_url(item->property("url").toUrl()), m_thumbnail(target.isValid())
    {
        // Request only this QQuickItem's subtree. Never take a desktop or
        // whole-window screenshot, even when the page is in a split view.
        m_result = item->grabToImage(target);
        if (!m_result) return;
        connect(m_result.data(), &QQuickItemGrabResult::ready, this, [this] {
            if (live()) {
                m_pixels = m_result->image().size();
                if (!m_pixels.isEmpty()) m_preview = m_result->url();
            }
            // An in-memory thumbnail has no subsequent crop, copy or save
            // operation. Don't hold an engine work ticket while it is cached.
            if (m_thumbnail) finishWork();
            emit changed();
        });
    }
    ~PageCapture() override { release(); }
    QUrl preview() const { return m_preview; }
    QSize pixels() const { return fullPage() ? m_document.size() : m_pixels; }
    bool fullPage() const { return m_sheet && !m_document.isNull(); }
    bool failed() const { return !m_result || (m_pixels.isValid() && m_preview.isEmpty()); }
    // The original viewport remains available throughout a scroll capture.
    // Accept only a complete set of adjacent, non-overlapping rows, in order.
    Q_INVOKABLE bool beginDocument(int width, int height)
    {
        if (!live() || m_thumbnail || m_preview.isEmpty() || !m_document.isNull()
            || width < 1 || height < 1 || width > 32760 || height > 32760
            || qint64(width) * height > 24000000) return false;
        m_document = QImage(width, height, QImage::Format_ARGB32_Premultiplied);
        if (m_document.isNull()) return false;
        m_document.fill(Qt::transparent);
        m_next = {};
        m_rowHeight = 0;
        m_tileCount = 0;
        return true;
    }
    Q_INVOKABLE bool grabTile(const QRect &source, const QPoint &destination)
    {
        if (!live() || !source.isValid() || m_document.isNull() || m_sheet || m_tile
            || destination != m_next || m_tileCount >= 48
            || !QRect(QPoint(), m_pixels).contains(source)
            || !m_document.rect().contains(QRect(destination, source.size()))
            || (m_next.x() && m_rowHeight != source.height())) return false;
        m_tile = m_item->grabToImage();
        if (!m_tile) return false;
        ++m_tileCount;
        connect(m_tile.data(), &QQuickItemGrabResult::ready, this, [this, source, destination] {
            auto tile = std::move(m_tile);
            if (!tile || !live() || m_document.isNull()
                || tile->image().size() != m_pixels) {
                emit tileReady(false);
                return;
            }
            QImage image = tile->image();
            image.setDevicePixelRatio(1);
            {
                QPainter painter(&m_document);
                if (painter.isActive()) {
                    painter.setCompositionMode(QPainter::CompositionMode_Source);
                    painter.drawImage(destination, image, source);
                } else {
                    emit tileReady(false);
                    return;
                }
            }
            m_next.rx() += source.width();
            m_rowHeight = source.height();
            if (m_next.x() == m_document.width()) {
                m_next.setX(0);
                m_next.ry() += m_rowHeight;
            }
            emit tileReady(true);
        });
        return true;
    }
    Q_INVOKABLE bool showDocument(QObject *surface)
    {
        auto *host = qobject_cast<QQuickItem *>(surface);
        if (!host || !live() || m_sheet || m_tile || m_document.isNull()
            || host->window() != m_item->window()
            || m_next != QPoint(0, m_document.height())) return false;
        m_sheet = new FeriaImagePreview(host);
        m_sheet->setParent(this);
        m_sheet->setImage(m_document);
        emit changed();
        return true;
    }
    Q_INVOKABLE void cancelDocument()
    {
        if (m_tile) disconnect(m_tile.data(), nullptr, this, nullptr);
        m_tile.clear();
        m_document = {};
        if (m_sheet) {
            delete m_sheet.data();
            emit changed();
        }
    }
    Q_INVOKABLE bool copy(const QRect &area) const
    {
        return FeriaPageImage::copy(crop(area));
    }
    Q_INVOKABLE bool save(const QUrl &url, const QRect &area) const
    {
        return live() && FeriaPageImage::save(m_policy, url, crop(area));
    }
    Q_INVOKABLE void discard()
    {
        release();
        deleteLater();
    }

signals:
    void changed();
    void tileReady(bool ok);

private:
    void finishWork()
    {
        if (m_policy && m_work) m_policy->runtime()->releaseWork(m_work);
        m_work = 0;
    }
    void release()
    {
        finishWork();
        cancelDocument();
        m_result.clear();
    }
    bool live() const
    {
        return m_policy && m_item && m_result && m_work
            && m_policy->runtime()->ownsRequest(m_item, m_work)
            && FeriaPageImage::currentPage(m_item) && m_item->property("url").toUrl() == m_url;
    }
    QImage crop(const QRect &area) const
    {
        if (!live() || m_preview.isEmpty() || !area.isValid()
            || !QRect(QPoint(0, 0), pixels()).contains(area)) return {};
        auto image = fullPage() ? m_document : m_result->image();
        if (area != image.rect()) image = image.copy(area);
        image.setDevicePixelRatio(1);
        return image;
    }
    QPointer<const FeriaBrowserPolicy> m_policy;
    QPointer<QQuickItem> m_item;
    qint64 m_work;
    QUrl m_url;
    const bool m_thumbnail;
    QSharedPointer<QQuickItemGrabResult> m_result;
    QSharedPointer<QQuickItemGrabResult> m_tile;
    QPointer<FeriaImagePreview> m_sheet;
    QImage m_document;
    QPoint m_next;
    int m_rowHeight = 0;
    int m_tileCount = 0;
    QSize m_pixels;
    QUrl m_preview;
};
}

QObject *FeriaBrowserPolicy::capturePage(QObject *view, bool thumbnail) const
{
    auto *item = qobject_cast<QQuickItem *>(view);
    if (!FeriaPageImage::currentPage(item) || !m_runtime->hasView(item)) return nullptr;
    const auto url = view->property("url").toUrl();
    if (url.scheme() != "https" && url.scheme() != "http") return nullptr;
    const auto size = item->size() * item->window()->effectiveDevicePixelRatio();
    if (size.isEmpty() || size.width() > 8192 || size.height() > 8192
        || size.width() * size.height() > 24000000) return nullptr;
    QSize target;
    if (thumbnail) {
        auto *profile = qobject_cast<QQuickWebEngineProfile *>(view->property("profile").value<QObject *>());
        if (!profile || profile->isOffTheRecord() || !m_runtime->hasProfile(profile)
            || !view->property("thumbnailAllowed").toBool() || !canReloadAutomatically(url))
            return nullptr;
        target = item->size().scaled(360, 216, Qt::KeepAspectRatio).toSize();
        if (target.isEmpty()) return nullptr;
    }
    const auto work = m_runtime->admitWork(item, QStringLiteral("request"));
    return work ? new PageCapture(this, item, work, target) : nullptr;
}

#include "FeriaPageCapture.moc"
