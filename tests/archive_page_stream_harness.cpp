// Reading a zip while it arrives. A fake torrent owns the real archive and writes only the
// byte ranges that were asked for, so a page can only open if the stream asked for it.
#include "engine/CbzArchive.h"
#include "torrent/ArchivePageStream.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QMutex>
#include <QRandomGenerator>
#include <QTemporaryDir>
#include <QUrl>

#include <cstdlib>
#include <iostream>
#include <memory>

using namespace MangaTankoban;

namespace {

void require(bool ok, const char* what)
{
    if (ok) return;
    std::cerr << "FAIL: " << what << '\n';
    std::exit(1);
}

template <typename F> bool waitFor(F done, int ms = 8000)
{
    QElapsedTimer clock;
    clock.start();
    while (!done() && clock.elapsed() < ms) QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
    return done();
}

constexpr qint64 kPiece = 64 * 1024;
constexpr int kPages = 60;

struct FakeTorrent {
    QByteArray whole;
    QString path;
    QMutex lock;
    QSet<qint64> pieces;
    QList<std::array<qint64, 3>> asked;
    int replaced = 0;
    QList<QPair<qint64, qint64>> held;
    int holds = 0, releases = 0;
    bool generous = true;      // deliver what is asked for
    bool announceOnly = false; // "have" a piece before its bytes are on disk

    void deliver(qint64 begin, qint64 length, bool write = true)
    {
        QFile file(path);
        require(file.open(QIODevice::ReadWrite), "fake torrent file opens");
        for (qint64 p = begin / kPiece; p <= (begin + length - 1) / kPiece; ++p) {
            if (p * kPiece >= whole.size()) break;
            pieces.insert(p);
            if (!write) continue;
            file.seek(p * kPiece);
            file.write(whole.mid(p * kPiece, kPiece));
        }
    }
    ArchiveStreamSource source()
    {
        return {[this] {
                    QMutexLocker guard(&lock);
                    QList<QPair<qint64, qint64>> out;
                    for (qint64 p = 0; p * kPiece < whole.size(); ++p) {
                        if (!pieces.contains(p)) continue;
                        const qint64 begin = p * kPiece, end = qMin<qint64>(whole.size(), begin + kPiece);
                        if (!out.isEmpty() && out.last().second == begin) out.last().second = end;
                        else out.append({begin, end});
                    }
                    return out;
                },
                [this](const QList<std::array<qint64, 3>>& ranges, bool replace) {
                    QMutexLocker guard(&lock);
                    replaced += replace;
                    asked = ranges;
                    for (const auto& r : ranges)
                        for (qint64 p = r[0] / kPiece; p * kPiece < qMin<qint64>(r[0] + r[1], whole.size()); ++p)
                            require(releases > 0 || pieces.contains(p)
                                    || std::any_of(held.begin(), held.end(), [&](const auto& k) {
                                           return k.first < (p + 1) * kPiece && k.first + k.second > p * kPiece; }),
                                    "nothing is asked for while it is held back");
                    if (generous) for (const auto& r : ranges) deliver(r[0], r[1], !announceOnly);
                },
                [this](const QList<QPair<qint64, qint64>>& keep) {
                    QMutexLocker guard(&lock);
                    require(releases == 0, "a released download is never held again");
                    held = keep;
                    ++holds;
                },
                [this] { QMutexLocker guard(&lock); ++releases; }};
    }
};

QByteArray pageBytes(int page)
{
    QByteArray bytes("\xFF\xD8\xFF", 3);
    QRandomGenerator rng(page + 1);
    for (int i = 0; i < 30000; ++i) { const quint32 v = rng.generate(); bytes.append(reinterpret_cast<const char*>(&v), 4); }
    return bytes;
}

QByteArray fileBytes(const QString& path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

} // namespace

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    QTemporaryDir root;
    const QString src = root.filePath("src");
    QDir().mkpath(src);
    // Names without zero padding: page 10 must still follow page 9.
    QStringList names;
    for (int i = 0; i < kPages; ++i) {
        names << QStringLiteral("p%1.jpg").arg(i + 1);
        QFile file(src + '/' + names.last());
        require(file.open(QIODevice::WriteOnly), "fixture page");
        file.write(pageBytes(i));
    }
    QStringList scrambled = names;
    std::reverse(scrambled.begin(), scrambled.end());   // stored in another order than read
    const QString whole = root.filePath("whole.cbz");
    QString error;
    require(CbzArchive::writeImagesAtomic(whole, src, scrambled, &error), "fixture archive");

    const auto fresh = [&](const QString& name) {
        auto torrent = std::make_unique<FakeTorrent>();
        torrent->whole = fileBytes(whole);
        torrent->path = root.filePath(name);
        QFile empty(torrent->path);
        require(empty.open(QIODevice::WriteOnly) && empty.resize(torrent->whole.size()), "sparse file");
        return torrent;
    };

