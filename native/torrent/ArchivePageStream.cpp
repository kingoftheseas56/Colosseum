#include "ArchivePageStream.h"

#include "engine/CbzArchive.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QMutex>
#include <QSaveFile>
#include <QThread>
#include <QUrl>
#include <QWaitCondition>
#include <QtConcurrentRun>
#include <QtEndian>

#include <algorithm>

namespace MangaTankoban {
namespace {

constexpr int kPollMs = 100;
constexpr int kReadAhead = 8;
// Requests already sent can't be overtaken: with the whole file wanted, peers are asked for
// about ten seconds of it at once and a jump waits behind that. So only a window ahead of the
// reader is wanted, about this long at full speed and topped up every poll.
constexpr int kWindowPollMs = 50;
constexpr double kWindowSeconds = 2.5;
constexpr qint64 kMinWindow = 4 * 1024 * 1024, kMaxWindow = 64 * 1024 * 1024;
constexpr int kStalledMs = 5000;                 // peers lack the window's parts: want it all
constexpr int kMaxBadReads = 50;                 // ~5 s: long past any unwritten piece
constexpr qint64 kTail = 22 + 65535;             // end record + longest comment
constexpr qint64 kHeaderSlack = 30 + 1024;       // local header, its name and extras

bool covers(const QList<QPair<qint64, qint64>>& ranges, qint64 begin, qint64 end)
{
    return std::any_of(ranges.begin(), ranges.end(),
                       [=](const auto& r) { return r.first <= begin && r.second >= end; });
}

} // namespace

// Keeps a stretch ahead of the reader wanted. It has a thread of its own because it must never
// run dry: a torrent that has everything it wants drops its seeds, and neither a slow disk nor
// a busy GUI thread may cause that.
class ArchivePageStream::Window {
public:
    Window(ArchiveStreamSource source, qint64 size) : m_source(std::move(source)), m_size(size) {}

    // The reader is at `start`; `reading` {offset, length} is wanted whatever the window holds.
    void move(qint64 start, const QList<QPair<qint64, qint64>>& reading)
    {
        QMutexLocker lock(&m_lock);
        m_start = start;
        m_reading = reading;
        if (!m_stopped) fill(m_source.hold ? m_source.arrived() : QList<QPair<qint64, qint64>>{});
    }
    void stop()
    {
        QMutexLocker lock(&m_lock);
        m_stopped = true;
        m_wake.wakeAll();
    }
    // Runs until stop() (true), or until the peers turn out not to have what is wanted (false).
    bool keepFilled()
    {
        QElapsedTimer rateClock, lastArrival;
        rateClock.start();
        lastArrival.start();
        qint64 total = 0, rateFrom = 0;
        QMutexLocker lock(&m_lock);
        while (!m_stopped) {
            const auto have = m_source.arrived();
            qint64 now = 0;
            for (const auto& range : have) now += range.second - range.first;
            if (now > total) {
                total = now;
                lastArrival.start();
            } else if (total > 0 && total < m_size && lastArrival.hasExpired(kStalledMs)) {
                m_stopped = true;
                return false;
            }
            if (const qint64 ms = rateClock.elapsed(); ms >= 1000) {
                // The best speed seen: following a dip would shrink the window and keep it slow.
                m_rate = qMax(m_rate, double(now - rateFrom) * 1000 / ms);
                rateFrom = now;
                rateClock.start();
            }
            fill(have);
            m_wake.wait(&m_lock, kWindowPollMs);
        }
        return true;
    }

private:
    void fill(const QList<QPair<qint64, qint64>>& have)
    {
        if (!m_source.hold) return;
        const qint64 tail = qMax<qint64>(0, m_size - kTail);
        auto keep = m_reading;
        keep.append({tail, m_size - tail});
        qint64 left = qBound(kMinWindow, qint64(m_rate * kWindowSeconds), kMaxWindow);
        const auto want = [&](qint64 from, qint64 to) {
            const qint64 gap = qMin(to - from, left);
            if (gap <= 0) return;
            keep.append({from, gap});
            left -= gap;
        };
        // The next missing stretches from the reader on, then whatever was skipped before.
        const auto stretch = [&](qint64 from, qint64 to) {
            for (const auto& range : have) {
                if (range.second <= from) continue;
                want(from, qMin(range.first, to));
                from = range.second;
                if (from >= to) return;
            }
            want(from, to);
        };
        stretch(m_start, m_size);
        stretch(0, m_start);
        m_source.hold(keep);
    }

