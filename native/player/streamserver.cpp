#include "streamserver.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QLocale>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QScopedValueRollback>
#include <QSet>
#include <QStandardPaths>
#include <QTcpServer>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include "streampreview.h"
#include <memory>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QtCore/qcoreapplication_platform.h>
#endif

namespace {

#ifndef COLOSSEUM_STREAM_START_TIMEOUT_MS
#define COLOSSEUM_STREAM_START_TIMEOUT_MS 10000
#endif

QString enginePath()
{
#ifdef Q_OS_ANDROID
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid()) return {};
    const auto info = context.callObjectMethod("getApplicationInfo", "()Landroid/content/pm/ApplicationInfo;");
    if (!info.isValid()) return {};
    const auto dir = info.getObjectField("nativeLibraryDir", "Ljava/lang/String;").toString();
    return dir.isEmpty() ? QString() : dir + QStringLiteral("/libcolosseum_stream.so");
#else
#if defined(Q_OS_WIN)
    const QString name = QStringLiteral("/colosseum-stream.exe");
#else
    const QString name = QStringLiteral("/colosseum-stream");
#endif
    const QString chosen = qEnvironmentVariable("COLOSSEUM_STREAM_SERVER");
    if (!chosen.isEmpty() && QFileInfo::exists(chosen + name))
        return chosen + name;
    return QCoreApplication::applicationDirPath() + name;
#endif
}

QString engineUnavailableMessage()
{
    return QStringLiteral("Streaming engine unavailable. Repair or reinstall Colosseum.");
}

// Earlier versions streamed through Stremio's runtime, which left gigabytes here.
void removeStremioLeftovers(const QString &cacheDir)
{
    QThreadPool::globalInstance()->start([cacheDir] {
        const QDir dir(cacheDir);
        QDir(dir.filePath(QStringLiteral("stremio-cache"))).removeRecursively();
        QFile::remove(dir.filePath(QStringLiteral("server-colosseum.js")));
        QFile::remove(dir.filePath(QStringLiteral("server-settings.json")));
    });
}

constexpr qsizetype maxManifestBytes = 4 * 1024 * 1024;
constexpr qsizetype maxBundledSubtitles = 16;
constexpr qint64 maxSubtitleBytes = 2 * 1024 * 1024;

QJsonArray manifestFiles(const QByteArray &bytes, const QString &hash)
{
    if (bytes.size() > maxManifestBytes)
        return {};
    const auto document = QJsonDocument::fromJson(bytes);
    const auto object = document.object();
    const auto identity = object.value(QStringLiteral("infoHash"));
    const auto files = object.value(QStringLiteral("files")).toArray();
    if (!document.isObject() || files.size() > 20000
        || (!identity.isUndefined()
            && (!identity.isString() || (!identity.toString().isEmpty()
                && identity.toString().compare(hash, Qt::CaseInsensitive) != 0))))
        return {};
    return files;
}

QString manifestPath(QString path)
{
    static const QRegularExpression drivePrefix(QStringLiteral("^[A-Za-z]:"));
    path.replace(QLatin1Char('\\'), QLatin1Char('/'));
    if (path.isEmpty() || path.size() > 2048 || QDir::isAbsolutePath(path)
        || path.contains(QChar::Null) || path.split('/').contains(QStringLiteral(".."))
        || drivePrefix.match(path).hasMatch())
        return {};
    return path;
}

bool isVideoSuffix(const QString &suffix)
{
    static const QSet<QString> suffixes = {
        QStringLiteral("mkv"), QStringLiteral("mp4"), QStringLiteral("m4v"),
        QStringLiteral("avi"), QStringLiteral("mov"), QStringLiteral("wmv"),
        QStringLiteral("webm"), QStringLiteral("ts"), QStringLiteral("m2ts"),
        QStringLiteral("mpg"), QStringLiteral("mpeg"), QStringLiteral("asf"),
        QStringLiteral("flv"), QStringLiteral("ogv"), QStringLiteral("vob"),
        QStringLiteral("3gp"), QStringLiteral("rm"), QStringLiteral("rmvb")
    };
    return suffixes.contains(suffix.toLower());
}

QString subtitleLanguage(QString label)
{
    static const QRegularExpression separators(QStringLiteral(R"([.\s_-]+)"));
    static const QRegularExpression modifiers(
        QStringLiteral(R"(\b(sdh|hi|hearing impaired|forced|cc)\b)"));
    static const QRegularExpression regionName(
        QStringLiteral(R"(^(canadian|latin american|brazilian|european|british|american|traditional|simplified) )"));
    // Qt provides both ISO language codes and English language names.
    static const auto languageNames = [] {
        QHash<QString, QLocale::Language> names;
        for (int i = QLocale::C + 1; i <= QLocale::LastLanguage; ++i) {
            const auto language = static_cast<QLocale::Language>(i);
            names.insert(QLocale::languageToString(language).toLower(), language);
        }
        return names;
    }();

    label = label.toLower();
    label.replace(separators, QStringLiteral(" "));
    // 'hi' alone may mean Hindi. In a label such as 'SDH.eng.HI' it is a modifier.
    if (label.trimmed() != QStringLiteral("hi"))
        label.remove(modifiers);
    label = label.simplified();
    label.remove(regionName);
    auto language = languageNames.value(label, QLocale::AnyLanguage);
    if (language == QLocale::AnyLanguage) {
        constexpr auto codes = QLocale::ISO639Part1 | QLocale::ISO639Part2;
        language = QLocale::codeToLanguage(label, codes);
        const auto split = label.indexOf(' ');
        if (language == QLocale::AnyLanguage && (split == 2 || split == 3)
            && QLocale::codeToTerritory(QStringView(label).mid(split + 1)) != QLocale::AnyTerritory)
            language = QLocale::codeToLanguage(QStringView(label).left(split), codes);
    }
    if (language == QLocale::C || language == QLocale::AnyLanguage)
        return {};
    return QLocale::languageToCode(language, QLocale::ISO639Part2B | QLocale::ISO639Part2T
                                   | QLocale::ISO639Part1);
}

