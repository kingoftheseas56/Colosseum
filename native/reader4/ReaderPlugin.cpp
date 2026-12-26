#include "epub/EpubBook.h"
#include "PublicationIndex.h"
#include <QClipboard>
#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_UNIX_READER)
#include <QStandardPaths>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif
#include <QSaveFile>
#endif
#include <QBuffer>

#include <QCommandLineParser>
#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QMimeDatabase>
#include <QPainter>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QTimer>
#include <QQuickWindow>
#include <QRandomGenerator>
#include <QUrl>

#include <algorithm>
#include <climits>
#include <cstdio>
#include <functional>
#include <memory>

#include <QQmlExtensionPlugin>
#include <QPointer>
#include <QFutureWatcher>
#include <QtConcurrent/QtConcurrentRun>
#include <unicode/putil.h>
#include <QFontDatabase>
#include <QFontMetrics>
#include <QDesktopServices>
#include <QThreadPool>
#include <mutex>
#include "stardict.h"
#include "lemma_std.h"


extern "C" {
#include "plutobook.h"
}

struct WordBox {
    int order;
    QString text;
    QRectF rect; // CSS px on the page
};

// ---- EPUB -> PlutoBook resources -------------------------------------------

static const char kBase[] = "epub://book/";

struct Resources { EpubBook *epub; bool invert; };
static plutobook_resource_data_t *fetchFromEpub(void *closure, const char *rawUrl)
{
    auto resources = static_cast<Resources *>(closure);
    auto book=resources->epub;
    QString url = QString::fromUtf8(rawUrl);
    if (!url.startsWith(QLatin1String(kBase)))
        return nullptr;
    QString path = QUrl::fromPercentEncoding(url.mid(int(sizeof(kBase)) - 1).toUtf8());
    int cut = path.indexOf(QLatin1Char('#'));
    if (cut >= 0)
        path.truncate(cut);
    cut = path.indexOf(QLatin1Char('?'));
    if (cut >= 0)
        path.truncate(cut);
    QByteArray bytes = book->readBytes(path);
    if (bytes.isEmpty())
        return nullptr;
    static QMimeDatabase mimes;
    QString mime = mimes.mimeTypeForFile(path, QMimeDatabase::MatchExtension).name();
    if (path.endsWith(QLatin1String(".css"), Qt::CaseInsensitive))
        mime = QStringLiteral("text/css");
    if (resources->invert && mime.startsWith("image/")) {
        auto image=QImage::fromData(bytes);
        if(!image.isNull()) {
            image.invertPixels(QImage::InvertRgb);
            QBuffer buffer;
            buffer.open(QIODevice::WriteOnly);
            if(image.save(&buffer,"PNG")) {bytes=buffer.data(); mime="image/png";}
        }
    }
    return plutobook_resource_data_create(bytes.constData(), unsigned(bytes.size()), mime.toUtf8().constData(), "utf-8");
}

static void collectWord(void *closure, unsigned int order, const char *text, unsigned int length,
                        float x, float y, float w, float h)
{
    auto *out = static_cast<QList<WordBox> *>(closure);
    out->append({int(order), QString::fromUtf8(text, int(length)), QRectF(x, y, w, h)});
}

// ---- one laid-out spine document ----------------------------------------------

class LaidOutChapter {
public:
    ~LaidOutChapter() { if (m_book) plutobook_destroy(m_book); }

    bool load(EpubBook &epub, int spineIndex, QSizeF pagePx, QByteArray css={},bool invert=false)
    {
        const auto &chapter = epub.chapters().at(spineIndex);
        const QByteArray xhtml = epub.readBytes(chapter.path);
        if (xhtml.isEmpty())
            return false;
        m_pagePx = pagePx;
        // Page size in points (1 CSS px = 0.75 pt), no page margins: the window frames the page.
        if (qEnvironmentVariableIsSet("COLOSSEUM_READER4_TRACE")) std::printf("  creating plutobook\n");
        m_book = plutobook_create({float(pagePx.width() * 0.75), float(pagePx.height() * 0.75)},
                                  PLUTOBOOK_PAGE_MARGINS_NONE, PLUTOBOOK_MEDIA_TYPE_SCREEN);
        if (!m_book)
            return false;
        if (qEnvironmentVariableIsSet("COLOSSEUM_READER4_TRACE")) std::printf("  load %d %s (%d bytes)\n", spineIndex, qPrintable(chapter.path), int(xhtml.size()));
        resources={&epub,invert};
        plutobook_set_custom_resource_fetcher(m_book, fetchFromEpub, &resources);
        const QByteArray base = (QString::fromLatin1(kBase) + chapter.path).toUtf8();
        // Breathing room inside the page only; the publisher's own CSS is left as is.
        // Reader frame plus the image-fitting rule browser readers (Readium CSS, Foliate) add:
        // a picture never grows past the page, so full-page covers fit instead of being cropped.
        static const char frame[] =
            "@page { margin: 48px 56px }"
            "img, svg { width: auto !important; height: auto !important; max-width: 100% !important; max-height: calc(100vh - 100px) !important; object-fit: contain; }";
        if (!plutobook_load_html(m_book, xhtml.constData(), int(xhtml.size()), css.isEmpty()?frame:css.constData(), "", base.constData()))
            return false;
        m_pageCount = int(plutobook_get_page_count(m_book));
        if (qEnvironmentVariableIsSet("COLOSSEUM_READER4_TRACE")) std::printf("  -> %d pages\n", m_pageCount);
        return m_pageCount > 0;
    }

