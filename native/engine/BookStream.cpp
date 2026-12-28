#include "engine/BookStream.h"

#include "engine/BookDownloader.h"
#include "engine/BookFormat.h"
#include "player/streamserver.h"
#include "torrent/BookTorrentFilePicker.h"
#include "torrent/BookTorrentMagnet.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QTemporaryFile>
#include <algorithm>
#include <utility>

namespace {
constexpr int kPatienceMs = 60000;          // LibGen: 13 KB/s is real, and every byte starts the wait again
constexpr int kTorrentPatienceMs = 25000;   // a book is small: a shared torrent answers well inside this
constexpr int kRounds = 5;
constexpr int kAtOnce = 3;
constexpr int kGoOn = 2;                      // copies that stay in a race
constexpr int kMeasureMs = 3000;
constexpr int kLookMs = 4000;
constexpr qint64 kFlowing = 400 * 1024;      // bytes in one look
constexpr int kKeptBooks = 40;
constexpr qint64 kKeptBytes = 512LL * 1024 * 1024;
}

BookStream::BookStream(StreamServer *stream, QNetworkAccessManager *net, const QString &root, QObject *parent)
    : QObject(parent), m_stream(stream), m_net(net), m_root(root)
{
    m_next.setSingleShot(true);
    m_patience.setSingleShot(true);
    connect(&m_next, &QTimer::timeout, this, [this] {
        if (torrent()) ask();
        else if (m_tries.isEmpty()) askPages();
        else {
            m_next.start(kLookMs);
            if (std::exchange(m_arrived, 0) >= kFlowing) return;
            // Nothing left to put beside a crawling download: the addresses that failed are asked again.
            if (m_links.isEmpty() && m_pages.isEmpty() && m_again && m_round < kRounds && m_tries.size() < m_atOnce) askPages();
            else nextLink();
        }
    });
    connect(&m_patience, &QTimer::timeout, this, [this] {
        fail(torrent() ? tr("Nobody is sharing this book right now.") : tr("LibGen is not answering."));
    });
    m_judge.setInterval(1000);
    connect(&m_judge, &QTimer::timeout, this, &BookStream::judge);
    connect(m_stream, &StreamServer::torrentManifestReady, this,
            [this](const QString &token, const QString &, const QVariantList &files) {
        if (!m_token.isEmpty() && token == m_token) choose(files);
    });
    connect(m_stream, &StreamServer::torrentRequestError, this, [this](const QString &token, const QString &message) {
        if (m_token.isEmpty() || token != m_token) return;
        qWarning() << "BookStream:" << message;
        m_next.start(1000);      // until the patience runs out
    });
}

BookStream::~BookStream() { stop(); }

QString BookStream::nameOf(const QString &edition, const QString &title)
{
    static const QRegularExpression id(QStringLiteral("^([0-9a-f]{32}|[0-9a-f]{40})$")), noise(QStringLiteral("[^\\p{L}\\p{N}]+"));
    if (!id.match(edition).hasMatch()) return {};
    if (edition.size() == 32) return edition;
    return edition + QLatin1Char('-') + QString::fromLatin1(
        QCryptographicHash::hash(title.toLower().remove(noise).toUtf8(), QCryptographicHash::Sha1).toHex().left(8));
}

QString BookStream::localBook(const QString &edition, const QString &title, bool epubOnly) const
{
    const auto name = nameOf(edition.toLower(), title);
    if (name.isEmpty()) return {};
    for (const auto &file : QDir(m_root).entryInfoList({name + QStringLiteral(".*")}, QDir::Files))
        if (epubOnly ? file.suffix() == QStringLiteral("epub") : BookFormat::supported(file.suffix()))
            return file.absoluteFilePath();
    return {};
}

bool BookStream::owns(const QString &edition, const QString &path) const
{
    const QFileInfo file(path);
    return !edition.isEmpty() && file.completeBaseName().section(QLatin1Char('-'), 0, 0) == edition.toLower()
        && QDir::cleanPath(file.absolutePath()) == QDir::cleanPath(QFileInfo(m_root).absoluteFilePath());
}

