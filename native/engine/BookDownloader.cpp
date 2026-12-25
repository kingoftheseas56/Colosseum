#include "ParallelHttpReply.h"
#include "BookDownloader.h"
#include "DownloadOrder.h"
#include "BookFormat.h"
#define MINIZ_NO_ZLIB_COMPATIBLE_NAMES
#include "../third_party/miniz/miniz.h"
#include "DownloadFileOps.h"
#include "DownloadMediaPaths.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimer>
#include <QUrl>
#include <QXmlStreamReader>
#include <QtEndian>
#include <array>

namespace {

BookDownloader::Source& librarySource()
{
    static BookDownloader::Source source;
    return source;
}

// Match LibGen's UA — some CDNs (cdn2.booksdl.lc) flag bare Qt / curl defaults.
constexpr const char* kUserAgent =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

constexpr qint64 kDiskSpaceSafetyBytes = 50LL * 1024 * 1024;
constexpr int    kProgressThrottleMs    = 500;
constexpr qint64 kProgressThrottleBytes = 512LL * 1024;
constexpr int    kRequestTimeoutMs     = 30000;
constexpr int    kMaxAttempts           = 3;       // per URL, 2/4/8s backoff

int attemptDelayMs(int attempt)
{
    switch (attempt) {
    case 0:  return 0;       // first try immediate
    case 1:  return 2000;
    case 2:  return 4000;
    default: return 8000;
    }
}

std::chrono::milliseconds requestTimeout(const QNetworkAccessManager* nam)
{
    const auto configured = nam->transferTimeoutAsDuration();
    return configured.count() > 0 ? configured : std::chrono::milliseconds(kRequestTimeoutMs);
}

QString networkFailure(const QString& stage, QNetworkReply* reply)
{
    if (reply->property("bookResolverDeadline").toBool()
        || reply->error() == QNetworkReply::TimeoutError)
        return stage + QStringLiteral(" request timed out. Please try again.");
    // Qt's errorString may contain the signed URL. Keep diagnostics to codes.
    return QStringLiteral("%1 request failed (network error %2, HTTP status %3).")
        .arg(stage).arg(int(reply->error()))
        .arg(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt());
}

QString sanitizeFilename(const QString& raw)
{
    static const QRegularExpression kBadCharRe(
        QStringLiteral("[<>:\"/\\\\|?*\\x00-\\x1f]"));
    QString s = raw;
    s.replace(kBadCharRe, QStringLiteral("_"));
    s = s.trimmed();
    while (s.endsWith(QChar('.')) || s.endsWith(QChar(' '))) s.chop(1);
    if (s.isEmpty()) s = QStringLiteral("download");
    if (s.size() > 200) {
        const QString suffix = QFileInfo(s).suffix();
        const QString ext = suffix.isEmpty() ? QString() : QStringLiteral(".") + suffix;
        const int keep = qMax(1, 200 - ext.size());
        s = s.left(keep).trimmed();
        while (s.endsWith(QChar('.')) || s.endsWith(QChar(' '))) s.chop(1);
        s += ext;
    }
    return s;
}

QString filenameFromContentDisposition(const QString& cd)
{
    if (cd.isEmpty()) return {};
    static const QRegularExpression kFilenameStarRe(
        QStringLiteral(R"RX(filename\*\s*=\s*(?:UTF-8|utf-8)'[^']*'([^;]+))RX"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kFilenameRe(
        QStringLiteral(R"RX(filename\s*=\s*"([^"]+)")RX"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kFilenameBareRe(
        QStringLiteral(R"RX(filename\s*=\s*([^;]+))RX"),
        QRegularExpression::CaseInsensitiveOption);
    auto m = kFilenameStarRe.match(cd);
    if (m.hasMatch()) return QUrl::fromPercentEncoding(m.captured(1).toLatin1()).trimmed();
    m = kFilenameRe.match(cd);
    if (m.hasMatch()) return m.captured(1).trimmed();
    m = kFilenameBareRe.match(cd);
    if (m.hasMatch()) return m.captured(1).trimmed();
    return {};
}

bool hasReadableSpineItem(mz_zip_archive& zip, const QByteArray& packagePath, const QByteArray& packageXml)
{
    QXmlStreamReader opf(packageXml);
    if (!opf.readNextStartElement() || opf.name() != QLatin1String("package"))
        return false;

    QHash<QString, QString> manifest;
    QStringList spine;
    while (opf.readNextStartElement()) {
        const bool isManifest = opf.name() == QLatin1String("manifest");
        if (!isManifest && opf.name() != QLatin1String("spine")) {
            opf.skipCurrentElement();
            continue;
        }
        while (opf.readNextStartElement()) {
            const auto attributes = opf.attributes();
            if (isManifest && opf.name() == QLatin1String("item")) {
                const QString id = attributes.value(QLatin1String("id")).toString();
                if (!id.isEmpty() && !manifest.contains(id))
                    manifest.insert(id, attributes.value(QLatin1String("href")).toString());
            } else if (!isManifest && opf.name() == QLatin1String("itemref")) {
                spine.append(attributes.value(QLatin1String("idref")).toString());
            }
            opf.skipCurrentElement();
        }
    }
    while (!opf.atEnd()) opf.readNext();
    if (opf.hasError())
        return false;

    const auto base = QUrl::fromLocalFile(QStringLiteral("/") + QString::fromUtf8(packagePath));
    constexpr mz_uint64 maxCheckedSection = 64 * 1024 * 1024;
    bool checkedSection = false;
    for (const QString& id : spine) {
        const QUrl href(manifest.value(id));
        if (!href.isValid() || !href.isRelative() || !href.authority().isEmpty() || href.path().isEmpty())
            return false;
        const QByteArray member = base.resolved(href).path(QUrl::FullyDecoded).mid(1).toUtf8();
        if (member.isEmpty() || member.contains('\0'))
            return false;
        const int index = mz_zip_reader_locate_file(&zip, member.constData(), nullptr, MZ_ZIP_FLAG_CASE_SENSITIVE);
        mz_zip_archive_file_stat entry{};
        if (index < 0 || !mz_zip_reader_file_stat(&zip, mz_uint(index), &entry)
            || entry.m_is_directory || !entry.m_is_supported || entry.m_uncomp_size == 0)
            return false;

        // Every spine item must exist. Stream one section through the CRC
        // checker without inflating unrelated media or buffering the section.
        if (!checkedSection && entry.m_uncomp_size <= maxCheckedSection) {
            if (!mz_zip_validate_file(&zip, mz_uint(index), 0))
                return false;
            checkedSection = true;
        }
    }
    return checkedSection;
}

QString packageText(const QByteArray& packageXml, QLatin1String name)
{
    QXmlStreamReader opf(packageXml);
    while (!opf.atEnd())
        if (opf.readNext() == QXmlStreamReader::StartElement && opf.name() == name)
            return opf.readElementText(QXmlStreamReader::IncludeChildElements).simplified();
    return {};
}

bool validEpub(QFile& file, BookFormat::EpubLabel* label = nullptr)
{
    mz_zip_archive zip{};
    zip.m_pIO_opaque = &file;
    zip.m_pRead = [](void* opaque, mz_uint64 offset, void* data, size_t size) -> size_t {
        auto& source = *static_cast<QFile*>(opaque);
        if (offset > mz_uint64(source.size()) || size > mz_uint64(source.size()) - offset
            || !source.seek(qint64(offset)))
            return 0;
        const qint64 count = source.read(static_cast<char*>(data), qint64(size));
        return count > 0 ? size_t(count) : 0;
    };
    if (!mz_zip_reader_init(&zip, mz_uint64(file.size()), 0))
        return false;

    const auto metadata = [&zip](const char* name, mz_uint64 limit) -> QByteArray {
        const int index = mz_zip_reader_locate_file(&zip, name, nullptr, MZ_ZIP_FLAG_CASE_SENSITIVE);
        mz_zip_archive_file_stat entry{};
        if (index < 0 || !mz_zip_reader_file_stat(&zip, mz_uint(index), &entry)
            || entry.m_uncomp_size == 0 || entry.m_uncomp_size > limit)
            return {};
        QByteArray bytes(qsizetype(entry.m_uncomp_size), Qt::Uninitialized);
        return mz_zip_reader_extract_to_mem(&zip, mz_uint(index), bytes.data(), size_t(bytes.size()), 0)
            ? bytes : QByteArray();
    };
    bool valid = false;
    if (mz_zip_validate_archive(&zip, MZ_ZIP_FLAG_VALIDATE_HEADERS_ONLY)
        && metadata("mimetype", 20) == "application/epub+zip") {
        QXmlStreamReader container(metadata("META-INF/container.xml", 64 * 1024));
        bool checkedPackage = false;
        while (!container.atEnd()) {
            container.readNext();
            if (!checkedPackage && container.isStartElement() && container.name() == QLatin1String("rootfile")
                && container.namespaceUri() == QLatin1String("urn:oasis:names:tc:opendocument:xmlns:container")
                && container.attributes().value(QLatin1String("media-type")) == QLatin1String("application/oebps-package+xml")) {
                checkedPackage = true;
                const QByteArray package = container.attributes().value(QLatin1String("full-path")).toUtf8();
                const QByteArray packageXml = metadata(package.constData(), 8 * 1024 * 1024);
                valid = hasReadableSpineItem(zip, package, packageXml);
                if (label)
                    *label = {packageText(packageXml, QLatin1String("title")), packageText(packageXml, QLatin1String("language"))};
            }
        }
        valid = valid && !container.hasError();
    }
    mz_zip_reader_end(&zip);
    return valid;
}

bool validPdf(QFile& file)
{
    if (!file.read(8).startsWith("%PDF-") || !file.seek(qMax<qint64>(0, file.size() - 4096)))
        return false;
    const QByteArray tail = file.readAll().trimmed();
    if (!tail.endsWith("%%EOF"))
        return false;
    const qsizetype marker = tail.lastIndexOf("startxref");
    if (marker < 0)
        return false;
    bool ok = false;
    const qint64 offset = tail.mid(marker + 9, tail.size() - marker - 14).trimmed().toLongLong(&ok);
    if (!ok || offset <= 0 || offset >= file.size() || !file.seek(offset))
        return false;
    const QByteArray xref = file.read(128).trimmed();
    static const QRegularExpression objectHeader(QStringLiteral(R"(^\d+\s+\d+\s+obj\b)"));
    return xref.startsWith("xref") || objectHeader.match(QString::fromLatin1(xref)).hasMatch();
}

bool validMobi(QFile& file)
{
    const QByteArray header = file.read(78);
    if (header.size() != 78 || header.mid(60, 8) != "BOOKMOBI")
        return false;
    const auto records = qFromBigEndian<quint16>(header.constData() + 76);
    if (records < 2)
        return false;
    const QByteArray table = file.read(qint64(records) * 8);
    if (table.size() != qsizetype(records) * 8)
        return false;
    quint32 previous = 0;
    for (quint16 i = 0; i < records; ++i) {
        const auto offset = qFromBigEndian<quint32>(table.constData() + i * 8);
        if (offset < 78u + unsigned(records) * 8u || offset <= previous || offset >= quint64(file.size()))
            return false;
        previous = offset;
    }
    const auto first = qFromBigEndian<quint32>(table.constData());
    const auto second = qFromBigEndian<quint32>(table.constData() + 8);
    return second - first >= 24 && file.seek(qint64(first) + 16) && file.read(4) == "MOBI";
}

} // namespace

bool BookFormat::validatePayload(const QString& path, const QString& extension)
{
    const auto ext = extension.toLower();
    if (!supported(ext))
        return false;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly) || file.size() <= 0)
        return false;
    if (ext == QLatin1String("epub"))
        return file.peek(4) == QByteArray("PK\x03\x04", 4) && validEpub(file);
    if (ext == QLatin1String("pdf"))
        return validPdf(file);
    if (ext == QLatin1String("mobi") || ext == QLatin1String("azw3"))
        return validMobi(file);

    QXmlStreamReader fb2(&file);
    if (!fb2.readNextStartElement() || fb2.name() != QLatin1String("FictionBook"))
        return false;
    bool hasBody = false;
    while (!fb2.atEnd()) {
        fb2.readNext();
        if (fb2.isStartElement() && fb2.name() == QLatin1String("body"))
            hasBody = true;
    }
    return hasBody && !fb2.hasError();
}

BookFormat::EpubLabel BookFormat::epubLabel(const QString& path)
{
    QFile file(path);
    EpubLabel label;
    if (path.endsWith(QLatin1String(".epub"), Qt::CaseInsensitive) && file.open(QIODevice::ReadOnly))
        validEpub(file, &label);
    return label;
}

BookDownloader::BookDownloader(QNetworkAccessManager* nam, QObject* parent)
    : QObject(parent), m_nam(nam)
{
    loadIndex();
}

BookDownloader::~BookDownloader()
{
    const auto resolvingReplies = m_resolving.keys();
    m_resolving.clear();
    for (QNetworkReply* reply : resolvingReplies) {
        reply->disconnect(this);
        reply->abort();
        reply->deleteLater();
    }
    if (m_active) {
        closeAndDeletePart(*m_active);
        delete m_active;
        m_active = nullptr;
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// disk + index
// ─────────────────────────────────────────────────────────────────────────────

QString BookDownloader::baseDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
           + QStringLiteral("/books");
}

void BookDownloader::loadIndex()
{
    QFile f(baseDir() + QStringLiteral("/index.json"));
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    bool repaired = false;
    for (auto it = root.begin(); it != root.end(); ++it) {
        const QJsonObject o = it.value().toObject();
        Entry e;
        e.path    = DownloadMediaPaths::resolved(o.value(QStringLiteral("path")).toString());
        e.title   = o.value(QStringLiteral("title")).toString();
        e.author  = o.value(QStringLiteral("author")).toString();
        e.coverUrl = o.value(QStringLiteral("coverUrl")).toString();
        e.bytes   = static_cast<qint64>(o.value(QStringLiteral("bytes")).toDouble());
        e.addedAt = static_cast<qint64>(o.value(QStringLiteral("addedAt")).toDouble());
        if (e.path.isEmpty()) continue;
        // Self-heal (repair-then-prune): the stored path is ABSOLUTE and breaks when the
        // app-data dir moves — e.g. the org-name migration Roaming/Colosseum ->
        // Roaming/Brotherhood/Colosseum left every recorded path pointing at the vanished
        // old tree, so the whole library read as "not downloaded" and the reader hit
        // "can't find". If the recorded file is gone but a same-named file lives under the
        // CURRENT books dir, re-root onto it before pruning; only drop a truly-missing file.
        if (!QFileInfo::exists(e.path) && !DownloadMediaPaths::waitingForDrive(e.path)) {
            const QString rerooted = baseDir() + QStringLiteral("/") + QFileInfo(e.path).fileName();
            if (rerooted != e.path && QFileInfo::exists(rerooted)) { e.path = rerooted; repaired = true; }
            else continue;
        }
        m_index.insert(it.key(), e);
    }
    if (repaired) saveIndex();   // persist the re-rooted paths so the heal happens once
}

bool BookDownloader::saveIndex() const
{
    QDir().mkpath(baseDir());
    QJsonObject root;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        QJsonObject o;
        o[QStringLiteral("path")]    = it.value().path;
        o[QStringLiteral("title")]   = it.value().title;
        o[QStringLiteral("author")]  = it.value().author;
        if (!it.value().coverUrl.isEmpty()) o[QStringLiteral("coverUrl")] = it.value().coverUrl;
        o[QStringLiteral("bytes")]   = static_cast<double>(it.value().bytes);
        o[QStringLiteral("addedAt")] = static_cast<double>(it.value().addedAt);
        root[it.key()] = o;
    }
    QSaveFile f(baseDir() + QStringLiteral("/index.json"));
    const QByteArray bytes = QJsonDocument(root).toJson(QJsonDocument::Compact);
    return f.open(QIODevice::WriteOnly) && f.write(bytes) == bytes.size() && f.commit();
}

bool BookDownloader::writeEntry(const InFlight& f)
{
    Entry e;
    e.path    = f.finalPath;
    e.title   = f.title;
    e.author  = m_pendingAuthor.take(f.md5);
    e.coverUrl = f.coverUrl;
    e.bytes   = f.receivedBytes;
    e.addedAt = QDateTime::currentMSecsSinceEpoch();
    const auto previous = m_index.value(f.md5);
    m_index.insert(f.md5, e);
    if (saveIndex())
        return true;
    if (previous.path.isEmpty()) m_index.remove(f.md5);
    else m_index.insert(f.md5, previous);
    return false;
}

// ─────────────────────────────────────────────────────────────────────────────
// QML entry points
// ─────────────────────────────────────────────────────────────────────────────

QString BookDownloader::localBook(const QString& md5) const
{
    auto it = m_index.constFind(md5.trimmed().toLower());
    if (it == m_index.constEnd()) return {};
    if (DownloadMediaPaths::waitingForDrive(it.value().path) || !QFileInfo::exists(it.value().path)) return {};
    return it.value().path;
}

bool BookDownloader::isDownloaded(const QString& md5) const
{
    return !localBook(md5).isEmpty();
}

bool BookDownloader::isActive(const QString& md5) const
{
    const QString m = md5.trimmed().toLower();
    if (m_active && m_active->md5 == m) return true;
    for (const InFlight& q : m_queue)
        if (q.md5 == m) return true;
    for (auto it = m_resolving.constBegin(); it != m_resolving.constEnd(); ++it)
        if (it.value().md5 == m) return true;
    return false;
}

QVariantMap BookDownloader::statusOf(const QString& md5) const
{
    const QString m = md5.trimmed().toLower();
    QVariantMap s;
    if (isDownloaded(m)) {
        s[QStringLiteral("state")]    = QStringLiteral("done");
        s[QStringLiteral("received")] = static_cast<double>(m_index.value(m).bytes);
        s[QStringLiteral("total")]    = static_cast<double>(m_index.value(m).bytes);
        return s;
    }
    if (m_active && m_active->md5 == m) {
        s[QStringLiteral("state")]    = QStringLiteral("downloading");
        s[QStringLiteral("received")] = static_cast<double>(m_active->receivedBytes);
        s[QStringLiteral("total")]    = static_cast<double>(m_active->expectedBytes);
        return s;
    }
    for (auto it = m_resolving.constBegin(); it != m_resolving.constEnd(); ++it) {
        if (it.value().md5 == m) { s[QStringLiteral("state")] = QStringLiteral("resolving"); return s; }
    }
    for (const InFlight& q : m_queue) {
        if (q.md5 == m) { s[QStringLiteral("state")] = QStringLiteral("queued"); return s; }
    }
    s[QStringLiteral("state")] = QStringLiteral("none");
    return s;
}

void BookDownloader::downloadBook(const QString& md5In, const QString& suggestedName,
                                  const QString& title, double expectedBytes,
                                  const QString& author)
{
    const QString md5 = md5In.trimmed().toLower();
    static const QRegularExpression digestPattern(QStringLiteral("^[0-9a-f]{32}$"));
    if (!digestPattern.match(md5).hasMatch()) {
        emit failed(md5, tr("This book does not have a valid download identifier."));
        return;
    }
    const QString name = suggestedName.isEmpty() ? (md5 + QStringLiteral(".epub")) : suggestedName;
    if (!BookFormat::supported(QFileInfo(name).suffix())) {
        emit failed(md5, tr("The reader on this device does not support this book format."));
        return;
    }

    // Idempotent: already on disk → just re-announce it.
    if (isDownloaded(md5)) { emit finished(md5, localBook(md5)); return; }
    // Already resolving / downloading / queued → no-op.
    if (isActive(md5)) return;
    if (DownloadMediaPaths::moving()) {
        emit failed(md5, tr("Downloads are moving. Try again when the move finishes."));
        return;
    }

    if (!author.isEmpty()) m_pendingAuthor.insert(md5, author);
    InFlight job;
    job.generation = ++m_nextGeneration;
    job.md5 = md5;
    job.title = title;
    if (m_coverLookup) job.coverUrl = m_coverLookup(title, author);
    job.suggestedName = name;
    job.expectedBytes = static_cast<qint64>(expectedBytes);
    TransferJournal::instance().remember("book:" + md5,
        {{"name", name}, {"title", title}, {"author", author}, {"bytes", expectedBytes}});
    m_queue.append(std::move(job));
    // Queued notifications use the existing signal; consumers read canonical state.
    if (m_active || !m_resolving.isEmpty() || m_queue.size() > 1) {
        QPointer<BookDownloader> guard(this);
        emit resolving(md5);
        if (!guard) return;
    }
    startQueuedDownload();
}

const BookDownloader::Source &BookDownloader::source() { return librarySource(); }
QByteArray BookDownloader::userAgent() { return kUserAgent; }

void BookDownloader::setSource(Source source)
{
    librarySource() = std::move(source);
}

void BookDownloader::startResolution(InFlight job)
{
    // The resolver and transfer share one slot: signed keys never age in the queue.
    const auto &source = librarySource();
    job.pages = source.pages ? source.pages(job.md5) : QList<QUrl>();
    if (job.pages.isEmpty() || !source.links) {
        const QString md5 = job.md5;
        qWarning() << "[BookDownloader] no LibGen site file for" << md5;
        QPointer<BookDownloader> guard(this);
        emit failed(md5, tr("LibGen is off or its Tankorent site file is missing. Turn on LibGen in Tankorent."));
        if (guard) startQueuedDownload();
        return;
    }
    const QString md5 = job.md5;
    requestPage(std::move(job));
    emit resolving(md5);
}

void BookDownloader::requestPage(InFlight job)
{
    QNetworkRequest req(job.pages.first());
    req.setTransferTimeout(requestTimeout(m_nam));
    req.setRawHeader("User-Agent", kUserAgent);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::SameOriginRedirectPolicy);

    QNetworkReply* reply = m_nam->get(req);
    m_resolving.insert(reply, std::move(job));
    // The app-owned NAM may destroy replies before this sibling service dies.
    connect(reply, &QObject::destroyed, this, [this, reply]() {
        m_resolving.remove(reply);
    });
    // Inactivity alone does not bound a resolver that continually trickles HTML.
    auto* deadline = new QTimer(reply);
    deadline->setSingleShot(true);
    connect(reply, &QNetworkReply::finished, deadline, &QTimer::stop);
    connect(deadline, &QTimer::timeout, reply, [reply]() {
        reply->setProperty("bookResolverDeadline", true);
        reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply]() { onResolveFinished(reply); });
    deadline->start(requestTimeout(m_nam));
}

void BookDownloader::onResolveFinished(QNetworkReply* reply)
{
    if (!reply) return;
    InFlight job = m_resolving.take(reply);
    const QNetworkReply::NetworkError err = reply->error();
    const QByteArray body = err == QNetworkReply::NoError ? reply->readAll() : QByteArray();
    const QUrl page = reply->url();
    const QString reason = networkFailure(QStringLiteral("Book link resolution"), reply);
    reply->deleteLater();

    if (job.md5.isEmpty()) return;  // cancelled or retired reply

    const auto &source = librarySource();
    const QStringList urls = err == QNetworkReply::NoError && source.links
        ? source.links(body, page) : QStringList();
    if (err != QNetworkReply::NoError || urls.isEmpty()) {
        const QString failure = err != QNetworkReply::NoError ? reason
            : QStringLiteral("LibGen's waiting page had no download links");
        qWarning() << "[BookDownloader] resolver:" << page.host() << failure;
        // One LibGen address down is not the book unavailable: try the next.
        job.pages.removeFirst();
        if (!job.pages.isEmpty()) {
            requestPage(std::move(job));
            return;
        }
        QPointer<BookDownloader> guard(this);
        emit failed(job.md5, failure);
        if (guard) startQueuedDownload();
        return;
    }
    qInfo() << "[BookDownloader] resolved" << urls.size() << "mirror URL(s) for" << job.md5 << "on" << page.host();
    startDownload(std::move(job), urls);
}

void BookDownloader::cancelDownload(const QString& md5In)
{
    const QString md5 = md5In.trimmed().toLower();
    // Resolving (ads.php in flight)
    for (auto it = m_resolving.begin(); it != m_resolving.end(); ++it) {
        if (it.value().md5 == md5) {
            QNetworkReply* r = it.key();
            m_resolving.erase(it);
            if (r) { r->disconnect(this); r->abort(); r->deleteLater(); }
            QPointer<BookDownloader> guard(this);
            emit removed(md5);
            if (guard) startQueuedDownload();
            return;
        }
    }
    // Active stream
    if (m_active && m_active->md5 == md5) {
        cancelAndCleanup(*m_active);
        return;
    }
    // Queued
    for (int i = 0; i < m_queue.size(); ++i) {
        if (m_queue[i].md5 == md5) {
            m_queue.removeAt(i);
            QTimer::singleShot(0, this, [this] { startQueuedDownload(); });
            emit removed(md5);
            return;
        }
    }
}

QVariantMap BookDownloader::removeIncompleteDownloads()
{
    if (m_active || !m_queue.isEmpty() || !m_resolving.isEmpty())
        return DownloadFileOps::toMap({false, QStringLiteral("Book downloads are still stopping.")});
    if (!m_index.isEmpty())
        return DownloadFileOps::toMap({false, QStringLiteral("Some downloaded books could not be deleted.")});
    return DownloadFileOps::toMap(DownloadFileOps::removeTree(baseDir()));
}

QVariantMap BookDownloader::dismissMissingBook(const QString &md5In, const QString &expectedPath, qint64 expectedAddedAt)
{
    const QString md5 = md5In.trimmed().toLower();
    auto it = m_index.find(md5);
    if (it == m_index.end())
        return DownloadFileOps::toMap({true, {}});
    const auto result = DownloadFileOps::checkMissingDismissal(it->path, expectedPath,
        it->addedAt, expectedAddedAt);
    if (!result.success)
        return DownloadFileOps::toMap(result);
    const Entry previous = it.value();
    m_index.erase(it);
    if (!saveIndex()) {
        m_index.insert(md5, previous);
        return DownloadFileOps::toMap({false, tr("The Downloads entry could not be saved.")});
    }
    emit removed(md5);
    return DownloadFileOps::toMap(result);
}

QVariantMap BookDownloader::deleteBook(const QString& md5In)
{
    const QString md5 = md5In.trimmed().toLower();
    auto it = m_index.find(md5);
    if (it == m_index.end())
        return DownloadFileOps::toMap({true, QString()});
    if (DownloadMediaPaths::moving() || DownloadMediaPaths::waitingForDrive(it.value().path))
        return DownloadFileOps::toMap({false, tr("The download location is unavailable.")});
    const auto result = DownloadFileOps::removeFile(it.value().path);
    if (!result.success) {
        qWarning() << "[downloads] delete failed" << md5 << result.message;
        return DownloadFileOps::toMap(result);
    }
    m_index.erase(it);
    saveIndex();
    emit removed(md5);
    return DownloadFileOps::toMap(result);
}

// ─────────────────────────────────────────────────────────────────────────────
// HTTP streaming download (ported from TB2 BookDownloader, HTTP path)
// ─────────────────────────────────────────────────────────────────────────────

void BookDownloader::startDownload(InFlight job, const QStringList& urls)
{
    job.urls = urls;
    job.suggestedName = sanitizeFilename(job.suggestedName);
    const QString md5 = job.md5;
    const quint64 generation = job.generation;
    m_active = new InFlight(std::move(job));
    QPointer<BookDownloader> guard(this);
    startAttempt(*m_active);
    // Publish the transition even before the first byte/progress notification.
    if (guard && m_active && m_active->generation == generation)
        emit resolving(md5);
}

void BookDownloader::startAttempt(InFlight& f)
{
    if (f.urlIdx >= f.urls.size()) {
        failAndCleanup(f, QStringLiteral("all mirror URLs exhausted"));
        return;
    }
    const QString url = f.urls.value(f.urlIdx);
    if (url.isEmpty()) { startNextUrlOrFail(f); return; }

    const int delay = attemptDelayMs(f.attempt);
    if (delay <= 0) {
        issueAttempt(f);
    } else {
        const quint64 generation = f.generation;
        QTimer::singleShot(delay, this, [this, generation]() {
            if (!m_active || m_active->generation != generation) return;
            issueAttempt(*m_active); // keep the attempt count after serving the delay
        });
    }
}

void BookDownloader::issueAttempt(InFlight& f)
{
    // Disk-space pre-check when LibGen gave us a usable size.
    if (f.expectedBytes > 0) {
        const QStorageInfo storage(DownloadMediaPaths::enabled() ? DownloadMediaPaths::root() : baseDir());
        if (storage.isValid() && storage.isReady()
            && storage.bytesAvailable() < qMax<qint64>(0, f.expectedBytes - (f.file ? f.receivedBytes : 0)) + kDiskSpaceSafetyBytes) {
            failAndCleanup(f, QStringLiteral("insufficient disk space for download"));
            return;
        }
    }

    if (!f.file) {
        if (!pickTargetFilename(f)) { failAndCleanup(f, QStringLiteral("could not prepare destination path")); return; }
        f.file = new QFile(f.partPath);
        if (!f.file->open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
            const QString err = f.file->errorString();
            delete f.file; f.file = nullptr;
            failAndCleanup(f, QStringLiteral("cannot open .part file: %1").arg(err));
            return;
        }
        f.receivedBytes = 0;
        f.transfer = {};
        m_digest.reset();
    }
    f.headersChecked = false;
    f.lastProgressEmit = 0; f.lastProgressBytes = 0;

    QNetworkRequest req{QUrl(f.urls.value(f.urlIdx))};
    f.transfer.prepare(req, f.receivedBytes);
    req.setTransferTimeout(requestTimeout(m_nam));
    req.setRawHeader("User-Agent", kUserAgent);
    req.setRawHeader("Accept", "*/*");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::NoLessSafeRedirectPolicy);
    auto *reply = DownloadReply::get(m_nam, req, "book:" + f.md5);
    reply->setReadBufferSize(512 * 1024);
    watchReply(f, reply);
}

