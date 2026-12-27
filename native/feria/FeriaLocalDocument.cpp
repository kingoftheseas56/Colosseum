#include "FeriaBrowserPolicy.h"
#include "FeriaImagePreview.h"

#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QPdfBookmarkModel>
#include <QPdfDocument>
#include <QPdfLinkModel>
#include <QPdfPageRenderer>
#include <QPdfSearchModel>
#include <QPdfSelection>
#include <QPointer>
#include <cmath>
#include <optional>
#include <QQuickItem>
#include <QtWebEngineCore/QWebEngineCookieStore>
#include <QtWebEngineCore/QWebEngineUrlRequestInfo>
#include <QtWebEngineCore/QWebEngineUrlRequestInterceptor>
#include <QtWebEngineQuick/QQuickWebEngineProfile>

#ifdef Q_OS_WIN
#include <QtCore/qt_windows.h>
#endif

namespace {
// A separate, one-document profile. No change to allowsNavigation(), shared
// request filters, or the profiles that hold browsing data and credentials.
class OfflineOnly final : public QWebEngineUrlRequestInterceptor
{
public:
    OfflineOnly(QObject *parent, const QUrl &source)
        : QWebEngineUrlRequestInterceptor(parent), m_source(source) {}
    void interceptRequest(QWebEngineUrlRequestInfo &request) override
    {
        if (request.resourceType() != QWebEngineUrlRequestInfo::ResourceTypeMainFrame
            || request.requestMethod() != "GET" || request.isDownload()
            || !m_source.matches(request.requestUrl(), QUrl::RemoveFragment))
            request.block(true);
    }
private:
    const QUrl m_source;
};

// The Chromium PDF frontend needs capabilities the offline browser has
// deliberately disabled. Use the same Qt PDF renderer as print preview.
class OfflinePdf final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int pageCount READ pageCount NOTIFY opened)
    Q_PROPERTY(bool protectedFile READ protectedFile CONSTANT)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    OfflinePdf(QQuickItem *holder, const QString &file)
        : QObject(holder), m_file(file)
    {
        if (!m_file.open(QIODevice::ReadOnly) || m_file.size() > 64 * 1024 * 1024
            || !m_file.peek(5).startsWith("%PDF-")) return;
        m_document.load(&m_file);
        m_protected = m_document.error() == QPdfDocument::Error::IncorrectPassword;
        if (pageCount()) prepare();
    }

    bool protectedFile() const { return m_protected; }
    Q_INVOKABLE bool openWithPassword(const QString &password)
    {
        auto *holder = qobject_cast<QQuickItem *>(parent());
        if (!m_protected || pageCount() || !holder || !holder->window() || !holder->isVisible()
                || password.isEmpty() || password.contains(QChar::Null)
                || m_file.size() > 64 * 1024 * 1024 || !m_file.seek(0)) return false;
        // Use the handle already checked by the local file picker. The
        // password belongs to this one Qt PDF load, never a web profile.
        m_document.setPassword(password);
        m_document.load(&m_file);
        m_document.setPassword({});
        if (!pageCount()) return false;
        prepare();
        emit opened();
        return true;
    }

private:
    void prepare()
    {
        m_search.setDocument(&m_document);
        connect(&m_search, &QPdfSearchModel::countChanged, this, &OfflinePdf::countChanged);
        m_renderer.setDocument(&m_document);
        m_renderer.setRenderMode(QPdfPageRenderer::RenderMode::MultiThreaded);
        connect(&m_renderer, &QPdfPageRenderer::pageRendered, this,
                [this](int index, QSize, const QImage &image, QPdfDocumentRenderOptions, quint64) {
            m_busy = false;
            if (!m_sheet) return;
            // Only keep the latest destination when keys are held down.
            if (index != m_wanted) { render(); return; }
            m_sheet->setTextureSize(image.size());
            m_sheet->setImage(image);
            emit rendered(index, !image.isNull());
        });
    }

