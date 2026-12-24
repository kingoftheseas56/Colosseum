#include "engine/MangaVolumeStream.h"

#include "engine/CbzArchive.h"
#include "player/streamserver.h"
#include "torrent/BookTorrentMagnet.h"
#include "torrent/MangaVolumeFilePicker.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QIODevice>
#include <QJsonArray>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QUrl>
#include <QtEndian>

namespace MangaTankoban {
namespace {

constexpr int kAhead = 24;                    // pages fetched past the reader: a few minutes of Cinematic
constexpr int kAtOnce = 3;
constexpr int kKeptVolumes = 2;
constexpr int kPatienceMs = 90000;            // nothing to show by then: this torrent is too slow to stream
constexpr int kSilenceMs = 45000;
constexpr int kMisses = 4;
constexpr qint64 kTail = 22 + 65535;          // a zip's end record and its longest comment
constexpr qint64 kHeader = 30 + 1024;         // a page's own header, name and extras
constexpr qint64 kLongestList = 16 * 1024 * 1024;

// The parts of an archive that are here, at their own places in it. The rest reads as zeros: the zip
// reader looks at whole blocks, and a page made of them would not pass its checksum.
class Parts : public QIODevice {
public:
    Parts(qint64 size, QList<QPair<qint64, QByteArray>> parts) : m_size(size), m_parts(std::move(parts))
    { open(ReadOnly | Unbuffered); }
    qint64 size() const override { return m_size; }
protected:
    qint64 readData(char *to, qint64 wanted) override
    {
        const qint64 at = pos(), all = qMin(wanted, m_size - at);
        if (all <= 0) return -1;
        memset(to, 0, size_t(all));
        for (const auto &[from, bytes] : m_parts) {
            const qint64 begin = qMax(at, from), end = qMin(at + all, from + bytes.size());
            if (begin < end) memcpy(to + (begin - at), bytes.constData() + (begin - from), size_t(end - begin));
        }
        return all;
    }
    qint64 writeData(const char *, qint64) override { return -1; }
private:
    qint64 m_size;
    QList<QPair<qint64, QByteArray>> m_parts;
};

} // namespace

MangaVolumeStream::MangaVolumeStream(StreamServer *stream, const QString &root, QObject *parent)
    : QObject(parent), m_stream(stream), m_root(root)
{
    m_worker.setMaxThreadCount(1);
    m_retry.setSingleShot(true);
    m_retry.setInterval(1000);
    m_patience.setSingleShot(true);
    m_patience.setInterval(kPatienceMs);
    connect(&m_retry, &QTimer::timeout, this, [this] {
        if (m_file < 0 || m_stream->streamUrl(m_hash, m_file).isEmpty()) ask();
        else if (m_pages.isEmpty()) readList(qMax<qint64>(0, m_size - kTail));
        else next();
    });
    connect(&m_patience, &QTimer::timeout, this, [this] { fail(tr("This source is too slow to stream.")); });
    connect(m_stream, &StreamServer::torrentManifestReady, this,
            [this](const QString &token, const QString &, const QVariantList &files) {
        if (token == m_token && !m_token.isEmpty()) choose(files);
    });
    connect(m_stream, &StreamServer::torrentRequestError, this, [this](const QString &token, const QString &message) {
        if (token != m_token || m_token.isEmpty()) return;
        qWarning() << "MangaVolumeStream:" << message;
        m_retry.start();      // until the patience runs out
    });
}

MangaVolumeStream::~MangaVolumeStream()
{
    stop();
    m_worker.waitForDone();
}

QString MangaVolumeStream::folder(const QString &volumeId) const
{
    return m_root + '/' + QString::fromLatin1(QCryptographicHash::hash(volumeId.toUtf8(), QCryptographicHash::Sha1).toHex());
}

QString MangaVolumeStream::source(const QString &volumeId) const
{
    QFile file(folder(volumeId) + QStringLiteral("/source"));
    return file.open(QIODevice::ReadOnly) ? QString::fromLatin1(file.read(40)) : QString();
}

void MangaVolumeStream::open(const QString &volumeId, const QString &number, const QString &infoHash, const QString &release)
{
    const QString hash = infoHash.toLower();
    const bool same = hash == m_hash && !m_files.isEmpty();
    const QVariantList files = same ? m_files : QVariantList{};
    const QString title = release.isEmpty() && same ? m_release : release;
    stop();
    m_volume = volumeId;
    m_number = number;
    m_hash = hash;
    m_release = title;
    m_focus = 0;
    m_patience.start();
    if (same && m_stream->ready()) QMetaObject::invokeMethod(this, [this, files, run = m_run] { if (run == m_run) choose(files); }, Qt::QueuedConnection);
    else ask();
}

void MangaVolumeStream::close(const QString &volumeId)
{
    if (volumeId == m_volume) stop();
}

void MangaVolumeStream::stop()
{
    ++m_run;
    m_retry.stop();
    m_patience.stop();
    if (!m_token.isEmpty()) m_stream->cancelRequest(std::exchange(m_token, {}));
    auto replies = m_coming.values();
    if (m_listing) replies.append(m_listing);
    m_coming.clear();
    m_listing = nullptr;
    for (QNetworkReply *reply : replies) { reply->disconnect(this); reply->abort(); reply->deleteLater(); }
    m_unpacking.clear();
    m_volume.clear();
    m_file = -1;
    m_pages.clear();
    m_list.clear();
}

void MangaVolumeStream::fail(const QString &reason)
{
    const QString volume = m_volume;
    qWarning() << "MangaVolumeStream:" << volume << reason;
    stop();
    emit failed(volume, reason);
}

void MangaVolumeStream::ask()
{
    m_token = QStringLiteral("volume-%1").arg(m_run);
    m_stream->requestMagnetManifest(m_token, m_hash, BookTorrentMagnet::buildMagnet(m_hash));
}

QString MangaVolumeStream::pick(const QString &number, int *index, qint64 *size) const
{
    QJsonArray rows;
    for (const QVariant &f : m_files) {
        const QVariantMap file = f.toMap();
        rows.append(QJsonObject{{"index", rows.size()}, {"name", file.value("path").toString()}, {"size", file.value("length").toDouble()}});
    }
    const auto found = MangaVolumeFilePicker::pick(number, rows, m_release);
    if (found.failure != MangaVolumeFilePicker::PickFailure::None || found.index < 0)
        return tr("This source does not say which file is the volume.");
    const QString kind = QFileInfo(found.path).suffix().toLower();
    if (kind != QLatin1String("cbz") && kind != QLatin1String("zip"))
        return tr("This kind of file has to be downloaded whole.");
    if (index) *index = found.index;
    if (size) *size = found.size;
    return {};
}

bool MangaVolumeStream::holds(const QString &number) const
{
    return !m_files.isEmpty() && pick(number, nullptr, nullptr).isEmpty();
}

void MangaVolumeStream::choose(const QVariantList &files)
{
    m_files = files;
    const bool reading = !m_pages.isEmpty();       // the engine was restarted under us
    const QString why = pick(m_number, &m_file, &m_size);
    if (!why.isEmpty()) { fail(why); return; }
    if (reading) next();
    else readList(qMax<qint64>(0, m_size - kTail));
}

QNetworkReply *MangaVolumeStream::fetch(qint64 from, qint64 length)
{
    QNetworkRequest request{QUrl(m_stream->streamUrl(m_hash, m_file))};
    request.setRawHeader("Range", "bytes=" + QByteArray::number(from) + '-' + QByteArray::number(from + length - 1));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setTransferTimeout(kSilenceMs);
    return m_net.get(request);
}

void MangaVolumeStream::readList(qint64 from)
{
    if (m_listing || m_size <= 0) return;
    auto *reply = m_listing = fetch(from, m_size - from);
    connect(reply, &QNetworkReply::finished, this, [this, reply, from] {
        m_listing = nullptr;
        reply->deleteLater();
        const QByteArray bytes = reply->readAll();
        if (reply->error() != QNetworkReply::NoError || bytes.size() != m_size - from) {
            qWarning() << "MangaVolumeStream: list" << reply->error() << bytes.size() << m_size - from;
            if (reply->error() == QNetworkReply::ConnectionRefusedError) m_file = -1;   // ask again; that restarts it
            m_retry.start();
            return;
        }
        const qsizetype end = bytes.lastIndexOf(QByteArray("PK\x05\x06", 4));
        const qint64 begin = end < 0 || end + 22 > bytes.size() ? -1 : qFromLittleEndian<quint32>(bytes.constData() + end + 16);
        if (begin < 0 || begin >= m_size || m_size - begin > kLongestList) {
            fail(tr("This volume's page list can't be read."));
            return;
        }
        if (begin < from) { readList(begin); return; }
        m_listAt = begin;
        m_list = bytes.mid(begin - from);

        Parts parts(m_size, {{m_listAt, m_list}});
        const auto entries = CbzArchive::imageEntries(parts);
        QSet<QString> names;
        QList<Page> pages;
        const QDir home(folder(m_volume));
        for (const CbzPageEntry &entry : entries) {
            const qint64 at = qint64(entry.offset);
            if (!entry.readable || at >= m_listAt || names.contains(entry.name.toLower())) { pages.clear(); break; }
            names.insert(entry.name.toLower());
            Page page{entry.name, home.filePath(QStringLiteral("page_%1.%2").arg(pages.size(), 4, 10, QLatin1Char('0'))
                                                    .arg(QFileInfo(entry.name).suffix().toLower())),
                      at, qMin(kHeader + qint64(entry.compressedBytes), m_listAt - at)};
            page.here = source(m_volume) == m_hash && QFileInfo(page.file).size() == qint64(entry.uncompressedBytes);
            pages.append(page);
        }
        if (pages.isEmpty()) { fail(tr("This volume's pages can't be read one by one.")); return; }
        QDir().mkpath(home.path());
        if (source(m_volume) != m_hash)
            for (const QString &old : home.entryList({QStringLiteral("page_*")}, QDir::Files)) QFile::remove(home.filePath(old));
        QSaveFile name(home.filePath(QStringLiteral("source")));   // written each time: it also dates the folder
        if (name.open(QIODevice::WriteOnly)) { name.write(m_hash.toLatin1()); name.commit(); }
        // Older volumes keep only the name of their torrent.
        const QFileInfoList kept = QDir(m_root).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Time);
        int older = 0;
        for (const QFileInfo &one : kept) {
            if (one.absoluteFilePath() == QFileInfo(home.path()).absoluteFilePath() || ++older < kKeptVolumes) continue;
            QDir dir(one.absoluteFilePath());
            for (const QString &page : dir.entryList({QStringLiteral("page_*")}, QDir::Files)) dir.remove(page);
        }
        m_pages = pages;
        emit listed(m_volume);
        next();
    });
}