void BookDownloader::watchReply(InFlight& f, QNetworkReply *reply)
{
    f.reply = reply;
    connect(reply, &QNetworkReply::readyRead,        this, &BookDownloader::onReadyRead);
    connect(reply, &QNetworkReply::finished,         this, &BookDownloader::onFinished);
    connect(reply, &QNetworkReply::downloadProgress, this, &BookDownloader::onProgressFromReply);
}

void BookDownloader::onReadyRead()
{
    if (!m_active || !m_active->reply || sender() != m_active->reply.data()) return;
    InFlight& f = *m_active;
    QNetworkReply* reply = f.reply.data();
    if (!reply) return;

    if (!drainReply(f, false) || f.attempt != 0) return;
    if (auto *ranges = HttpDownloadRange::ParallelReply::takeOver(this, m_nam, f.reply.data(),
            f.transfer.tag, f.receivedBytes, f.transfer.total)) {
        f.transfer.offset = 0; // The combined reply reports absolute progress.
        watchReply(f, ranges);
    }
}

bool BookDownloader::drainReply(InFlight& f, bool finished)
{
    QNetworkReply* reply = f.reply.data();
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status >= 300 && !finished) return true;
    if (!f.transfer.checked) {
        const auto previous = f.receivedBytes;
        if (!f.transfer.accept(*reply, *f.file, f.receivedBytes)) {
            f.lastFailure = tr("The provider returned an invalid book range.");
            closeAndDeletePart(f);
            startNextUrlOrFail(f);
            return false;
        }
        if (!DownloadQueue::instance().reserve(f.admission, f.file->fileName(), f.transfer.total - f.receivedBytes)) {
            failAndCleanup(f, tr("There is not enough space for this book."));
            return false;
        }
        if (previous && !f.receivedBytes) m_digest.reset();
    }
    if (!f.headersChecked) {
        const QString type = reply->header(QNetworkRequest::ContentTypeHeader).toString();
        const QByteArray prefix = reply->peek(4096).trimmed().toLower();
        if (type.contains(QLatin1String("text/html"), Qt::CaseInsensitive)
            || (!f.transfer.offset && (prefix.startsWith("<html") || prefix.startsWith("<!doctype")))) {
            f.lastFailure = tr("The provider returned an HTML page instead of a book.");
            closeAndDeletePart(f);
            startNextUrlOrFail(f);
            return false;
        }
        if (!finished && reply->bytesAvailable() < 4096)
            return true;
        f.headersChecked = true;
        // Honour a safe Content-Disposition filename (only finalPath; partPath
        // stays in sync with the already-open QFile, renamed at finalize).
        const QString cd = reply->header(QNetworkRequest::ContentDispositionHeader).toString();
        const QString cdName = filenameFromContentDisposition(cd);
        if (!cdName.isEmpty() && !DownloadMediaPaths::enabled()) {
            const QString sane = sanitizeFilename(cdName);
            if (sane != f.suggestedName && sane != QFileInfo(f.finalPath).fileName()) {
                const QString path = availablePrivatePath(sane);
                if (!path.isEmpty())
                    f.finalPath = path;
            }
        } else if (!cdName.isEmpty()) {
            const QString suffix = QFileInfo(sanitizeFilename(cdName)).suffix();
            if (!suffix.isEmpty() && suffix.compare(QFileInfo(f.finalPath).suffix(), Qt::CaseInsensitive) != 0) {
                const QString path = DownloadMediaPaths::allocate(DownloadMediaPaths::bookPath(
                    f.title, m_pendingAuthor.value(f.md5), suffix));
                if (!path.isEmpty())
                    f.finalPath = path;
            }
        }
    }

    std::array<char, 64 * 1024> chunk;
    while (reply->bytesAvailable() > 0) {
        const qint64 count = reply->read(chunk.data(), chunk.size());
        if (count <= 0 || f.file->write(chunk.data(), count) != count) {
            failAndCleanup(f, tr("Could not write the complete book to the download folder."));
            return false;
        }
        m_digest.addData(QByteArrayView(chunk.data(), count));
        f.receivedBytes += count;
        if (f.admission) f.admission->written(count);
    }
    return true;
}