    int pageCount() const { return m_pageCount; }

    QImage render(int page, qreal scale) const
    {
        const int w = int(m_pagePx.width() * scale), h = int(m_pagePx.height() * scale);
        auto *canvas = plutobook_image_canvas_create(w, h, PLUTOBOOK_IMAGE_FORMAT_ARGB32);
        plutobook_canvas_clear_surface(canvas, 1, 1, 1, 1);
        plutobook_canvas_scale(canvas, float(scale), float(scale));
        plutobook_render_page(m_book, canvas, unsigned(page));
        plutobook_canvas_flush(canvas);
        QImage image(plutobook_image_canvas_get_data(canvas), w, h,
                     plutobook_image_canvas_get_stride(canvas), QImage::Format_ARGB32_Premultiplied);
        QImage copy = image.copy();
        plutobook_canvas_destroy(canvas);
        copy.setDevicePixelRatio(scale);
        return copy;
    }

    QList<WordBox> words(int page) const
    {
        QList<WordBox> out;
        plutobook_collect_page_words(m_book, unsigned(page), collectWord, &out);
        return out;
    }

private:
    Resources resources{};
    plutobook_t *m_book = nullptr;
    QSizeF m_pagePx;
    int m_pageCount = 0;
};

// ---- selection maths shared by the window and the self-test -------------------

// Word order under a point, or -1. Gaps between words on a line snap to the nearest word.
static int hitTest(const QList<WordBox> &words, QPointF p)
{
    for (const auto &w : words)
        if (w.rect.contains(p))
            return w.order;
    int best = -1;
    qreal bestDx = 1e9;
    for (const auto &w : words) {
        if (p.y() < w.rect.top() || p.y() > w.rect.bottom())
            continue;
        qreal dx = p.x() < w.rect.left() ? w.rect.left() - p.x() : p.x() - w.rect.right();
        if (dx < bestDx) { bestDx = dx; best = w.order; }
    }
    return best;
}

// One bar per line for the words between two orders, spaces between words included.
static QList<QRectF> rangeRects(const QList<WordBox> &words, int a, int b)
{
    if (a > b) std::swap(a, b);
    QList<QRectF> lines;
    for (const auto &w : words) {
        if (w.order < a || w.order > b)
            continue;
        bool merged = false;
        for (auto &line : lines) {
            if (qAbs(line.center().y() - w.rect.center().y()) < w.rect.height() * 0.5) {
                line = line.united(w.rect);
                merged = true;
                break;
            }
        }
        if (!merged)
            lines.append(w.rect);
    }
    std::sort(lines.begin(), lines.end(), [](const QRectF &l, const QRectF &r) { return l.top() < r.top(); });
    return lines;
}

// ---- the backend QML talks to -----------------------------------------------------

namespace {
QString moduleDir;
#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_UNIX_READER)
// ICU, fontconfig and StarDict require real files, not Android asset URLs.
bool copyAsset(const QString &name)
{
#ifdef Q_OS_ANDROID
    QFile src("assets:/reader4/" + name);
#else
    QFile src(":/reader4/" + name);
#endif
    const QString path = moduleDir + "/" + name;
    if (!src.open(QIODevice::ReadOnly)) return false;
    if (QFileInfo(path).size() == src.size()) return true;
    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly)) return false;
    while (!src.atEnd()) {
        const auto chunk = src.read(256 * 1024);
        if (chunk.isEmpty() || out.write(chunk) != chunk.size()) return false;
    }
    return out.commit();
}