bool safeSidecarPath(const QString &path)
{
    static const QRegularExpression unsafeName(QStringLiteral(R"([<>:"|?*#%]|[\p{Cc}\p{Cf}])"));
    if (path.isEmpty() || unsafeName.match(path).hasMatch())
        return false;
    for (const auto &part : path.split('/')) {
        if (part.isEmpty() || part == QStringLiteral(".")
            || part.endsWith(QLatin1Char('.')) || part != part.trimmed())
            return false;
    }
    return true;
}

QVariantList findBundledSubtitles(const QByteArray &bytes, const QString &hash, int videoIndex)
{
    static const QRegularExpression hashPattern(QStringLiteral("^[0-9a-f]{40}$"));
    static const QRegularExpression delimiters(QStringLiteral(R"([.\s_-]+)"));
    static const QRegularExpression modifierOnly(
        QStringLiteral(R"(^(?:(?:sdh|hi|forced|cc)(?:[.\s_-]+|$))+$)"),
        QRegularExpression::CaseInsensitiveOption);
    if (!hashPattern.match(hash).hasMatch())
        return {};
    const auto files = manifestFiles(bytes, hash);
    if (videoIndex < 0 || videoIndex >= files.size())
        return {};

    // The engine serves the position in files[], independent of any fields in a row.
    QStringList paths;
    paths.reserve(files.size());
    QHash<QString, int> videoStems;
    int videoCount = 0;
    for (const auto &file : files) {
        const auto row = file.toObject();
        const auto path = manifestPath(row.value("path").toString(row.value("name").toString()));
        if (path.isEmpty())
            return {};
        paths.append(path);
        const QFileInfo entry(path);
        if (isVideoSuffix(entry.suffix())) {
            ++videoCount;
            ++videoStems[entry.path().toCaseFolded() + '/' + entry.completeBaseName().toCaseFolded()];
        }
    }

    const QFileInfo video(paths.at(videoIndex));
    const auto videoName = video.completeBaseName();
    const auto videoStem = videoName.toCaseFolded();
    const auto videoDir = video.path().toCaseFolded();
    if (!safeSidecarPath(paths.at(videoIndex)) || !isVideoSuffix(video.suffix()) || videoStem.isEmpty()
        || files.at(videoIndex).toObject().value(QStringLiteral("length")).toInteger(-1) <= 0
        || videoStems.value(videoDir + '/' + videoStem) != 1)
        return {};
    // QFileInfo reports "." as the parent of root-level torrent files.
    const auto relativeDir = videoDir == QStringLiteral(".") ? QString() : videoDir + '/';
    const auto subsDir = relativeDir + QStringLiteral("subs");
    const auto subtitlesDir = relativeDir + QStringLiteral("subtitles");

    QVariantList named;
    QVariantList unnamed;
    for (int index = 0; index < paths.size(); ++index) {
        const auto &path = paths.at(index);
        const QFileInfo subtitle(path);
        if (subtitle.suffix().compare(QStringLiteral("srt"), Qt::CaseInsensitive) != 0
            || !safeSidecarPath(path))
            continue;
        const auto length = files.at(index).toObject().value(QStringLiteral("length")).toInteger(-1);
        if (length <= 0 || length > maxSubtitleBytes)
            continue;
        const auto folder = subtitle.path().toCaseFolded();
        const bool videoSubtitleFolder = folder == subsDir + '/' + videoStem
            || folder == subtitlesDir + '/' + videoStem;
        const bool subtitleFolder = folder == subsDir || folder == subtitlesDir || videoSubtitleFolder;
        if (folder != videoDir && !subtitleFolder)
            continue;

        const auto title = subtitle.completeBaseName();
        const auto stem = title.toCaseFolded();
        QString label;
        if (stem.startsWith(videoStem) && stem.size() > videoStem.size()) {
            // Use a delimiter at the boundary; "Episode1" cannot claim "Episode10.en".
            const auto boundary = delimiters.match(title, videoName.size(),
                                                   QRegularExpression::NormalMatch,
                                                   QRegularExpression::AnchorAtOffsetMatchOption);
            if (boundary.hasMatch())
                label = title.mid(boundary.capturedEnd());
        }
        auto language = subtitleLanguage(label);
        if (stem != videoStem && (label.isEmpty()
                || (language.isEmpty() && !modifierOnly.match(label).hasMatch()))) {
            if (!videoSubtitleFolder && videoCount != 1)
                continue;
            label = title;
            language = subtitleLanguage(label);
            if (language.isEmpty() && !modifierOnly.match(label).hasMatch())
                continue;
        }

        // A more specific video stem owns the sidecar in a multi-video torrent.
        if (videoCount > 1 && stem != videoStem) {
            bool otherVideo = videoStems.contains(folder + '/' + stem)
                || videoStems.contains(videoDir + '/' + stem);
            if (!label.isEmpty() && !videoSubtitleFolder) {
                auto boundaries = delimiters.globalMatch(stem, videoStem.size() + 1);
                while (!otherVideo && boundaries.hasNext()) {
                    const auto start = boundaries.next().capturedStart();
                    otherVideo = videoStems.contains(videoDir + '/' + stem.left(start))
                        || videoStems.contains(folder + '/' + stem.left(start));
                }
            }
            if (otherVideo)
                continue;
        }

        // Prefer an explicit label over an otherwise identical generic movie-stem
        // file. The loader compares actual bytes to decide whether they duplicate.
        auto &candidates = label.isEmpty() ? unnamed : named;
        if (candidates.size() < maxBundledSubtitles)
            candidates.append(QVariantMap{{"fileIdx", index},
                {"title", label.isEmpty() ? title : label}, {"language", language}});
    }
    named.append(unnamed.mid(0, qMax<qsizetype>(0, maxBundledSubtitles - named.size())));
    return named;
}

} // namespace

StreamServer::StreamServer(QObject *parent)
    : StreamServer(0, parent)
{
}

StreamServer::StreamServer(quint16 servicePort, QObject *parent, const QString &cacheDirectory)
    : QObject(parent), m_servicePort(servicePort), m_cacheDirectory(cacheDirectory)
{
    m_nam = new QNetworkAccessManager(this);
    connect(this, &StreamServer::readyChanged, this, [this] {
        if (!ready() && StreamPreview::owner == this)
            StreamPreview::owner.clear();
    });
    connect(this, &StreamServer::streamReady, this, [this](const QString &url) {
        ++StreamPreview::generation; // Even a reload of the same URL revokes outstanding reads.
        StreamPreview::active = QUrl(url);
        StreamPreview::owner = ready() ? this : nullptr;
    });
}

StreamServer::~StreamServer()
{
    clearWarmSource();
    for (const auto &token : m_scoped.keys()) cancelRequest(token);
    if (m_proc) {
        // Teardown is not a startup failure. Disconnect lifecycle callbacks before
        // stopping the owned runtime so an intentional exit cannot emit the
        // fail-before-ready warning path while this object is being destroyed.
        disconnect(m_proc, nullptr, this, nullptr);
#ifdef Q_OS_WIN
        // The engine is a console process without a WM_CLOSE handler.
        // QProcess::terminate cannot stop it on Windows; waiting only delays exit.
        m_proc->kill();
        m_proc->waitForFinished(2000);
#else
        m_proc->terminate();
        if (!m_proc->waitForFinished(2000)) {
            m_proc->kill();
            m_proc->waitForFinished(2000);
        }
#endif
    }
}

void StreamServer::setEngineUnavailable(bool unavailable)
{
    if (m_engineUnavailable == unavailable)
        return;
    m_engineUnavailable = unavailable;
    Q_EMIT engineUnavailableChanged();
}

void StreamServer::markEngineUnavailable(const QString &message)
{
    // Requests queued before a terminal startup failure belong to the failed
    // attempt. Do not replay them later if the installation is repaired.
    // A startup triggered solely by warmSource() stays silent.
    const bool suppressError = m_warmOnlyStartup && m_pending.isEmpty() && m_scoped.isEmpty();
    const bool notifyLegacy = !suppressError && (!m_pending.isEmpty() || m_scoped.isEmpty());
    m_warmOnlyStartup = false;
    clearWarmSource();
    m_pending.clear();
    const auto requests = m_scoped;
    for (auto it = requests.cbegin(); it != requests.cend(); ++it)
        failRequest(it.key(), it->generation, message);
    setEngineUnavailable(true);
    if (notifyLegacy) Q_EMIT streamError(message);
}

void StreamServer::warmUp()
{
#ifndef Q_OS_ANDROID
    m_warmOnlyStartup = false;
    ensureStarted();
#endif
}

#ifdef Q_OS_ANDROID
void StreamServer::setForegroundProbe(std::function<bool()> probe)
{
    m_foregroundProbe = std::move(probe);
}

void StreamServer::setForeground(bool foreground)
{
    if (m_foreground == foreground) return;
    m_foreground = foreground;
    if (foreground) return;
    stopDemand();
    if (!m_backgroundDownloads) stopFetchDemand();
}

void StreamServer::setBackgroundDownloadsActive(bool active)
{
    m_backgroundDownloads = active;
    if (!active && !m_foreground) stopFetchDemand();
}

void StreamServer::stopDemand()
{
    ++m_playGeneration;
    m_pending.removeIf([](const Pending &p) { return !p.fetch; });
    unwatchStats();
    clearWarmSource();
    parkIfIdle();
}

void StreamServer::stopFetchDemand()
{
    ++m_fetchGeneration;
    m_pending.removeIf([](const Pending &p) { return p.fetch; });
    parkIfIdle();
}

void StreamServer::parkIfIdle()
{
    // Never retire a book's loopback URLs or interrupt a download with an OS lease
    // when the video player goes away. The next foreground play gets a fresh URL.
    if (m_foreground || m_backgroundDownloads || !m_scoped.isEmpty() || !m_proc) return;
    auto *process = m_proc;
    m_proc = nullptr;
    disconnect(process, nullptr, this, nullptr);
    connect(process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished),
            process, &QObject::deleteLater);
    process->kill();
    if (process->state() == QProcess::NotRunning) process->deleteLater();
    const bool wasReady = ready(), wasStarting = m_starting;
    m_port = -1;
    m_starting = false;
    if (wasReady) Q_EMIT readyChanged();
    if (wasStarting) Q_EMIT startingChanged();
}
#endif

