// Cinematic Reading's backend (QML `CinematicReader`): lays a chapter out as spreads, analyses its
// pages a little ahead of the reader, and remembers each result so a page is only analysed once.
//
// All state lives on the GUI thread. One low-priority worker does the reading, decoding and analysis.
#pragma once

#include <QImage>
#include <QObject>
#include <QSet>
#include <QSize>
#include <QThreadPool>
#include <QVariantList>
#include <memory>

class QQuickImageProvider;

namespace comicreader {

class GuidedAnalyzer;

struct CinematicSource {
    QString file;    // a loose page, or the archive that holds it
    QString entry;   // empty for a loose page
};
struct CinematicBook;   // the open chapter's sources, shared with the image provider

class CinematicReader : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)

public:
    // Resolve the installed models and Read Along runtime for this platform.
    explicit CinematicReader(const QString &cache, QObject *parent = nullptr);
    // `pack` holds the page models, `runtime` is the ONNX library, `cache` keeps finished pages.
    CinematicReader(const QString &pack, const QString &runtime, const QString &cache, QObject *parent = nullptr);
    ~CinematicReader() override;

    bool available() const { return m_available; }

    // `pages` is a page store's localPages(). Answers with opened(), then pageReady() as pages finish.
    // Returns the ticket close() needs, so a player on its way out cannot close its successor's chapter.
    // `leftToRight` is for western comics.
    Q_INVOKABLE int open(const QVariantList &pages, int focus, bool leftToRight = false);
    // A page the store called `pending` when it was opened is here now. Answers with laidOut().
    Q_INVOKABLE void arrived(int page);
    Q_INVOKABLE void setFocus(int page);
    Q_INVOKABLE void close(int ticket);

    // image://cinematic/<book>/<page>. The engine takes ownership.
    QQuickImageProvider *createProvider() const;

signals:
    // One entry per page: src, w (pages are 900 tall), start and end (its spread), x on that spread, and
    // `pending` for one that has not arrived: it has no src, and is taken for an ordinary page.
    void opened(const QVariantList &pages);
    // The same again, after a page arrived. A double page among them moves the pairs around it.
    void laidOut(const QVariantList &pages);
    // panels in reading order, measured in the same units. Empty when the page could not be analysed.
    void pageReady(int page, const QVariantList &panels);

private:
    void next();

    QString m_pack, m_runtime, m_cache;
    bool m_available = false;
    QThreadPool m_worker;
    std::shared_ptr<GuidedAnalyzer> m_analyzer;   // touched only on the worker
    std::shared_ptr<CinematicBook> m_book;
    int m_token = 0;
    int m_pages = 0, m_focus = 0;
    bool m_leftToRight = false;
    bool m_busy = false;
    QSet<int> m_done, m_pending;
    QVector<QSize> m_sizes;   // empty until opened()
    int m_opening = 0;   // how many pages from the first look like covers, contents or credits
};

} // namespace comicreader