void MangaVolumeStream::setFocus(int page)
{
    if (page == m_focus || page < 0) return;
    // A jump lets go of what is no longer next, so the page asked for has the line to itself.
    const bool jumped = page < m_focus || page > m_focus + 2;
    m_focus = page;
    if (jumped) {
        const auto pages = m_coming.keys();
        for (int coming : pages) if (coming < page || coming > page + kAtOnce) {
            auto *reply = m_coming.take(coming);
            reply->disconnect(this);
            reply->abort();
            reply->deleteLater();
        }
    }
    next();
}

void MangaVolumeStream::next()
{
    if (m_pages.isEmpty() || m_file < 0) return;
    // From the reader on; the page before it too, since its spread may begin there.
    for (int i = qMax(0, m_focus - 1); i < m_pages.size() && i <= m_focus + kAhead && m_coming.size() < kAtOnce; ++i) {
        if (m_pages[i].here || m_coming.contains(i) || m_unpacking.contains(i)) continue;
        auto *reply = fetch(m_pages[i].begin, m_pages[i].length);
        m_coming.insert(i, reply);
        connect(reply, &QNetworkReply::finished, this, [this, reply, i] {
            m_coming.remove(i);
            reply->deleteLater();
            const QByteArray bytes = reply->readAll();
            if (reply->error() == QNetworkReply::NoError && bytes.size() == m_pages[i].length) {
                unpack(i, bytes);
                next();
                return;
            }
            if (reply->error() == QNetworkReply::ConnectionRefusedError) m_file = -1;
            m_retry.start();
        });
    }
}