    ArchiveStreamSource m_source;
    const qint64 m_size;
    QMutex m_lock;
    QWaitCondition m_wake;
    QList<QPair<qint64, qint64>> m_reading;
    qint64 m_start = 0;
    double m_rate = 0;            // bytes per second
    bool m_stopped = false;
};

struct ArchivePageStream::Work {
    ArchiveStreamSource source;
    QString archive, outDir, lastWish;
    qint64 size = 0, listBegin = -1;
    QList<Page> pages;
    QList<int> missing;           // nearest to the reader first
    int focus = 0;
    bool complete = false, refocused = false;
    std::shared_ptr<Window> window;
};

ArchivePageStream::ArchivePageStream(ArchiveStreamSource source, const QString& archivePath,
                                     qint64 archiveSize, const QString& outDir, QObject* parent)
    : QObject(parent), m_source(std::move(source)), m_archive(archivePath), m_outDir(outDir),
      m_size(archiveSize)
{
    m_pool.setMaxThreadCount(1);
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &ArchivePageStream::tick);
    connect(&m_watcher, &QFutureWatcher<Result>::finished, this, [this] {
        if (!m_stopped) apply(m_watcher.result());
    });
    if (m_source.hold) {
        m_window = std::make_shared<Window>(m_source, m_size);
        m_windowThread.reset(QThread::create([this, window = m_window] {
            if (!window->keepFilled())
                QMetaObject::invokeMethod(this, &ArchivePageStream::endHold, Qt::QueuedConnection);
        }));
        m_windowThread->start();
    } else {
        m_window = std::make_shared<Window>(ArchiveStreamSource{}, m_size);
    }
    m_timer.start(0);
}

ArchivePageStream::~ArchivePageStream()
{
    releaseArchive();
    QDir(m_outDir).removeRecursively();
}

void ArchivePageStream::setFocus(int page)
{
    page = qMax(0, page);
    if (page == m_focus) return;
    // Reading on keeps the pages already asked for; a jump starts over from there.
    if (page < m_focus || page > m_focus + 2) m_refocused = true;
    m_focus = page;
    if (m_timer.isActive()) m_timer.start(0);
}

void ArchivePageStream::retry(int page)
{
    if (!m_failed.remove(page)) return;
    m_badReads.remove(page);
    m_refocused = true;
    if (!m_stopped) m_timer.start(0);
}

QVariantList ArchivePageStream::pages() const
{
    QVariantList out;
    out.reserve(m_pages.size());
    for (int i = 0; i < m_pages.size(); ++i) {
        QVariantMap page{{QStringLiteral("index"), i}, {QStringLiteral("group"), 0},
            {QStringLiteral("url"), QUrl::fromLocalFile(m_outDir + '/' + m_pages[i].file).toString()},
            {QStringLiteral("pending"), !m_files[i]}};
        if (m_failed.contains(i)) page.insert(QStringLiteral("error"), QStringLiteral("download_failed"));
        out.append(page);
    }
    return out;
}

void ArchivePageStream::releaseArchive()
{
    m_stopped = true;
    m_timer.stop();
    m_pool.waitForDone();
    endHold();
}

// Lets the rest of the file download. Owner's thread.
void ArchivePageStream::endHold()
{
    if (!m_windowThread) return;
    m_window->stop();
    m_windowThread->wait();
    m_windowThread.reset();
    if (m_source.release) m_source.release();
}

