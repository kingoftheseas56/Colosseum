// native/comicreader/ComicReaderPdf.h
//
// PDF pages as a third comic-reader page source (Agent 1, 2026-12-16: Biblio PDFs
// read in the comic reader). A PDF page descriptor is {index, pdf, pdfPage, group};
// the decode pool renders it lazily, exactly like a CBZ entry is read lazily.
//
// The renderer is a hook so the reader core stays free of any PDF library: the app
// installs the platform backend at startup (desktop: Qt PDF / PDFium; Android:
// android.graphics.pdf.PdfRenderer). With no hook installed a PDF page fails as
// DecodeFailed, so the core harnesses build and run without a PDF library.
#pragma once

#include <QImage>
#include <QObject>
#include <QString>
#include <QVariantList>

namespace comicreader {

// Renders page `page` (0-based) of the PDF at `path` to an opaque image whose long
// edge is about kPdfRenderLongEdge px. Returns a null image on failure and fills
// `error` when given. Called from decode-pool threads; implementations serialize.
using PdfRenderFn = QImage (*)(const QString& path, int page, QString* error);

// Long edge of a rendered PDF page. Comfortable for fit-width on a 1440p screen and a
// 4K TV's fit-height, and small enough for the 256/512 MiB page cache budget.
inline constexpr int kPdfRenderLongEdge = 2400;

inline PdfRenderFn& pdfRendererSlot() {
    static PdfRenderFn fn = nullptr;
    return fn;
}
inline void setPdfRenderer(PdfRenderFn fn) { pdfRendererSlot() = fn; }
inline PdfRenderFn pdfRenderer() { return pdfRendererSlot(); }

// Page counts are asked from the GUI thread (page lists, resume), while the decode pool holds the
// renderer for up to a second per heavy page. Counting once per file and remembering it keeps the
// GUI thread off the renderer's lock: a 705-page book froze the reader for 4 s without this.
int cachedPdfPageCount(const QString& path, int (*count)(const QString&));

// Platform backend entry points (ComicReaderPdf_desktop.cpp / ComicReaderPdf_android.cpp).
int pdfPageCount(const QString& path);   // -1 when the file can't be opened as a PDF
QImage renderPdfPage(const QString& path, int page, QString* error);

} // namespace comicreader

// The injected-store adapter a PDF host (qml/comicreader/BiblioPdfReader.qml) hands to
// ComicReaderShell: localPages(pdfPath) lists every page as a PDF page descriptor.
class PdfPageStore : public QObject
{
    Q_OBJECT

public:
    explicit PdfPageStore(QObject* parent = nullptr) : QObject(parent) {}

    Q_INVOKABLE QVariantList localPages(const QString& pdfPath) const;
    Q_INVOKABLE int pageCount(const QString& pdfPath) const;
};