void BookDownloader::onProgressFromReply(qint64 received, qint64 total)
{
    if (!m_active || !m_active->reply || sender() != m_active->reply.data()) return;
    InFlight& f = *m_active;
    if (f.transfer.checked && f.transfer.offset) {
        received += f.transfer.offset;
        total = f.transfer.total;
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const qint64 elapsedMs = (f.lastProgressEmit == 0) ? (kProgressThrottleMs + 1)
                                                       : (nowMs - f.lastProgressEmit);
    const qint64 deltaBytes = received - f.lastProgressBytes;
    if (elapsedMs >= kProgressThrottleMs || deltaBytes >= kProgressThrottleBytes) {
        f.lastProgressEmit = nowMs;
        f.lastProgressBytes = received;
        emit progress(f.md5, static_cast<double>(received), static_cast<double>(total));
    }
}

void BookDownloader::onFinished()
{
    if (!m_active || !m_active->reply || sender() != m_active->reply.data()) return;
    InFlight& f = *m_active;
    QNetworkReply* reply = f.reply.data();
    if (!reply) return;

    const QNetworkReply::NetworkError err = reply->error();
    const QString reason = networkFailure(QStringLiteral("Book download"), reply);

    if (err != QNetworkReply::NoError) {
        qWarning() << "[BookDownloader] download:" << reason;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 429 || reply->hasRawHeader("Retry-After")) {
            failAndCleanup(f, tr("The book server is busy. Please retry later."));
            return;
        }
        if ((status == 200 || status == 206) && reply->bytesAvailable() && !drainReply(f, true)) return;
        retryOrFailover(f, reason);
        return;
    }
    if (!drainReply(f, true))
        return;
    reply->deleteLater();
    f.reply.clear();
    if (!f.transfer.complete(f.receivedBytes)) {
        f.lastFailure = tr("The provider returned an incomplete book.");
        closeAndDeletePart(f);
        startNextUrlOrFail(f);
        return;
    }
    finalizeSuccess(f);
}

