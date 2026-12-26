#include "EpubTextIndexer.h"
#include <QCoreApplication>
#include <QQmlComponent>
#include <QUrl>
#ifdef Q_OS_WIN
#include <QLibrary>
#else
#include <plutobook.h>
#endif
#ifdef Q_OS_ANDROID
bool initializeAndroidReaderResources();
#endif
#include <QDir>
#include <QFontMetricsF>
#include <QFutureWatcher>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickImageProvider>
#include <QRegularExpression>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <cmath>

namespace {
struct Word {
    QString text;
    int start = 0, end = 0, page = -1, paragraph = 0;
    QRect rect;
    QImage ink;
    QList<qreal> cuts;
};
struct Pluto {
#ifdef Q_OS_WIN
    // Reader4 ships a statically linked PlutoBook and exports this C ABI.
    // Use the packaged module from the application directory.
    struct Size { float width, height; };
    struct Margins { float top, right, bottom, left; };
    using Book = void;
    using Canvas = void;
    using Media = int;
    using Format = int;
    static constexpr Media screen = 1;
    static constexpr Format argb = 0;
    QLibrary lib;
#define PLUTO_API(result, name, args) result (*name) args = nullptr
#else
    using Size = plutobook_page_size_t;
    using Margins = plutobook_page_margins_t;
    using Book = plutobook_t;
    using Canvas = plutobook_canvas_t;
    using Media = plutobook_media_type_t;
    using Format = plutobook_image_format_t;
    static constexpr Media screen = PLUTOBOOK_MEDIA_TYPE_SCREEN;
    static constexpr Format argb = PLUTOBOOK_IMAGE_FORMAT_ARGB32;
#define PLUTO_API(result, name, args) static constexpr auto name = plutobook_##name
#endif
    PLUTO_API(Book *, create, (Size, Margins, Media));
    PLUTO_API(void, destroy, (Book *));
    PLUTO_API(bool, load_html, (Book *, const char *, int, const char *, const char *, const char *));
    PLUTO_API(unsigned, get_page_count, (const Book *));
    PLUTO_API(Canvas *, image_canvas_create, (int, int, Format));
    PLUTO_API(void, canvas_destroy, (Canvas *));
    PLUTO_API(void, canvas_scale, (Canvas *, float, float));
    PLUTO_API(void, render_page, (const Book *, Canvas *, unsigned));
    PLUTO_API(void, canvas_flush, (Canvas *));
    PLUTO_API(unsigned char *, image_canvas_get_data, (const Canvas *));
    PLUTO_API(int, image_canvas_get_stride, (const Canvas *));
#undef PLUTO_API

    bool init(QQmlEngine &engine) {
#ifdef Q_OS_WIN
        lib.setFileName(QDir(QCoreApplication::applicationDirPath()).filePath("Reader4/ReaderPlugin.dll"));
        if (!lib.load())
            return false;
#define RESOLVE_PLUTO(name) if (!(name = reinterpret_cast<decltype(name)>(lib.resolve("plutobook_" #name)))) return false
        RESOLVE_PLUTO(create);
        RESOLVE_PLUTO(destroy);
        RESOLVE_PLUTO(load_html);
        RESOLVE_PLUTO(get_page_count);
        RESOLVE_PLUTO(image_canvas_create);
        RESOLVE_PLUTO(canvas_destroy);
        RESOLVE_PLUTO(canvas_scale);
        RESOLVE_PLUTO(render_page);
        RESOLVE_PLUTO(canvas_flush);
        RESOLVE_PLUTO(image_canvas_get_data);
        RESOLVE_PLUTO(image_canvas_get_stride);
#undef RESOLVE_PLUTO
        // Register the module so its packaged fonts and ICU data are configured.
        QQmlComponent module(&engine);
        module.setData("import QtQml\nimport Reader4 1.0\nQtObject {}", QUrl());
        return module.isReady();
#elif defined(Q_OS_ANDROID)
        Q_UNUSED(engine);
        return initializeAndroidReaderResources();
#else
        Q_UNUSED(engine);
        return true;
#endif
    }

