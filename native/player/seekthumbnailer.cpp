#include "seekthumbnailer.h"

#include "mpvitem.h"
#include "streampreview.h"

#include <QBuffer>
#include <QNetworkAccessManager>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QMetaMethod>
#include <QPointer>
#include <cmath>

namespace {
constexpr double kBucketSecs = 5.0;
constexpr int kStallMs = 10000;   // torrent-HTTP seek can stall; never leave a zombie ffmpeg
constexpr qint64 glassBucket = -1; // Outside the seek cache's non-negative timeline.
}

SeekThumbnailer::SeekThumbnailer(QObject *parent)
    : QObject(parent)
{
    m_stallTimer.setSingleShot(true);
    m_stallTimer.setInterval(kStallMs);
    connect(&m_stallTimer, &QTimer::timeout, this, &SeekThumbnailer::killJob);
    m_decodeTimeout.setSingleShot(true);
    connect(&m_decodeTimeout, &QTimer::timeout, this, [this] {
        stopBufferedFrame();
        finishBufferedFrame(m_ticket, m_source, -1, {});
    });
}

SeekThumbnailer::~SeekThumbnailer()
{
    stopBufferedFrame();
    killJob();
}

qint64 SeekThumbnailer::bucketOf(double timeSec)
{
    if (timeSec < 0)
        timeSec = 0;
    return static_cast<qint64>(timeSec / kBucketSecs) * static_cast<qint64>(kBucketSecs);
}

// Only the rendered video item, never a window grab or a read from the bridge.
// One asynchronous readback at a time. Cancel on seek, reset on load.
void SeekThumbnailer::sample(QQuickItem *video, const QUrl &source, double timeSec, bool nativeSurface)
{
    if (source.isLocalFile() || !std::isfinite(timeSec) || timeSec < 0)
        return;
    captureFrame(video, source, bucketOf(timeSec), nativeSurface);
}

void SeekThumbnailer::sampleGlass(QQuickItem *video, const QUrl &source, bool nativeSurface)
{
    captureFrame(video, source, glassBucket, nativeSurface);
}

void SeekThumbnailer::captureFrame(QQuickItem *video, const QUrl &source, qint64 bucket, bool nativeSurface)
{
    if (!video || (!nativeSurface && !video->isVisible()) || video->width() <= 0 || video->height() <= 0
        || source.isEmpty())
        return;
    if (source != m_source) {
        reset();
        m_source = source;
    }
    if (m_capture || m_nativeCapture || m_cache.contains(bucket))
        return;
    const auto generation = m_sampleGeneration;
    const QPointer<QQuickItem> target(video);
    if (nativeSurface) {
        auto *player = qobject_cast<MpvItem *>(video);
        if (!player || player->currentUrl() != source || !player->requestVideoSample())
            return;
        m_nativeCapture = connect(player, &MpvItem::videoSampleReady, this,
            [this, bucket, generation, target](const QImage &image) {
                if (generation != m_sampleGeneration)
                    return;
                m_nativeCapture = {};
                cacheSample(target, bucket, image);
            }, Qt::SingleShotConnection);
        return;
    }
    const auto size = video->size().toSize().scaled(320, 240, Qt::KeepAspectRatio);
    if (size.isEmpty())
        return;
    m_capture = video->grabToImage(size);
    if (!m_capture)
        return;
    connect(m_capture.data(), &QQuickItemGrabResult::ready, this, [this, bucket, generation, target] {
        if (generation != m_sampleGeneration)
            return;
        auto capture = std::move(m_capture);
        cacheSample(target, bucket, capture->image());
    });
}

static QString thumbnailUrl(const QImage &image)
{
    QByteArray bytes;
    QBuffer buffer(&bytes);
    const auto thumbnail = image.width() > 320 || image.height() > 240
        ? image.scaled(320, 240, Qt::KeepAspectRatio, Qt::SmoothTransformation) : image;
    if (thumbnail.isNull() || !buffer.open(QIODevice::WriteOnly)
        || !thumbnail.save(&buffer, "JPEG", 75) || bytes.size() > 65536)
        return {};
    return QStringLiteral("data:image/jpeg;base64,") + QString::fromLatin1(bytes.toBase64());
}

