// native/comicreader/ComicReaderPdf_desktop.cpp — Qt PDF (PDFium) backend.
#include "comicreader/ComicReaderPdf.h"

#include <QMutex>
#include <QMutexLocker>
#include <QPainter>
#include <QPdfDocument>
#include <QHash>
#include <QUrl>
#include <QVariantMap>

#include <memory>

namespace comicreader {

namespace {

// One open document, reused across pages. PDFium is not re-entrant, so every call
// goes through this lock; the decode pool has only two lanes anyway.
QMutex& docMutex() {
    static QMutex m;
    return m;
}
std::unique_ptr<QPdfDocument>& cachedDoc() {
    static std::unique_ptr<QPdfDocument> doc;
    return doc;
}
QString& cachedPath() {
    static QString path;
    return path;
}

QString localPathOf(const QString& path) {
    const QUrl url(path);
    return url.isLocalFile() ? url.toLocalFile() : path;
}

// Caller holds docMutex().
QPdfDocument* openLocked(const QString& rawPath) {
    const QString path = localPathOf(rawPath);
    auto& doc = cachedDoc();
    if (doc && cachedPath() == path && doc->status() == QPdfDocument::Status::Ready)
        return doc.get();
    doc = std::make_unique<QPdfDocument>();
    cachedPath() = path;
    if (doc->load(path) != QPdfDocument::Error::None
        || doc->status() != QPdfDocument::Status::Ready) {
        doc.reset();
        cachedPath().clear();
        return nullptr;
    }
    return doc.get();
}

} // namespace

int pdfPageCount(const QString& path) {
    QMutexLocker lock(&docMutex());
    QPdfDocument* doc = openLocked(path);
    return doc ? doc->pageCount() : -1;
}

QImage renderPdfPage(const QString& path, int page, QString* error) {
    QMutexLocker lock(&docMutex());
    QPdfDocument* doc = openLocked(path);
    if (!doc) {
        if (error) *error = QStringLiteral("cannot open PDF");
        return {};
    }
    if (page < 0 || page >= doc->pageCount()) {
        if (error) *error = QStringLiteral("page out of range");
        return {};
    }
    const QSizeF points = doc->pagePointSize(page);
    if (points.width() <= 0 || points.height() <= 0) {
        if (error) *error = QStringLiteral("empty page");
        return {};
    }
    const qreal scale = kPdfRenderLongEdge / qMax(points.width(), points.height());
    const QSize target(qMax(1, qRound(points.width() * scale)),
                       qMax(1, qRound(points.height() * scale)));
    const QImage rendered = doc->render(page, target);   // annotations are drawn by default
    if (rendered.isNull()) {
        if (error) *error = QStringLiteral("render failed");
        return {};
    }
    // PDFs assume white paper; PDFium leaves unpainted areas transparent.
    QImage paper(rendered.size(), QImage::Format_RGB32);
    paper.fill(Qt::white);
    QPainter painter(&paper);
    painter.drawImage(0, 0, rendered);
    painter.end();
    return paper;
}

} // namespace comicreader

int comicreader::cachedPdfPageCount(const QString& path, int (*count)(const QString&)) {
    static QMutex mutex;
    static QHash<QString, int> counts;
    {
        QMutexLocker lock(&mutex);
        const auto it = counts.constFind(path);
        if (it != counts.constEnd()) return it.value();
    }
    const int n = count(path);   // the one slow call per file, outside the cache lock
    if (n > 0) {
        QMutexLocker lock(&mutex);
        counts.insert(path, n);
    }
    return n;
}

QVariantList PdfPageStore::localPages(const QString& pdfPath) const {
    QVariantList out;
    const int count = comicreader::cachedPdfPageCount(pdfPath, &comicreader::pdfPageCount);
    const QUrl url(pdfPath);
    const QString path = url.isLocalFile() ? url.toLocalFile() : pdfPath;
    for (int i = 0; i < count; ++i) {
        out.append(QVariantMap{
            {QStringLiteral("index"), i},
            {QStringLiteral("pdf"), path},
            {QStringLiteral("pdfPage"), i},
            {QStringLiteral("group"), 0},
        });
    }
    return out;
}

int PdfPageStore::pageCount(const QString& pdfPath) const {
    return comicreader::cachedPdfPageCount(pdfPath, &comicreader::pdfPageCount);
}
