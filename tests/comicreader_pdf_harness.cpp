// tests/comicreader_pdf_harness.cpp — Biblio PDFs in the comic reader (Agent 1, 2026-12-16).
// Proves the desktop PDF backend end to end on a PDF written here with QPdfWriter:
//   1. PdfPageStore lists one {pdf, pdfPage} descriptor per page;
//   2. renderPdfPage gives an opaque page at kPdfRenderLongEdge with the drawn ink on it;
//   3. PageMeta round-trips the PdfPage source kind;
//   4. ComicReaderCore accepts the descriptors and decodes page 1 through the installed hook.
#include "comicreader/ComicReaderCore.h"
#include "comicreader/ComicReaderPdf.h"
#include "comicreader/ComicReaderTypes.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QPageSize>
#include <QPainter>
#include <QPdfWriter>
#include <QTemporaryDir>

#include <cstdio>

static int g_failures = 0;
#define CHECK(cond, what)                                                        \
    do {                                                                         \
        if (cond) std::printf("PASS %s\n", what);                                \
        else { std::printf("FAIL %s\n", what); ++g_failures; }                   \
    } while (0)

static QString writeFixture(const QString& dir) {
    const QString path = dir + QStringLiteral("/fixture.pdf");
    QPdfWriter writer(path);
    writer.setPageSize(QPageSize(QPageSize::A4));
    writer.setResolution(72);
    QPainter p(&writer);
    for (int page = 0; page < 3; ++page) {
        if (page) writer.newPage();
        p.fillRect(QRect(100, 100, 200, 200), Qt::black);   // ink square, top-left area
    }
    p.end();
    return path;
}

int main(int argc, char** argv) {
    QGuiApplication app(argc, argv);
    QTemporaryDir dir;
    const QString pdf = argc > 1 ? QString::fromLocal8Bit(argv[1]) : writeFixture(dir.path());

    PdfPageStore store;
    const QVariantList pages = store.localPages(pdf);
    std::printf("pages=%lld\n", static_cast<long long>(pages.size()));
    CHECK(pages.size() >= 1, "store lists pages");
    if (argc <= 1) CHECK(pages.size() == 3, "fixture has three pages");
    const QVariantMap first = pages.value(0).toMap();
    CHECK(first.value("pdfPage").toInt() == 0 && first.value("pdf").toString() == pdf,
          "descriptor carries pdf + pdfPage");

    QString why;
    QElapsedTimer t; t.start();
    const QImage img = comicreader::renderPdfPage(pdf, 0, &why);
    std::printf("render %dx%d in %lld ms %s\n", img.width(), img.height(),
                static_cast<long long>(t.elapsed()), qPrintable(why));
    CHECK(!img.isNull(), "page renders");
    CHECK(qMax(img.width(), img.height()) == comicreader::kPdfRenderLongEdge, "long edge at render size");
    CHECK(!img.hasAlphaChannel(), "page is opaque paper");
    if (argc <= 1) {
        const qreal s = comicreader::kPdfRenderLongEdge / 842.0;   // A4 height in points
        CHECK(qGray(img.pixel(int(200 * s), int(200 * s))) < 40, "ink drawn where the square is");
        CHECK(qGray(img.pixel(img.width() - 5, img.height() - 5)) > 240, "white paper elsewhere");
    }
    CHECK(comicreader::renderPdfPage(pdf, 9999, &why).isNull(), "out-of-range page fails cleanly");

    comicreader::PageMeta meta;
    meta.index = 2; meta.sourceKind = comicreader::PageSourceKind::PdfPage;
    meta.pdfPath = pdf; meta.pdfPage = 2;
    const comicreader::PageMeta back = comicreader::PageMeta::fromVariantMap(meta.toVariantMap());
    CHECK(back.sourceKind == comicreader::PageSourceKind::PdfPage && back.pdfPage == 2
          && back.pdfPath == pdf, "PageMeta round-trips the PDF source");

    comicreader::setPdfRenderer(&comicreader::renderPdfPage);
    comicreader::ComicReaderCore core;
    core.openEntry(QStringLiteral("pdf-entry"), pages, QStringLiteral("ltr"), {});
    CHECK(core.pageCount() == pages.size(), "core accepts PDF descriptors");
    const QVariantMap info = core.pageInfo(0);
    CHECK(info.value("error").toString() == QLatin1String("none"), "page 1 has no error on open");
    core.setVisible(QVariantList{0});
    QElapsedTimer wait; wait.start();
    while (core.readyCount() < 1 && wait.elapsed() < 10000)
        QCoreApplication::processEvents(QEventLoop::AllEvents, 50);
    std::printf("core readyCount=%d after %lld ms\n", core.readyCount(),
                static_cast<long long>(wait.elapsed()));
    CHECK(core.readyCount() >= 1, "core decodes a PDF page through the hook");

    std::printf(g_failures ? "RESULT FAIL (%d)\n" : "RESULT PASS\n", g_failures);
    return g_failures ? 1 : 0;
}