#endif
#ifdef Q_OS_ANDROID
bool initAndroidReader()
{
    moduleDir = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
        + "/reader4-v1";
    if (!QDir().mkpath(moduleDir) || !copyAsset("icudt78l.dat")) return false;
    QSaveFile config(moduleDir + "/fonts.conf");
    if (!config.open(QIODevice::WriteOnly)) return false;
    const auto xml = QStringLiteral("<fontconfig><dir>/system/fonts</dir>"
        "<cachedir>%1</cachedir>"
        "<alias><family>serif</family><prefer><family>Noto Serif</family></prefer></alias>"
        "<alias><family>sans-serif</family><prefer><family>Roboto</family></prefer></alias>"
        "</fontconfig>").arg(moduleDir.toHtmlEscaped()).toUtf8();
    if (config.write(xml) != xml.size() || !config.commit()) return false;
    static const auto dir = moduleDir.toUtf8();
    u_setDataDirectory(dir.constData());
    plutobook_set_fontconfig_path(dir.constData());
    qputenv("FONTCONFIG_FILE", dir + "/fonts.conf");
    return true;
}
#endif
}
class Reader : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString provider READ provider NOTIFY bookChanged)
    Q_PROPERTY(QString title READ title NOTIFY bookChanged)
    Q_PROPERTY(QVariantList toc READ toc NOTIFY bookChanged)
    Q_PROPERTY(int chapterIndex READ chapterIndex NOTIFY pageChanged)
    Q_PROPERTY(int chapterCount READ chapterCount NOTIFY bookChanged)
    Q_PROPERTY(int pageIndex READ pageIndex NOTIFY pageChanged)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY pageChanged)
    Q_PROPERTY(QString chapterLabel READ chapterLabel NOTIFY pageChanged)
    Q_PROPERTY(int layoutMs READ layoutMs NOTIFY pageChanged)
    Q_PROPERTY(qreal pageWidth READ pageWidth NOTIFY pageChanged)
    Q_PROPERTY(qreal pageHeight READ pageHeight NOTIFY pageChanged)
