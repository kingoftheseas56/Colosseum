#pragma once

#include <QImage>
#include <QPainter>
#include <QQuickPaintedItem>

// Shared by the browser's print preview and offline PDF reader. Keep one
// rendered page in memory, without a temporary file or global image cache.
class FeriaPdfSheet final : public QQuickPaintedItem
{
public:
    explicit FeriaPdfSheet(QQuickItem *host) : QQuickPaintedItem(host)
    {
        setSize(host->size());
        connect(host, &QQuickItem::widthChanged, this, [this, host] { setWidth(host->width()); });
        connect(host, &QQuickItem::heightChanged, this, [this, host] { setHeight(host->height()); });
    }
    QSize setImage(QImage image)
    {
        m_image = std::move(image);
        update();
        return m_image.size();
    }
    void paint(QPainter *painter) override
    {
        if (m_image.isNull() || width() <= 0 || height() <= 0) return;
        const auto fit = QSizeF(m_image.size()).scaled(size(), Qt::KeepAspectRatio);
        const QRectF target((width() - fit.width()) / 2, (height() - fit.height()) / 2,
                            fit.width(), fit.height());
        painter->setRenderHint(QPainter::SmoothPixmapTransform);
        painter->drawImage(target, m_image);
    }
private:
    QImage m_image;
};
