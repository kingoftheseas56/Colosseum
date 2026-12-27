#include "FeriaBrowserPolicy.h"
#include "FeriaImagePreview.h"

#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QPdfDocument>
#include <QPdfPageRenderer>
#include <QPdfSearchModel>
#include <QPointer>
#include <cmath>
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
    Q_PROPERTY(int pageCount READ pageCount CONSTANT)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    OfflinePdf(QQuickItem *holder, const QString &file)
        : QObject(holder), m_file(file)
    {
        if (!m_file.open(QIODevice::ReadOnly) || m_file.size() > 64 * 1024 * 1024
            || !m_file.peek(5).startsWith("%PDF-")) return;
        m_document.load(&m_file);
        if (!pageCount()) return;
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
        if (!m_busy) render();
        return size;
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
    void countChanged();
    void rendered(int page, bool ok);

private:
    void render()
    {
        const auto size = m_document.pagePointSize(m_wanted).scaled(1920, 2304, Qt::KeepAspectRatio);
        m_busy = true;
        m_renderer.requestPage(m_wanted, size.toSize().expandedTo(QSize(1, 1)));
    }
    QFile m_file;
    QPdfDocument m_document;
    QPdfSearchModel m_search;
    QPdfPageRenderer m_renderer;
    QPointer<FeriaImagePreview> m_sheet;
    int m_wanted = -1;
    bool m_busy = false;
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
        if (pdf->pageCount() <= 0) {
            delete pdf;
            return {{"error", tr("This PDF is locked, damaged or unreadable.")}};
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