void MangaVolumeStream::unpack(int index, const QByteArray &bytes)
{
    m_unpacking.insert(index);
    m_worker.start([this, index, run = m_run, page = m_pages[index], bytes, list = m_list, listAt = m_listAt, size = m_size] {
        Parts parts(size, {{page.begin, bytes}, {listAt, list}});
        const QByteArray picture = CbzArchive::readEntry(parts, page.entry);   // checks it against the archive's own sum
        QSaveFile file(page.file);
        const bool good = !picture.isEmpty() && file.open(QIODevice::WriteOnly)
            && file.write(picture) == picture.size() && file.commit();
        QMetaObject::invokeMethod(this, [this, index, run, good] {
            if (run != m_run) return;
            m_unpacking.remove(index);
            Page &page = m_pages[index];
            // A page that never comes out whole is passed on as it is: one bad picture must not end the book.
            if (!good && ++page.misses < kMisses) { m_retry.start(); return; }
            page.here = true;
            m_patience.stop();
            emit arrived(m_volume, index);
            next();
        }, Qt::QueuedConnection);
    });
}

QVariantList MangaVolumeStream::localPages(const QString &volumeId) const
{
    QVariantList out;
    if (volumeId != m_volume) return out;
    for (int i = 0; i < m_pages.size(); ++i)
        out.append(QVariantMap{{"index", i}, {"url", QUrl::fromLocalFile(m_pages[i].file).toString()}, {"pending", !m_pages[i].here}});
    return out;
}

} // namespace MangaTankoban