public:

    Q_PROPERTY(QVariantMap state READ state NOTIFY stateChanged)
    QVariantMap state() const { return store; }
    Q_INVOKABLE bool open(const QString &path, const QVariantMap &initial);
    bool load(const QString &path)
    {
        if (!m_epub.open(path) || m_epub.chapters().isEmpty()) {
            m_error = m_epub.errorString();
            return false;
        }
        emit bookChanged();
        return true;
    }


    QString provider() const { return m_provider; }
    QString title() const { return m_epub.title(); }
    int chapterIndex() const { return m_chapterIndex; }
    int chapterCount() const { return int(m_epub.chapters().size()); }
    int pageIndex() const { return m_pageIndex; }
    int pageCount() const { return m_chapter ? m_chapter->pageCount() : 0; }
    int layoutMs() const { return m_layoutMs; }
    // The page in logical (CSS) pixels; the image itself is rendered sharper for high-DPI screens.
    qreal pageWidth() const { return m_pagePx.width(); }
    qreal pageHeight() const { return m_pagePx.height(); }
    QString chapterLabel() const
    {
        if (m_chapterIndex < 0 || m_chapterIndex >= chapterCount()) return {};
        QString title;
        for (auto entry: toc()) {
            const auto item=entry.toMap();
            int section=item["chapter"].toInt();
            if(section>=0 && section<=m_chapterIndex) title=item["label"].toString();
        }
        return title;
    }
    QVariantList toc() const
    {
        QVariantList out;
        std::function<void(const QVector<TocItem> &, int)> walk = [&](const QVector<TocItem> &items, int depth) {
            for (const auto &item : items) {
                QString path = item.href.section(QLatin1Char('#'), 0, 0);
                out.append(QVariantMap{{"label", item.label},{"href",item.href}, {"depth", depth},{"parentRow", !item.subitems.isEmpty()},
                                       {"chapter", m_epub.chapterIndexForPath(path)}});
                walk(item.subitems, depth + 1);
            }
        };
        walk(m_epub.toc(), 0);
        return out;
    }
    const QList<WordBox> &words() const { return m_words; }
    LaidOutChapter *chapter() const { return m_chapter.get(); }

    Q_INVOKABLE QStringList fonts() const {
        QStringList list{"Book Default"};
        auto names = QFontDatabase::families(QFontDatabase::Latin);
        for (const auto &name : QStringList{"Georgia","Cambria","Palatino Linotype","Book Antiqua","Garamond","Times New Roman","Verdana","Segoe UI"} + names) {
            if (!names.contains(name) || list.contains(name) || name.contains("'") || name.contains("\\")
                || name.startsWith('@') || name.contains("Emoji") || name.contains("Symbol") || name.contains("Dings",Qt::CaseInsensitive)) continue;
            QFontMetrics fm{QFont(name)};
            bool ok = true;
            for(auto c : name + "AaZz09") if (!fm.inFont(c)) {ok=false; break;}
            if (ok) list << name;
        }
        return list;
    }
    Q_INVOKABLE int savedAnchor() const {return store.value("anchor",0).toInt();}
    Q_INVOKABLE QString settings() const { return store.value("preferences").toString(); }
    Q_INVOKABLE void saveSettings(const QString &json) {store.insert("preferences",json); emit stateChanged();}
    Q_INVOKABLE bool search(const QString &text, bool define) {
        auto query = text.simplified().left(250);
        if (query.isEmpty()) return false;
        if (define) query.prepend("define ");
        auto url = QUrl::fromEncoded("https://www.google.com/search?q=" + QUrl::toPercentEncoding(query));

        return QDesktopServices::openUrl(url);
    }
    static QString definition(QString term) {
        const auto path = moduleDir;
        static std::once_flag once;
        static QString error;
        std::call_once(once,[&]{
#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_UNIX_READER)
            if (!QDir().mkpath(path)) { error = "Dictionary unavailable"; return; }
            for (const auto name : {"english.idx","english.ifo","english.dict"}) {
                if (!copyAsset(QString::fromLatin1(name))) {
                    error = "Dictionary unavailable";
                    return;
                }
            }
#endif
            QFileInfo offsets(path+"/english.idx.kobalt");
            if(!offsets.exists() || offsets.lastModified()<QFileInfo(path+"/english.idx").lastModified())
                kobalt::StarDict::prepare(path,"english",&error);
        });
        kobalt::StarDict dict;
        QString why;
        if(!error.isEmpty() || !dict.open(path,"english",&why)) return "Offline dictionary unavailable";
        term = term.toLower().replace(QChar(0x2019),QChar(39));
        QStringList choices{term};
        if(term.endsWith("'s")) choices << term.chopped(2);
        for(const auto &v: UnidictCoreStd::Lemma::lemma_candidates(term.toStdString()))
            choices << QString::fromStdString(v);
        for(const auto &v:choices) {
            auto r=dict.lookup(v);
            if(!r.html.isEmpty()) return "<b>"+v.toHtmlEscaped()+"</b><br>"+r.html;
        }
        return {};
    }
    Q_INVOKABLE void lookup(QString word) {
        int ticket=++request;
        if(word.isEmpty()) return;
        auto watcher = new QFutureWatcher<QString>(this);
        connect(watcher, &QFutureWatcher<QString>::finished, this, [this,ticket,watcher] {
            if(ticket==request) emit defined(watcher->result());
            watcher->deleteLater();
        });
        watcher->setFuture(QtConcurrent::run(&Reader::definition,word));
    }

    Q_PROPERTY(bool indexed READ indexed NOTIFY indexReady)
    bool indexed() const { return chapterCount()>0 && index.texts.size()==chapterCount(); }

    Q_INVOKABLE QString sectionName(int ch) const {
        if(ch<0 || ch>=chapterCount()) return {};
        auto label=m_epub.chapters().at(ch).label;
        return label.isEmpty()?tr("Section %1").arg(ch+1):label;
    }
    Q_INVOKABLE bool hasWords(int page) const { return !boxes(page).isEmpty(); }
    Q_INVOKABLE QVariantList findText(const QString &query) const {
        QVariantList result;
        for (const auto &hit:searchChapters(index.texts,query,501)) {
            const int ch=m_epub.chapterIndexForPath(hit.chapterPath);
            if (ch<0) continue;
            result.append(QVariantMap{{"chapter",ch},{"offset",hit.start},{"until",hit.end},
                {"text",hit.snippetBefore+hit.snippetMatch+hit.snippetAfter}});
        }
        return result;
    }
    // Match rendered words to their source offsets once per layout. A split
    // word can have several rectangles but must only consume its text once.
    struct Span { int word, begin, end; };
    QList<Span> spans;
    int mappedPages=0;
    void mapWords(int word,int offset) {
        if (!indexed() || !m_chapter) return;
        const auto &body=index.texts.at(m_chapterIndex).body;
        int cursor=spans.empty()?0:spans.last().end;
        int previous=spans.empty()?-1:spans.last().word;
        while(mappedPages<pageCount() && (spans.empty() || previous<word || cursor<=offset)) {
            const int p=mappedPages++;
            for(const auto &w:boxes(p)) {
                if(w.order<=previous || w.text.isEmpty()) continue;
                previous=w.order;
                int pos=int(QStringView(body).mid(cursor,4096).indexOf(w.text,0,Qt::CaseInsensitive));
                if(pos<0) continue;
                pos+=cursor;
                cursor=pos+int(w.text.size());
                spans.append({w.order,pos,cursor});
            }
        }
    }
    int wordFor(int offset) {
        mapWords(-1,offset);
        auto it=std::upper_bound(spans.cbegin(),spans.cend(),offset,
            [](int pos,const Span &w){return pos<w.end;});
        if(it!=spans.cend())return it->word;
        return spans.isEmpty()?0:spans.last().word;
    }
    int offsetFor(int word) {
        mapWords(word,-1);
        auto it=std::lower_bound(spans.cbegin(),spans.cend(),word,
            [](const Span &w,int id){return w.word<id;});
        if(it!=spans.cend())return it->begin;
        return spans.isEmpty()?0:spans.last().begin;
    }
    Q_INVOKABLE double progress(int word,int page) {
        if(!indexed() || m_chapterIndex<0) return 0;
        if(m_chapterIndex==chapterCount()-1 && page==pageCount()-1) return 1;
        return double(index.starts.at(m_chapterIndex)+offsetFor(word))/index.starts.last();
    }
    Q_INVOKABLE QVariantMap destination(double fraction) const {
        if(!indexed()) return {};
        const auto pos=qBound<qint64>(0,qint64(fraction*index.starts.last()),index.starts.last()-1);
        int ch=int(std::upper_bound(index.starts.cbegin(),index.starts.cend(),pos)-index.starts.cbegin())-1;
        return {{"chapter",ch},{"offset",pos-index.starts.at(ch)}};
    }
    Q_INVOKABLE QVariantMap jump(QVariantMap to) {
        int ch=to.value("chapter",-1).toInt();
        if(ch<0 || ch>=chapterCount()) return {};
        if(ch!=m_chapterIndex && !loadChapter(ch,0)) return {};
        int start=to.contains("offset")?wordFor(to["offset"].toInt()):to.value("a",0).toInt();
        int end=to.contains("until")?wordFor(to["until"].toInt()-1):to.value("b",start).toInt();
        showPage(locate(start));
        return {{"a",start},{"b",end}};
    }
    Q_INVOKABLE QVariantMap resolveLink(QString href) {
        if(!indexed() || href.isEmpty()) return {};
        auto path=path_util::stripHash(href);
        int ch=m_epub.chapterIndexForPath(path);
        const auto fragment=path_util::hashOf(href);
        PublicationIndex::Section extra;
        if(ch<0) {
            if(fragment.isEmpty() || !m_epub.contains(path)) return {};
            QString text;
            extra=index.parse(m_epub.readText(path),text);
        }
        const auto &section=ch>=0?index.sections.at(ch):extra;
        const auto target=section.targets.value(fragment);
        if(!fragment.isEmpty() && !section.targets.contains(fragment)) return {};
        return {{"chapter",ch},{"offset",target.offset},{"text",target.text},{"note",target.note||ch<0}};
    }
    Q_INVOKABLE QVariantMap linkAt(int word) {
        if(!indexed() || word<0 || m_chapterIndex<0) return {};
        const auto &section=index.sections.at(m_chapterIndex);
        if(section.links.empty()) return {};
        const int pos=offsetFor(word);
        const auto &path=m_epub.chapters().at(m_chapterIndex).path;
        for(const auto &link:section.links) {
            if(pos<link.begin || pos>=link.end) continue;
            const auto href=link.href.startsWith('#')?path+link.href:path_util::resolve(path_util::dirname(path),link.href);
            auto dest=resolveLink(href);
            if(!dest.isEmpty() && (link.note || link.href.contains("footnote",Qt::CaseInsensitive)
                || link.href.contains("#fn",Qt::CaseInsensitive))) dest["note"]=true;
            return dest;
        }
        return {};
    }
    // Word boxes exclude punctuation. Preserve intervening punctuation when
    // the two selected endpoints have an exact match in the source.
    Q_INVOKABLE QString selectedText(int a,int b) {
        if(a>b) std::swap(a,b);
        if(indexed() && a>=0) {
            mapWords(b,-1);
            int start=-1;
            for(const auto &span:std::as_const(spans)) {
                if(span.word==a) start=span.begin;
                if(span.word==b && start>=0)
                    return index.texts.at(m_chapterIndex).body.mid(start,span.end-start).simplified();
            }
        }
        return quote(a,b);
    }
    Q_INVOKABLE void copySelection(int a,int b) {
        const auto text=selectedText(a,b);
        if(!text.isEmpty()) QGuiApplication::clipboard()->setText(text);
    }
    Q_INVOKABLE QVariantList entries() const {
        QVariantList result;
        for(int i=0;i<chapterCount();++i) {
            for(const auto &kind:{QString("marks"),QString("bookmarks")}) {
                for(auto v:store.value(kind+"/"+QString::number(i)).toList()) {
                    auto e=v.toMap();
                    e["chapter"]=i;
                    e["kind"]=kind;
                    result.append(e);
                }
            }
        }
        return result;
    }
    Q_INVOKABLE void editEntry(QVariantMap e,bool remove) {
        const int ch=e.take("chapter").toInt();
        const auto kind=e.take("kind").toString();
        if(ch<0 || ch>=chapterCount() || (kind!="marks" && kind!="bookmarks")) return;
        const auto key=kind+"/"+QString::number(ch);
        auto rows=store.value(key).toList();
        for(int i=int(rows.size())-1;i>=0;--i) {
            auto row=rows.at(i).toMap();
            if(row["a"].toInt()==e["a"].toInt() && row["b"].toInt()==e["b"].toInt()) rows.removeAt(i);
        }
        if(!remove) rows.append(e);
        store[key]=rows;
        emit entriesChanged();
        emit stateChanged();
    }

    // Readium-style overrides, targeting prose across editions.
    // Leave chapter titles, verse, captions and other display text alone.
    Q_INVOKABLE void configure(int width,int height,double dpr,QVariantMap cfg,int anchor) {
        const auto fg=cfg["ink"].toString(), bg=cfg["paper"].toString();
        const bool scroll=cfg["scroll"].toBool();
        QString css=QString(
            "@page {margin: %1px 0 !important; background:%2 !important;}"
            "html,body {font-size:%3px !important; background:%2 !important;}"
            "body, body * {color:%4 !important;}"
            "img,svg {width:auto !important;height:auto !important;max-width:100% !important;max-height:%5px !important;object-fit:contain;}"
            "p:not([class*=title]):not([class*=TITLE]):not([class*=heading]):not([align]):not([class*=epigraph]),li,dd {font-size:1rem !important;"
            "line-height:%6 !important; word-spacing:%7em !important; text-align:%8 !important;"
            "hyphens:%9 !important; orphans:1 !important; widows:1 !important;")
            .arg(scroll?0:18).arg(bg).arg(cfg["size"].toInt()).arg(fg).arg(height-40)
            .arg(cfg["line"].toDouble()).arg(cfg["word"].toDouble()*0.05)
            .arg(cfg["align"].toString()).arg(cfg["align"]=="justify"?"auto":"manual");
        if(cfg["para"].toInt()) css+=QString("margin-bottom:%1em !important;").arg(cfg["para"].toInt()*.25);
        css+="}";
        if(cfg["face"]!="Book Default")
            css+="body, p, p span, li, dd {font-family:'"+cfg["face"].toString()+"' !important;}";
        if(cfg["weight"].toInt()>0)
            css+=QString("body,p,li,dd {font-weight:%1 !important;}").arg(cfg["weight"].toInt());
        css+="\n"+cfg.value("css").toString();
        const bool invert=cfg["invert"].toBool() && QColor(bg).lightnessF()<0.5;
        QSizeF size(width,height);
        if(m_chapter && invert==invertImages && m_css==css.toUtf8() && size==m_pagePx && dpr==m_dpr) return;
        invertImages=invert;
        m_css=css.toUtf8();
        m_pagePx=size;
        m_dpr=dpr;
        int index=m_chapterIndex<0 ? store.value("chapter",0).toInt() : m_chapterIndex;
        if(anchor<0) anchor=savedAnchor();
        if(!loadChapter(index,0,anchor) && !m_chapter) {
            for(int i=0; i<chapterCount(); ++i)
                if(loadChapter(i,0)) break;
        }
    }
    Q_INVOKABLE void remember(int anchor) {
        if(m_chapterIndex<0) return;
        if(store.contains("anchor") && store["chapter"].toInt()==m_chapterIndex && store["anchor"].toInt()==anchor) return;
        store.insert("chapter",m_chapterIndex);
        store.insert("anchor",qMax(0,anchor));
        emit stateChanged();
    }
    const QList<WordBox> &boxes(int page) const {
        static const QList<WordBox> none;
        if(page<0 || page>=pageCount()) return none;
        auto it=cache.constFind(page);
        if(it==cache.cend()) it=cache.insert(page,m_chapter->words(page));
        return it.value();
    }
    Q_INVOKABLE int firstWord(int page,double y) const {
        auto &list=boxes(page);
        for(auto &w:list) if(w.rect.bottom()>y+1) return w.order;
        return list.isEmpty()?0:list.last().order;
    }
    Q_INVOKABLE double topOf(int page,int anchor) const {
        for(auto &w:boxes(page)) if(w.order>=anchor) return w.rect.top();
        return 0;
    }
    int locate(int anchor) const {
        if(anchor<=0) return 0;
        int l=0,h=pageCount()-1;
        while(l<h) {
            int mid=(l+h)/2;
            auto &list=boxes(mid);
            if(list.isEmpty() || list.last().order<anchor) l=mid+1;
            else h=mid;
        }
        return l;
    }
    Q_INVOKABLE int wordAt(int page,double x,double y) const {
        auto &list=boxes(page);
        int id=hitTest(list,{x,y});
        for(auto &w:list) if(w.order==id && w.rect.adjusted(-8,0,8,0).contains(x,y)) return id;
        return -1;
    }
    Q_INVOKABLE QString quote(int a,int b) const {
        if(a>b) std::swap(a,b);
        QStringList parts;
        int last=-1;
        for(int p=locate(a);p<pageCount();++p) {
            for(auto &w:boxes(p)) {
                if(w.order>b) return parts.join(' ');
                if(w.order>=a && w.order!=last){parts<<w.text;last=w.order;}
            }
            if(last>=b) break;
        }
        return parts.join(' ');
    }
    Q_INVOKABLE QVariantList bars(int page,int a,int b) const {
        QVariantList out;
        for(auto &r:rangeRects(boxes(page),a,b))
            out.append(QVariantMap{{"x",r.x()},{"y",r.y()},{"w",r.width()},{"h",r.height()}});
        return out;
    }
    Q_INVOKABLE QVariantList marks() const {
        QVariantList out;
        for(auto v:store.value("marks/"+QString::number(m_chapterIndex)).toList()){
            auto m=v.toMap();
            if(quote(m["a"].toInt(),m["b"].toInt())==m["text"].toString()) out.append(v);
        }
        return out;
    }
    Q_INVOKABLE void mark(int a,int b,int color) {
        if(a>b) std::swap(a,b);
        const QString key="marks/"+QString::number(m_chapterIndex);
        auto data=store.value(key).toList();
        QString note;
        for(int i=int(data.size())-1;i>=0;--i) {
            auto m=data[i].toMap();
            if(m["a"].toInt()==a && m["b"].toInt()==b) {note=m.value("note").toString();data.removeAt(i);}
        }
        if(color>=0) data.append(QVariantMap{{"a",a},{"b",b},{"text",quote(a,b)},{"color",color},{"note",note}});
        store.insert(key,data);
        emit entriesChanged();
        emit stateChanged();
    }
    Q_INVOKABLE void navigate(int chapter,int page) {
        if(chapter!=m_chapterIndex) {
            int step=chapter>m_chapterIndex?1:-1;
            for(;chapter>=0 && chapter<chapterCount();chapter+=step)
                if(loadChapter(chapter,page<0?1:0)) return;
        } else if(page>=0 && page<pageCount()) showPage(page);
    }
    QImage render(int page) const {
        if(!m_chapter || page<0 || page>=pageCount()) return {};
        return m_chapter->render(page,m_dpr);
    }

    bool loadChapter(int index, qreal fraction, int anchor=-1)
    {
        QElapsedTimer timer;
        timer.start();
        auto chapter = std::make_unique<LaidOutChapter>();
        if (index<0 || index>=chapterCount() || !chapter->load(m_epub, index, m_pagePx, m_css,invertImages)) return false;
        spans.clear();
        mappedPages=0;
        cache.clear();
        m_chapter = std::move(chapter);
        m_chapterIndex = index;
        m_layoutMs = int(timer.elapsed());
        int page = qBound(0, int(fraction * m_chapter->pageCount()), m_chapter->pageCount() - 1);
        if (fraction >= 1.0) page = m_chapter->pageCount() - 1;
        showPage(anchor>=0 ? locate(anchor) : page);
        return true;
    }
    void showPage(int page)
    {
        m_pageIndex = page;
        m_words = boxes(page);
        emit pageChanged();
    }