void SeekThumbnailer::cacheSample(QQuickItem *video, qint64 bucket, const QImage &image)
{
    if (!video)
        return;
    // A delayed readback can cross a bucket even without an explicit seek.
    // Both player properties below are cached by the playback observer.
    if (auto *player = qobject_cast<MpvItem *>(video); player && bucket != glassBucket) {
        const double now = player->position();
        if (player->currentUrl() != m_source || player->coreSeeking()
            || !std::isfinite(now) || now < 0 || bucketOf(now) != bucket)
            return;
    }
    QByteArray bytes;
    QBuffer buffer(&bytes);
    // Discard detail before handing the scene colours to the controls window.
    // Never store the backdrop in the hover history or the filesystem.
    if (bucket == glassBucket) {
        if (!image.isNull() && buffer.open(QIODevice::WriteOnly)
            && image.scaled(80, 45, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).save(&buffer, "PNG"))
            Q_EMIT glassReady(m_source, QStringLiteral("data:image/png;base64,") + QString::fromLatin1(bytes.toBase64()));
        return;
    }
    // Qt grabs use physical pixels on high-DPI screens. Keep the same
    // thumbnail size and memory bound as native capture at every scale.
    const auto url = thumbnailUrl(image);
    if (url.isEmpty())
        return;
    m_cache.insert(bucket, new QString(url));
    if (bucket == m_hover)
        Q_EMIT thumbReady(bucket, url);
}

void SeekThumbnailer::request(const QUrl &source, double timeSec)
{
    if (source.isEmpty() || !std::isfinite(timeSec)) {
        reset();
        return;
    }
    if (source != m_source) {
        reset();
        m_source = source;
    }
    const qint64 bucket = bucketOf(timeSec);
    // An absent stream bucket explicitly clears the previous hover. Never
    // approximate ranges from cacheTime or feed even loopback URLs to FFmpeg.
    if (!source.isLocalFile()) {
        if (bucket != m_hover || m_streamGeneration != StreamPreview::generation)
            m_hoverPreview.clear();
        m_hover = bucket;
        const auto *hit = m_cache.object(bucket);
        const QString url = hit ? *hit : m_hoverPreview;
        Q_EMIT thumbReady(bucket, url);
        if (url.isEmpty())
            requestBufferedFrame();
        return;
    }
    if (const QString *hit = m_cache.object(bucket)) {
        Q_EMIT thumbReady(static_cast<double>(bucket), *hit);
        return;
    }
    // Harbor's liveness rules (thumb-preview.tsx): while the exact frame loads, serve the
    // NEAREST cached neighbour so a sweeping cursor sees motion, and NEVER kill an
    // in-flight fetch — each completed frame fills the cache; the newest hover waits as
    // the single pending slot (latest-wins). Killing on every bucket change is what made
    // sweeps complete nothing and freeze on frame #1 (2026-07-18).
    if (const QString *near = nearestCached(bucket))
        Q_EMIT thumbReady(static_cast<double>(bucket), *near);
    if (m_proc) {
        if (m_jobBucket != bucket)
            m_pendingBucket = bucket;
        return;
    }
    startJob(bucket);
}

void SeekThumbnailer::requestBufferedFrame()
{
    if (m_bufferedJob >= 0 || m_hover < 0 || m_cache.contains(m_hover) || !m_hoverPreview.isEmpty())
        return;
    const bool owned = !StreamPreview::endpoint(m_source).isEmpty();
    if (!owned && !isSignalConnected(QMetaMethod::fromSignal(&SeekThumbnailer::bufferedFrameRequested)))
        return;
    m_streamGeneration = StreamPreview::generation;
    m_bufferedJob = m_hover;
    const QUrl source = m_source;
    ++m_ticket;
    if (owned)
        decodeBufferedFrame(m_ticket, source, m_hover);
    else
        Q_EMIT bufferedFrameRequested(m_ticket, source, m_hover);
}

void SeekThumbnailer::stopBufferedFrame()
{
    m_decodeTimeout.stop();
    if (m_range) {
        m_range->disconnect(this);
        m_range->abort();
        m_range->manager()->deleteLater();
        m_range = nullptr;
    }
    if (m_decoder) {
        m_decoder->disconnect(this);
        m_decoder->kill();
        m_decoder->deleteLater();
        m_decoder = nullptr;
    }
}