void StreamServer::cancelRequest(const QString &token)
{
    auto it = m_scoped.find(token);
    if (it == m_scoped.end()) return;
    const auto reply = it->reply;
    m_scoped.erase(it);
    if (reply) { reply->disconnect(this); reply->abort(); reply->deleteLater(); }
#ifdef Q_OS_ANDROID
    if (!m_foreground) QTimer::singleShot(0, this, &StreamServer::parkIfIdle);
#endif
    // The shared engine owns its swarm/disk cache. Never remove a torrent here:
    // Theatre or downloads may still be using it.
}

void StreamServer::failRequest(const QString &token, quint64 generation, const QString &message)
{
    const auto it = m_scoped.constFind(token);
    if (it == m_scoped.cend() || it->generation != generation) return;
    cancelRequest(token);
    Q_EMIT torrentRequestError(token, message);
}

void StreamServer::requestManifest(const QString &token, const QString &infoHash)
{
    requestMagnetManifest(token, infoHash, {});
}

void StreamServer::requestMagnetManifest(const QString &token, const QString &infoHash, const QString &magnet)
{
    cancelRequest(token);
    if (token.isEmpty() || token.size() > 128 || m_scoped.size() >= 32) {
        QTimer::singleShot(0, this, [this, token] {
            if (!m_scoped.contains(token)) Q_EMIT torrentRequestError(token, QStringLiteral("Invalid or excess torrent request."));
        });
        return;
    }
    const auto hash = infoHash.toLower();
    const auto generation = ++m_requestGeneration;
    ScopedRequest request; request.hash = hash; request.generation = generation; request.magnet = magnet;
    m_scoped.insert(token, request);
    const QUrl magnetUrl(magnet);
    if (!QRegularExpression(QStringLiteral("^[0-9a-f]{40}$")).match(hash).hasMatch()
        || (!magnet.isEmpty() && (magnet.size()>8192 || magnetUrl.scheme()!="magnet"
            || QUrlQuery(magnetUrl).queryItemValue("xt").toLower()!=QStringLiteral("urn:btih:")+hash))) {
        QTimer::singleShot(0, this, [this, token, generation] { failRequest(token, generation, QStringLiteral("Invalid torrent hash.")); });
        return;
    }
    QTimer::singleShot(30000, this, [this, token, generation] {
        const auto it = m_scoped.constFind(token);
        if (it != m_scoped.cend() && it->generation == generation && it->files.isEmpty())
            failRequest(token, generation, QStringLiteral("Torrent metadata timed out."));
    });
    if (ready()) startManifest(token, generation);
    else {
        m_warmOnlyStartup = false;
        ensureStarted();
    }
}

