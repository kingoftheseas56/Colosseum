#include "SceneAudio.h"

#include <QCoreApplication>
#include <QDeadlineTimer>
#include <QDir>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>

#include <algorithm>
#include <bit>
#include <cstring>

namespace {
constexpr int maxReferences = 12;
constexpr int sampleSeconds = 16;
constexpr int referenceSeconds = 480;
constexpr int minimumFrames = 42; // ~8 s including Chromaprint's startup window.
using Fingerprint = QList<quint32>;

QVariantMap response(const QString &status, const QString &message)
{
    return {{"status", status}, {"message", message}, {"track", QVariantMap{}}};
}

QString localFile(const QString &source)
{
    QString path = QDir::fromNativeSeparators(source);
    if (path.startsWith("file:", Qt::CaseInsensitive)) {
        const QUrl url(path, QUrl::StrictMode);
        if (!url.isLocalFile() || !url.authority().isEmpty() || url.hasQuery() || url.hasFragment())
            return {};
        path = QDir::fromNativeSeparators(url.toLocalFile());
    }
    if (path.contains(QChar::Null) || path.startsWith("//") || !QDir::isAbsolutePath(path)
        || path.startsWith(':'))
        return {};
    const QFileInfo info(path);
    if (!info.isFile())
        return {};
    const QString canonical = info.canonicalFilePath();
    return canonical.startsWith("//") ? QString() : canonical;
}

bool validStream(const QString &source)
{
    static const QRegularExpression route(
        R"(\Ahttp://127\.0\.0\.1:([1-9][0-9]{0,4})/[a-fA-F0-9]{40}/(0|[1-9][0-9]{0,9})\z)");
    const auto match = route.match(source);
    bool validIndex = false;
    match.captured(2).toInt(&validIndex);
    return match.hasMatch() && validIndex && match.captured(1).toInt() <= 65535;
}

// Keep the same executable discovery order as MpvItem and VaultThumbnailer.
QString findFfmpeg()
{
    const QString app = QCoreApplication::applicationDirPath();
    const auto local = QStandardPaths::findExecutable("ffmpeg", {app, app + "/tools"});
    return local.isEmpty() ? QStandardPaths::findExecutable("ffmpeg") : local;
}

struct Analyzer {
    const std::atomic_bool &cancelled;
    const QString ffmpeg = findFfmpeg();
    const QDeadlineTimer deadline{20000};

    bool stopped() const { return cancelled || deadline.hasExpired(); }

