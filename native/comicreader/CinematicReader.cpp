#include "comicreader/CinematicReader.h"

#include "comicreader/ComicReaderPairing.h"
#include "comicreader/GuidedAnalyzer.h"
#include "engine/CbzArchive.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QQuickImageProvider>
#include <QSaveFile>
#include <QUrl>

namespace comicreader {

struct CinematicBook {
    QMutex lock;
    int token = 0;
    QVector<CinematicSource> pages;
};

namespace {

constexpr int kAhead = 8;            // pages analysed beyond the one being read
constexpr int kKept = 2000;          // remembered pages, about 60 KB each
constexpr double kPageHeight = 900;
constexpr auto kVersion = "11";       // raise when the analysis changes, so old results are not reused

QByteArray bytesOf(const CinematicSource &page) {
    if (!page.entry.isEmpty()) return MangaTankoban::ComicArchive::readEntry(page.file, page.entry);
    QFile file(page.file);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

QImage decode(QByteArray bytes, const QSize &wanted = {}) {
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    reader.setDecideFormatFromContent(true);
    const QSize full = reader.size();
    if (full.isValid() && (wanted.width() > 0 || wanted.height() > 0)) {
        const QSize box(wanted.width() > 0 ? wanted.width() : full.width(),
                        wanted.height() > 0 ? wanted.height() : full.height());
        const QSize small = full.scaled(box, Qt::KeepAspectRatio);
        if (small.width() < full.width()) reader.setScaledSize(small);
    }
    return reader.read();
}

QSize sizeOf(QByteArray bytes) {
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    reader.setDecideFormatFromContent(true);
    const QSize size = reader.size();
    return reader.transformation() & QImageIOHandler::TransformationRotate90 ? size.transposed() : size;
}

// An image says its size near its start. Only one that does not is read whole.
QSize sizeOf(const CinematicSource &page) {
    constexpr qsizetype kHead = 64 * 1024;
    QByteArray head;
    if (!page.entry.isEmpty()) head = MangaTankoban::ComicArchive::readEntryHead(page.file, page.entry, kHead);
    else if (QFile file(page.file); file.open(QIODevice::ReadOnly)) head = file.read(kHead);
    const QSize size = head.isEmpty() ? QSize() : sizeOf(head);
    return size.isEmpty() ? sizeOf(bytesOf(page)) : size;
}

QVariantList layout(const QVector<QSize> &sizes, const QSet<int> &pending, int token, bool leftToRight) {
    QVector<PageMeta> metas(sizes.size());
    double usual = 600;   // the book's own single page, once one is here
    for (const QSize &size : sizes) if (!size.isEmpty() && !spreadRatioExceeded(size)) {
        usual = kPageHeight * size.width() / size.height();
        break;
    }
    QVariantList out;
    QVector<double> widths;
    for (int i = 0; i < sizes.size(); ++i) {
        const QSize size = sizes[i];
        metas[i].index = i;
        metas[i].sourceSize = size;
        metas[i].detectedSpread = !size.isEmpty() && spreadRatioExceeded(size);
        widths.push_back(size.isEmpty() ? usual : kPageHeight * size.width() / size.height());
    }
    // The same pairing law the manga reader opens with.
    for (const PairUnit &unit : buildUnits(metas, CouplingPhase::Normal)) {
        const bool pair = unit.leftIndex >= 0 && unit.rightIndex >= 0;
        const int first = pair ? qMin(unit.leftIndex, unit.rightIndex) : qMax(unit.leftIndex, unit.rightIndex);
        const int last = pair ? first + 1 : first;
        const int right = leftToRight ? last : first;   // manga's first page read sits on the right
        for (int i = first; i <= last; ++i)
            out.append(QVariantMap{{"src", pending.contains(i) ? QString() : QStringLiteral("image://cinematic/%1/%2").arg(token).arg(i)},
                                   {"w", widths[i]}, {"start", first}, {"end", last}, {"pending", pending.contains(i)},
                                   {"x", pair && i == right ? widths[first + last - i] : 0.}});
    }
    return out;
}

QVariantList box(const QRectF &r, double w, double h) {
    return {r.x() * w, r.y() * h, r.width() * w, r.height() * h};
}

QVariantList panelsOf(const GuidedPage &page, const QDir &home) {
    const double w = kPageHeight * page.size.width() / page.size.height();
    QVariantList panels;
    int cuts = 0;
    for (const GuidedPanel &panel : page.panels) {
        QVariantList lines;
        for (const GuidedLine &line : panel.lines) {
            QVariantList words;
            for (const GuidedWord &word : line.words) words.append(QVariant(QVariantList{word.from, word.to}));
            QVariantMap out{{"words", words}};
            if (!line.words.isEmpty()) out.insert("trails", line.words.last().text.endsWith(QLatin1String("...")));
            const QString name = QString::number(cuts);
            if (!line.cut.paper.isNull() && line.cut.paper.save(home.filePath(name + "-paper.png"))
                && line.cut.ink.save(home.filePath(name + "-ink.png"))) {
                const double cw = line.cut.box.width() * w, ch = line.cut.box.height() * kPageHeight;
                QVariantList spots;
                for (const QRectF &r : line.cut.words) spots.append(QVariant(box(r, cw, ch)));
                out.insert("cut", QVariantMap{{"box", box(line.cut.box, w, kPageHeight)}, {"words", spots}, {"ragged", line.cut.ragged}, {"bubble", line.cut.bubble}, {"name", name}});
                ++cuts;
            }
            lines.append(out);
        }
        QVariantMap out{{"box", box(panel.box, w, kPageHeight)}, {"lines", lines}, {"loud", panel.loud}, {"busy", panel.busy}};
        if (panels.isEmpty()) { out.insert("front", page.front); out.insert("back", page.back); }   // about the whole page
        panels.append(out);
    }
    return panels;
}

// Where a page's result is remembered. A changed file gets a new place.
QString homeOf(const QString &cache, const CinematicSource &page, bool leftToRight) {
    const QFileInfo info(page.file);
    QString key = QStringList{QLatin1String(kVersion), info.absoluteFilePath(), page.entry,
                                    QString::number(info.size()),
                                    QString::number(info.lastModified().toMSecsSinceEpoch())}.join('\n');
    if (leftToRight) key += QLatin1String("\nltr");
    return cache + '/' + QString::fromLatin1(QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha1).toHex());
}

QVariantList withFolder(QVariantList panels, const QString &home) {
    const QString folder = QUrl::fromLocalFile(home).toString() + '/';
    for (QVariant &p : panels) {
        QVariantMap panel = p.toMap();
        QVariantList lines = panel.value("lines").toList();
        for (QVariant &l : lines) {
            QVariantMap line = l.toMap();
            if (!line.contains("cut")) continue;
            QVariantMap cut = line.value("cut").toMap();
            const QString name = folder + cut.take("name").toString();
            cut.insert("paper", name + "-paper.png");
            cut.insert("ink", name + "-ink.png");
            line.insert("cut", cut);
            l = line;
        }
        panel.insert("lines", lines);
        p = panel;
    }
    return panels;
}

void forgetOldest(const QString &cache) {
    const QFileInfoList kept = QDir(cache).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Time);
    for (int i = kKept; i < kept.size(); ++i) QDir(kept[i].absoluteFilePath()).removeRecursively();
}

class Provider : public QQuickImageProvider {
public:
    explicit Provider(std::shared_ptr<CinematicBook> book)
        : QQuickImageProvider(Image, ForceAsynchronousImageLoading), m_book(std::move(book)) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &wanted) override {
        CinematicSource page;
        {
            QMutexLocker held(&m_book->lock);
            const int at = id.section('/', 1).toInt();
            if (id.section('/', 0, 0).toInt() != m_book->token || at < 0 || at >= m_book->pages.size()) return {};
            page = m_book->pages[at];
        }
        const QImage image = decode(bytesOf(page), wanted);
        if (size) *size = image.size();
        return image;
    }
private:
    std::shared_ptr<CinematicBook> m_book;
};

} // namespace

