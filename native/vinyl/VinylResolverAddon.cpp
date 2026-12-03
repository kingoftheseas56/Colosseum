#include "VinylResolverAddon.h"
#include "update/UpdateTrust.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QLockFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTimer>
#include <QVersionNumber>
#include <memory>

namespace {
constexpr qint64 maxPackageSize = 25 * 1024 * 1024;
constexpr qint64 maxManifestSize = 8192;

bool writeAtomically(const QString &path, const QByteArray &data)
{
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}

bool newer(const QJsonObject &candidate, const QJsonObject &installed)
{
    return QVersionNumber::fromString(candidate.value("version").toString())
         > QVersionNumber::fromString(installed.value("version").toString());
}
}

QUrl VinylResolverAddon::manifestUrl()
{
    return QUrl(QStringLiteral("https://colosseum-ytdlp.colosseum-watchparty-relay.workers.dev/manifest.json"));
}

QByteArray VinylResolverAddon::publicKey()
{
    return QByteArray::fromHex("27869716d37b1df1c34f1c34cec06ebf71802aa085359137f35b6b46615c1889");
}

bool VinylResolverAddon::supported()
{
#if defined(Q_OS_ANDROID) && (defined(Q_PROCESSOR_ARM_64) || defined(Q_PROCESSOR_X86_64))
    return true;
#elif defined(Q_OS_WIN) && defined(Q_PROCESSOR_X86_64)
    return true;
#elif (defined(Q_OS_MACOS) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))) \
      && (defined(Q_PROCESSOR_X86_64) || defined(Q_PROCESSOR_ARM_64))
    return true;
#else
    return false;
#endif
}

VinylResolverAddon::VinylResolverAddon(QNetworkAccessManager *network, QString directory,
                                       QUrl feed, QByteArray key, QObject *parent)
    : QObject(parent), m_network(network), m_directory(std::move(directory)),
      m_feed(std::move(feed)), m_key(std::move(key))
{
    load();
}

QString VinylResolverAddon::version() const
{
    return archivePath().isEmpty() ? QString() : m_current.value("version").toString();
}

QString VinylResolverAddon::archivePath() const
{
    if (m_current.isEmpty()) return {};
    const QString path = packagePath(m_current);
    const QFileInfo file(path);
    return file.isFile() && !file.isSymLink()
        && file.size() == m_current.value("size").toInteger() ? path : QString();
}

QJsonObject VinylResolverAddon::verifiedManifest(const QJsonObject &manifest) const
{
    const QString version = manifest.value("version").toString();
    const QString digest = manifest.value("sha256").toString();
    const qint64 size = manifest.value("size").toInteger();
    static const QRegularExpression versionPattern(QStringLiteral("\\A20[0-9]{2}\\.(?:[1-9]|1[0-2])\\.(?:[1-9]|[12][0-9]|3[01])\\.[1-9][0-9]{0,5}\\z"));
    static const QRegularExpression digestPattern(QStringLiteral("\\A[0-9a-f]{64}\\z"));
    if (manifest.value("id").toString() != QLatin1String("colosseum.vinyl.ytdlp")
        || !versionPattern.match(version).hasMatch() || !digestPattern.match(digest).hasMatch()
        || size <= 0 || size > maxPackageSize)
        return {};
    const auto signature = QByteArray::fromBase64(manifest.value("signature").toString().toLatin1(),
                                                  QByteArray::AbortOnBase64DecodingErrors);
    const QByteArray signedBytes = "colosseum.vinyl.ytdlp/v1\n" + version.toLatin1()
                                 + '\n' + digest.toLatin1() + '\n' + QByteArray::number(size) + '\n';
    if (!Colosseum::Update::verifyEd25519Raw(signedBytes, signature, m_key, nullptr)) return {};
    return manifest;
}

QString VinylResolverAddon::packagePath(const QJsonObject &manifest) const
{
    return QDir(m_directory).filePath(manifest.value("sha256").toString() + QStringLiteral(".zip"));
}

bool VinylResolverAddon::packageMatches(const QJsonObject &manifest, const QByteArray &data) const
{
    return data.size() == manifest.value("size").toInteger()
        && QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex()
            == manifest.value("sha256").toString().toLatin1();
}

bool VinylResolverAddon::fileMatches(const QJsonObject &manifest) const
{
    if (manifest.isEmpty()) return false;
    QFile file(packagePath(manifest));
    return !QFileInfo(file).isSymLink() && file.open(QIODevice::ReadOnly)
        && file.size() == manifest.value("size").toInteger()
        && Colosseum::Update::sha256(&file, nullptr).toHex() == manifest.value("sha256").toString().toLatin1();
}

void VinylResolverAddon::load()
{
    m_current = {};
    m_previous = {};
    QFile state(QDir(m_directory).filePath(QStringLiteral("installed.json")));
    if (!state.open(QIODevice::ReadOnly) || state.size() > 2 * maxManifestSize) return;
    const auto object = QJsonDocument::fromJson(state.readAll()).object();
    auto current = verifiedManifest(object.value("current").toObject());
    auto previous = verifiedManifest(object.value("previous").toObject());
    if (fileMatches(current)) {
        m_current = current;
        if (fileMatches(previous)) m_previous = previous;
    } else if (fileMatches(previous)) {
        m_current = previous;
    }
}