public:
    int pageCount() const
    {
        return m_document.status() == QPdfDocument::Status::Ready ? m_document.pageCount() : 0;
    }
    Q_INVOKABLE QSizeF show(QObject *surface, int page)
    {
        auto *host = qobject_cast<QQuickItem *>(surface);
        auto *owner = qobject_cast<QQuickItem *>(parent());
        if (!host || !owner || !owner->window() || host->window() != owner->window()
            || page < 0 || page >= pageCount() || (m_sheet && m_sheet->parentItem() != host)) return {};
        const auto size = m_document.pagePointSize(page);
        if (size.isEmpty() || !std::isfinite(size.width()) || !std::isfinite(size.height())
            || size.width() / size.height() > 256 || size.height() / size.width() > 256) return {};
        if (!m_sheet) {
            m_sheet = new FeriaImagePreview(host);
            m_sheet->setZ(-1);
        }
        m_wanted = page;
        m_selection.reset();
        if (!m_busy) render();
        return size;
    }
    // Read the outline on demand. Keep labels plain and bounded, and never
    // execute actions associated with a heading.
    Q_INVOKABLE QVariantList outline()
    {
        QPdfBookmarkModel model;
        model.setDocument(&m_document);
        using Role = QPdfBookmarkModel::Role;
        QVariantList rows;
        const auto visit = [&](auto &self, const QModelIndex &parent, int depth) -> void {
            const int count = model.rowCount(parent);
            for (int i = 0; i < count && rows.size() < 4096; ++i) {
                const auto item = model.index(i, 0, parent);
                const int page = item.data(int(Role::Page)).toInt();
                auto title = item.data(int(Role::Title)).toString().left(256).simplified();
                if (page >= 0 && page < pageCount() && !title.isEmpty())
                    rows.append(QVariantMap{{"title", title}, {"page", page}, {"depth", depth},
                        {"point", destination(page, item.data(int(Role::Location)).toPointF())}});
                if (depth < 32 && model.hasChildren(item)) self(self, item, depth + 1);
            }
        };
        visit(visit, {}, 0);
        return rows;
    }
    Q_INVOKABLE QVariantList links()
    {
        QVariantList rows;
        if (!m_sheet || m_wanted < 0 || m_busy) return rows;
        if (!m_links.document()) m_links.setDocument(&m_document);
        m_links.setPage(m_wanted);
        const QRectF bounds({}, m_document.pagePointSize(m_wanted));
        const int count = m_links.rowCount({});
        for (int i = 0; i < count && rows.size() < 512; ++i) {
            const auto item = m_links.index(i, 0);
            const auto link = item.data(int(QPdfLinkModel::Role::Link)).value<QPdfLink>();
            const QUrl url = link.url();
            const int page = link.page();
            if (url.isEmpty()) {
                if (page < 0 || page >= pageCount()) continue;
            } else if ((url.scheme() != "http" && url.scheme() != "https")
                       || !FeriaBrowserPolicy::allows(url) || !url.userInfo().isEmpty()
                       || url.toEncoded().size() > 8192) continue;
            for (const auto &area : link.rectangles()) {
                const QRectF rect = bounds.intersected(area);
                if (!rect.isValid() || rows.size() >= 512) continue;
                rows.append(QVariantMap{{"box", rect}, {"url", QString::fromLatin1(url.toEncoded())},
                    {"page", page}, {"point", url.isEmpty() ? destination(page, link.location()) : QPointF{}}});
            }
        }
        return rows;
    }
    Q_INVOKABLE QVariantMap selectText(QPointF first, QPointF last, bool wholePage)
    {
        m_selection.reset();
        // Qt PDF does not report per-document extraction permissions.
        if (m_protected || !m_sheet || m_wanted < 0 || m_busy) return {};
        // Qt 6.11 normalizes character indices, but still uses the second
        // point to decide whether to include the final glyph. Give the same
        // two endpoints a consistent order for both drag directions.
        if (first.y() > last.y() || (first.y() == last.y() && first.x() > last.x()))
            qSwap(first, last);
        auto selection = wholePage ? m_document.getAllText(m_wanted)
                                   : m_document.getSelection(m_wanted, first, last);
        if (!wholePage && first.x() > last.x() && selection.bounds().size() == 1)
            selection = m_document.getSelection(m_wanted, last, first);
        if (!selection.isValid() || selection.text().isEmpty()) return {};
        QVariantList boxes;
        const QRectF bounds({}, m_document.pagePointSize(m_wanted));
        for (const auto &polygon : selection.bounds()) {
            const auto rect = bounds.intersected(polygon.boundingRect());
            if (rect.isValid()) boxes.append(rect);
            if (boxes.size() == 1024) break;
        }
        m_selection = selection;
        return {{"boxes", boxes}, {"text", selection.text()}};
    }
    Q_INVOKABLE void clearSelection() { m_selection.reset(); }
    Q_INVOKABLE void copySelection() const
    {
        if (!m_protected && m_sheet && m_selection) m_selection->copyToClipboard();
    }

    int count() const { return m_search.count(); }
    Q_INVOKABLE void search(const QString &text) { m_search.setSearchString(text.left(512)); }
    Q_INVOKABLE QVariantMap result(int index) const
    {
        if (index < 0 || index >= count()) return {};
        const QPdfLink link = m_search.resultAtIndex(index);
        if (link.page() < 0 || link.page() >= pageCount()) return {};
        const auto size = m_document.pagePointSize(link.page());
        if (size.isEmpty()) return {};
        QRectF bounds;
        for (const auto &rect : link.rectangles()) bounds |= rect;
        if (bounds.isEmpty()) return {};
        return {{"page", link.page()}, {"x", bounds.x() / size.width()}, {"y", bounds.y() / size.height()},
                {"w", bounds.width() / size.width()}, {"h", bounds.height() / size.height()}};
    }