    {   // Opens from a sliver, keeps the finished volume's order, stays ahead, jumps.
        auto torrent = fresh("a.cbz");
        const QString out = root.filePath("live-a");
        {
            ArchivePageStream stream(torrent->source(), torrent->path, torrent->whole.size(), out);
            int count = 0;
            QHash<int, QString> ready;
            QObject::connect(&stream, &ArchivePageStream::listReady, [&](int n) { count = n; });
            QObject::connect(&stream, &ArchivePageStream::pageReady, [&](int p, const QString& f) { ready[p] = f; });
            require(waitFor([&] { return ready.contains(0); }), "page 1 arrives");
            require(count == kPages && stream.pages().size() == kPages, "the whole page list is known");
            require(fileBytes(ready[0]) == pageBytes(0), "page 1 is page 1, byte for byte");
            require(torrent->holds > 0, "the rest waits for the opening pages");
            { QMutexLocker guard(&torrent->lock); qint64 wanted = 0; for (const auto& k : torrent->held) wanted += k.second;
              require(wanted > 0, "something is always wanted, or the torrent drops its seeds"); }
            require(waitFor([&] { return ready.contains(8); }), "eight pages ahead arrive");
            require(fileBytes(ready[8]) == pageBytes(8), "read-ahead page is right");
            require(!ready.contains(30), "pages far ahead were not asked for");
            const auto rows = stream.pages();
            require(!rows[0].toMap()["pending"].toBool() && rows[30].toMap()["pending"].toBool(),
                    "only arrived pages are marked here");
            const auto finished = CbzArchive::imageEntries(whole);
            for (int i = 0; i < kPages; ++i) require(finished[i].name == names[i], "finished order");

            stream.setFocus(40);
            require(waitFor([&] { return ready.contains(40); }), "a jump fetches its page");
            require(fileBytes(ready[40]) == pageBytes(40), "jumped page is right");
            require(torrent->replaced >= 1, "a jump forgets the old wishes");
            require(!ready.contains(30), "pages jumped over are left for later");

            // The download ends: the rest comes from the finished volume.
            stream.releaseArchive();
            require(torrent->releases == 1, "the reader letting go frees the download");
            QFile::remove(torrent->path);
            QVariantList local;
            for (int i = 0; i < kPages; ++i)
                local.append(QVariantMap{{"index", i}, {"archive", whole}, {"entry", names[i]}});
            require(stream.completeFrom(local), "finished volume lines up");
            require(waitFor([&] { return ready.size() == kPages; }), "every page is here in the end");
            for (int i = 0; i < kPages; ++i) require(fileBytes(ready[i]) == pageBytes(i), "every page is right");
        }
        require(!QFileInfo::exists(out), "leaving the reader removes the live pages");
    }
    {   // A piece can be counted before it is written. That must never show a broken page.
        auto torrent = fresh("b.cbz");
        torrent->announceOnly = true;
        ArchivePageStream stream(torrent->source(), torrent->path, torrent->whole.size(), root.filePath("live-b"));
        bool ready = false, failed = false;
        QObject::connect(&stream, &ArchivePageStream::pageReady, [&](int p, const QString& f) {
            ready = true; require(fileBytes(f) == pageBytes(p), "late write still gives the right page"); });
        QObject::connect(&stream, &ArchivePageStream::failed, [&] { failed = true; });
        require(!waitFor([&] { return ready || failed; }, 900), "unwritten bytes are waited for");
        { QMutexLocker guard(&torrent->lock); torrent->announceOnly = false; torrent->deliver(0, torrent->whole.size()); }
        require(waitFor([&] { return ready; }) && !failed, "then the page opens");
    }
    {   // Nobody here has the parts being asked for: the download must not wait for them.
        auto torrent = fresh("e.cbz");
        torrent->generous = false;
        torrent->deliver(3 * kPiece, kPiece);
        ArchivePageStream stream(torrent->source(), torrent->path, torrent->whole.size(), root.filePath("live-e"));
        require(waitFor([&] { return torrent->releases == 1; }), "a stalled stream frees the download");
    }
    {   // Finished before the page list was read.
        auto torrent = fresh("c.cbz");
        torrent->generous = false;
        ArchivePageStream stream(torrent->source(), torrent->path, torrent->whole.size(), root.filePath("live-c"));
        bool ready = false;
        QObject::connect(&stream, &ArchivePageStream::pageReady, [&](int p, const QString&) { ready |= p == 0; });
        require(!waitFor([&] { return ready; }, 500), "nothing arrived, nothing opens");
        require(torrent->releases == 0, "still held");
        stream.releaseArchive();
        require(torrent->releases == 1, "stopping early lets the download go");
        require(!stream.completeFrom({}), "an empty volume is refused");
        QVariantList local;
        for (int i = 0; i < kPages; ++i) local.append(QVariantMap{{"archive", whole}, {"entry", names[i]}});
        require(stream.completeFrom(local) && waitFor([&] { return ready; }), "opens from the finished volume");
    }
    {   // Not a zip at all.
        auto torrent = fresh("d.cbz");
        torrent->whole = QByteArray(torrent->whole.size(), 'x');
        ArchivePageStream stream(torrent->source(), torrent->path, torrent->whole.size(), root.filePath("live-d"));
        int page = 0;
        QObject::connect(&stream, &ArchivePageStream::failed, [&](int p, const QString&) { page = p; });
        require(waitFor([&] { return page == -1; }), "says it can't be read early");
        require(torrent->releases == 1, "and downloads normally");
    }
    std::cout << "ARCHIVE_PAGE_STREAM_OK\n";
    return 0;
}