bool VinylResolverAddon::save(const QJsonObject &current, const QJsonObject &previous) const
{
    const QJsonObject state{{"current", current}, {"previous", previous}};
    return writeAtomically(QDir(m_directory).filePath(QStringLiteral("installed.json")),
                           QJsonDocument(state).toJson(QJsonDocument::Compact));
}

void VinylResolverAddon::prune() const
{
    const QDir dir(m_directory);
    const auto current = m_current.value("sha256").toString();
    const auto previous = m_previous.value("sha256").toString();
    static const QRegularExpression digest(QStringLiteral("\\A[0-9a-f]{64}\\z"));
    const auto entries = dir.entryInfoList({"*.zip", "*.runtime"},
                                           QDir::Files | QDir::Dirs | QDir::NoSymLinks);
    for (const auto &entry : entries) {
        const auto stem = entry.completeBaseName();
        if (!digest.match(stem).hasMatch() || stem == current || stem == previous) continue;
        if (entry.isDir()) QDir(entry.absoluteFilePath()).removeRecursively();
        else QFile::remove(entry.absoluteFilePath());
    }
}

void VinylResolverAddon::startAutoUpdates()
{
    auto *timer = new QTimer(this);
    timer->setInterval(6 * 60 * 60 * 1000);
    const auto update = [this] {
        if (!m_busy && !version().isEmpty()) refresh(true, true);
    };
    connect(timer, &QTimer::timeout, this, update);
    timer->start();
    QTimer::singleShot(20000, this, update);
}

void VinylResolverAddon::checkForUpdate()
{
    if (!version().isEmpty()) refresh(false);
}

void VinylResolverAddon::install()
{
    refresh(true);
}

bool VinylResolverAddon::uninstall()
{
    if (m_busy) return false;
    QLockFile lock(QDir(m_directory).filePath(QStringLiteral("install.lock")));
    if (!lock.tryLock() || !save({}, {})) return false;
    m_current = {};
    m_previous = {};
    m_updateAvailable = false;
    m_error.clear();
    prune();
    emit changed();
    return true;
}

void VinylResolverAddon::refresh(bool installing, bool installedOnly)
{
    if (m_busy) {
        if (installing) emit installationFinished(false, tr("yt-dlp is already being checked. Try again shortly."));
        return;
    }
    // Reopen the verified index before comparing versions. A deleted or damaged
    // active archive must be repairable even when the feed still has that version.
    load();
    if (installedOnly && m_current.isEmpty()) {
        emit changed();
        return;
    }
    m_busy = true;
    m_error.clear();
    emit changed();
    get(m_feed, maxManifestSize, [this, installing, installedOnly](QByteArray bytes) {
        const auto candidate = verifiedManifest(QJsonDocument::fromJson(bytes).object());
        if (candidate.isEmpty()) {
            finish(installing, tr("Couldn’t verify the yt-dlp update information. Try again."));
            return;
        }
        m_updateAvailable = !m_current.isEmpty() && newer(candidate, m_current);
        if (!installing || (!m_current.isEmpty() && !m_updateAvailable)) {
            finish(installing);
            return;
        }
        const QUrl url = m_feed.resolved(QUrl(QStringLiteral("packages/")
            + candidate.value("sha256").toString() + QStringLiteral(".zip")));
        get(url, candidate.value("size").toInteger(), [this, candidate, installedOnly](QByteArray package) {
            if (!packageMatches(candidate, package)) {
                finish(true, tr("Couldn’t verify the yt-dlp download. Try again."));
                return;
            }
            if (!QDir().mkpath(m_directory)) {
                finish(true, tr("Couldn’t create the yt-dlp installation folder."));
                return;
            }
            QLockFile lock(QDir(m_directory).filePath(QStringLiteral("install.lock")));
            if (!lock.tryLock()) {
                finish(true, tr("Another Colosseum window is changing yt-dlp. Try again."));
                return;
            }
            load();
            if (installedOnly && m_current.isEmpty()) {
                finish(false);
                return;
            }
            if (!m_current.isEmpty() && !newer(candidate, m_current)) {
                m_updateAvailable = false;
                finish(true);
                return;
            }
            if (!writeAtomically(packagePath(candidate), package)
                || !save(candidate, m_current)) {
                prune();
                finish(true, tr("Couldn’t save the yt-dlp installation."));
                return;
            }
            m_previous = m_current;
            m_current = candidate;
            m_updateAvailable = false;
            prune();
            finish(true);
        });
    });
}

void VinylResolverAddon::get(const QUrl &url, qint64 limit, std::function<void(QByteArray)> done)
{
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    auto *reply = m_network->get(request);
    reply->setReadBufferSize(64 * 1024);
    auto *timer = new QTimer(reply);
    timer->setSingleShot(true);
    connect(timer, &QTimer::timeout, reply, &QNetworkReply::abort);
    timer->start(60000);

    auto data = std::make_shared<QByteArray>();
    auto read = [reply, data, limit] {
        data->append(reply->read(limit - data->size() + 1));
        return data->size() <= limit;
    };
    connect(reply, &QNetworkReply::readyRead, this, [reply, read] {
        if (!read()) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [reply, read, data, done = std::move(done)] {
        const bool ok = reply->error() == QNetworkReply::NoError
            && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200 && read();
        reply->deleteLater();
        done(ok ? std::move(*data) : QByteArray());
    });
}

void VinylResolverAddon::finish(bool installing, const QString &error)
{
    m_busy = false;
    m_error = error;
    emit changed();
    if (installing) emit installationFinished(error.isEmpty(), error);
}