    QList<Word> render(const alignment::SpineDocument &doc, int width, int px, QString family,
                       const std::shared_ptr<std::atomic_bool> &cancelled, int baseOffset) {
        const auto &text = doc.displaySource;
        if (text.isEmpty() || text.size() > 150000)
            return {};
        QString html = QString("<style>@page{margin:0}body{margin:0;color:black;background:white}"
                               "p{font:%1px/1.73 %2,serif;word-spacing:.24em;margin:0 6px "
                               "12px;widows:2;orphans:2}span{white-space:nowrap}</style>")
                           .arg(px)
                           .arg(family);
        QList<Word> words;
        QRegularExpression token("\\S+", QRegularExpression::UseUnicodePropertiesOption);
        auto it = token.globalMatch(text);
        int pos = 0, paragraph = 0;
        auto canonical = [&](int offset) {
            return int(std::lower_bound(doc.map.cbegin(), doc.map.cend(), offset) - doc.map.cbegin());
        };
        while (it.hasNext()) {
            auto m = it.next();
            if (m.capturedLength() > 128 || words.size() >= 12000)
                return {};
            if (words.empty())
                html += "<p>";
            else if (text.mid(pos, m.capturedStart() - pos).contains('\n')) {
                ++paragraph;
                html += "</p><p>";
            } else {
                html += " ";
            }
            pos = m.capturedEnd();
            Word word;
            word.paragraph = paragraph;
            word.text = m.captured();
            word.start = baseOffset + canonical(m.capturedStart());
            word.end = baseOffset + canonical(pos);
            words.append(word);
            html += QString("<span style=\"background:#ff%1\">%2</span>")
                        .arg(words.size(), 4, 16, QChar('0'))
                        .arg(word.text.toHtmlEscaped());
        }
        auto bytes = (html + "</p>").toUtf8();
        if (cancelled->load())
            return {};
        int W = width * 2, H = 1280;
        qint64 maskBytes = 0;
        auto book = create({W * .375f, H * .375f}, {0, 0, 0, 0}, screen);
        if (!book || !load_html(book, bytes.data(), int(bytes.size()), "", "", "")) {
            if (book)
                destroy(book);
            return {};
        }
        int pages = get_page_count(book);
        QFont font(family);
        font.setPixelSize(px * 2);
        QFontMetricsF fm(font);
        for (int n = 0; n < pages; n++) {
            if (cancelled->load() || pages > 200) {
                destroy(book);
                return {};
            }
            auto canvas = image_canvas_create(W, H, argb);
            if (!canvas) {
                destroy(book);
                return {};
            }
            canvas_scale(canvas, 2, 2);
            render_page(book, canvas, n);
            canvas_flush(canvas);
            QImage page(image_canvas_get_data(canvas), W, H,
                        image_canvas_get_stride(canvas), QImage::Format_ARGB32);
            if (page.isNull()) {
                canvas_destroy(canvas);
                destroy(book);
                return {};
            }
            // Solid background IDs give the word boxes. The red channel holds unmodified ink.
            QVector<QRect> bounds(words.size());
            for (int y = 1; y < H - 1; y++) {
                auto row = reinterpret_cast<const QRgb *>(page.constScanLine(y));
                for (int x = 1; x < W - 1; x++) {
                    auto v = row[x];
                    int k = int(v & 65535) - 1;
                    if (k < 0 || k >= words.size() || qRed(v) != 255 || row[x - 1] != v ||
                        row[x + 1] != v || row[x - W] != v || row[x + W] != v)
                        continue;
                    bounds[k] |= QRect(x, y, 1, 1);
                }
            }
            for (int k = 0; k < bounds.size(); k++) {
                if (bounds[k].isEmpty())
                    continue;
                auto &w = words[k];
                if (w.page >= 0) {
                    canvas_destroy(canvas);
                    destroy(book);
                    return {};
                }
                w.page = n;
                w.rect = bounds[k].adjusted(-1, -1, 1, 1);
                maskBytes += qint64(w.rect.width()) * w.rect.height();
                if (maskBytes > 96000000) {
                    canvas_destroy(canvas);
                    destroy(book);
                    return {};
                }
                w.ink = page.copy(w.rect).convertToFormat(QImage::Format_Alpha8);
                for (int y = 0; y < w.ink.height(); y++) {
                    auto dest = w.ink.scanLine(y);
                    auto src =
                        reinterpret_cast<const QRgb *>(page.constScanLine(y + w.rect.y())) + w.rect.x();
                    for (int x = 0; x < w.ink.width(); x++)
                        dest[x] = 255 - qRed(src[x]);
                }
                double width = qMax(1., fm.horizontalAdvance(w.text));
                w.cuts << 0.;
                for (int i = 1; i < w.text.size(); i++) {
                    if (w.text.at(i).isLowSurrogate())
                        continue;
                    int approx = qRound(w.rect.width() * fm.horizontalAdvance(w.text.left(i)) / width);
                    int best = approx, cost = INT_MAX;
                    for (int x = qMax(1, approx - 4); x < qMin(w.ink.width(), approx + 5); x++) {
                        int c = abs(x - approx) * 12;
                        for (int y = 0; y < w.ink.height(); y++)
                            c += w.ink.constScanLine(y)[x];
                        if (c < cost) {
                            best = x;
                            cost = c;
                        }
                    }
                    int low = qRound(w.cuts.last() * 2) + 1;
                    int high = w.ink.width() - int(w.text.size() - i);
                    if (low > high) {
                        canvas_destroy(canvas);
                        destroy(book);
                        return {};
                    }
                    w.cuts << qBound(low, best, high) * .5;
                }
                w.cuts << w.rect.width() * .5;
            }
            canvas_destroy(canvas);
        }
        destroy(book);

        for (const auto &word : std::as_const(words))
            if (word.page < 0)
                return {};
        return words;
    }
};
struct Ink : QQuickImageProvider {
    Ink() : QQuickImageProvider(Image) {}
    QList<Word> words;
    int revision = 0;
    // Work in 2x alpha space. Only build masks when Qt requests a new texture.
    static QImage stroke(const QImage &src, qreal radius) {
        QImage mask = src.copy();
        const int extent = qCeil(radius);
        for (int y = 0; y < src.height(); ++y) {
            auto dst = mask.scanLine(y);
            for (int j = qMax(0, y - extent); j <= qMin(src.height() - 1, y + extent); ++j) {
                auto row = src.constScanLine(j);
                for (int x = 0; x < src.width(); ++x) {
                    for (int i = qMax(0, x - extent); i <= qMin(src.width() - 1, x + extent); ++i) {
                        const auto weight = qBound(0., 1. + radius - std::hypot(i - x, j - y), 1.);
                        dst[x] = qMax(dst[x], uchar(qRound(row[i] * weight)));
                    }
                }
            }
        }
        return mask;
    }