void BookDownloader::finalizeSuccess(InFlight& f)
{
    if (!f.file->flush()) {
        failAndCleanup(f, tr("Could not save the complete book to disk."));
        return;
    }
    f.file->close();
    if (f.file->error() != QFileDevice::NoError) {
        failAndCleanup(f, tr("Could not close the downloaded book."));
        return;
    }
    const QString ext = QFileInfo(f.finalPath).suffix();
    if (m_digest.result().toHex() != f.md5.toLatin1()
        || QFileInfo(*f.file).size() != f.receivedBytes
        || !BookFormat::validatePayload(f.partPath, ext)) {
        f.lastFailure = !BookFormat::supported(ext)
            ? tr("The reader on this device does not support the downloaded format.")
            : tr("The downloaded book failed verification.");
        closeAndDeletePart(f);
        startNextUrlOrFail(f);
        return;
    }
    delete f.file;
    f.file = nullptr;

    if (!QFile::rename(f.partPath, f.finalPath)) {
        const QString reason = QStringLiteral("rename %1 -> %2 failed").arg(f.partPath, f.finalPath);
        QFile::remove(f.partPath);
        failAndCleanup(f, reason);
        return;
    }

    const QString md5 = f.md5;
    const QString finalPath = f.finalPath;
    const double bytes = static_cast<double>(f.receivedBytes);
    if (!writeEntry(f)) {
        QFile::remove(finalPath);
        failAndCleanup(f, tr("Could not record the completed book."));
        return;
    }
    qInfo() << "[BookDownloader] complete md5=" << md5 << "path=" << finalPath
            << "bytes=" << f.receivedBytes;
    delete m_active; m_active = nullptr;
    QPointer<BookDownloader> guard(this);
    emit progress(md5, bytes, bytes);
    if (!guard) return;
    emit finished(md5, finalPath);
    if (guard) startQueuedDownload();
}