signals:
    void indexReady();
    void entriesChanged();
    void stateChanged();
    void defined(QString result);
    void bookChanged();
    void pageChanged();

private:
    PublicationIndex index;
    bool invertImages=false;
    QVariantMap store;
    mutable QMap<int,QList<WordBox>> cache;
    QByteArray m_css;
    int request=0;
    QString m_provider;
    EpubBook m_epub;
    QString m_error;
    std::unique_ptr<LaidOutChapter> m_chapter;
    QSizeF m_pagePx{720, 960};
    qreal m_dpr = 1;
    int m_chapterIndex = -1;
    int m_pageIndex = 0;
    int m_layoutMs = 0;

    QList<WordBox> m_words;
};

// Serves the reader's current page image to QML.
class PageProvider : public QQuickImageProvider {
public:
    explicit PageProvider(Reader *reader) : QQuickImageProvider(QQuickImageProvider::Image), m_reader(reader) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &) override
    {
        if (!m_reader) return {};
        auto image=m_reader->render(id.section('/',-1).toInt());
        if(size) *size=image.size();
        return image;
    }
private:
    QPointer<Reader> m_reader;
};


#ifdef Q_OS_ANDROID
// Both native book surfaces require the same packaged fonts and ICU data.
bool initializeAndroidReaderResources()
{
    static const bool ready = initAndroidReader();
    return ready;
}
#endif

