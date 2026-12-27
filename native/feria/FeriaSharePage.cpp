#include "FeriaBrowserPolicy.h"
#include "FeriaBrowserAddress.h"
#include "FeriaPageImage.h"
#include "FeriaShareLink.h"
#include "../third_party/qrcodegen/qrcodegen.hpp"

#include <algorithm>
#include <QPointer>
#include <QQuickItem>

namespace {
// The code, preview and clipboard bytes all describe the same URL shown in
// the prompt. Nothing is fetched, rendered into a website, or sent to a service.
class PageShare final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString original READ original CONSTANT)
    Q_PROPERTY(QString clean READ clean CONSTANT)
    Q_PROPERTY(int removed READ removed CONSTANT)
public:
    PageShare(const FeriaBrowserPolicy *policy, QQuickItem *view, qint64 work,
              const QUrl &source, const FeriaShare::Links &links)
        : QObject(view), m_policy(policy), m_view(view), m_work(work), m_source(source), m_links(links) {}
    ~PageShare() override { release(); }

    QString original() const { return m_links.original; }
    QString clean() const { return m_links.clean; }
    int removed() const { return m_links.removed; }

    Q_INVOKABLE bool copyLink(bool strip) const
    {
#ifndef QT_NO_CLIPBOARD
        if (live() && QGuiApplication::clipboard()) {
            QGuiApplication::clipboard()->setText(strip ? clean() : original());
            return true;
        }
#else
        Q_UNUSED(strip)
#endif
        return false;
    }
    Q_INVOKABLE QVariantMap makeCode(bool strip)
    {
        m_code = {};
        if (!live()) return {};
        const auto address = (strip ? clean() : original()).toUtf8();
        // Keep modules legible on a compact display. Longer links can
        // still be copied exactly, without a URL shortening service.
        if (address.isEmpty() || address.size() > 720) return {};
        using qrcodegen::QrCode;
        try {
            const auto qr = QrCode::encodeText(address.constData(), QrCode::Ecc::MEDIUM);
            constexpr int quiet = 4;
            constexpr int scale = 8;
            const int modules = qr.getSize() + 2 * quiet;
            const int side = modules * scale;
            QImage image(side, side, QImage::Format_Grayscale8);
            if (image.isNull()) return {};
            image.fill(Qt::white);
            // The prompt paints the same module grid directly. A data URL
            // would send this local preview through the QML image loader.
            QString cells(modules * modules, QLatin1Char('0'));
            for (int y = 0; y < qr.getSize(); ++y) {
                auto *row = image.scanLine((y + quiet) * scale);
                for (int x = 0; x < qr.getSize(); ++x) {
                    if (!qr.getModule(x, y)) continue;
                    cells[(y + quiet) * modules + x + quiet] = QLatin1Char('1');
                    std::fill_n(row + (x + quiet) * scale, scale, 0);
                }
                for (int n = 1; n < scale; ++n)
                    std::copy_n(row, side, image.scanLine((y + quiet) * scale + n));
            }
            m_code = image;
            m_stripped = strip;
            return {{"modules", modules}, {"cells", cells}};
        } catch (const std::exception &) {
            return {};
        }
    }
    Q_INVOKABLE bool saveCode(const QUrl &url, bool strip) const
    {
        return live() && strip == m_stripped && FeriaPageImage::save(m_policy, url, m_code);
    }
    Q_INVOKABLE bool copyCode(bool strip) const
    {
        return live() && strip == m_stripped && FeriaPageImage::copy(m_code);
    }
    Q_INVOKABLE void discard() { release(); deleteLater(); }

private:
    bool live() const
    {
        return m_policy && m_work && FeriaPageImage::currentPage(m_view)
            && m_policy->runtime()->ownsRequest(m_view, m_work) && m_view->property("url").toUrl() == m_source;
    }
    void release()
    {
        if (m_work && m_policy) m_policy->runtime()->releaseWork(m_work);
        m_work = 0;
        m_links = {};
        m_code = {};
    }
    QPointer<const FeriaBrowserPolicy> m_policy;
    QPointer<QQuickItem> m_view;
    qint64 m_work;
    const QUrl m_source;
    FeriaShare::Links m_links;
    QImage m_code;
    bool m_stripped = false;
};
}

QObject *FeriaBrowserPolicy::sharePage(QObject *object, const QString &target, const QString &selection) const
{
    auto *view = qobject_cast<QQuickItem *>(object);
    if (!FeriaPageImage::currentPage(view) || !m_runtime->hasView(view)
        || (!target.isEmpty() && !selection.isEmpty())) return nullptr;
    const auto source = view->property("url").toUrl();
    if (!allows(source) || target.size() > 8192) return nullptr;
    const QUrl address = target.isEmpty() ? source : FeriaAddress::fromDisplayedUrl(target);
    if (!allows(address)) return nullptr;
    const auto links = FeriaShare::forPage(address, selection);
    if (links.original.isEmpty()) return nullptr;
    const auto ticket = m_runtime->admitWork(view, QStringLiteral("request"));
    return ticket ? new PageShare(this, view, ticket, source, links) : nullptr;
}

#include "FeriaSharePage.moc"
