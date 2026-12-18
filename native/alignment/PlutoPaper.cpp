// Developer-only PlutoBook 0.21 C ABI. The opt-in directory contains the library
// and its fontconfig folder. Never search PATH or load a book-supplied library.
#include "EpubTextIndexer.h"
#include "LiveNarration.h"
#include <QDir>
#include <QFontMetricsF>
#include <QFutureWatcher>
#include <QLibrary>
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
    int start = 0, end = 0, page = -1;
    QRect rect;
    QImage ink;
    QList<qreal> cuts;
};
struct Pluto {
    struct Size {
        float width, height;
    };
    struct Margins {
        float top, right, bottom, left;
    };
    QLibrary lib;
    void *(*create)(Size, Margins, int) = nullptr;
    void (*destroy)(void *) = nullptr;
    bool (*load_html)(void *, const char *, int, const char *, const char *, const char *) = nullptr;
    unsigned (*get_page_count)(const void *) = nullptr;
    void *(*image_canvas_create)(int, int, int) = nullptr;
    void (*canvas_destroy)(void *) = nullptr;
    void (*canvas_scale)(void *, float, float) = nullptr;
    void (*render_page)(const void *, void *, unsigned) = nullptr;
    void (*canvas_flush)(void *) = nullptr;
    unsigned char *(*image_canvas_get_data)(const void *) = nullptr;
    void (*set_fontconfig_path)(const char *) = nullptr;
    bool init(QDir dir) {
        lib.setFileName(dir.filePath("plutobook"));
        if (!lib.load())
            return false;
        if (!(create = reinterpret_cast<decltype(create)>(lib.resolve("plutobook_create"))))
            return false;
        if (!(destroy = reinterpret_cast<decltype(destroy)>(lib.resolve("plutobook_destroy"))))
            return false;
        if (!(load_html = reinterpret_cast<decltype(load_html)>(lib.resolve("plutobook_load_html"))))
            return false;
        if (!(get_page_count =
                  reinterpret_cast<decltype(get_page_count)>(lib.resolve("plutobook_get_page_count"))))
            return false;
        if (!(image_canvas_create = reinterpret_cast<decltype(image_canvas_create)>(
                  lib.resolve("plutobook_image_canvas_create"))))
            return false;
        if (!(canvas_destroy =
                  reinterpret_cast<decltype(canvas_destroy)>(lib.resolve("plutobook_canvas_destroy"))))
            return false;
        if (!(canvas_scale =
                  reinterpret_cast<decltype(canvas_scale)>(lib.resolve("plutobook_canvas_scale"))))
            return false;
        if (!(render_page =
                  reinterpret_cast<decltype(render_page)>(lib.resolve("plutobook_render_page"))))
            return false;
        if (!(canvas_flush =
                  reinterpret_cast<decltype(canvas_flush)>(lib.resolve("plutobook_canvas_flush"))))
            return false;
        if (!(image_canvas_get_data = reinterpret_cast<decltype(image_canvas_get_data)>(
                  lib.resolve("plutobook_image_canvas_get_data"))))
            return false;
        if (!(set_fontconfig_path = reinterpret_cast<decltype(set_fontconfig_path)>(
                  lib.resolve("plutobook_set_fontconfig_path"))))
            return false;
        set_fontconfig_path(QDir::toNativeSeparators(dir.filePath("fontconfig")).toUtf8().constData());
        return true;
    }
    QList<Word> render(const alignment::SpineDocument &doc, int width, int px, QString family,
                       const std::shared_ptr<std::atomic_bool> &cancelled) {
        const auto &text = doc.displaySource;
        if (text.isEmpty() || text.size() > 150000)
            return {};
        QString html = QString("<style>@page{margin:0}body{margin:0;color:black;background:white}"
                               "p{font:%1px/1.55 %2,serif;margin:0 6px "
                               "12px;widows:2;orphans:2}span{white-space:nowrap}</style>")
                           .arg(px)
                           .arg(family);
        QList<Word> words;
        QRegularExpression token("\\S+", QRegularExpression::UseUnicodePropertiesOption);
        auto it = token.globalMatch(text);
        int pos = 0;
        auto canonical = [&](int offset) {
            return int(std::lower_bound(doc.map.cbegin(), doc.map.cend(), offset) - doc.map.cbegin());
        };
        while (it.hasNext()) {
            auto m = it.next();
            if (m.capturedLength() > 128 || words.size() >= 12000)
                return {};
            if (words.empty())
                html += "<p>";
            else
                html += text.mid(pos, m.capturedStart() - pos).contains('\n') ? "</p><p>" : " ";
            pos = m.capturedEnd();
            Word word;
            word.text = m.captured();
            word.start = canonical(m.capturedStart());
            word.end = canonical(pos);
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
        auto book = create({W * .375f, H * .375f}, {0, 0, 0, 0}, 0);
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
            auto canvas = image_canvas_create(W, H, 0);
            if (!canvas) {
                destroy(book);
                return {};
            }
            canvas_scale(canvas, 2, 2);
            render_page(book, canvas, n);
            canvas_flush(canvas);
            QImage page(image_canvas_get_data(canvas), W, H, QImage::Format_ARGB32);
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
    bool dark = true;
    // Work in 2x alpha space. Only build masks when Qt requests a new texture.
    static QImage filtered(const QImage &src, bool glow) {
        const int pad = glow ? 10 : 0;
        const int W = src.width() + 2 * pad, H = src.height() + 2 * pad;
        QImage mask(W, H, QImage::Format_Alpha8);
        mask.fill(0);
        if (!glow) {
            for (int y = 0; y < H; y++) {
                auto dst = mask.scanLine(y);
                for (int j = qMax(0, y - 2); j <= qMin(H - 1, y + 2); j++) {
                    auto row = src.constScanLine(j);
                    for (int x = 0; x < W; x++)
                        for (int i = qMax(0, x - 2); i <= qMin(W - 1, x + 2); i++)
                            dst[x] = qMax(dst[x], row[i]);
                }
            }
            return mask;
        }
        constexpr float sigma = 3.6f;
        float kernel[21], sum = 0;
        for (int i = -10; i <= 10; i++) {
            kernel[i + 10] = std::exp(-i * i / (2 * sigma * sigma));
            sum += kernel[i + 10];
        }
        for (float &x : kernel)
            x /= sum;
        QVector<float> temp(W * H);
        for (int y = 0; y < src.height(); y++) {
            auto row = src.constScanLine(y);
            for (int x = 0; x < src.width(); x++)
                if (row[x])
                    for (int i = 0; i < 21; i++)
                        temp[(y + 10) * W + x + i] += kernel[i] * row[x];
        }
        for (int y = 0; y < H; y++) {
            auto dst = mask.scanLine(y);
            for (int x = 0; x < W; x++) {
                float a = 0;
                for (int j = qMax(10, y - 10); j <= qMin(H - 11, y + 10); j++)
                    a += kernel[10 + j - y] * temp[j * W + x];
                dst[x] = uchar(qBound(0, qRound(a), 255));
            }
        }
        return mask;
    }
    QImage requestImage(const QString &id, QSize *size, const QSize &) override {
        auto parts = id.split('/');
        int index = parts.last().toInt();
        if (parts.size() != 3 || parts[1].toInt() != revision || index < 0 || index >= words.size())
            return {};
        const auto &w = words.at(index);
        const auto type = parts.first();
        bool glow = type == "glow", bold = type == "bold";
        QColor color(glow                     ? "#ce9450"
                     : type == "warm"         ? "#f5dcb1"
                     : type == "gold" || bold ? "#ebbf78"
                     : type == "dark"         ? "#161719"
                                              : "#ede7da");
        if (!dark && type != "dark")
            color = type == "white" ? "#161719" : type == "warm" ? "#89552a" : "#995800";
        QImage mask = (glow || bold) ? filtered(w.ink, glow) : w.ink;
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
    LiveNarration *live;
    Ink *ink;
    std::shared_ptr<Pluto> api;
    std::shared_ptr<std::atomic_bool> cancelled;
    alignment::SpineDocument doc;
    QThreadPool pool;

  public:
    PlutoPaper(QQmlEngine &engine, LiveNarration *session, std::shared_ptr<Pluto> runtime)
        : QObject(&engine), live(session), ink(new Ink), api(runtime) {
        pool.setMaxThreadCount(1);
        engine.addImageProvider("plutoink", ink);
        connect(live, &LiveNarration::paintRequested, this, [this] { doc = live->currentProse(); });
    }
    ~PlutoPaper() override {
        if (cancelled)
            cancelled->store(true);
    }
    Q_INVOKABLE void reset() {
        if (cancelled)
            cancelled->store(true);
        doc = {};
        ink->words.clear();
        ++ink->revision;
    }
    Q_INVOKABLE QVariantMap locate(int offset) const {
        const auto &words = ink->words;
        auto it = std::lower_bound(words.cbegin(), words.cend(), offset,
                                   [](const Word &word, int at) { return word.end <= at; });
        if (it == words.cend() || it->start > offset)
            return {};
        return {{"id", int(it - words.cbegin())},
                {"y", it->page * 640 + it->rect.y() * .5},
                {"x", it->rect.x() * .5},
                {"w", it->rect.width() * .5},
                {"h", it->rect.height() * .5}};
    }
    Q_INVOKABLE void layout(QString href, int width, int px, QString family, bool dark) {
        if (cancelled)
            cancelled->store(true);
        if (doc.href != href || width < 160 || width > 2000 || px < 10 || px > 48) {
            emit ready({});
            return;
        }
        auto ticket = cancelled = std::make_shared<std::atomic_bool>(false);
        auto watcher = new QFutureWatcher<QList<Word>>(this);
        connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, ticket, dark, width, px] {
            watcher->deleteLater();
            if (ticket->load())
                return;
            ink->words = watcher->result();
            ink->dark = dark;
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
            emit ready(pages);
        });
        watcher->setFuture(
            QtConcurrent::run(&pool, [runtime = api, ticket, chapter = doc, width, px, family] {
                return runtime->render(chapter, width, px, family == "Literata" ? "Literata" : "Georgia",
                                       ticket);
            }));
    }
  signals:
    void ready(QVariantList pages);
};
} // namespace
void installPlutoPaper(QQmlEngine &engine, LiveNarration *live) {
    QString path = qEnvironmentVariable("COLOSSEUM_PLUTOBOOK_READALONG");
    if (path.isEmpty())
        return;
    auto runtime = std::make_shared<Pluto>();
    QDir dir(path);
    if (!dir.isAbsolute() || !dir.exists("fontconfig") || !runtime->init(dir)) {
        qWarning() << "PlutoBook Read Along unavailable, using shared publication view" << runtime->lib.errorString();
        return;
    }
    engine.rootContext()->setContextProperty("PlutoReadAlong", new PlutoPaper(engine, live, runtime));
    qInfo() << "PlutoBook Read Along enabled";
}
#include "PlutoPaper.moc"