    bool decode(const QString &source, bool stream, qint64 startMs, int seconds,
                int track, Fingerprint &out) const
    {
        if (stopped())
            return false;
        QProcess process;
        process.setStandardErrorFile(QProcess::nullDevice());
        QStringList args{"-nostdin", "-loglevel", "error", "-threads", "1",
                         "-probesize", "4194304", "-analyzeduration", "3000000",
                         "-format_whitelist",
                         "matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpeg,mpegts,flac,wav,mp3,aac,ogg,asf"};
        if (stream) {
            // Reject redirections even to another loopback server. Use no proxy.
            auto env = QProcessEnvironment::systemEnvironment();
            env.remove("http_proxy");
            env.remove("HTTP_PROXY");
            env.insert("no_proxy", "*");
            process.setProcessEnvironment(env);
            args << "-protocol_whitelist" << "http,tcp" << "-max_redirects" << "0"
                 << "-rw_timeout" << "3000000";
        } else {
            args << "-protocol_whitelist" << "file";
        }
        args << "-ss" << QString::number(startMs / 1000.0, 'f', 3) << "-i" << source
             << "-map" << QString("0:a:%1").arg(track) << "-vn" << "-sn" << "-dn"
             << "-t" << QString::number(seconds) << "-ac" << "1" << "-ar" << "11025"
             << "-f" << "chromaprint" << "-fp_format" << "raw" << "pipe:1";

        const QDeadlineTimer limit(7000);
        process.start(ffmpeg, args, QIODevice::ReadOnly);
        while (process.state() != QProcess::NotRunning) {
            if (stopped() || limit.hasExpired() || process.bytesAvailable() > 32768) {
                process.kill();
                process.waitForFinished(1000);
                return false;
            }
            process.waitForFinished(50);
        }
        if (process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0
            || process.error() == QProcess::FailedToStart)
            return false;
        const QByteArray bytes = process.readAllStandardOutput();
        if (bytes.size() > 32768 || bytes.size() % sizeof(quint32))
            return false;
        out.resize(bytes.size() / sizeof(quint32));
        if (!bytes.isEmpty())
            std::memcpy(out.data(), bytes.constData(), bytes.size());
        return true;
    }
};

// Look for one consistent time offset across the whole excerpt. Each third
// must agree independently so a brief common effect cannot carry a match.
double similarity(const Fingerprint &sample, const Fingerprint &reference)
{
    double best = 0;
    for (qsizetype offset = 0; offset + sample.size() <= reference.size(); ++offset) {
        int total = 0;
        for (int part = 0; part < 3; ++part) {
            const auto first = part * sample.size() / 3;
            const auto end = (part + 1) * sample.size() / 3;
            int errors = 0;
            for (auto i = first; i < end; ++i)
                errors += std::popcount(sample[i] ^ reference[i + offset]);
            if (errors > (end - first) * 32 * 0.23)
                break;
            total += errors;
            if (part == 2)
                best = std::max(best, 1.0 - total / (32.0 * sample.size()));
        }
    }
    return best;
}

QVariantMap recognize(const QString &source, qint64 positionMs, int audioTrack,
                      const QVariantList &references, bool trustedLocalStream,
                      const std::atomic_bool &cancelled)
{
    if (audioTrack < 0 || positionMs < 0)
        return response("unavailable", "No internal audio track is selected.");
    if (references.isEmpty())
        return response("unavailable", "No local soundtrack tracks are available.");

    const bool stream = trustedLocalStream && validStream(source);
    const QString media = stream ? source : localFile(source);
    if (media.isEmpty())
        return response("unavailable", "This playback source cannot be sampled locally.");
    const Analyzer analyzer{cancelled};
    if (analyzer.ffmpeg.isEmpty())
        return response("unavailable", "Soundtrack matching needs FFmpeg with Chromaprint.");

    Fingerprint sample;
    const auto start = std::max<qint64>(0, positionMs - sampleSeconds * 500);
    if (!analyzer.decode(media, stream, start, sampleSeconds, std::max(0, audioTrack - 1), sample))
        return response("unavailable", "Could not fingerprint the selected audio with FFmpeg.");
    const auto empty = response("empty", "No confident soundtrack match here.");
    if (sample.size() < minimumFrames || QSet<quint32>(sample.cbegin(), sample.cend()).size() < 16)
        return empty;

    double best = 0, runner = 0;
    QVariantMap winner;
    QSet<QString> seen;
    bool compared = false;
    for (const auto &item : references) {
        if (analyzer.stopped())
            return response("error", "Soundtrack matching timed out.");
        const QVariantMap candidate = item.toMap();
        const QString path = localFile(candidate.value("path").toString());
        if (path.isEmpty() || path == media || seen.contains(path)
            || candidate.value("title").toString().trimmed().isEmpty())
            continue;
        seen.insert(path);
        Fingerprint reference;
        if (!analyzer.decode(path, false, 0, referenceSeconds, 0, reference)
            || reference.size() < sample.size())
            continue;
        compared = true;
        const double score = similarity(sample, reference);
        if (score > best) {
            runner = best;
            best = score;
            winner = candidate;
        } else {
            runner = std::max(runner, score);
        }
    }
    if (analyzer.stopped())
        return response("error", "Soundtrack matching timed out.");
    if (!compared)
        return response("unavailable", "No usable local soundtrack tracks are available.");
    if (best < 0.84 || best - runner < 0.04)
        return empty;

    QVariantMap track{{"source", "local"}, {"score", best}};
    for (const auto &key : {"title", "artist", "album", "artwork", "recordingId", "vinylId"})
        track.insert(key, winner.value(key).toString());
    return {{"status", "ready"}, {"message", QString()}, {"track", track}};
}
} // namespace

SceneAudio::SceneAudio(QObject *parent) : QObject(parent) {}
SceneAudio::~SceneAudio() { cancel(); }

void SceneAudio::cancel()
{
    if (m_cancelled)
        *m_cancelled = true;
    m_cancelled.reset();
}

void SceneAudio::identify(quint64 generation, qint64 positionMs, const QString &mediaSource,
                          int audioTrack, const QVariantList &references, bool trustedLocalStream)
{
    cancel();
    const auto token = m_cancelled = std::make_shared<std::atomic_bool>(false);
    auto *watcher = new QFutureWatcher<QVariantMap>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, token, generation, positionMs] {
        watcher->deleteLater();
        if (*token)
            return;
        m_cancelled.reset();
        Q_EMIT result(generation, positionMs, watcher->result());
    });
    watcher->setFuture(QtConcurrent::run([=, candidates = references.mid(0, maxReferences)] {
        if (*token)
            return QVariantMap{};
        return recognize(mediaSource, positionMs, audioTrack, candidates, trustedLocalStream, *token);
    }));
    Q_EMIT result(generation, positionMs, response("loading", "Matching soundtrack…"));
}