void BookDownloader::retryOrFailover(InFlight& f, const QString& reason)
{
    f.lastFailure = reason;
    f.attempt += 1;
    if (f.attempt < kMaxAttempts && f.transfer.canContinue(f.receivedBytes)) {
        f.reply->disconnect(this);
        f.reply->deleteLater();
        f.reply.clear();
    } else {
        closeAndDeletePart(f);
    }
    if (f.attempt < kMaxAttempts) { startAttempt(f); return; }
    qInfo() << "[BookDownloader] url exhausted, failover:" << reason;
    startNextUrlOrFail(f);
}

void BookDownloader::startNextUrlOrFail(InFlight& f)
{
    f.urlIdx += 1;
    f.attempt = 0;
    if (f.urlIdx >= f.urls.size()) { failAndCleanup(f, f.lastFailure.isEmpty() ? QStringLiteral("all mirror URLs failed") : f.lastFailure); return; }
    startAttempt(f);
}

void BookDownloader::failAndCleanup(InFlight& f, const QString& reason)
{
    closeAndDeletePart(f);
    const QString md5 = f.md5;
    const QString failure = reason;
    delete m_active; m_active = nullptr;
    QPointer<BookDownloader> guard(this);
    emit failed(md5, failure);
    if (guard) startQueuedDownload();
}