    // A CSS shadow's standard deviation is half its blur radius, at twice screen resolution.
    static QImage shadow(const QImage &src, qreal blur) {
        const int pad = qCeil(3 * blur);
        const int width = src.width() + 2 * pad, height = src.height() + 2 * pad;
        QVector<float> kernel(2 * pad + 1);
        float sum = 0;
        for (int i = -pad; i <= pad; ++i) {
            kernel[i + pad] = std::exp(-i * i / (2 * blur * blur));
            sum += kernel[i + pad];
        }
        for (auto &value : kernel)
            value /= sum;
        QVector<float> temp(width * src.height());
        for (int y = 0; y < src.height(); ++y) {
            auto row = src.constScanLine(y);
            for (int x = 0; x < src.width(); ++x)
                if (row[x])
                    for (int i = 0; i < kernel.size(); ++i)
                        temp[y * width + x + i] += kernel[i] * row[x];
        }
        QImage mask(width, height, QImage::Format_Alpha8);
        for (int y = 0; y < height; ++y) {
            auto dst = mask.scanLine(y);
            for (int x = 0; x < width; ++x) {
                float alpha = 0;
                for (int j = qMax(0, y - 2 * pad); j <= qMin(src.height() - 1, y); ++j)
                    alpha += kernel[y - j] * temp[j * width + x];
                dst[x] = uchar(qBound(0, qRound(alpha), 255));
            }
        }
        return mask;
    }