void StreamServer::startManifest(const QString &token, quint64 generation)
{
    auto it = m_scoped.find(token);
    if (it == m_scoped.end() || it->generation != generation || it->started || !ready()) return;
    it->started = true; it->port = m_port;
    const auto hash = it->hash;
    const int requestPort = it->port;
    const QUrl endpoint(QStringLiteral("http://127.0.0.1:%1/%2/create").arg(m_port).arg(hash));
    QNetworkRequest request(endpoint);
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setTransferTimeout(20000);
    const auto payload=it->magnet.isEmpty()?QByteArrayLiteral("{}"):
        QJsonDocument(QJsonObject{{"torrent",it->magnet}}).toJson(QJsonDocument::Compact);
    auto *reply = m_nam->post(request, payload);
    it->reply = reply;
    auto bytes = std::make_shared<QByteArray>();
    connect(reply, &QNetworkReply::readyRead, this, [reply, bytes] {
        bytes->append(reply->readAll());
        if (bytes->size() > maxManifestBytes) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, token, generation, reply, bytes, hash, endpoint, requestPort] {
        auto current = m_scoped.find(token);
        if (current == m_scoped.end() || current->generation != generation || current->reply != reply) return;
        const auto networkError = reply->error();
        bytes->append(reply->readAll()); current->reply = nullptr;
        reply->deleteLater();
        if (networkError == QNetworkReply::ConnectionRefusedError) {
            // The listener can disappear after readiness. Keep this token and
            // generation pending until the shared server recovery path is done.
            current->started = false;
            current->port = -1;
            if (m_port == requestPort)
                recoverDeadServer(requestPort);
            else if (m_port > 0)
                startManifest(token, generation);
            else
                ensureStarted();
            return;
        }
        if (networkError != QNetworkReply::NoError || reply->url() != endpoint
            || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 200
            || reply->attribute(QNetworkRequest::RedirectionTargetAttribute).isValid()
            || bytes->size() > maxManifestBytes) {
            failRequest(token, generation, QStringLiteral("Torrent metadata is unavailable.")); return;
        }
        const auto files = manifestFiles(*bytes, hash);
        if (files.isEmpty()) {
            failRequest(token, generation, QStringLiteral("Torrent file manifest is invalid.")); return;
        }
        QVariantList admitted;
        for (int index = 0; index < files.size(); ++index) {
            auto row = files[index].toObject().toVariantMap();
            const auto path = manifestPath(row.value(QStringLiteral("path"), row.value(QStringLiteral("name"))).toString());
            if (path.isEmpty() || row.value(QStringLiteral("length")).toLongLong() <= 0) {
                failRequest(token, generation, QStringLiteral("Torrent file manifest is invalid.")); return;
            }
            row.insert(QStringLiteral("fileIdx"), index);
            row.insert(QStringLiteral("path"), path);
            admitted.append(row);
        }
        current->files = admitted;
        // A validated scoped response is health evidence even when the
        // best-effort /settings request failed. A later outage is independent.
        m_consecutiveHealthRestarts = 0;
        Q_EMIT torrentManifestReady(token, hash, admitted);
    });
}

void StreamServer::requestFile(const QString &token, const QString &infoHash, int fileIdx)
{
    const auto it = m_scoped.constFind(token);
    if (it == m_scoped.cend() || it->hash != infoHash.toLower() || it->files.isEmpty()
        || fileIdx < 0 || fileIdx >= it->files.size() || it->port != m_port || !ready()) {
        Q_EMIT torrentRequestError(token, QStringLiteral("The selected torrent file was not admitted for this request."));
        return;
    }
    const auto hash = it->hash;
    const auto url = streamUrl(hash, fileIdx);
    Q_EMIT torrentStreamReady(token, url, hash, fileIdx);
}

void StreamServer::prepareFile(const QString &token, const QString &infoHash, int fileIdx)
{
    const auto it = m_scoped.find(token);
    if (it == m_scoped.end() || it->hash != infoHash.toLower() || fileIdx < 0
        || fileIdx >= it->files.size() || it->port != m_port || !ready()) {
        Q_EMIT torrentRequestError(token, QStringLiteral("The selected torrent file was not admitted for this request."));
        return;
    }
    const auto hash = it->hash;
    const auto generation = it->generation;
    const auto url = streamUrl(hash, fileIdx);
    const qint64 opening = qMin<qint64>(1024 * 1024, it->files[fileIdx].toMap().value(QStringLiteral("length")).toLongLong());
    QNetworkRequest request{QUrl(url)};
    request.setRawHeader("Range", "bytes=0-" + QByteArray::number(opening - 1));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setTransferTimeout(20000);         // silence, not slowness
    auto *reply = m_nam->get(request);
    it->reply = reply;
    auto got = std::make_shared<qint64>(0);
    connect(reply, &QNetworkReply::readyRead, this, [reply, got] { *got += reply->readAll().size(); });
    connect(reply, &QNetworkReply::finished, this, [this, token, generation, reply, got, opening, hash, url, fileIdx] {
        const auto current = m_scoped.find(token);
        if (current == m_scoped.end() || current->generation != generation || current->reply != reply) return;
        *got += reply->readAll().size();
        current->reply = nullptr;
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError || *got != opening) {
            failRequest(token, generation, QStringLiteral("The torrent file did not start."));
            return;
        }
        if (!m_preparedHash.isEmpty() && m_preparedHash != hash) queueFiles(m_preparedHash, {});
        m_preparedHash = hash;
        queueFiles(hash, {fileIdx});
        Q_EMIT torrentStreamReady(token, url, hash, fileIdx);
    });
}