void BookDownloader::cancelAndCleanup(InFlight& f)
{
    closeAndDeletePart(f);
    const QString md5 = f.md5;
    delete m_active; m_active = nullptr;
    QPointer<BookDownloader> guard(this);
    emit removed(md5);
    if (guard) startQueuedDownload();
}

void BookDownloader::startQueuedDownload()
{
    if (m_active || !m_resolving.isEmpty() || m_queue.isEmpty() || !DownloadMediaPaths::ready())
        return;
    selectDownloadHead(m_queue, [](auto &j) { return &j; },
                       [](auto *j) { return "book:" + j->md5; });
    auto &job = m_queue.first();
    if (DownloadMediaPaths::enabled() && job.finalPath.isEmpty()) {
        const QString suffix = QFileInfo(job.suggestedName).suffix();
        job.finalPath = DownloadMediaPaths::allocate(DownloadMediaPaths::bookPath(
            job.title, m_pendingAuthor.value(job.md5), suffix), false, {}, QStringLiteral("book:") + job.md5);
        if (job.finalPath.isEmpty())
            return;
        job.partPath = job.finalPath + QStringLiteral(".part");
    }
    if (!DownloadQueue::instance().enter(job.admission, this, QStringLiteral("book:") + job.md5,
            [this] { startQueuedDownload(); })) return;
    startResolution(std::move(m_queue.takeFirst()));
}