    QImage requestImage(const QString &id, QSize *size, const QSize &) override {
        // RGB / mask / radius in hundredths of a pixel / layout revision / word index
        const auto parts = id.split('/');
        if (parts.size() != 5 || parts[3].toInt() != revision)
            return {};
        const int index = parts[4].toInt();
        const QColor color("#" + parts[0]);
        if (!color.isValid() || index < 0 || index >= words.size())
            return {};
        const auto &source = words.at(index).ink;
        const qreal radius = parts[2].toInt() / 100.;
        QImage mask = source;
        if (parts[1] == "shadow" && radius > 0 && radius <= 14)
            mask = shadow(source, radius);
        else if (parts[1] == "stroke" && radius > 0 && radius <= 1.2)
            mask = stroke(source, radius);
        QImage result(mask.size(), QImage::Format_ARGB32_Premultiplied);
        for (int y = 0; y < mask.height(); y++) {
            auto dst = reinterpret_cast<QRgb *>(result.scanLine(y));
            auto src = mask.constScanLine(y);
            for (int x = 0; x < mask.width(); x++)
                dst[x] = qPremultiply(qRgba(color.red(), color.green(), color.blue(), src[x]));
        }
        if (size)
            *size = result.size();
        return result;
    }
};

class PlutoPaper final : public QObject {
    Q_OBJECT
    QQmlEngine &engine;
    Ink *ink;
    std::shared_ptr<Pluto> api;
    std::shared_ptr<std::atomic_bool> cancelled;
    struct Chapter {
        alignment::SpineDocument text;
        QList<int> breaks;
    };
    QList<Chapter> chapters;

    const Chapter *chapterFor(const QString &href) const {
        auto it = std::find_if(chapters.cbegin(), chapters.cend(),
                               [&href](const auto &chapter) { return chapter.text.href == href; });
        return it == chapters.cend() ? nullptr : &*it;
    }
    static QPair<int, int> bounds(const Chapter &chapter, int offset) {
        const auto &breaks = chapter.breaks;
        offset = qBound(0, offset, breaks.last() - 1);
        auto end = std::upper_bound(breaks.cbegin(), breaks.cend(), offset);
        return {*(end - 1), *end};
    }
    static QList<int> sectionBreaks(const QString &text) {
        // Keep each batch of word textures bounded even for a single-spine EPUB.
        QList<int> result{0};
        static constexpr int sectionSize = 8000;
        while (text.size() - result.last() > sectionSize) {
            const int after = result.last() + sectionSize;
            const int space = text.lastIndexOf(u' ', after);
            result.append(space > result.last() ? space + 1 : after);
        }
        result.append(text.size());
        return result;
    }
    quint64 publication = 0;
    bool initialized = false;
    QThreadPool pool;