bool ArchivePageStream::completeFrom(const QVariantList& localPages)
{
    if (!m_pages.isEmpty() && localPages.size() != m_pages.size()) return false;
    QList<Page> pages;
    for (int i = 0; i < localPages.size(); ++i) {
        const auto row = localPages[i].toMap();
        Page page;
        page.archive = row.value(QStringLiteral("archive")).toString();
        page.entry = row.value(QStringLiteral("entry")).toString();
        if (page.archive.isEmpty() || page.entry.isEmpty()) return false;
        if (!m_pages.isEmpty() && m_pages[i].entry != page.entry) return false;
        page.file = QStringLiteral("page_%1.%2").arg(i, 4, 10, QLatin1Char('0'))
                        .arg(QFileInfo(page.entry).suffix().toLower());
        pages.append(page);
    }
    if (pages.isEmpty()) return false;
    const bool first = m_pages.isEmpty();
    m_pages = pages;
    if (first) m_files = QList<bool>(pages.size(), false);
    m_complete = true;
    m_stopped = false;
    if (first) emit listReady(m_pages.size());
    m_timer.start(0);
    return true;
}

void ArchivePageStream::tick()
{
    if (m_stopped || m_watcher.isRunning()) return;
    Work work{m_source, m_archive, m_outDir, m_lastWish, m_size, m_listBegin, m_pages, {}, m_focus,
              m_complete, std::exchange(m_refocused, false)};
    work.window = m_window;
    for (int i = 0; i < m_files.size(); ++i)
        if (!m_files[i] && !m_failed.contains(i)) work.missing.append(i);
    if (!m_pages.isEmpty() && work.missing.isEmpty()) return;   // everything is here
    const int focus = m_focus;
    const auto distance = [focus](int page) { return page >= focus ? page - focus : (focus - page) * 4; };
    std::stable_sort(work.missing.begin(), work.missing.end(),
                     [&](int a, int b) { return distance(a) < distance(b); });
    m_watcher.setFuture(QtConcurrent::run(&m_pool, &ArchivePageStream::run, work));
}