void BookDownloader::closeAndDeletePart(InFlight& f)
{
    if (f.reply) {
        QNetworkReply* r = f.reply.data();
        if (r) { r->disconnect(this); r->abort(); r->deleteLater(); }
        f.reply.clear();
    }
    if (f.file) {
        f.file->close();
        const QString path = f.file->fileName();
        delete f.file; f.file = nullptr;
        QFile::remove(path);
    }
}

bool BookDownloader::pickTargetFilename(InFlight& f)
{
    if (DownloadMediaPaths::enabled()) {
        // Content-Disposition belongs to the current mirror. Restore the
        // original allocation before retrying or starting a different URL.
        f.finalPath = f.partPath.isEmpty() ? QString() : f.partPath.chopped(5); // remove ".part"
        return !f.finalPath.isEmpty() && !DownloadMediaPaths::waitingForDrive(f.finalPath)
            && DownloadMediaPaths::destinationParentsSafe(DownloadMediaPaths::root(), f.finalPath)
            && QDir().mkpath(QFileInfo(f.finalPath).absolutePath());
    }
    QDir dir(baseDir());
    if (!dir.exists() && !dir.mkpath(QStringLiteral("."))) {
        qWarning() << "[BookDownloader] mkpath failed for" << baseDir();
        return false;
    }
    QString chosen = f.suggestedName;
    if (chosen.isEmpty()) chosen = f.md5 + QStringLiteral(".epub");
    f.finalPath = availablePrivatePath(chosen);
    if (f.finalPath.isEmpty())
        return false;
    f.partPath  = f.finalPath + QStringLiteral(".part");
    return true;
}

