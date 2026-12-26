#include "FeriaBrowserPolicy.h"

#include <QClipboard>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QPointer>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QSaveFile>

namespace {
class PageCapture final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QUrl preview READ preview NOTIFY changed)
    Q_PROPERTY(QSize pixels READ pixels NOTIFY changed)
    Q_PROPERTY(bool failed READ failed NOTIFY changed)

public:
    PageCapture(const FeriaBrowserPolicy *policy, QQuickItem *item, qint64 work)
        : QObject(item), m_policy(policy), m_item(item), m_work(work),
          m_url(item->property("url").toUrl())
    {
        // Request only this QQuickItem's subtree. Never take a desktop or
        // whole-window screenshot, even when the page is in a split view.
        m_result = item->grabToImage();
        if (!m_result) return;
        connect(m_result.data(), &QQuickItemGrabResult::ready, this, [this] {
            if (!live()) return;
            m_pixels = m_result->image().size();
            if (!m_pixels.isEmpty()) m_preview = m_result->url();
            emit changed();
        });
    }
    ~PageCapture() override { release(); }
    QUrl preview() const { return m_preview; }
    QSize pixels() const { return m_pixels; }
    bool failed() const { return !m_result || (m_pixels.isValid() && m_preview.isEmpty()); }
    Q_INVOKABLE bool copy(const QRect &area) const
    {
#ifndef QT_NO_CLIPBOARD
        const auto image = crop(area);
        if (!image.isNull() && QGuiApplication::clipboard()) {
            QGuiApplication::clipboard()->setImage(image);
            return true;
        }
#else
        Q_UNUSED(area)
#endif
        return false;
    }
    Q_INVOKABLE bool save(const QUrl &url, const QRect &area) const
    {
        if (!live() || !url.isLocalFile() || !url.authority().isEmpty()
            || url.hasQuery() || url.hasFragment()) return false;
        const auto path = QDir::fromNativeSeparators(url.toLocalFile());
        if (!path.endsWith(".png", Qt::CaseInsensitive) || !m_policy->canOpenDownload(path)
            || QFileInfo(path).isSymLink()) return false;
        const auto image = crop(area);
        if (image.isNull()) return false;
        QSaveFile target(path);
        return target.open(QIODevice::WriteOnly) && image.save(&target, "PNG") && target.commit();
    }
    Q_INVOKABLE void discard()
    {
        release();
        deleteLater();
    }

signals:
    void changed();

private:
    void release()
    {
        if (m_policy && m_work) m_policy->runtime()->releaseWork(m_work);
        m_work = 0;
        m_result.clear();
    }
    bool live() const
    {
        return m_policy && m_item && m_result && m_work
            && m_policy->runtime()->ownsRequest(m_item, m_work)
            && m_item->isVisible() && m_item->property("url").toUrl() == m_url
            && m_item->property("documentReady").toBool()
            && !m_item->property("closingSession").toBool();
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
    QSharedPointer<QQuickItemGrabResult> m_result;
    QSize m_pixels;
    QUrl m_preview;
};
}

QObject *FeriaBrowserPolicy::capturePage(QObject *view) const
{
    auto *item = qobject_cast<QQuickItem *>(view);
    if (!item || !m_runtime->hasView(item) || !item->isVisible() || !item->window()
        || !item->window()->isVisible() || !view->property("documentReady").toBool()
        || view->property("closingSession").toBool() || view->property("rendererLost").toBool()
        || view->property("secondaryPane").toBool()) return nullptr;
    const auto url = view->property("url").toUrl();
    if (url.scheme() != "https" && url.scheme() != "http") return nullptr;
    const auto size = item->size() * item->window()->effectiveDevicePixelRatio();
    if (size.isEmpty() || size.width() > 8192 || size.height() > 8192
        || size.width() * size.height() > 24000000) return nullptr;
    const auto work = m_runtime->admitWork(item, QStringLiteral("request"));
    return work ? new PageCapture(this, item, work) : nullptr;
}

#include "FeriaPageCapture.moc"
