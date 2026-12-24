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
#include <utility>

namespace {
constexpr int kPatienceMs = 60000;
constexpr int kKeptBooks = 40;
constexpr qint64 kKeptBytes = 512LL * 1024 * 1024;
constexpr auto kPart = "fetching.part";
}

BookStream::BookStream(StreamServer *stream, QNetworkAccessManager *net, const QString &root, QObject *parent)
    : QObject(parent), m_stream(stream), m_net(net), m_root(root)
{
    m_retry.setSingleShot(true);
    m_retry.setInterval(1000);
    m_patience.setSingleShot(true);
    m_patience.setInterval(kPatienceMs);
    connect(&m_retry, &QTimer::timeout, this, &BookStream::ask);
    connect(&m_patience, &QTimer::timeout, this, [this] {
        fail(torrent() ? tr("Nobody is sharing this book right now.") : tr("LibGen is not answering."));
    });
    connect(m_stream, &StreamServer::torrentManifestReady, this,
            [this](const QString &token, const QString &, const QVariantList &files) {
        if (!m_token.isEmpty() && token == m_token) choose(files);
    });
    connect(m_stream, &StreamServer::torrentRequestError, this, [this](const QString &token, const QString &message) {
        if (m_token.isEmpty() || token != m_token) return;
        qWarning() << "BookStream:" << message;
        m_retry.start();      // until the patience runs out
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

QString BookStream::localBook(const QString &edition, const QString &title) const
{
    const auto name = nameOf(edition.toLower(), title);
    if (name.isEmpty()) return {};
    for (const auto &file : QDir(m_root).entryInfoList({name + QStringLiteral(".*")}, QDir::Files))
        if (BookFormat::supported(file.suffix())) return file.absoluteFilePath();
    return {};
}

bool BookStream::owns(const QString &edition, const QString &path) const
{
    const QFileInfo file(path);
    return !edition.isEmpty() && file.completeBaseName().section(QLatin1Char('-'), 0, 0) == edition.toLower()
        && QDir::cleanPath(file.absolutePath()) == QDir::cleanPath(QFileInfo(m_root).absoluteFilePath());
}

void BookStream::open(const QString &edition, const QString &format, const QString &title, const QString &author)
{
    const auto id = edition.trimmed().toLower();
    if (id == m_edition && title == m_title) return;
    stop();
    m_edition = id;
    const auto here = localBook(id, title);
    if (!here.isEmpty()) {
        QFile file(here);      // dated by its last reading
        if (file.open(QIODevice::ReadWrite)) file.setFileTime(QDateTime::currentDateTime(), QFileDevice::FileModificationTime);
        QMetaObject::invokeMethod(this, [this, here, run = m_run] {
            if (run != m_run) return;
            const auto done = std::exchange(m_edition, {});
            emit finished(done, here);
        }, Qt::QueuedConnection);
        return;
    }
    m_format = format.trimmed().toLower();
    m_title = title;
    m_author = author;
    m_patience.start();
    if (nameOf(id, title).isEmpty()) {
        QMetaObject::invokeMethod(this, [this, run = m_run] { if (run == m_run) fail(tr("This edition has no address.")); }, Qt::QueuedConnection);
        return;
    }
    if (torrent()) { ask(); return; }
    if (BookDownloader::source().pages) askPages(BookDownloader::source().pages(id));
    // A caller hears of a failure after it asked, never while asking.
    if (m_pages.isEmpty())
        QMetaObject::invokeMethod(this, [this, run = m_run] { if (run == m_run) nextLink(); }, Qt::QueuedConnection);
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
    reply->deleteLater();
}

void BookStream::drop()
{
    forget(std::exchange(m_reply, nullptr));
    if (m_file.isOpen()) m_file.close();
    if (!m_file.fileName().isEmpty()) m_file.remove();
}

void BookStream::stop()
{
    ++m_run;
    m_retry.stop();
    m_patience.stop();
    drop();
    if (!m_token.isEmpty()) m_stream->cancelRequest(std::exchange(m_token, {}));
    m_edition.clear();
    for (auto *page : std::exchange(m_pages, {})) forget(page);
    m_links.clear();
    m_index = -1;
}

void BookStream::fail(const QString &reason)
{
    const auto edition = m_edition;
    qWarning() << "BookStream:" << edition << reason;
    stop();
    emit failed(edition, reason);
}

void BookStream::missed(const QString &reason)
{
    qWarning() << "BookStream:" << m_edition << reason;
    drop();
    if (torrent()) m_retry.start();
    else nextLink();
}

void BookStream::ask()
{
    m_token = QStringLiteral("book-%1").arg(m_run);
    m_stream->requestMagnetManifest(m_token, m_edition, BookTorrentMagnet::buildMagnet(m_edition));
}

void BookStream::choose(const QVariantList &manifest)
{
    if (m_reply) return;
    QList<ManifestFile> files;
    for (int i = 0; i < manifest.size(); ++i) {
        const auto row = manifest[i].toMap();
        files.append({i, row.value(QStringLiteral("path")).toString(), row.value(QStringLiteral("length")).toLongLong()});
    }
    const auto picked = BookTorrentFilePicker::pick(m_title, m_author, files);
    if (picked.idx < 0) { fail(tr("This source has no book the reader can open.")); return; }
    m_index = picked.idx;
    m_format = picked.ext;
    fetch(QUrl(m_stream->streamUrl(m_edition, m_index)));
}

void BookStream::askPages(const QList<QUrl> &pages)
{
    // An address can take twenty seconds to answer while the next one takes one.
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
            else qWarning() << "BookStream:" << reply->url().host() << reply->errorString();
            if (!m_reply) nextLink();
        });
    }
}