namespace {
// Read only the EBML levels needed for SeekHead -> Cues -> Cluster.
// Never search payload bytes for magic numbers or allocate from a declared size.
struct Element {
    quint32 id = 0;
    QByteArrayView body;
    bool complete = false;
};

qint64 vint(QByteArrayView &input, bool id)
{
    if (input.empty() || !input.front()) return -1;
    int mask = 128, length = 1;
    while (!(input.front() & mask)) { mask >>= 1; ++length; }
    if (length > input.size() || (id && length > 4)) return -1;
    qint64 value = uchar(input.front()) & (id ? 255 : mask - 1);
    for (int i = 1; i < length; ++i) value = value * 256 + uchar(input[i]);
    input = input.sliced(length);
    return value;
}

Element takeElement(QByteArrayView &input)
{
    const auto id = vint(input, true);
    const auto size = vint(input, false);
    if (id < 0 || size < 0) { input = {}; return {}; }
    const auto body = input.first(qMin<qint64>(size, input.size()));
    input = input.sliced(body.size());
    return {quint32(id), body, body.size() == size};
}

qint64 number(QByteArrayView input, quint32 id)
{
    for (int i = 0; i < 64 && !input.empty(); ++i) {
        const auto item = takeElement(input);
        if (item.id != id) continue;
        if (!item.complete || item.body.empty() || item.body.size() > 7) return -1;
        qint64 value = 0;
        for (char c : item.body) value = value * 256 + uchar(c);
        return value;
    }
    return -1;
}

constexpr int indexLimit = 1 << 20;
constexpr quint32 cuesId = 0x1c53bb6b;
constexpr quint32 clusterId = 0x1f43b675;
struct Matroska {
    qint64 segment = 0, cues = -1, track = -1, scale = 1000000;
    QByteArray header;

    bool parse(QByteArrayView input)
    {
        input = input.first(qMin<qsizetype>(input.size(), indexLimit));
        const auto original = input;
        if (takeElement(input).id != 0x1a45dfa3) return false;
        auto root = takeElement(input);
        if (root.id != 0x18538067) return false;
        segment = original.size() - input.size() - root.body.size();
        auto children = root.body;
        for (int i = 0; i < 128 && !children.empty(); ++i) {
            const auto offset = root.body.size() - children.size();
            auto item = takeElement(children);
            if (item.id == clusterId) {
                if (track <= 0 || cues < 0 || scale <= 0) return false;
                header = original.first(segment + offset).toByteArray();
                return true;
            }
            if (!item.complete) return false;
            if (item.id == 0x1549a966) {
                const auto ns = number(item.body, 0x2ad7b1);
                if (ns >= 0) scale = ns;
            } else if (item.id == 0x114d9b74 || item.id == 0x1654ae6b) {
                for (int j = 0; j < 128 && !item.body.empty(); ++j) {
                    const auto entry = takeElement(item.body);
                    if (entry.id == 0x4dbb && number(entry.body, 0x53ab) == cuesId)
                        cues = number(entry.body, 0x53ac);
                    if (entry.id == 0xae && track < 0 && number(entry.body, 0x83) == 1)
                        track = number(entry.body, 0xd7);
                }
            }
        }
        return false;
    }

    qint64 locate(QByteArrayView input, qint64 bucket, double &pts) const
    {
        auto index = takeElement(input);
        if (index.id != cuesId) return -1;
        for (int i = 0; i < 16384 && !index.body.empty(); ++i) {
            auto point = takeElement(index.body);
            if (point.id != 0xbb || !point.complete) continue;
            const auto ticks = number(point.body, 0xb3);
            const double time = double(ticks) * scale / 1e9;
            if (ticks < 0 || time < bucket || time >= bucket + kBucketSecs) continue;
            for (int j = 0; j < 64 && !point.body.empty(); ++j) {
                const auto pos = takeElement(point.body);
                if (pos.id != 0xb7 || number(pos.body, 0xf7) != track) continue;
                const auto relative = number(pos.body, 0xf1);
                if (relative < 0) return -1;
                pts = time;
                return segment + relative;
            }
        }
        return -1;
    }
};
}

void SeekThumbnailer::decodeBufferedFrame(quint64 ticket, const QUrl &source, qint64 bucket)
{
    m_decodeTimeout.start(3000); // One deadline for prefix, optional index and cluster, and FFmpeg.
    readCached(0, StreamPreview::maxBytes, [this, ticket, source, bucket](QByteArray prefix) {
        Matroska mkv;
        if (!bucket || !mkv.parse(prefix)) {
            decodeBytes(prefix);
            return;
        }
        auto follow = [this, ticket, source, bucket, mkv, prefix](QByteArray index) {
            double pts = -1;
            const auto offset = mkv.locate(index, bucket, pts);
            if (offset < prefix.size()) {
                decodeBytes(prefix);
                return;
            }
            readCached(offset, 8 << 20, [this, ticket, source, mkv, pts](QByteArray cluster) {
                QByteArrayView view(cluster);
                if (takeElement(view).id != clusterId) {
                    finishBufferedFrame(ticket, source, -1, {});
                    return;
                }
                decodeBytes(mkv.header + cluster, pts);
            });
        };
        const auto offset = mkv.segment + mkv.cues;
        if (offset < prefix.size())
            follow(prefix.mid(offset, indexLimit));
        else
            readCached(offset, indexLimit, follow, true);
    });
}