void StreamServer::queueFiles(const QString &infoHash, const QList<int> &files, bool audiobook)
{
    if (!ready()) return;
    QJsonArray list;
    for (int file : files) list.append(file);
    QUrl url(QStringLiteral("http://127.0.0.1:%1/%2/next").arg(m_port).arg(infoHash));
    if (audiobook) url.setQuery(QStringLiteral("audiobook=1"));
    QNetworkRequest request{url};
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setTransferTimeout(5000);
    auto *reply = m_nam->post(request, QJsonDocument(QJsonObject{{"files", list}}).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, reply, &QObject::deleteLater);
}

void StreamServer::ensureStarted()
{
    if (m_proc || m_starting || m_port > 0)
        return;

    // A previous failed attempt may have happened before the user repaired the
    // installation. A new attempt gets a clean state.
    setEngineUnavailable(false);
    m_starting = true;
    Q_EMIT startingChanged();

    if (m_servicePort == 0) {
        launchChild();
        return;
    }

    // Tests name a port where their own engine is already listening.
    QNetworkRequest probe(QUrl(QStringLiteral("http://127.0.0.1:%1/settings").arg(m_servicePort)));
    probe.setTransferTimeout(1500);
    QNetworkReply *r = m_nam->get(probe);
    connect(r, &QNetworkReply::finished, this, [this, r]() {
        r->deleteLater();
        if (r->error() == QNetworkReply::NoError) {
            m_port = m_servicePort;
            setEngineUnavailable(false);
            m_starting = false;
            qInfo("[stream] using the engine already on port %d", m_port);
            Q_EMIT readyChanged();
            Q_EMIT startingChanged();
            pushTunedSettings();   // flushes pending once the caps have landed
            return;
        }
        launchChild();
    });
}

void StreamServer::launchChild()
{
    const QString engine = enginePath();
    if (!QFileInfo::exists(engine)) {
        m_starting = false;
        Q_EMIT startingChanged();
        markEngineUnavailable(engineUnavailableMessage());
        return;
    }

    const QString cacheDir = m_cacheDirectory.isEmpty()
        ? QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/colosseum-stream")
        : m_cacheDirectory;
    QDir().mkpath(cacheDir);

    removeStremioLeftovers(cacheDir);

    QTcpServer portReservation;
    if (!portReservation.listen(QHostAddress::LocalHost, 0)) {
        m_starting = false;
        Q_EMIT startingChanged();
        markEngineUnavailable(engineUnavailableMessage());
        return;
    }
    const int childPort = portReservation.serverPort();
    portReservation.close();

    m_stdoutBuf.clear();
    m_proc = new QProcess(this);
    // Relative folders keep non-ASCII user names off the command line.
    m_proc->setWorkingDirectory(cacheDir);
    m_proc->setProgram(engine);
    QStringList arguments{QStringLiteral("--port"), QString::number(childPort),
                          QStringLiteral("--cache"), QStringLiteral("small-engine")};
    // Diagnostics name every torrent played, so only Colosseum Developer keeps them.
#ifdef COLOSSEUM_DEVELOPER_EDITION
    const bool log = true;
#else
    const bool log = qEnvironmentVariableIsSet("COLOSSEUM_STREAM_LOG");
#endif
    if (log)
        arguments << QStringLiteral("--log") << QStringLiteral("stream-log");
    m_proc->setArguments(arguments);
    m_proc->setProcessChannelMode(QProcess::MergedChannels);

    connect(m_proc, &QProcess::readyReadStandardOutput, this, &StreamServer::onStdout);
    QProcess *process = m_proc;
    const auto failBeforeReady = [this](QProcess *failedProcess) {
        if (m_proc != failedProcess || !failedProcess || m_port > 0)
            return;
        m_port = -1;
        m_starting = false;
        m_proc->deleteLater();
        m_proc = nullptr;
        Q_EMIT readyChanged();
        Q_EMIT startingChanged();
        if (!m_engineUnavailable)
            markEngineUnavailable(engineUnavailableMessage());
    };

    connect(process, &QProcess::errorOccurred, this,
            [this, process, failBeforeReady](QProcess::ProcessError error) {
        // FailedToStart can report only errorOccurred(), without a finished()
        // signal. Clean up the terminal process here so a later play() can retry.
        if (m_proc == process && process->state() == QProcess::NotRunning) {
            qWarning("[stream] engine failed before ready: %s", qUtf8Printable(process->errorString()));
            failBeforeReady(process);
        } else if (error == QProcess::FailedToStart) {
            qWarning("[stream] engine reported FailedToStart while still active");
        }
    });
    connect(process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
            [this, process, failBeforeReady](int, QProcess::ExitStatus) {
                if (m_proc != process)
                    return;
                const bool failedBeforeReady = m_port <= 0;
                if (failedBeforeReady) {
                    failBeforeReady(process);
                    return;
                }
                m_port = -1;
                m_starting = false;
                // Reset the handle so a later play() can relaunch the engine. Without this,
                // m_proc stays non-null after the engine exits and
                // ensureStarted()'s `if (m_proc) return` wedges streaming dead until app restart.
                if (m_proc) { m_proc->deleteLater(); m_proc = nullptr; }
                Q_EMIT readyChanged();
                Q_EMIT startingChanged();
            });

    QTimer::singleShot(COLOSSEUM_STREAM_START_TIMEOUT_MS, process, [this, process]() {
        if (m_proc != process || m_port > 0 || process->state() == QProcess::NotRunning)
            return;
        qWarning("[stream] engine startup timed out before opening its HTTP listener");
        process->kill();
    });

    qInfo("[stream] launching %s", qUtf8Printable(m_proc->program()));
    m_proc->start();
}