signals:
    void opened();
    void countChanged();
    void rendered(int page, bool ok);

private:
    QPointF destination(int page, const QPointF &point) const
    {
        const auto size = m_document.pagePointSize(page);
        if (!std::isfinite(point.x()) || !std::isfinite(point.y())) return {};
        return {qBound(0.0, point.x(), qMax(0.0, size.width())),
                qBound(0.0, point.y(), qMax(0.0, size.height()))};
    }
    void render()
    {
        const auto size = m_document.pagePointSize(m_wanted).scaled(1920, 2304, Qt::KeepAspectRatio);
        m_busy = true;
        m_renderer.requestPage(m_wanted, size.toSize().expandedTo(QSize(1, 1)));
    }
    QFile m_file;
    QPdfDocument m_document;
    QPdfLinkModel m_links;
    std::optional<QPdfSelection> m_selection;
    QPdfSearchModel m_search;
    QPdfPageRenderer m_renderer;
    QPointer<FeriaImagePreview> m_sheet;
    int m_wanted = -1;
    bool m_busy = false;
    bool m_protected = false;
};

bool directPath(const QString &file)
{
#ifdef Q_OS_WIN
    const QString volume = QDir::toNativeSeparators(file.left(3));
    const auto type = GetDriveTypeW(reinterpret_cast<LPCWSTR>(volume.utf16()));
    if (type != DRIVE_FIXED && type != DRIVE_REMOVABLE && type != DRIVE_CDROM && type != DRIVE_RAMDISK)
        return false;
    // Do not walk into a junction or follow a symlink onto a network share.
    for (int i = file.indexOf('/', 3); i != -1; i = file.indexOf('/', i + 1)) {
        const QFileInfo folder(file.left(i));
        if (folder.isSymLink() || folder.isJunction()) return false;
    }
#else
    Q_UNUSED(file);
#endif
    return true;
}
}

QVariantMap FeriaBrowserPolicy::openLocalDocument(QObject *surface, const QUrl &file) const
{
    const QVariantMap invalid{{"error", tr("Choose a supported file on this computer.")}};
    auto *holder = qobject_cast<QQuickItem *>(surface);
    if (!holder || !holder->window() || !holder->isVisible() || m_storageRoot.isEmpty()
        || !file.isValid() || !file.isLocalFile() || !file.authority().isEmpty()
        || file.hasFragment() || file.hasQuery()) return invalid;
    const QString path = QDir::fromNativeSeparators(file.toLocalFile());
    if (!localFileName(path)) return invalid;
    static const QSet<QString> suffixes{"mhtml", "mht", "html", "htm", "txt", "pdf",
                                        "png", "jpg", "jpeg", "gif", "webp", "bmp", "avif"};
    const QFileInfo info(path);
    if (!suffixes.contains(info.suffix().toLower()) || !directPath(path)
        || info.isSymLink() || info.isJunction() || !info.isFile() || !info.isReadable())
        return invalid;
    if (info.size() > 64 * 1024 * 1024)
        return {{"error", tr("Choose a file up to 64 MB.")}};
    const QUrl selected = QUrl::fromLocalFile(info.absoluteFilePath());
    if (info.suffix().compare("pdf", Qt::CaseInsensitive) == 0) {
        auto *pdf = new OfflinePdf(holder, info.absoluteFilePath());
        if (pdf->pageCount() <= 0 && !pdf->protectedFile()) {
            delete pdf;
            return {{"error", tr("This PDF is damaged or unreadable.")}};
        }
        return {{"pdf", QVariant::fromValue<QObject *>(pdf)}, {"name", info.fileName()}};
    }

    auto *profile = new QQuickWebEngineProfile(m_runtime);
    if (!profile->isOffTheRecord()) {
        delete profile;
        return invalid;
    }
    profile->setHttpCacheType(QQuickWebEngineProfile::NoCache);
    profile->setUrlRequestInterceptor(new OfflineOnly(profile, selected));
    profile->cookieStore()->setCookieFilter([](const auto &) { return false; });
    // The surface owns its engine view. Deferred deletion lets that child
    // finish destruction before the profile, including during account exit.
    connect(holder, &QObject::destroyed, profile, &QObject::deleteLater);
    m_runtime->registerProfile(profile);
    return {{"profile", QVariant::fromValue(profile)}, {"url", selected},
            {"name", info.fileName()}};
}

#include "FeriaLocalDocument.moc"
