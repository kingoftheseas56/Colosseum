#include "FeriaBrowserPolicy.h"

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
    QSize pixels() const { return m_pixels; }
    bool failed() const { return !m_result || (m_pixels.isValid() && m_preview.isEmpty()); }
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

private:
    void finishWork()
    {
        if (m_policy && m_work) m_policy->runtime()->releaseWork(m_work);
        m_work = 0;
    }
    void release()
    {
        finishWork();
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
            || !QRect(QPoint(0, 0), m_pixels).contains(area)) return {};
        auto image = m_result->image().copy(area);
        image.setDevicePixelRatio(1);
        return image;
    }
    QPointer<const FeriaBrowserPolicy> m_policy;
    QPointer<QQuickItem> m_item;
    qint64 m_work;
    QUrl m_url;
    const bool m_thumbnail;
    QSharedPointer<QQuickItemGrabResult> m_result;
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