void StreamServer::onStdout()
{
    m_stdoutBuf += QString::fromUtf8(m_proc->readAllStandardOutput());

    if (m_port <= 0) {
        // "EngineFS server started at http://127.0.0.1:11470"
        static const QRegularExpression re(
            QStringLiteral("EngineFS server started at http://127\\.0\\.0\\.1:(\\d+)"));
        const auto m = re.match(m_stdoutBuf);
        if (m.hasMatch()) {
            m_port = m.captured(1).toInt();
            setEngineUnavailable(false);
            m_starting = false;
            qInfo("[stream] ready on port %d", m_port);
            Q_EMIT readyChanged();
            Q_EMIT startingChanged();
            pushTunedSettings();   // flushes pending once the caps have landed
        }
    }
    // A partial piece is still invisible to both mpv and Read Along. Deliver
    // progress once per complete line, even on a split or batched pipe read.
    if (m_port > 0) {
        static const QRegularExpression progress(QStringLiteral("^Audio buffering ([0-9a-f]{40})/([0-9]+)$"));
        for (auto end = m_stdoutBuf.indexOf('\n'); end >= 0; end = m_stdoutBuf.indexOf('\n')) {
            const auto m = progress.match(m_stdoutBuf.left(end).trimmed());
            m_stdoutBuf.remove(0, end + 1);
            if (m.hasMatch())
                Q_EMIT audiobookProgress(streamUrl(m.captured(1), m.captured(2).toInt()) + QStringLiteral("?audiobook=1"));
        }
    }
    // keep the buffer from growing unbounded once we're up
    if (m_stdoutBuf.size() > 8192)
        m_stdoutBuf = m_stdoutBuf.right(2048);
}

QString StreamServer::streamUrl(const QString &infoHash, int fileIdx) const
{
    if (m_port <= 0 || infoHash.isEmpty() || fileIdx < 0)
        return {};
    return QStringLiteral("http://127.0.0.1:%1/%2/%3")
        .arg(m_port)
        .arg(infoHash.toLower())
        .arg(fileIdx);
}

QVariantList StreamServer::bundledSubtitles(const QString &videoUrl) const
{
    return videoUrl == m_readySubtitles.first ? m_readySubtitles.second : QVariantList{};
}

void StreamServer::play(const QString &infoHash, int fileIdx)
{
#ifdef Q_OS_ANDROID
    if (m_foregroundProbe) setForeground(m_foregroundProbe());
    if (!m_foreground) return;
#endif
    if (infoHash.isEmpty()) {
        Q_EMIT streamError(QStringLiteral("This source has no torrent hash to play."));
        return;
    }
    const QString hash = infoHash.toLower();
    if (m_warm.active()) {
        if (m_warm.infoHash == hash && m_warm.fileIdx == fileIdx) {
            // Play adopts the matching warm-up so a subsequent cancel from closing
            // the source list cannot abort the opening fetch.
            m_warm.promoted = true;
        } else {
            clearWarmSource();
        }
    }
    m_warmOnlyStartup = false;
    const Pending pending{infoHash, fileIdx, false, ++m_playGeneration};
    if (m_port > 0) {
        registerThenReady(pending);
        return;
    }
    m_pending.append(pending);
    ensureStarted();
}

void StreamServer::prefetch(const QString &infoHash, int fileIdx)
{
#ifdef Q_OS_ANDROID
    if (m_foregroundProbe) setForeground(m_foregroundProbe());
    if (!m_foreground && !m_backgroundDownloads) return;
#endif
    if (infoHash.isEmpty()) {
        Q_EMIT streamError(QStringLiteral("This source has no torrent hash to fetch."));
        return;
    }
    m_warmOnlyStartup = false;
    if (m_port > 0) {
        registerThenReady({infoHash, fileIdx, true, m_fetchGeneration});
        return;
    }
    m_pending.append({infoHash, fileIdx, true, m_fetchGeneration});
    ensureStarted();
}

void StreamServer::warmSource(const QString &infoHash, int fileIdx)
{
#ifdef Q_OS_ANDROID
    if (m_foregroundProbe) setForeground(m_foregroundProbe());
    if (!m_foreground) return;
#endif
    const QString hash = infoHash.toLower();
    if (hash.isEmpty() || fileIdx < 0) {
        cancelWarmSource();
        return;
    }
    if (m_warm.active() && m_warm.infoHash == hash && m_warm.fileIdx == fileIdx)
        return;
    clearWarmSource();
    m_warm.generation = ++m_warmGeneration;
    m_warm.infoHash = hash;
    m_warm.fileIdx = fileIdx;
    m_warm.waitingForEngine = (m_port <= 0);
    if (m_port > 0) {
        startWarmSource(m_warm.generation);
        return;
    }
    if (!m_proc && !m_starting)
        m_warmOnlyStartup = true;
    ensureStarted();
}

void StreamServer::cancelWarmSource()
{
    if (!m_warm.active() || m_warm.promoted)
        return;
    clearWarmSource();
}

void StreamServer::clearWarmSource()
{
    const auto createReply = m_warm.createReply;
    const auto rangeReply = m_warm.rangeReply;
    m_warm = {};
    if (createReply) {
        createReply->disconnect(this);
        createReply->abort();
        createReply->deleteLater();
    }
    if (rangeReply) {
        rangeReply->disconnect(this);
        rangeReply->abort();
        rangeReply->deleteLater();
    }
}