static QString installedModels() {
#ifdef Q_OS_ANDROID
    return QStringLiteral("assets:/cinematic");
#else
    const QString beside = QCoreApplication::applicationDirPath();
#ifdef Q_OS_MACOS
    if (beside.endsWith(QStringLiteral("/Contents/MacOS")))
        return beside + QStringLiteral("/../Resources/cinematic");
#endif
    return beside + QStringLiteral("/cinematic");
#endif
}

static QString installedRuntime() {
#ifdef Q_OS_WIN
    const QString shared = QCoreApplication::applicationDirPath() + QStringLiteral("/readalong/onnxruntime.dll");
    return QFileInfo::exists(shared) ? shared : installedModels() + QStringLiteral("/onnxruntime.dll");
#else
    return {}; // Linked to Read Along's runtime.
#endif
}

CinematicReader::CinematicReader(const QString &cache, QObject *parent)
    : CinematicReader(installedModels(), installedRuntime(), cache, parent) {}

CinematicReader::CinematicReader(const QString &pack, const QString &runtime, const QString &cache, QObject *parent)
    : QObject(parent), m_pack(pack), m_runtime(runtime), m_cache(cache),
      m_available(GuidedAnalyzer::available(pack, runtime)), m_book(std::make_shared<CinematicBook>()) {
    m_worker.setMaxThreadCount(1);
    m_worker.setThreadPriority(QThread::LowPriority);
}

CinematicReader::~CinematicReader() {
    m_worker.clear();
    m_worker.waitForDone();
}