void BookStream::open(const QString &edition, const QString &format, const QString &title, const QString &author,
                      const QStringList &trackers, bool epubOnly)
{
    const auto id = edition.trimmed().toLower();
    if (id == m_edition && title == m_title && epubOnly == m_epubOnly && m_racers.isEmpty()) return;
    stop();
    m_edition = id;
    m_epubOnly = epubOnly;
    const auto here = localBook(id, title, epubOnly);
    if (!here.isEmpty()) {
        // Read Along identifies saved timings by content and modification time.
        QFile file(here);
        if (file.open(QIODevice::ReadWrite)) file.setFileTime(QDateTime::currentDateTime(), QFileDevice::FileAccessTime);
        QMetaObject::invokeMethod(this, [this, here, run = m_run] {
            if (run != m_run) return;
            const auto done = std::exchange(m_edition, {});
            const auto label = BookFormat::epubLabel(here);
            emit finished(done, here, label.title, label.language);
        }, Qt::QueuedConnection);
        return;
    }
    m_format = format.trimmed().toLower();
    m_trackers = trackers;
    m_title = title;
    m_author = author;
    m_patience.start(torrent() ? kTorrentPatienceMs : kPatienceMs);
    if (nameOf(id, title).isEmpty()) {
        QMetaObject::invokeMethod(this, [this, run = m_run] { if (run == m_run) fail(tr("This edition has no address.")); }, Qt::QueuedConnection);
        return;
    }
    if (torrent()) { ask(); return; }
    // A caller hears of a failure after it asked, never while asking.
    QMetaObject::invokeMethod(this, [this, run = m_run] { if (run == m_run) askPages(); }, Qt::QueuedConnection);
}

void BookStream::race(const QVariantList &copies, const QString &title, const QString &author, bool epubOnly,
                      bool awaitingCopies)
{
    if (copies.isEmpty()) return;
    const auto field = [](const QVariant &copy, const char *name) { return copy.toMap().value(QLatin1String(name)).toString(); };
    for (const auto &copy : copies)
        if ((!awaitingCopies && copies.size() == 1) || !localBook(field(copy, "id"), title, epubOnly).isEmpty()) {
            open(field(copy, "id"), field(copy, "format"), title, author,
                 copy.toMap().value("trackers").toStringList(), epubOnly);
            return;
        }
    stop();
    m_edition = field(copies.first(), "id").trimmed().toLower();
    m_title = title;
    m_author = author;
    m_epubOnly = epubOnly;
    m_awaitingCopies = awaitingCopies;
    m_judge.start();
    addCopies(copies);
}

void BookStream::finishLookup(const QString &edition, const QVariantList &copies)
{
    if (!m_awaitingCopies || m_edition != edition.toLower()) return;
    m_awaitingCopies = false;
    m_patience.stop();
    if (copies.isEmpty() && m_racers.isEmpty()) { fail(std::exchange(m_lastFailure, {})); return; }
    addCopies(copies);
}

void BookStream::addCopies(const QVariantList &copies)
{
    QList<BookStream *> added;
    for (int i = 0; i < copies.size(); ++i) {
        auto *copy = new BookStream(m_stream, m_net, m_root, this);
        copy->m_atOnce = 1;
        m_racers.append(copy);
        added.append(copy);
        connect(copy, &BookStream::progress, this, [this](const QString &, double got, double total) {
            if (total <= 0 || got / total <= m_ahead) return;
            m_ahead = got / total;
            emit progress(m_edition, got, total);
        });
        connect(copy, &BookStream::finished, this, [this](const QString &edition, const QString &path, const QString &name, const QString &language) {
            qInfo() << "BookStream: the race is won by" << edition;
            stop();
            emit finished(edition, path, name, language);
        });
        connect(copy, &BookStream::failed, this, [this, copy](const QString &, const QString &reason) {
            drop(copy);
            if (!m_racers.isEmpty()) return;
            if (!m_awaitingCopies) { fail(reason); return; }
            m_lastFailure = reason;
            m_patience.start(kPatienceMs);
        });
    }
    for (int i = 0; i < added.size(); ++i) {
        const auto row = copies[i].toMap();
        added[i]->open(row.value("id").toString(), row.value("format").toString(), m_title, m_author,
                       row.value("trackers").toStringList(), m_epubOnly);
    }
}

double BookStream::secondsLeft() const
{
    if (!m_most || m_total <= 0 || !m_since.isValid() || m_since.elapsed() < kMeasureMs) return -1;
    const double speed = double(m_most - m_start) * 1000 / double(m_since.elapsed());
    return speed > 0 ? double(m_total - m_most) / speed : 1e9;
}

// Only copies that were measured are compared. One that has sent nothing yet costs nothing, and a torrent
// that needs a while to find its peers may still be the fastest.
void BookStream::judge()
{
    QList<BookStream *> measured;
    for (auto *copy : std::as_const(m_racers)) if (copy->secondsLeft() >= 0) measured.append(copy);
    std::sort(measured.begin(), measured.end(), [](auto *a, auto *b) { return a->secondsLeft() < b->secondsLeft(); });
    while (measured.size() > kGoOn) {
        auto *last = measured.takeLast();
        qInfo() << "BookStream:" << last->m_edition << "leaves the race," << qRound(last->secondsLeft()) << "s to go; the first has"
                << qRound(measured.first()->secondsLeft()) << "s";
        drop(last);
    }
}