void SeekThumbnailer::readCached(qint64 offset, int limit, std::function<void(QByteArray)> next, bool optional)
{
    const auto ticket = m_ticket;
    const auto source = m_source;
    const auto url = StreamPreview::endpoint(source, offset, limit);
    if (url.isEmpty()) {
        finishBufferedFrame(ticket, source, -1, {});
        return;
    }
    auto *manager = new QNetworkAccessManager(this);
    manager->setProxy(QNetworkProxy::NoProxy);
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setRawHeader("Accept-Encoding", "identity");
    m_range = manager->get(request);
    m_range->setReadBufferSize(limit + 1);
    connect(m_range, &QNetworkReply::readyRead, this, [this, limit] {
        if (m_range->bytesAvailable() > limit)
            m_range->abort();
    });
    connect(m_range, &QNetworkReply::finished, this, [=, this] {
        auto *reply = m_range;
        m_range = nullptr;
        reply->manager()->deleteLater();
        const auto size = reply->bytesAvailable();
        const auto status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (ticket != m_ticket || m_hover != m_bufferedJob || reply->url() != url
            || StreamPreview::generation != m_streamGeneration
            || StreamPreview::endpoint(source, offset, limit) != url) {
            finishBufferedFrame(ticket, source, -1, {});
        } else if (optional && status == 404) {
            next({}); // No cached index. Keep the original prefix decoder available.
        } else if (reply->error() != QNetworkReply::NoError || status != 200
            || reply->rawHeader("Content-Type") != "application/octet-stream"
            || size <= 0 || size > limit || reply->rawHeader("Content-Length").toLongLong() != size) {
            finishBufferedFrame(ticket, source, -1, {});
        } else {
            next(reply->readAll());
        }
    });
}

void SeekThumbnailer::decodeBytes(QByteArray bytes, double cue)
{
    const auto ticket = m_ticket;
    const auto source = m_source;
    const auto bucket = m_bufferedJob;
    const auto ffmpeg = MpvItem::findFfmpeg();
    if (ffmpeg.isEmpty()) {
        finishBufferedFrame(ticket, source, -1, {});
        return;
    }
    // FFmpeg receives bytes only. Even a playlist or external track in
    // the torrent cannot open another file or network protocol.
    m_decoder = new QProcess(this);
    connect(m_decoder, &QProcess::errorOccurred, this, [this, ticket, source](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finishBufferedFrame(ticket, source, -1, {});
    });
    connect(m_decoder, &QProcess::finished, this, [this, ticket, source, cue](int code, QProcess::ExitStatus status) {
        const auto log = QString::fromUtf8(m_decoder->readAllStandardError());
        static const QRegularExpression timestamp(QStringLiteral(
            "\\[Parsed_showinfo_[^\\]]+\\]\\s+n:\\s*0\\s+pts:\\s*(-?\\d+)\\s+pts_time:[^\\r\\n]*?iskey:([01])"));
        bool ok = false;
        const auto match = timestamp.match(log);
        // showinfo rounds pts_time for long movies. Read integer microseconds instead.
        const double pts = match.captured(1).toLongLong(&ok) / 1e6;
        QImage frame;
        if (ok && !code && status == QProcess::NormalExit && !StreamPreview::endpoint(source).isEmpty()
            && m_streamGeneration == StreamPreview::generation
            && (cue < 0 || (std::abs(pts - cue) < 0.000002 && match.captured(2) == "1")))
            frame.loadFromData(m_decoder->readAllStandardOutput(), "JPEG");
        finishBufferedFrame(ticket, source, pts, frame);
    });
    const QString filter = QStringLiteral("select=%1gte(t\\,%2),scale=320:240:force_original_aspect_ratio=decrease,"
                                          "settb=1/1000000,showinfo")
        .arg(cue < 0 ? "" : "key*").arg(bucket);
    QStringList args{"-hide_banner", "-nostats", "-nostdin", "-xerror",
        "-protocol_whitelist", "pipe", "-format_whitelist", "matroska,webm,mov,mp4,m4a,3gp,3g2,mj2",
        "-threads", "2", "-max_pixels", "16777216", "-i", "pipe:0", "-map", "0:V:0",
        "-frames:v", "1", "-vf", filter, "-fps_mode", "passthrough", "-f", "mjpeg", "pipe:1"};
    if (cue >= 0)
        args.prepend("-copyts"); // Preserve the late cluster's absolute presentation time.
    m_decoder->start(ffmpeg, args);
    m_decoder->write(bytes);
    m_decoder->closeWriteChannel();
}

