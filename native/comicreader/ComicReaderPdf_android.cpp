// native/comicreader/ComicReaderPdf_android.cpp — android.graphics.pdf.PdfRenderer backend.
// The platform renderer ships on every Android device (API 21+) and every ABI, the TV's
// ARM32 included, so Android carries no PDF library. Java side:
// native/platform/android/src/org/colosseum/platform/PdfPages.java (synchronized there).
#include "comicreader/ComicReaderPdf.h"

#include <QCoreApplication>
#include <QJniEnvironment>
#include <QJniObject>
#include <QHash>
#include <QMutex>
#include <QMutexLocker>
#include <QUrl>
#include <QVariantMap>

namespace comicreader {
QString javaPathOf(const QString& path);
namespace {

constexpr const char* kPdfPagesClass = "org/colosseum/platform/PdfPages";

} // namespace
QString javaPathOf(const QString& path) {
    // content:// stays a content URI (the Java side opens it through the resolver);
    // file:// becomes a plain filesystem path.
    const QUrl url(path);
    return url.isLocalFile() ? url.toLocalFile() : path;
}

int pdfPageCount(const QString& path) {
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid())
        return -1;
    const QJniObject jpath = QJniObject::fromString(javaPathOf(path));
    return QJniObject::callStaticMethod<jint>(
        kPdfPagesClass, "pageCount", "(Landroid/content/Context;Ljava/lang/String;)I",
        context.object<jobject>(), jpath.object<jstring>());
}

QImage renderPdfPage(const QString& path, int page, QString* error) {
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid()) {
        if (error) *error = QStringLiteral("no Android context");
        return {};
    }
    const QJniObject jpath = QJniObject::fromString(javaPathOf(path));
    const QJniObject result = QJniObject::callStaticObjectMethod(
        kPdfPagesClass, "render", "(Landroid/content/Context;Ljava/lang/String;II)[I",
        context.object<jobject>(), jpath.object<jstring>(), jint(page),
        jint(kPdfRenderLongEdge));
    QJniEnvironment env;
    if (env.checkAndClearExceptions() || !result.isValid()) {
        if (error) *error = QStringLiteral("PdfRenderer failed");
        return {};
    }
    const auto array = result.object<jintArray>();
    const jsize length = env->GetArrayLength(array);
    if (length < 2) {
        if (error) *error = QStringLiteral("PdfRenderer returned nothing");
        return {};
    }
    jint header[2] = {0, 0};
    env->GetIntArrayRegion(array, 0, 2, header);
    const int width = header[0];
    const int height = header[1];
    if (width <= 0 || height <= 0 || length != 2 + jsize(width) * jsize(height)) {
        if (error) *error = QStringLiteral("PdfRenderer size mismatch");
        return {};
    }
    // Bitmap.getPixels gives packed 0xAARRGGBB ints == QImage::Format_ARGB32 in native order.
    QImage image(width, height, QImage::Format_ARGB32);
    for (int y = 0; y < height; ++y) {
        env->GetIntArrayRegion(array, 2 + y * width, width,
                               reinterpret_cast<jint*>(image.scanLine(y)));
    }
    return image.convertToFormat(QImage::Format_RGB32);
}

} // namespace comicreader

using comicreader::javaPathOf;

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
    for (int i = 0; i < count; ++i) {
        out.append(QVariantMap{
            {QStringLiteral("index"), i},
            {QStringLiteral("pdf"), javaPathOf(pdfPath)},
            {QStringLiteral("pdfPage"), i},
            {QStringLiteral("group"), 0},
        });
    }
    return out;
}

int PdfPageStore::pageCount(const QString& pdfPath) const {
    return comicreader::cachedPdfPageCount(pdfPath, &comicreader::pdfPageCount);
}
