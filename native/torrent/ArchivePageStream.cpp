#include "ArchivePageStream.h"

#include "engine/CbzArchive.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QUrl>
#include <QtConcurrentRun>
#include <QtEndian>

#include <algorithm>

namespace MangaTankoban {
namespace {

constexpr int kPollMs = 200;
constexpr int kReadAhead = 8;
constexpr int kMaxBadReads = 25;                 // ~5 s: long past any unwritten piece
constexpr qint64 kTail = 22 + 65535;             // end record + longest comment
constexpr qint64 kHeaderSlack = 30 + 1024;       // local header, its name and extras

bool covers(const QList<QPair<qint64, qint64>>& ranges, qint64 begin, qint64 end)
{
    return std::any_of(ranges.begin(), ranges.end(),
                       [=](const auto& r) { return r.first <= begin && r.second >= end; });
}

} // namespace

struct ArchivePageStream::Work {
    ArchiveStreamSource source;
    QString archive, outDir, lastWish;
    qint64 size = 0, listBegin = -1;
    QList<Page> pages;
    QList<int> missing;           // nearest to the reader first
    int focus = 0;
    bool complete = false, refocused = false;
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
    m_timer.start(0);
}

ArchivePageStream::~ArchivePageStream()
{
    m_stopped = true;
    m_pool.waitForDone();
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