void BookStream::drop(BookStream *copy)
{
    m_racers.removeOne(copy);
    copy->disconnect(this);
    copy->stop();
    copy->deleteLater();
    for (auto *other : std::as_const(m_racers)) other->m_atOnce = qMax(1, kAtOnce + 1 - int(m_racers.size()));
}

void BookStream::cancel(const QString &edition)
{
    if (!m_edition.isEmpty() && edition.toLower() == m_edition) stop();
}

void BookStream::forget(QNetworkReply *reply)
{
    if (!reply) return;
    reply->disconnect(this);
    reply->abort();
    delete reply->findChild<QTemporaryFile *>();
    reply->deleteLater();
}

void BookStream::stop()
{
    ++m_run;
    m_next.stop();
    m_patience.stop();
    for (auto *reply : std::exchange(m_tries, {})) forget(reply);
    if (!m_token.isEmpty()) m_stream->cancelRequest(std::exchange(m_token, {}));
    m_edition.clear();
    for (auto *page : std::exchange(m_pages, {})) forget(page);
    m_links.clear();
    m_index = -1;
    m_round = 0;
    m_arrived = m_most = 0;
    m_total = 0;
    m_told.invalidate();
    m_since.invalidate();
    m_judge.stop();
    m_awaitingCopies = false;
    m_lastFailure.clear();
    m_ahead = 0;
    while (!m_racers.isEmpty()) drop(m_racers.first());
}

void BookStream::fail(const QString &reason)
{
    const auto edition = m_edition;
    qWarning() << "BookStream:" << edition << reason;
    stop();
    emit failed(edition, reason);
}

void BookStream::missed(QNetworkReply *reply, const QString &reason, bool again)
{
    qWarning() << "BookStream:" << m_edition << reason;
    m_tries.removeOne(reply);
    forget(reply);
    m_again |= again;
    if (m_tries.isEmpty()) {
        m_next.stop();
        m_most = 0;
    }
    if (torrent()) m_next.start(1000);
    else nextLink();
}

void BookStream::ask()
{
    static quint64 asked = 0;                    // several streams share the engine
    if (!m_token.isEmpty()) m_stream->cancelRequest(std::exchange(m_token, {}));
    m_token = QStringLiteral("book-%1").arg(++asked);
    m_stream->requestMagnetManifest(m_token, m_edition, BookTorrentMagnet::buildMagnet(m_edition, m_trackers));
}

void BookStream::choose(const QVariantList &manifest)
{
    if (!m_tries.isEmpty()) return;
    QList<ManifestFile> files;
    for (int i = 0; i < manifest.size(); ++i) {
        const auto row = manifest[i].toMap();
        const auto name = row.value(QStringLiteral("path")).toString();
        if (m_epubOnly && !name.endsWith(QStringLiteral(".epub"), Qt::CaseInsensitive)) continue;
        files.append({i, name, row.value(QStringLiteral("length")).toLongLong()});
    }
    const auto picked = BookTorrentFilePicker::pick(m_title, m_author, files);
    if (picked.idx < 0) {
        fail(m_epubOnly ? tr("This source has no EPUB for Read Along.") : tr("This source has no book the reader can open."));
        return;
    }
    m_index = picked.idx;
    m_format = picked.ext;
    m_patience.start();      // the torrent answered: the book itself gets a wait of its own
    fetch(QUrl(m_stream->streamUrl(m_edition, m_index)));
}

// LibGen's servers answer with an error every few times, and send one copy of a file many times faster than
// another. So every address is asked at once, a crawling download gets another beside it, and when all of
// them failed they are asked again.
void BookStream::askPages()
{
    if (m_epubOnly && m_format != QStringLiteral("epub")) {
        fail(tr("Read Along needs an EPUB. Pick another edition."));
        return;
    }
    const auto pages = BookDownloader::source().pages ? BookDownloader::source().pages(m_edition) : QList<QUrl>();
    m_again = false;
    ++m_round;
    for (const auto &page : pages) {
        QNetworkRequest request(page);
        request.setTransferTimeout(20000);
        request.setRawHeader("User-Agent", BookDownloader::userAgent());
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
        auto *reply = m_net->get(request);
        m_pages.append(reply);
        connect(reply, &QNetworkReply::finished, this, [this, reply] {
            m_pages.removeOne(reply);
            reply->deleteLater();
            if (reply->error() == QNetworkReply::NoError) m_links += BookDownloader::source().links(reply->readAll(), reply->url());
            else {
                qWarning() << "BookStream:" << reply->url().host() << reply->errorString();
                m_again = true;
            }
            if (m_tries.isEmpty()) nextLink();
        });
    }
    if (pages.isEmpty()) nextLink();
}