  public:
    explicit PlutoPaper(QQmlEngine &engine)
        : QObject(&engine), engine(engine), ink(new Ink), api(std::make_shared<Pluto>()) {
        pool.setMaxThreadCount(1);
        engine.addImageProvider("plutoink", ink);
    }
    ~PlutoPaper() override {
        if (cancelled)
            cancelled->store(true);
    }
    Q_INVOKABLE void reset() {
        if (cancelled)
            cancelled->store(true);
        ++publication;
        chapters.clear();
        ink->words.clear();
        ++ink->revision;
    }
    Q_INVOKABLE void open(const QString &path) {
        reset();
        if (!initialized)
            initialized = api->init(engine);
        if (!initialized) {
            emit opened({}, {}, {}, tr("The PlutoBook runtime could not be loaded."));
            return;
        }
        const auto request = publication;
        auto watcher = new QFutureWatcher<alignment::EpubIndex>(this);
        connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, request] {
            watcher->deleteLater();
            if (publication != request)
                return;
            auto index = watcher->result();
            QVariantList contents;
            if (index.ok) {
                for (auto &chapter : index.documents) {
                    if (chapter.canonical.isEmpty())
                        continue;
                    contents.append(QVariantMap{{"href", chapter.href}, {"label", chapter.label},
                                                {"length", chapter.canonical.size()}});
                    const auto breaks = sectionBreaks(chapter.canonical);
                    chapters.append(Chapter{std::move(chapter), breaks});
                }
            }
            emit opened(contents, index.title, index.author,
                        contents.isEmpty() ? tr("This EPUB has no readable prose.") : QString());
        });
        const auto url = QUrl(path);
        const QString local = url.isLocalFile() ? url.toLocalFile() : path;
        watcher->setFuture(QtConcurrent::run(&pool, [local] { return alignment::EpubTextIndexer().index(local); }));
    }
    Q_INVOKABLE QVariantMap locate(int offset) const {
        const auto &words = ink->words;
        auto it = std::lower_bound(words.cbegin(), words.cend(), offset,
                                   [](const Word &word, int at) { return word.end <= at; });
        if (words.isEmpty())
            return {};
        if (it == words.cend())
            --it;
        return {{"id", int(it - words.cbegin())},
                {"y", it->page * 640 + it->rect.y() * .5},
                {"x", it->rect.x() * .5},
                {"w", it->rect.width() * .5},
                {"h", it->rect.height() * .5}};
    }
    Q_INVOKABLE QVariantMap section(const QString &href, int offset) const {
        const auto *chapter = chapterFor(href);
        if (!chapter)
            return {};
        const auto [begin, end] = bounds(*chapter, offset);
        return {{"start", begin}, {"end", end}, {"length", chapter->breaks.last()}};
    }
    Q_INVOKABLE void layout(QString href, int offset, int width, int px, QString family) {
        if (cancelled)
            cancelled->store(true);
        const auto *chapter = chapterFor(href);
        if (!chapter || width < 160 || width > 2000 || px < 10 || px > 48) {
            emit ready(href, -1, {});
            return;
        }
        const auto [begin, end] = bounds(*chapter, offset);
        const auto &source = chapter->text;
        const int startText = source.map.at(begin);
        const qsizetype endText = end == source.map.size() ? source.displaySource.size() : source.map.at(end);
        alignment::SpineDocument doc;
        doc.displaySource = source.displaySource.mid(startText, endText - startText);
        doc.map.reserve(end - begin);
        for (int i = begin; i < end; ++i)
            doc.map.append(source.map.at(i) - startText);
        auto ticket = cancelled = std::make_shared<std::atomic_bool>(false);
        auto watcher = new QFutureWatcher<QList<Word>>(this);
        connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, ticket, href, begin, width, px] {
            watcher->deleteLater();
            if (ticket->load())
                return;
            ink->words = watcher->result();
            ++ink->revision;
            QVariantList pages, rows;
            int page = 0;
            for (int i = 0; i < ink->words.size(); ++i) {
                const auto &w = ink->words.at(i);
                while (page < w.page) {
                    pages.append(QVariant(rows));
                    rows.clear();
                    ++page;
                }
                QVariantList cuts;
                for (auto x : w.cuts)
                    cuts << x;
                rows << QVariantMap{{"id", i},
                                    {"rev", ink->revision},
                                    {"paragraph", w.paragraph},
                                    {"start", w.start},
                                    {"end", w.end},
                                    {"x", w.rect.x() * .5},
                                    {"y", w.rect.y() * .5},
                                    {"w", w.rect.width() * .5},
                                    {"h", w.rect.height() * .5},
                                    {"cuts", cuts}};
            }
            if (!rows.isEmpty())
                pages.append(QVariant(rows));
            qInfo() << "PlutoBook Read Along" << width << px << "words" << ink->words.size() << "pages"
                    << pages.size();
            emit ready(href, begin, pages);
        });
        watcher->setFuture(
            QtConcurrent::run(&pool, [runtime = api, ticket, chapter = std::move(doc), begin, width, px, family] {
                return runtime->render(chapter, width, px, family == "Literata" ? "Literata" : "Georgia",
                                       ticket, begin);
            }));
    }
  signals:
    void opened(QVariantList chapters, QString title, QString author, QString error);
    void ready(QString href, int start, QVariantList pages);
};
} // namespace
void installPlutoPaper(QQmlEngine &engine) {
    engine.rootContext()->setContextProperty("PlutoReadAlong", new PlutoPaper(engine));
}
#include "PlutoPaper.moc"