bool Reader::open(const QString &path, const QVariantMap &initial)
{
    auto engine = qmlEngine(this);
    const auto local = path.startsWith("file:") ? QUrl(path).toLocalFile() : path;
    if (!engine || !m_provider.isEmpty()) return false;
    bool document = false;
#ifdef Q_OS_ANDROID
    document = local.startsWith("content://");
    if (document && !local.endsWith(".epub",Qt::CaseInsensitive)) {
        const auto context = QNativeInterface::QAndroidApplication::context();
        const auto uri = QJniObject::fromString(local);
        const auto name = QJniObject::callStaticObjectMethod(
            "org/colosseum/platform/DocumentName", "displayName",
            "(Landroid/content/Context;Ljava/lang/String;)Ljava/lang/String;",
            context.object<jobject>(), uri.object<jstring>());
        if (!name.toString().endsWith(".epub",Qt::CaseInsensitive)) return false;
    }
#endif
    if (!document && (!local.endsWith(".epub",Qt::CaseInsensitive) || !QFileInfo(local).isFile()))
        return false;
#ifdef Q_OS_ANDROID
    if (!initializeAndroidReaderResources()) { qWarning("Reader 4 data initialization failed"); return false; }
#endif
    static int nextId = 0;
    m_provider = "reader4-" + QString::number(++nextId);
    store = initial;
    if (!load(local)) {
        qWarning() << "Reader 4 EPUB open failed" << (document ? "document" : "file") << m_error;
        return false;
    }
    auto job=new QFutureWatcher<PublicationIndex>(this);
    connect(job,&QFutureWatcher<PublicationIndex>::finished,this,[this,job] {
        index=job->result();
        job->deleteLater();
        emit indexReady();
    });
    job->setFuture(QtConcurrent::run(&PublicationIndex::build,local));
    engine->addImageProvider(m_provider, new PageProvider(this));
    connect(this, &QObject::destroyed, engine, [engine, id=m_provider] {
        engine->removeImageProvider(id);
    });
    return true;
}

#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_UNIX_READER)
static void registerBuiltinReader()
{
#ifdef COLOSSEUM_UNIX_READER
    moduleDir = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + "/reader4-v1";
#endif
    qmlRegisterType<Reader>("Reader4",1,0,"EpubEngine");
    qmlRegisterType(QUrl("qrc:/Reader4/NativeReader.qml"),"Reader4",1,0,"NativeReader");
}
Q_COREAPP_STARTUP_FUNCTION(registerBuiltinReader)
#else
class ReaderPlugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override {
        moduleDir = baseUrl().toLocalFile();
        static const auto data = QDir::toNativeSeparators(moduleDir+"/icu").toLocal8Bit();
        u_setDataDirectory(data.constData());
        plutobook_set_fontconfig_path(QDir::toNativeSeparators(moduleDir+"/fontconfig").toUtf8().constData());
        qmlRegisterType<Reader>(uri,1,0,"EpubEngine");
    }
};
#endif
#include "ReaderPlugin.moc"