void StreamServer::startWarmSource(quint64 generation)
{
    if (!m_warm.active() || m_warm.generation != generation || m_port <= 0)
        return;
    const QString hash = m_warm.infoHash;
    const int fileIdx = m_warm.fileIdx;
    const int requestPort = m_port;
    m_warm.waitingForEngine = false;
    m_warm.port = requestPort;

    const QUrl createUrl(QStringLiteral("http://127.0.0.1:%1/%2/create").arg(requestPort).arg(hash));
    QNetworkRequest createReq(createUrl);
    createReq.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    createReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    createReq.setTransferTimeout(30000);
    QNetworkReply *createReply = m_nam->post(createReq, QByteArrayLiteral("{}"));
    m_warm.createReply = createReply;
    createReply->setReadBufferSize(65536);
    connect(createReply, &QNetworkReply::readyRead, this, [this, createReply, generation]() {
        if (!m_warm.active() || m_warm.generation != generation || m_warm.createReply != createReply)
            return;
        while (createReply->bytesAvailable() > 0 && !createReply->read(65536).isEmpty()) {}
    });
    connect(createReply, &QNetworkReply::finished, this,
            [this, createReply, generation, hash, fileIdx, requestPort]() {
        if (!m_warm.active() || m_warm.generation != generation || m_warm.createReply != createReply) {
            createReply->deleteLater();
            return;
        }
        while (createReply->bytesAvailable() > 0 && !createReply->read(65536).isEmpty()) {}
        const auto err = createReply->error();
        const int status = createReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool redirected = createReply->attribute(QNetworkRequest::RedirectionTargetAttribute).isValid();
        m_warm.createReply = nullptr;
        createReply->deleteLater();
        // Best-effort and silent: drop on any error (including ConnectionRefusedError)
        // without retrying, restarting the engine, or emitting any legacy signal.
        if (err != QNetworkReply::NoError || status != 200 || redirected
            || m_port != requestPort || m_port <= 0) {
            clearWarmSource();
            return;
        }

        const QUrl fileUrl(streamUrl(hash, fileIdx));
        if (fileUrl.isEmpty()) {
            clearWarmSource();
            return;
        }
        QNetworkRequest rangeReq(fileUrl);
        rangeReq.setRawHeader(QByteArrayLiteral("Range"), QByteArrayLiteral("bytes=0-8388607"));
        rangeReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
        rangeReq.setTransferTimeout(30000);
        QNetworkReply *rangeReply = m_nam->get(rangeReq);
        m_warm.rangeReply = rangeReply;
        rangeReply->setReadBufferSize(65536);
        connect(rangeReply, &QNetworkReply::readyRead, this, [this, rangeReply, generation]() {
            if (!m_warm.active() || m_warm.generation != generation || m_warm.rangeReply != rangeReply)
                return;
            while (rangeReply->bytesAvailable() > 0 && !rangeReply->read(65536).isEmpty()) {}
        });
        connect(rangeReply, &QNetworkReply::finished, this, [this, rangeReply, generation]() {
            if (!m_warm.active() || m_warm.generation != generation || m_warm.rangeReply != rangeReply) {
                rangeReply->deleteLater();
                return;
            }
            while (rangeReply->bytesAvailable() > 0 && !rangeReply->read(65536).isEmpty()) {}
            m_warm.rangeReply = nullptr;
            rangeReply->deleteLater();
            clearWarmSource();
        });
    });
}

void StreamServer::flushPending()
{
    m_warmOnlyStartup = false;
    const auto pend = m_pending;
    m_pending.clear();
    for (const Pending &p : pend)
        registerThenReady(p);
    const auto requests = m_scoped;
    for (auto it = requests.cbegin(); it != requests.cend(); ++it)
        if (!it->started) startManifest(it.key(), it->generation);
    if (m_warm.active() && m_warm.waitingForEngine && m_port > 0)
        startWarmSource(m_warm.generation);
}

void StreamServer::registerThenReady(const Pending &pending)
{
    if (pending.generation != (pending.fetch ? m_fetchGeneration : m_playGeneration))
        return;
    const QString hash = pending.infoHash.toLower();
    const int requestPort = m_port;
    // Register the torrent with the engine. We emit the playable URL regardless of the
    // create result — the engine also auto-creates on the first ranged GET that mpv issues — but doing the POST first
    // matches TB2's proven sequence and warms the engine before playback.
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:%1/%2/create").arg(m_port).arg(hash)));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));

    QNetworkReply *reply = m_nam->post(req, QByteArray("{}"));
    // Keep bounded metadata only for playback. Discard excess bytes without
    // aborting registration; the normal ranged video request can still succeed.
    const auto manifest = pending.fetch ? nullptr : std::make_shared<QByteArray>();
    const auto readManifest = [reply, manifest] {
        if (!manifest)
            return;
        const auto room = maxManifestBytes + 1 - manifest->size();
        if (room > 0 && reply->bytesAvailable() > 0)
            manifest->append(reply->read(room));
        while (reply->bytesAvailable() > 0 && !reply->read(65536).isEmpty()) {}
    };
    if (manifest) {
        reply->setReadBufferSize(65536);
        connect(reply, &QNetworkReply::readyRead, this, readManifest);
    }
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, pending, hash, requestPort, endpoint = req.url(), manifest, readManifest]() {
        reply->deleteLater();
        if (pending.generation != (pending.fetch ? m_fetchGeneration : m_playGeneration))
            return;
        readManifest();
        const auto err = reply->error();
        const int fileIdx = pending.fileIdx;
        // A process handle is not a health signal: the runtime can stay alive after losing
        // its listener. Re-queue this request and retire the dead server.
        if (err == QNetworkReply::ConnectionRefusedError) {
            if (m_port > 0 && m_port != requestPort) {
                registerThenReady(pending);
                return;
            }
            m_pending.append(pending);
            if (m_port == requestPort)
                recoverDeadServer(requestPort);
            else
                ensureStarted();
            return;
        }
        if (err != QNetworkReply::NoError) {
            qWarning("[stream] create warning: %s", qUtf8Printable(reply->errorString()));
        } else {
            m_consecutiveHealthRestarts = 0;
        }
        const QString url = streamUrl(hash, fileIdx);
        if (url.isEmpty())
            Q_EMIT streamError(QStringLiteral("Stream engine not ready."));
        else if (pending.fetch)
            Q_EMIT fetchReady(url, hash, fileIdx);
        else {
            QVariantList subtitles;
            if (manifest && err == QNetworkReply::NoError && m_port == requestPort
                && reply->url() == endpoint
                && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200
                && !reply->attribute(QNetworkRequest::RedirectionTargetAttribute).isValid())
                subtitles = findBundledSubtitles(*manifest, hash, fileIdx);
            for (auto &subtitle : subtitles) {
                auto row = subtitle.toMap();
                row.insert(QStringLiteral("url"), streamUrl(hash, row.value(QStringLiteral("fileIdx")).toInt()));
                subtitle = row;
            }
            const QScopedValueRollback<QPair<QString, QVariantList>> delivery(
                m_readySubtitles, {url, std::move(subtitles)});
            Q_EMIT streamReady(url, hash, fileIdx);
        }
    });
}

