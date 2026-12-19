#pragma once
// Reads the pages of a .cbz/.zip while its torrent is still downloading.
//
// A zip lists its pages at the END of the file. So: fetch the end, read the list,
// then ask the torrent for the page being read and the ones after it. Each page that
// has fully arrived is unpacked (checksum verified) into `outDir` as its own file,
// which is the shape the reader's live mode already understands.
//
// The page order is CbzArchive::imageEntries' order: the finished volume uses the same
// call, so page N here is page N once the download is done.
//
// Pages are unpacked on one worker thread and the torrent is steered from another; signals
// arrive on the owner's.

#include <QFutureWatcher>
#include <QHash>
#include <QList>
#include <QObject>
#include <QPair>
#include <QSet>
#include <QString>
#include <QThread>
#include <QThreadPool>
#include <QTimer>
#include <QVariantList>

#include <array>
#include <functional>
#include <memory>

namespace MangaTankoban {

struct ArchiveStreamSource {
    // Byte ranges [begin, end) of the archive that have arrived, sorted and merged.
    std::function<QList<QPair<qint64, qint64>>()> arrived;
    // {offset, length, ms from now}; `replace` drops earlier wishes first.
    std::function<void(const QList<std::array<qint64, 3>>&, bool replace)> want;
    // Optional. Download only these {offset, length} parts until `release` (owner's thread).
    // The others are called from two worker threads.
    std::function<void(const QList<QPair<qint64, qint64>>&)> hold = {};
    std::function<void()> release = {};
};

class ArchivePageStream final : public QObject {
    Q_OBJECT
public:
    ArchivePageStream(ArchiveStreamSource source, const QString& archivePath, qint64 archiveSize,
                      const QString& outDir, QObject* parent = nullptr);
    ~ArchivePageStream() override;

    void setFocus(int page);
    void retry(int page);
    // {index, group, url, pending[, error]} per page; empty until the list arrived.
    QVariantList pages() const;
    int pageCount() const { return m_files.size(); }

    // The download ended and its archive is about to move: let go of it. Returns once
    // no read is running.
    void releaseArchive();
    // The finished volume, as MangaVolumeIndex::localPages gives it. Missing pages are
    // copied from there. False when it doesn't line up with the pages already shown.
    bool completeFrom(const QVariantList& localPages);

signals:
    void listReady(int count);
    void pageReady(int page, const QString& path);
    // page -1: this archive can't be read early (the download itself is fine).
    void failed(int page, const QString& reason);

private:
    struct Page { QString entry, archive, file; qint64 begin = 0, length = 0; };
    struct Work;
    class Window;
    struct Result {
        QString wish, error;
        qint64 listBegin = -1;
        QList<Page> pages;        // only when the list was just read
        QList<int> unpacked, bad; // bad: arrived but unreadable so far (-1 = the list)
        bool more = false;        // stopped early to look at the focus again
    };

    void tick();
    void endHold();
    void apply(const Result& result);
    static Result run(const Work& work);

    ArchiveStreamSource m_source;
    QString m_archive, m_outDir;
    qint64 m_size = 0;
    QList<Page> m_pages;
    QList<bool> m_files;          // page -> unpacked
    QHash<int, int> m_badReads;   // page -> failed checksums in a row
    QSet<int> m_failed;
    int m_focus = 0;
    qint64 m_listBegin = -1;      // where the page list starts, once known
    QString m_lastWish;
    bool m_refocused = true;
    std::shared_ptr<Window> m_window;
    std::unique_ptr<QThread> m_windowThread;   // set while only the window is downloading
    bool m_complete = false, m_stopped = false;
    QTimer m_timer;
    QThreadPool m_pool;
    QFutureWatcher<Result> m_watcher;
};

} // namespace MangaTankoban