// Worker thread. Touches only `work`, the torrent engine (thread-safe) and the disk.
ArchivePageStream::Result ArchivePageStream::run(const Work& work)
{
    QDir().mkpath(work.outDir);
    Result out;
    out.wish = work.lastWish;
    out.listBegin = work.listBegin;
    const auto have = work.complete ? QList<QPair<qint64, qint64>>{} : work.source.arrived();
    const auto want = [&](const QString& key, const QList<std::array<qint64, 3>>& ranges, bool replace) {
        if (key == work.lastWish && !replace) return;
        out.wish = key;
        if (!ranges.isEmpty()) work.source.want(ranges, replace);
    };

    QList<Page> pages = work.pages;
    QList<int> missing = work.missing;
    if (pages.isEmpty()) {
        // 1. The end of the file says where the page list is.
        const qint64 tail = qMax<qint64>(0, work.size - kTail);
        if (out.listBegin < 0) {
            if (!covers(have, tail, work.size)) {
                want(QStringLiteral("tail"), {{tail, work.size - tail, 0},
                     {0, qMin<qint64>(work.size, 1024 * 1024), 500}}, false);
                return out;
            }
            QFile file(work.archive);
            if (!file.open(QIODevice::ReadOnly) || !file.seek(tail)) return out;
            const QByteArray bytes = file.read(work.size - tail);
            if (bytes.count('\0') == bytes.size()) return out;   // arrived, not written yet
            const qsizetype end = bytes.lastIndexOf(QByteArray("PK\x05\x06", 4));
            if (end < 0 || end + 22 > bytes.size()) {
                out.error = QStringLiteral("no page list at the end of the file");
                return out;
            }
            const auto length = qFromLittleEndian<quint32>(bytes.constData() + end + 12);
            const auto begin = qFromLittleEndian<quint32>(bytes.constData() + end + 16);
            if (begin == 0xffffffffu || qint64(begin) + length > work.size) {
                out.error = QStringLiteral("this kind of zip can't be read early");
                return out;
            }
            out.listBegin = begin;
            work.window->move(0, {{out.listBegin, work.size - out.listBegin}});
        }
        // 2. The list itself (usually already inside the tail).
        if (!covers(have, out.listBegin, work.size)) {
            want(QStringLiteral("list"), {{out.listBegin, work.size - out.listBegin, 0}}, false);
            return out;
        }
        const auto entries = CbzArchive::imageEntries(work.archive);
        if (entries.isEmpty()) {
            out.bad.append(-1);       // unwritten or broken; apply() counts the tries
            return out;
        }
        QSet<QString> names;
        for (int i = 0; i < entries.size(); ++i) {
            const auto& entry = entries[i];
            if (!entry.readable || names.contains(entry.name.toLower())) {
                out.error = QStringLiteral("this archive's pages can't be read early");
                return out;
            }
            names.insert(entry.name.toLower());
            const qint64 begin = qint64(entry.offset);
            pages.append({entry.name, work.archive,
                QStringLiteral("page_%1.%2").arg(i, 4, 10, QLatin1Char('0'))
                    .arg(QFileInfo(entry.name).suffix().toLower()),
                begin, qMin(kHeaderSlack + qint64(entry.compressedBytes), out.listBegin - begin)});
            missing.append(i);
        }
        out.pages = pages;
        std::stable_sort(missing.begin(), missing.end(), [&](int a, int b) {
            return (a >= work.focus) != (b >= work.focus) ? a >= work.focus : a < b; });
    }

    const auto arrived = [&](int page) {
        return work.complete || covers(have, pages[page].begin, pages[page].begin + pages[page].length);
    };

    // 3. Ask for the page being read (and its facing page) alone until it is here, then
    //    stay ahead. Asking for everything at once would slow the page that matters.
    if (!work.complete) {
        QList<int> wish;
        for (int i = work.focus; i < qMin<int>(pages.size(), work.focus + 2); ++i)
            if (missing.contains(i) && !arrived(i)) wish.append(i);
        if (wish.isEmpty())
            for (int i = work.focus; i < qMin<int>(pages.size(), work.focus + 1 + kReadAhead); ++i)
                if (missing.contains(i) && !arrived(i)) wish.append(i);
        // Before asking: a part that isn't wanted ignores its deadline.
        QList<QPair<qint64, qint64>> reading{{out.listBegin, work.size - out.listBegin}};
        for (int i = work.focus; i < qMin<int>(pages.size(), work.focus + 1 + kReadAhead); ++i)
            reading.append({pages[i].begin, pages[i].length});
        work.window->move(pages[qMin<int>(work.focus, pages.size() - 1)].begin, reading);
        QList<std::array<qint64, 3>> ranges;
        QString key;
        for (int i : std::as_const(wish)) {
            ranges.append({pages[i].begin, pages[i].length, qint64(i - work.focus) * 300});
            key += QString::number(i) + ',';
        }
        want(key, ranges, work.refocused);
    }

    // 4. Unpack what arrived, nearest first, in short turns so a jump is never stuck
    //    behind a backlog.
    QElapsedTimer turn;
    turn.start();
    for (int i : std::as_const(missing)) {
        if (!arrived(i)) continue;
        if (turn.elapsed() > 120) { out.more = true; break; }
        const Page& page = pages[i];
        const QByteArray bytes = CbzArchive::readEntry(page.archive, page.entry);   // checks the CRC
        QSaveFile file(work.outDir + '/' + page.file);
        if (bytes.isEmpty() || !file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size()
            || !file.commit()) {
            out.bad.append(i);
            continue;
        }
        out.unpacked.append(i);
    }
    return out;
}

void ArchivePageStream::apply(const Result& result)
{
    m_lastWish = result.wish;
    if (m_pages.isEmpty()) m_listBegin = result.listBegin;
    if (!result.error.isEmpty()) {
        m_stopped = true;
        endHold();
        emit failed(-1, result.error);
        return;
    }
    if (m_pages.isEmpty() && !result.pages.isEmpty()) {
        m_pages = result.pages;
        m_files = QList<bool>(m_pages.size(), false);
        for (int page : result.unpacked) m_files[page] = true;
        m_badReads.clear();
        emit listReady(m_pages.size());
    }
    for (int page : result.unpacked) {
        m_files[page] = true;
        m_badReads.remove(page);
        emit pageReady(page, m_outDir + '/' + m_pages[page].file);
        if (m_stopped) return;
    }
    for (int page : result.bad) {
        if (++m_badReads[page] < kMaxBadReads) continue;
        if (page < 0) m_stopped = true; else m_failed.insert(page);
        emit failed(page, page < 0 ? QStringLiteral("the page list can't be read")
                                   : QStringLiteral("this page is damaged in the download"));
        if (m_stopped) return;
    }
    m_timer.start(result.more ? 0 : kPollMs);
}

} // namespace MangaTankoban