void BookStream::nextLink()
{
    if (!m_links.isEmpty()) fetch(QUrl(m_links.takeFirst()));
    else if (m_pages.isEmpty()) fail(tr("LibGen could not hand over this edition. Try another one."));
}

void BookStream::fetch(const QUrl &url)
{
    if (!url.isValid() || url.isEmpty()) { missed(tr("no address")); return; }
    if (!BookFormat::supported(m_format)) { fail(tr("The reader on this device does not support this book format.")); return; }
    QDir().mkpath(m_root);
    m_file.setFileName(m_root + QLatin1Char('/') + QLatin1String(kPart));
    if (!m_file.open(QIODevice::WriteOnly | QIODevice::Truncate)) { fail(tr("There is no room to open this book.")); return; }
    QNetworkRequest request(url);
    request.setTransferTimeout(torrent() ? 45000 : 20000);
    request.setRawHeader("User-Agent", BookDownloader::userAgent());
    request.setRawHeader("Accept-Encoding", "identity");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         torrent() ? QNetworkRequest::ManualRedirectPolicy : QNetworkRequest::NoLessSafeRedirectPolicy);
    auto *reply = m_reply = m_net->get(request);
    reply->setReadBufferSize(1024 * 1024);
    m_told.invalidate();
    connect(reply, &QNetworkReply::readyRead, this, [this, reply] {
        const auto bytes = reply->readAll();
        if (m_file.write(bytes) != bytes.size()) { fail(tr("There is no room to open this book.")); return; }
        m_patience.start();
        if (m_told.isValid() && m_told.elapsed() < 150) return;
        m_told.start();
        emit progress(m_edition, double(m_file.pos()), reply->header(QNetworkRequest::ContentLengthHeader).toDouble());
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const auto rest = reply->readAll();
        const auto length = reply->header(QNetworkRequest::ContentLengthHeader);
        const bool whole = reply->error() == QNetworkReply::NoError && m_file.write(rest) == rest.size()
            && m_file.flush() && m_file.size() > 0 && (!length.isValid() || length.toLongLong() == m_file.size());
        const auto why = reply->errorString();
        m_reply = nullptr;
        reply->deleteLater();
        if (whole) landed();
        else missed(why);
    });
}

void BookStream::landed()
{
    m_file.close();
    bool good = BookFormat::validatePayload(m_file.fileName(), m_format);
    if (good && !torrent()) {      // a LibGen edition is named by its own sum
        QCryptographicHash sum(QCryptographicHash::Md5);
        good = m_file.open(QIODevice::ReadOnly) && sum.addData(&m_file) && sum.result().toHex() == m_edition.toLatin1();
        m_file.close();
    }
    if (!good) {
        // A torrent's pieces are checked as they arrive: the same file would come again.
        if (torrent()) fail(tr("This file is not a book the reader can open."));
        else missed(tr("not the book it says it is"));
        return;
    }
    const QString path = QFileInfo(m_root).absoluteFilePath() + QLatin1Char('/')
        + nameOf(m_edition, m_title) + QLatin1Char('.') + m_format;
    QFile::remove(path);
    if (!m_file.rename(path)) { fail(tr("There is no room to open this book.")); return; }
    m_file.setFileName({});        // it is the reader's now
    const auto edition = m_edition;
    stop();
    prune();
    emit finished(edition, path);
}

void BookStream::prune() const
{
    int books = 0;
    qint64 bytes = 0;
    for (const auto &file : QDir(m_root).entryInfoList(QDir::Files, QDir::Time)) {
        bytes += file.size();
        // The newest always stays. One that is being read can't be removed, and goes another time.
        if (books++ && (books > kKeptBooks || bytes > kKeptBytes)) QFile::remove(file.absoluteFilePath());
    }
}
