#include "FeriaBrowserPolicy.h"

#include <QBuffer>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QPageRanges>
#include <QPainter>
#include <QPdfDocument>
#include <QPointer>
#include <QQuickPaintedItem>
#include <QSaveFile>

#ifdef FERIA_PRINT_SUPPORT
#include <QFutureWatcher>
#include <QPrinter>
#include <QPrinterInfo>
#include <QtConcurrent/QtConcurrentRun>
#endif

namespace {
QImage renderPage(QPdfDocument &doc, int page, const QSize &bounds)
{
    const auto points = doc.pagePointSize(page);
    if (points.isEmpty() || bounds.isEmpty()) return {};
    const auto size = points.scaled(bounds, Qt::KeepAspectRatio).toSize();
    if (size.isEmpty()) return {};
    const QImage pageData = doc.render(page, size);
    if (pageData.isNull()) return {};
    QImage result(size, QImage::Format_RGB32);
    result.fill(Qt::white);
    QPainter painter(&result);
    painter.drawImage(QPoint(0, 0), pageData);
    return result;
}

QPageRanges selectedPages(QString text, int count)
{
    QPageRanges ranges;
    text = text.trimmed();
    if (count <= 0 || text.size() > 512) return {};
    if (text.isEmpty()) {
        ranges.addRange(1, count);
        return ranges;
    }
    // Reject malformed, reversed and out-of-document selections. A typo
    // must never fall back to printing every page.
    for (const auto &item : text.split(',')) {
        const auto pair = item.split('-');
        if (pair.size() > 2) return {};
        bool firstOk = false, lastOk = false;
        const int first = pair.first().trimmed().toInt(&firstOk);
        const int last = pair.last().trimmed().toInt(&lastOk);
        if (!firstOk || !lastOk || first < 1 || first > last || last > count) return {};
        ranges.addRange(first, last);
    }
    return ranges;
}

#ifdef FERIA_PRINT_SUPPORT
// Enumerating and opening printers can involve a network spooler. Only do
// either after a user gesture, and use worker-local PDF and paint devices.
bool sendToPrinter(QByteArray bytes, const QString &device, const QPageRanges &pages,
                   int copies, bool grayscale)
{
    const auto target = QPrinterInfo::printerInfo(device);
    if (target.isNull() || target.printerName() != device) return false;
    QBuffer source(&bytes);
    if (!source.open(QIODevice::ReadOnly)) return false;
    QPdfDocument pdf;
    pdf.load(&source);
    if (pdf.status() != QPdfDocument::Status::Ready || pages.isEmpty()
            || pages.lastPage() > pdf.pageCount()) return false;

    QPrinter printer(target, QPrinter::HighResolution);
    if (!printer.isValid() || printer.printerName() != device) return false;
    const auto points = pdf.pagePointSize(pages.firstPage() - 1);
    if (points.isEmpty()) return false;
    const bool landscape = points.width() > points.height();
    const QPageSize stock(landscape ? points.transposed() : points, QPageSize::Point);
    if (!printer.setPageSize(stock)
            || !printer.setPageOrientation(landscape ? QPageLayout::Landscape : QPageLayout::Portrait))
        return false;
    printer.setDocName(QStringLiteral("Feria"));
    printer.setColorMode(grayscale ? QPrinter::GrayScale : QPrinter::Color);
    const bool collate = printer.supportsMultipleCopies();
    printer.setCopyCount(collate ? copies : 1);
    printer.setCollateCopies(true);
    QPainter painter;
    if (!painter.begin(&printer)) return false;
    bool first = true;
    for (int copy = 0; copy < (collate ? 1 : copies); ++copy) {
        for (const auto range : pages.toRangeList()) {
            for (int number = range.from; number <= range.to; ++number) {
                if (!first && !printer.newPage()) { printer.abort(); return false; }
                first = false;
                const QSize paper = printer.pageRect(QPrinter::DevicePixel).size().toSize();
                const auto image = renderPage(pdf, number - 1, paper.boundedTo(QSize(2800, 3300)));
                if (image.isNull()) { printer.abort(); return false; }
                const QSize area = image.size().scaled(paper, Qt::KeepAspectRatio);
                const QPoint offset((paper.width() - area.width()) / 2, (paper.height() - area.height()) / 2);
                painter.drawImage(QRect(offset, area), image);
            }
        }
    }
    return painter.end() && printer.printerState() != QPrinter::Error
        && printer.printerState() != QPrinter::Aborted;
}
#endif

// Render a single sheet directly in Qt Quick. A print preview never needs a
// disk file, image URL, network request, global image cache or web contents.
class PrintSheet final : public QQuickPaintedItem
{
public:
    explicit PrintSheet(QQuickItem *host) : QQuickPaintedItem(host)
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

// The preview and the saved PDF use the same byte array from Chromium.
// Keep previews in memory, including when the originating page is private.
class FeriaPrintDocument final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int pageCount READ pageCount CONSTANT)
    Q_PROPERTY(bool canPrint READ canPrint CONSTANT)
    Q_PROPERTY(QStringList devices READ devices NOTIFY devicesChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
public:
    FeriaPrintDocument(FeriaBrowserRuntime *runtime, QObject *view, qint64 work, const QByteArray &pdf)
        : QObject(view), m_runtime(runtime), m_work(work)
    {
        m_buffer.setData(pdf);
        if (m_buffer.open(QIODevice::ReadOnly)) m_document.load(&m_buffer);
    }

    int pageCount() const
    {
        return m_document.status() == QPdfDocument::Status::Ready ? m_document.pageCount() : 0;
    }
    QStringList devices() const { return m_devices; }
    bool busy() const { return m_busy; }
    bool canPrint() const
    {
#ifdef FERIA_PRINT_SUPPORT
        return true;
#else
        return false;
#endif
    }

    Q_INVOKABLE QSize preview(QObject *surface, int page)
    {
        auto *host = qobject_cast<QQuickItem *>(surface);
        auto *view = qobject_cast<QQuickItem *>(parent());
        if (!live() || page < 1 || page > pageCount() || !host || !view
                || !host->window() || host->window() != view->window()) return {};
        if (m_sheet && m_sheet->parentItem() != host) return {};
        if (!m_sheet) {
            m_sheet = new PrintSheet(host);
            m_sheet->setParent(this);
        }
        return m_sheet->setImage(renderPage(m_document, page - 1, QSize(1400, 1600)));
    }

    Q_INVOKABLE bool savePdf(const QUrl &url)
    {
        if (!live() || m_busy || !url.isLocalFile() || !url.authority().isEmpty()
                || url.hasQuery() || url.hasFragment()) return false;
        const auto path = QDir::fromNativeSeparators(url.toLocalFile());
        if (!QDir::isAbsolutePath(path) || path.startsWith("//") || path.contains(QChar::Null)
                || !path.endsWith(".pdf", Qt::CaseInsensitive) || QFileInfo(path).isSymLink())
            return false;
#ifdef Q_OS_WIN
        if (path.indexOf(':', 2) >= 0) return false;
#endif
        QSaveFile file(path);
        return file.open(QIODevice::WriteOnly)
            && file.write(m_buffer.data()) == m_buffer.size() && file.commit();
    }

    Q_INVOKABLE bool acceptsPages(const QString &pages) const
    {
        return live() && !selectedPages(pages, pageCount()).isEmpty();
    }

    Q_INVOKABLE void discover()
    {
#ifdef FERIA_PRINT_SUPPORT
        if (!live() || m_busy) return;
        m_busy = true;
        emit busyChanged();
        auto *watcher = new QFutureWatcher<QStringList>(this);
        connect(watcher, &QFutureWatcher<QStringList>::finished, this, [this, watcher] {
            watcher->deleteLater();
            if (!live()) return;
            m_devices = watcher->result();
            m_busy = false;
            emit devicesChanged();
            emit busyChanged();
        });
        watcher->setFuture(QtConcurrent::run([] { return QPrinterInfo::availablePrinterNames(); }));
#endif
    }

    Q_INVOKABLE bool print(const QString &device, const QString &selection, int copies, bool grayscale)
    {
#ifdef FERIA_PRINT_SUPPORT
        const auto pages = selectedPages(selection, pageCount());
        if (!live() || m_busy || device.isEmpty() || !m_devices.contains(device)
                || copies < 1 || copies > 20 || pages.isEmpty()) return false;
        m_busy = true;
        emit busyChanged();
        auto *watcher = new QFutureWatcher<bool>(this);
        connect(watcher, &QFutureWatcher<bool>::finished, this, [this, watcher] {
            watcher->deleteLater();
            if (!live()) return;
            m_busy = false;
            emit busyChanged();
            emit submitted(watcher->result());
        });
        watcher->setFuture(QtConcurrent::run(sendToPrinter, m_buffer.data(), device, pages, copies, grayscale));
        return true;
#else
        Q_UNUSED(device)
        Q_UNUSED(selection)
        Q_UNUSED(copies)
        Q_UNUSED(grayscale)
        return false;
#endif
    }

    Q_INVOKABLE void discard()
    {
        m_work = 0;
        if (m_sheet) m_sheet->setVisible(false);
        deleteLater();
    }

signals:
    void busyChanged();
    void devicesChanged();
    void submitted(bool ok);

private:
    bool live() const { return m_runtime && m_work && m_runtime->workValid(m_work); }
    QPointer<FeriaBrowserRuntime> m_runtime;
    qint64 m_work;
    QBuffer m_buffer;
    QPdfDocument m_document;
    QPointer<PrintSheet> m_sheet;
    bool m_busy = false;
    QStringList m_devices;
};
}

QObject *FeriaBrowserPolicy::createPrintDocument(QObject *view, qint64 work, const QByteArray &pdf) const
{
    if (!view || !m_runtime->ownsRequest(view, work)
            || !pdf.startsWith("%PDF-") || pdf.size() > 128 * 1024 * 1024) return nullptr;
    auto *job = new FeriaPrintDocument(m_runtime, view, work, pdf);
    if (job->pageCount() > 0) return job;
    delete job;
    return nullptr;
}

#include "FeriaPrintDocument.moc"