QString BookDownloader::availablePrivatePath(const QString& name) const
{
    const QDir dir(baseDir());
    QSet<QString> occupied{DownloadMediaPaths::pathKey(dir.filePath(QStringLiteral("index.json"))).toCaseFolded()};
    // Keep a missing edition's path reserved so it cannot resolve to a different book.
    for (const Entry& entry : m_index)
        occupied.insert(DownloadMediaPaths::pathKey(entry.path).toCaseFolded());
    return DownloadMediaPaths::availablePath(dir.absolutePath(), name, false, occupied);
}

// ─────────────────────────────────────────────────────────────────────────────
// dev smoke
// ─────────────────────────────────────────────────────────────────────────────

void BookDownloader::selfTest(const QString& md5)
{
    qInfo() << "[BookDownloader] selfTest resolving + downloading md5=" << md5;
    connect(this, &BookDownloader::finished, this, [](const QString& m, const QString& path) {
        qInfo() << "[BookDownloader] selfTest OK md5=" << m << "saved=" << path;
    });
    connect(this, &BookDownloader::failed, this, [](const QString& m, const QString& why) {
        qWarning() << "[BookDownloader] selfTest FAILED md5=" << m << "reason=" << why;
    });
    connect(this, &BookDownloader::progress, this, [](const QString& m, double rcv, double tot) {
        qInfo() << "[BookDownloader] selfTest progress md5=" << m << rcv << "/" << tot;
    });
    downloadBook(md5, QString(), QStringLiteral("selftest"), 0);
}

QVariantList BookDownloader::downloadedBooks() const
{
    QVariantList out;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        const Entry& e = it.value();
        out.append(QVariantMap{
            {QStringLiteral("id"), it.key()},
            {QStringLiteral("title"), e.title},
            {QStringLiteral("author"), e.author},
            {QStringLiteral("art"), e.coverUrl},
            {QStringLiteral("editionTransport"), QStringLiteral("books")},
            {QStringLiteral("path"), e.path},
            {QStringLiteral("bytes"), e.bytes},
            {QStringLiteral("addedAt"), e.addedAt},
            {QStringLiteral("missing"), DownloadMediaPaths::waitingForDrive(e.path) || !QFile::exists(e.path)}
        });
    }
    return out;
}

QList<DownloadLocation::Item> BookDownloader::managedDownloadItems() const
{
    QList<DownloadLocation::Item> result;
    for (const Entry &entry : m_index) {
        result.append({entry.path, DownloadMediaPaths::bookPath(
            entry.title, entry.author, QFileInfo(entry.path).suffix()), {}});
    }
    return result;
}

void BookDownloader::refreshDownloadPaths()
{
    for (Entry &entry : m_index)
        entry.path = DownloadMediaPaths::resolved(entry.path);
    saveIndex();
    emit downloadPathsChanged();
}

QVariantList BookDownloader::activeBookJobs() const
{
    QVariantList out;
    if (m_active)
        out.append(QVariantMap{
            {QStringLiteral("id"), m_active->md5},
            {QStringLiteral("title"), m_active->title},
            {QStringLiteral("art"), m_active->coverUrl},
            {QStringLiteral("editionTransport"), QStringLiteral("books")},
            {QStringLiteral("state"), QStringLiteral("downloading")},
            {QStringLiteral("done"), double(m_active->receivedBytes)},
            {QStringLiteral("total"), double(m_active->expectedBytes)}
        });
    for (auto it = m_resolving.constBegin(); it != m_resolving.constEnd(); ++it)
        out.append(QVariantMap{
            {QStringLiteral("id"), it.value().md5},
            {QStringLiteral("title"), it.value().title},
            {QStringLiteral("art"), it.value().coverUrl},
            {QStringLiteral("editionTransport"), QStringLiteral("books")},
            {QStringLiteral("state"), QStringLiteral("resolving")},
            {QStringLiteral("done"), 0.0}, {QStringLiteral("total"), 0.0}
        });
    for (const InFlight& q : m_queue)
        out.append(QVariantMap{
            {QStringLiteral("id"), q.md5},
            {QStringLiteral("title"), q.title},
            {QStringLiteral("art"), q.coverUrl},
            {QStringLiteral("editionTransport"), QStringLiteral("books")},
            {QStringLiteral("state"), QStringLiteral("queued")},
            {QStringLiteral("done"), 0.0}, {QStringLiteral("total"), double(q.expectedBytes)}
        });
    return out;
}