void SeekThumbnailer::finishBufferedFrame(quint64 ticket, const QUrl &source, double pts, const QImage &frame)
{
    if (ticket != m_ticket || m_bufferedJob < 0 || source != m_source)
        return;
    stopBufferedFrame();
    const auto bucket = m_bufferedJob;
    m_bufferedJob = -1;
    if (bucket != m_hover) {
        requestBufferedFrame(); // Coalesce the entire sweep into the latest miss.
        return;
    }
    if (m_cache.contains(bucket) || !std::isfinite(pts) || pts < bucket || pts >= bucket + kBucketSecs
        || frame.isNull() || frame.width() > 320 || frame.height() > 240)
        return;
    const auto url = thumbnailUrl(frame);
    if (!url.isEmpty()) {
        m_hoverPreview = url;
        Q_EMIT thumbReady(bucket, url);
    }
}

const QString *SeekThumbnailer::nearestCached(qint64 bucket) const
{
    constexpr qint64 kBucket = static_cast<qint64>(kBucketSecs);
    for (qint64 k = 1; k <= 6; ++k) {           // ±30s window, same as Harbor's
        if (const QString *hit = m_cache.object(bucket + k * kBucket))
            return hit;
        if (const QString *hit = m_cache.object(bucket - k * kBucket))
            return hit;
    }
    return nullptr;
}

void SeekThumbnailer::cancelSample()
{
    stopBufferedFrame();
    ++m_sampleGeneration; // A queued callback can outlive disconnect().
    disconnect(m_nativeCapture);
    m_nativeCapture = {};
    if (m_capture)
        m_capture->disconnect(this);
    m_capture.clear();
    m_hover = -1;
    m_bufferedJob = -1;
    m_hoverPreview.clear();
}

void SeekThumbnailer::reset()
{
    cancelSample();
    killJob();
    m_pendingBucket = -1;
    m_cache.clear();
    m_source = QUrl();
}

void SeekThumbnailer::startJob(qint64 bucket)
{
    if (!m_source.isLocalFile())
        return;
    const QString ffmpeg = MpvItem::findFfmpeg();
    if (ffmpeg.isEmpty())
        return;                   // silent fallback: tooltip stays timestamp-only

    m_jobBucket = bucket;
    m_proc = new QProcess(this);
    m_proc->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, &SeekThumbnailer::onJobFinished);

    const QString src = m_source.toLocalFile();
    const QStringList args {
        QStringLiteral("-hide_banner"), QStringLiteral("-loglevel"), QStringLiteral("error"),
        QStringLiteral("-ss"), QString::number(bucket),
        QStringLiteral("-i"), src,
        QStringLiteral("-frames:v"), QStringLiteral("1"),
        QStringLiteral("-vf"), QStringLiteral("scale=320:-2"),
        QStringLiteral("-f"), QStringLiteral("mjpeg"),
        QStringLiteral("pipe:1"),
    };
    m_proc->start(ffmpeg, args);
    m_stallTimer.start();
}

void SeekThumbnailer::killJob()
{
    m_stallTimer.stop();
    if (!m_proc)
        return;
    m_proc->disconnect(this);     // a killed job must not file its corpse as a result
    m_proc->kill();
    m_proc->deleteLater();
    m_proc = nullptr;
    m_jobBucket = -1;
}

void SeekThumbnailer::onJobFinished(int exitCode, QProcess::ExitStatus status)
{
    m_stallTimer.stop();
    QProcess *proc = m_proc;
    const qint64 bucket = m_jobBucket;
    m_proc = nullptr;
    m_jobBucket = -1;
    if (!proc)
        return;
    proc->deleteLater();
    // Failure (dead stream / unseekable spot) files nothing — but ALWAYS falls through to
    // chain the pending hover, or one bad frame would stall the whole pipeline.
    const QByteArray jpeg = (exitCode == 0 && status == QProcess::NormalExit)
                                ? proc->readAllStandardOutput() : QByteArray();
    if (!jpeg.isEmpty()) {
        const QString url = QStringLiteral("data:image/jpeg;base64,")
                            + QString::fromLatin1(jpeg.toBase64());
        m_cache.insert(bucket, new QString(url));
        Q_EMIT thumbReady(static_cast<double>(bucket), url);
    }
    // Chain the newest hover that queued up while this frame was extracting.
    if (m_pendingBucket >= 0) {
        const qint64 next = m_pendingBucket;
        m_pendingBucket = -1;
        if (!m_cache.object(next))
            startJob(next);
    }
}