void StreamServer::recoverDeadServer(int failedPort)
{
    // A delayed reply from the retired generation must never kill its healthy replacement.
    if (m_port != failedPort)
        return;
    if (m_warm.active() && !m_warm.waitingForEngine && m_warm.port == failedPort)
        clearWarmSource();
    const int deadPort = m_port;
    m_port = -1;
    const bool wasStarting = m_starting;
    m_starting = false;
    Q_EMIT readyChanged();
    if (wasStarting)
        Q_EMIT startingChanged();

    if (m_proc) {
        QProcess *deadProcess = m_proc;
        disconnect(deadProcess, nullptr, this, nullptr);
        m_proc = nullptr;
        connect(deadProcess, qOverload<int, QProcess::ExitStatus>(&QProcess::finished),
                deadProcess, &QObject::deleteLater);
        deadProcess->kill();
        if (deadProcess->state() == QProcess::NotRunning)
            deadProcess->deleteLater();
    }

    ++m_consecutiveHealthRestarts;
    if (m_consecutiveHealthRestarts > 1) {
        qWarning("[stream] server on :%d stayed unreachable after restart", deadPort);
        markEngineUnavailable(engineUnavailableMessage());
        return;
    }

    qWarning("[stream] server on :%d is unreachable — restarting", deadPort);
    QTimer::singleShot(0, this, &StreamServer::ensureStarted);
}

void StreamServer::pushTunedSettings()
{
    // The engine's own default is Stremio's 55 connections; 200 keeps heavy 4K files fed.
    // flushPending() waits for this, so the first stream of the session gets it too.
    const int requestPort = m_port;
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:%1/settings").arg(requestPort)));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setTransferTimeout(3000);
    const QByteArray body = QByteArrayLiteral("{\"btMaxConnections\":200}");
    QNetworkReply *r = m_nam->post(req, body);
    connect(r, &QNetworkReply::finished, this, [this, r, requestPort]() {
        const auto err = r->error();
        r->deleteLater();
        if (err == QNetworkReply::ConnectionRefusedError) {
            recoverDeadServer(requestPort);
            return;
        }
        if (err == QNetworkReply::NoError) {
            m_consecutiveHealthRestarts = 0;
            qInfo("[stream] swarm tuning pushed (200 connections)");
        } else {
            qWarning("[stream] swarm tuning push failed (streams keep the default): %s",
                     qUtf8Printable(r->errorString()));
        }
        flushPending();   // tuning is best-effort; playback must never be blocked by it
    });
}

void StreamServer::watchStats(const QString &infoHash, int fileIdx)
{
    if (infoHash.isEmpty() || fileIdx < 0)
        return;
    m_statsHash = infoHash.toLower();
    m_statsIdx = fileIdx;
    m_statsInflight = false;
    if (!m_statsTimer) {
        m_statsTimer = new QTimer(this);
        m_statsTimer->setInterval(1000);   // Popcorn Time's stats cadence (streamer.js updateStats)
        connect(m_statsTimer, &QTimer::timeout, this, &StreamServer::pollStats);
    }
    m_statsTimer->start();
    pollStats();                           // first sample immediately, not one second late
}

void StreamServer::unwatchStats()
{
    if (m_statsTimer)
        m_statsTimer->stop();
    m_statsHash.clear();
    m_statsIdx = -1;
}

void StreamServer::pollStats()
{
    if (m_port <= 0 || m_statsHash.isEmpty() || m_statsInflight)
        return;
    m_statsInflight = true;
    const QString hash = m_statsHash;
    const int idx = m_statsIdx;
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:%1/%2/%3/stats.json")
                                 .arg(m_port).arg(hash).arg(idx)));
    req.setTransferTimeout(900);           // must resolve inside the 1 s cadence
    QNetworkReply *r = m_nam->get(req);
    connect(r, &QNetworkReply::finished, this, [this, r, hash, idx]() {
        m_statsInflight = false;
        r->deleteLater();
        if (hash != m_statsHash || idx != m_statsIdx)   // watch retargeted/stopped mid-flight
            return;
        if (r->error() != QNetworkReply::NoError)
            return;                        // silent miss: the face falls back to its static line
        const QJsonObject o = QJsonDocument::fromJson(r->readAll()).object();
        if (o.isEmpty())
            return;
        QVariantMap stats;
        stats.insert(QStringLiteral("peers"),          o.value(QLatin1String("peers")).toInt());
        stats.insert(QStringLiteral("unchoked"),       o.value(QLatin1String("unchoked")).toInt());
        stats.insert(QStringLiteral("downloaded"),     o.value(QLatin1String("downloaded")).toDouble());
        stats.insert(QStringLiteral("downloadSpeed"),  o.value(QLatin1String("downloadSpeed")).toDouble());
        stats.insert(QStringLiteral("streamProgress"), o.value(QLatin1String("streamProgress")).toDouble());
        stats.insert(QStringLiteral("streamLen"),      o.value(QLatin1String("streamLen")).toDouble());
        Q_EMIT streamStats(hash, idx, stats);
    });
}