void BookStream::nextLink()
{
    if (!m_links.isEmpty()) {
        if (m_tries.size() < m_atOnce) fetch(QUrl(m_links.takeFirst()));
    } else if (m_pages.isEmpty() && m_tries.isEmpty()) {
        if (m_again && m_round < kRounds) m_next.start(m_round * 1000);
        else fail(tr("LibGen could not hand over this edition. Try another one."));
    }
}

void BookStream::fetch(const QUrl &url)
{
    if (!url.isValid() || url.isEmpty()) { missed(nullptr, tr("no address"), false); return; }
    if (!BookFormat::supported(m_format)) { fail(tr("The reader on this device does not support this book format.")); return; }
    QDir().mkpath(m_root);
    auto *file = new QTemporaryFile(m_root + QStringLiteral("/fetching-XXXXXX.part"));
    if (!file->open()) { delete file; fail(tr("There is no room to open this book.")); return; }
    QNetworkRequest request(url);
    request.setTransferTimeout(torrent() ? 45000 : 20000);
    request.setRawHeader("User-Agent", BookDownloader::userAgent());
    request.setRawHeader("Accept-Encoding", "identity");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         torrent() ? QNetworkRequest::ManualRedirectPolicy : QNetworkRequest::NoLessSafeRedirectPolicy);
    auto *reply = m_net->get(request);
    file->setParent(reply);
    m_tries.append(reply);
    if (!torrent()) m_next.start(kLookMs);
    reply->setReadBufferSize(1024 * 1024);
    connect(reply, &QNetworkReply::readyRead, this, [this, reply, file] {
        const auto bytes = reply->readAll();
        if (file->write(bytes) != bytes.size()) { fail(tr("There is no room to open this book.")); return; }
        m_arrived += bytes.size();
        m_patience.start();
        if (!m_most) {
            m_start = file->pos();
            m_since.start();
        }
        m_total = reply->header(QNetworkRequest::ContentLengthHeader).toLongLong();
        if (file->pos() <= m_most || (m_told.isValid() && m_told.elapsed() < 150)) return;
        m_most = file->pos();
        m_told.start();
        emit progress(m_edition, double(m_most), reply->header(QNetworkRequest::ContentLengthHeader).toDouble());
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, file] {
        const auto rest = reply->readAll();
        const auto length = reply->header(QNetworkRequest::ContentLengthHeader);
        const bool whole = reply->error() == QNetworkReply::NoError && file->write(rest) == rest.size()
            && file->flush() && file->size() > 0 && (!length.isValid() || length.toLongLong() == file->size());
        if (whole) landed(reply);
        else missed(reply, reply->errorString());
    });
}

void BookStream::landed(QNetworkReply *reply)
{
    auto *file = reply->findChild<QTemporaryFile *>();
    file->close();
    const bool book = BookFormat::validatePayload(file->fileName(), m_format);
    bool good = book;
    if (book && !torrent()) {      // a LibGen edition is named by its own sum
        QCryptographicHash sum(QCryptographicHash::Md5);
        QFile copy(file->fileName());
        good = copy.open(QIODevice::ReadOnly) && sum.addData(&copy) && sum.result().toHex() == m_edition.toLatin1();
    }
    if (!good) {
        // A torrent's pieces are checked as they arrive: the same file would come again.
        if (torrent()) fail(tr("This file is not a book the reader can open."));
        else missed(reply, tr("not the book it says it is"), !book);      // an error page goes away, another book does not
        return;
    }
    const QString path = QFileInfo(m_root).absoluteFilePath() + QLatin1Char('/')
        + nameOf(m_edition, m_title) + QLatin1Char('.') + m_format;
    QFile::remove(path);
    if (!file->rename(path)) { fail(tr("There is no room to open this book.")); return; }
    file->setAutoRemove(false);        // it is the reader's now
    const auto edition = m_edition;
    stop();
    prune();
    const auto label = BookFormat::epubLabel(path);
    emit finished(edition, path, label.title, label.language);
}

void BookStream::prune() const
{
    int books = 0;
    qint64 bytes = 0;
    auto entries = QDir(m_root).entryInfoList(QDir::Files, QDir::Unsorted);
    const auto recent = [](const QFileInfo &f) { return qMax(f.lastRead(), f.lastModified()); };
    std::sort(entries.begin(), entries.end(), [&](const auto &a, const auto &b) { return recent(a) > recent(b); });
    for (const auto &file : std::as_const(entries)) {
        bytes += file.size();
        // The newest always stays. One that is being read can't be removed, and goes another time.
        if (books++ && (books > kKeptBooks || bytes > kKeptBytes)) QFile::remove(file.absoluteFilePath());
    }
}