QQuickImageProvider *CinematicReader::createProvider() const { return new Provider(m_book); }

int CinematicReader::open(const QVariantList &pages, int focus, bool leftToRight) {
    QVector<CinematicSource> sources;
    m_pending.clear();
    m_sizes.clear();
    for (const QVariant &p : pages) {
        const QVariantMap page = p.toMap();
        if (page.value("pending").toBool()) m_pending.insert(int(sources.size()));
        const QString archive = page.value("archive").toString(), entry = page.value("entry").toString();
        if (!archive.isEmpty() && !entry.isEmpty()) sources.push_back({archive, entry});
        else sources.push_back({QUrl(page.value("url").toString()).toLocalFile(), {}});
    }
    const int token = ++m_token;
    {
        QMutexLocker held(&m_book->lock);
        m_book->token = token;
        m_book->pages = sources;
    }
    m_done.clear();
    m_opening = 0;
    m_pages = 0;
    m_focus = focus;
    m_leftToRight = leftToRight;
    m_worker.start([this, sources, token, pending = m_pending] {
        QDir().mkpath(m_cache);
        forgetOldest(m_cache);
        QVector<QSize> sizes(sources.size());
        for (int i = 0; i < sources.size(); ++i) if (!pending.contains(i)) sizes[i] = sizeOf(sources[i]);
        QMetaObject::invokeMethod(this, [this, token, sources, sizes, pending] {
            if (token != m_token) return;
            m_sizes = sizes;
            for (int late : pending) if (!m_pending.contains(late)) m_sizes[late] = sizeOf(sources[late]);
            m_pages = int(sizes.size());
            emit opened(layout(m_sizes, m_pending, token, m_leftToRight));
            next();
        }, Qt::QueuedConnection);
    });
    return token;
}

void CinematicReader::arrived(int page) {
    if (!m_pending.remove(page) || m_sizes.isEmpty()) return;
    CinematicSource source;
    {
        QMutexLocker held(&m_book->lock);
        source = m_book->pages.value(page);
    }
    m_sizes[page] = sizeOf(source);
    emit laidOut(layout(m_sizes, m_pending, m_token, m_leftToRight));
    next();
}

void CinematicReader::setFocus(int page) {
    m_focus = page;
    next();
}

void CinematicReader::close(int ticket) {
    if (ticket != m_token) return;
    ++m_token;
    m_pages = 0;
    {
        QMutexLocker held(&m_book->lock);
        m_book->token = 0;
        m_book->pages.clear();
    }
    m_worker.start([this] { m_analyzer.reset(); });   // the models take real memory; give it back
}

void CinematicReader::next() {
    if (m_busy) return;
    int page = qMax(0, m_focus);
    while (page < m_pages && m_done.contains(page)) ++page;
    if (page >= m_pages || page > m_focus + kAhead || m_pending.contains(page)) return;
    CinematicSource source;
    {
        QMutexLocker held(&m_book->lock);
        source = m_book->pages.value(page);
    }
    m_busy = true;
    m_worker.start([this, page, source, token = m_token, opening = page == m_opening, leftToRight = m_leftToRight] {
        const QString home = homeOf(m_cache, source, leftToRight), index = home + "/page.json";
        QVariantList panels;
        QFile saved(index);
        if (saved.open(QIODevice::ReadOnly)) panels = QJsonDocument::fromJson(saved.readAll()).array().toVariantList();
        if (panels.isEmpty()) {
            GuidedPage result;
            try {
                if (!m_analyzer) m_analyzer = std::make_shared<GuidedAnalyzer>(m_pack, m_runtime);
                const QImage image = decode(bytesOf(source));
                if (image.isNull()) result.error = QStringLiteral("the page could not be decoded");
                else result = m_analyzer->analyze(image, opening, leftToRight);
            } catch (const QString &message) {
                result.error = message;
            }
            if (result.panels.isEmpty()) {
                qWarning() << "CinematicReader: page" << page << "has no panels" << result.error;
            } else {
                QDir().mkpath(home);
                panels = panelsOf(result, QDir(home));
                QSaveFile out(index);   // written last, so a half-finished page is never trusted
                if (out.open(QIODevice::WriteOnly)) {
                    out.write(QJsonDocument(QJsonArray::fromVariantList(panels)).toJson(QJsonDocument::Compact));
                    out.commit();
                }
            }
        }
        panels = withFolder(panels, home);
        QMetaObject::invokeMethod(this, [this, page, panels, token] {
            m_busy = false;
            if (token == m_token) {
                m_done.insert(page);
                if (page == m_opening && !panels.isEmpty() && panels.first().toMap().value("front").toBool()) ++m_opening;
                emit pageReady(page, panels);
            }
            next();
        }, Qt::QueuedConnection);
    });
}

} // namespace comicreader
