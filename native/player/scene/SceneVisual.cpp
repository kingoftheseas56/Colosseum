#include "SceneVisual.h"

#if defined(COLOSSEUM_SCENE_RECOGNITION)
#include "SceneRecognition.h"
#include "SceneGallery.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QImageReader>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QSet>
#include <QTimer>
#include <QtConcurrentRun>
#include <algorithm>
#include <cstring>
#include <utility>

using namespace theatre::scene;

namespace {
constexpr int PriorityPortraits = 24;
constexpr int MaxPortraits = 80;
constexpr int ParallelLoads = 4;
constexpr int MaxBytes = 3 * 1024 * 1024;

QUrl portraitUrl(const QString &value)
{
    QUrl url(value, QUrl::StrictMode);
    if (QDir::isAbsolutePath(value))
        url = QUrl::fromLocalFile(value);
    if (!url.isValid() || !url.userInfo().isEmpty() || url.hasFragment())
        return {};
    if (url.isLocalFile()) {
        const QString path = QDir::fromNativeSeparators(url.toLocalFile());
        if (!url.host().isEmpty() || path.startsWith("//") || !QDir::isAbsolutePath(path))
            return {};
        return url;
    }
    const QString host = url.host();
    const bool allowed = host == "image.tmdb.org" || host == "m.media-amazon.com"
        || host == "live.metahub.space" || host == "images.metahub.space"
        || host == "img.anili.st" || host == "s4.anilist.co"
        || (host.startsWith("static") && host.endsWith(".tvmaze.com") && host.count('.') == 2);
    return allowed && url.scheme() == "https" && url.port(443) == 443 ? url : QUrl{};
}

Image packed(const QImage &input, int limit)
{
    auto image = input;
    if (image.width() > limit || image.height() > limit)
        image = image.scaled(limit, limit, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    image = image.convertToFormat(QImage::Format_RGB888);
    if (image.isNull())
        return {};
    const size_t stride = image.width() * 3;
    Image out{image.width(), image.height(), {}};
    out.rgb.resize(stride * image.height());
    for (int y = 0; y < image.height(); ++y)
        std::memcpy(out.rgb.data() + y * stride, image.constScanLine(y), stride);
    return out;
}

Image decodePortrait(QByteArray bytes, const QString &localPath)
{
    if (!localPath.isEmpty()) {
        QFile file(localPath);
        if (!QFileInfo(file).isFile() || !file.open(QIODevice::ReadOnly))
            return {};
        bytes = file.read(MaxBytes + 1);
    }
    if (bytes.isEmpty() || bytes.size() > MaxBytes)
        return {};
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    const auto format = reader.format();
    if (format != "jpeg" && format != "png" && format != "webp")
        return {};
    const QSize size = reader.size();
    if (size.isEmpty() || qint64(size.width()) * size.height() > 12000000)
        return {};
    if (size.width() > 512 || size.height() > 512)
        reader.setScaledSize(size.scaled(512, 512, Qt::KeepAspectRatio));
    reader.setAutoTransform(true);
    return packed(reader.read(), 512);
}
} // namespace
#endif

struct SceneVisual::State {
    SceneVisual *owner;
    quint64 generation = 0;
    bool active = false;
    QString unavailable;

    explicit State(SceneVisual *q) : owner(q)
    {
#if defined(COLOSSEUM_SCENE_RECOGNITION)
        deadline.setSingleShot(true);
        QObject::connect(&deadline, &QTimer::timeout, q, [this] { finishGallery(); });
        QObject::connect(&poll, &QTimer::timeout, q, [this] { receive(); });
#endif
    }

    void publish(qint64 position, const QString &status, const QString &message,
                 const QVariantList &matches = {})
    {
        emit owner->result(generation, position, {{"status", status}, {"message", message},
                                                  {"matches", matches}});
    }

#if defined(COLOSSEUM_SCENE_RECOGNITION)
    QNetworkAccessManager network;
    QTimer poll, deadline;
    QSet<QNetworkReply *> replies;
    QSet<QFutureWatcher<Image> *> decoders;
    using Lookup = QFutureWatcher<std::vector<Credit>>;
    Lookup *lookup = nullptr;
    QString cacheRoot;
    QByteArray models;
    bool started = false;
    int end = 0;
    QVariantList rows;
    QHash<QString, QString> portraits;
    std::vector<Credit> cast;
    int next = 0;
    std::unique_ptr<Recognition> worker;
    Image pending;
    qint64 position = -1;

    void stopLoads()
    {
        deadline.stop();
        if (lookup) {
            lookup->disconnect(owner);
            lookup->cancel();
            lookup->deleteLater();
            lookup = nullptr;
        }
        for (auto *reply : std::as_const(replies)) {
            reply->disconnect(owner);
            reply->abort();
            reply->deleteLater();
        }
        replies.clear();
        for (auto *watcher : std::as_const(decoders)) {
            watcher->disconnect(owner);
            watcher->cancel();
            watcher->deleteLater();
        }
        decoders.clear();
    }

    void decode(int index, QByteArray bytes, const QString &path = {})
    {
        auto *watcher = new QFutureWatcher<Image>(owner);
        decoders.insert(watcher);
        QObject::connect(watcher, &QFutureWatcher<Image>::finished, owner, [this, watcher, index] {
            decoders.remove(watcher);
            watcher->deleteLater();
            cast[index].portrait = watcher->future().takeResult();
            loadNext();
        });
        watcher->setFuture(QtConcurrent::run(decodePortrait, std::move(bytes), path));
    }

    void loadBatch()
    {
        const int first = end;
        next = first;
        end = first ? int(rows.size()) : std::min(PriorityPortraits, int(rows.size()));
        deadline.start(first ? 24000 : 12000);
        lookup = new Lookup(owner);
        QObject::connect(lookup, &Lookup::finished, owner, [this] {
            cast = lookup->future().takeResult();
            lookup->deleteLater();
            lookup = nullptr;
            loadNext();
        });
        lookup->setFuture(QtConcurrent::run([batch = rows.mid(first, end - first),
                                             root = cacheRoot, version = models] {
            std::vector<Credit> result;
            for (const auto &entry : batch) {
                const auto row = entry.toMap();
                const auto id = row.value("id").toString();
                Credit credit{id.toStdString(), row.value("name").toString().toStdString(),
                              row.value("character").toString().toStdString(), {}};
                SceneGallery cache(root, version, id, row.value("portrait").toUrl());
                if (cache.enabled()) {
                    credit.reference = cache.read();
                    if (!credit.reference)
                        credit.saveReference = [cache](const Feature &v) { cache.write(v); };
                }
                result.push_back(std::move(credit));
            }
            return result;
        }));
    }

    void loadNext()
    {
        const int parallel = started ? 2 : ParallelLoads;
        while (next < end && replies.size() + decoders.size() < parallel) {
            const int index = next++;
            const QUrl url = rows[index].toMap().value("portrait").toUrl();
            const int slot = index >= PriorityPortraits ? index - PriorityPortraits : index;
            if (cast[slot].reference)
                continue;
            if (url.isLocalFile()) {
                decode(slot, {}, url.toLocalFile());
                continue;
            }
            // Only approved public artwork leaves this process as a GET URL.
            // Do not follow redirects, forward cookies or attach frame data.
            QNetworkRequest request(url);
            request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
            request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
            request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
            request.setTransferTimeout(4000);
            auto *reply = network.get(request);
            replies.insert(reply);
            reply->setReadBufferSize(MaxBytes + 1);
            QObject::connect(reply, &QNetworkReply::readyRead, owner, [reply] {
                if (reply->bytesAvailable() > MaxBytes)
                    reply->abort();
            });
            QObject::connect(reply, &QNetworkReply::finished, owner, [this, reply, slot] {
                replies.remove(reply);
                reply->deleteLater();
                if (reply->error() == QNetworkReply::NoError
                    && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200
                    && reply->bytesAvailable() <= MaxBytes)
                    decode(slot, reply->read(MaxBytes + 1));
                else
                    loadNext();
            });
        }
        if (replies.isEmpty() && decoders.isEmpty())
            finishGallery();
    }

    void finishGallery()
    {
        stopLoads();
        const bool usable = std::any_of(cast.begin(), cast.end(), [](const Credit &c) {
            return c.portrait.valid() || c.reference.has_value();
        });
        if (started) {
            worker->extend(generation, std::move(cast));
            if (position >= 0)
                poll.start(35);
        } else if (usable) {
            started = worker->request(generation, Content::LiveAction, std::move(cast), end < rows.size());
        }
        cast.clear();
        if (end < rows.size())
            loadBatch();
        if (!started && !deadline.isActive()) {
            unavailable = tr("No cast portraits could be loaded.");
            pending = {};
            rows.clear();
            cast.clear();
            publish(position, "unavailable", unavailable);
            return;
        }
        if (started && pending.valid())
            scan();
    }

    void scan()
    {
        if (worker->submit(generation, position, std::move(pending)))
            poll.start(35);
        else
            publish(position, "error", tr("Could not read this frame."));
    }

    void receive()
    {
        const auto answer = worker->take();
        if (!answer)
            return;
        poll.stop();
        if (answer->generation != generation || answer->positionMs != position)
            return;
        QVariantList matches;
        switch (answer->status) {
        case Status::Matched:
            for (const auto &m : answer->matches) {
                const auto id = QString::fromStdString(m.id);
                matches.append(QVariantMap{{"id", id}, {"name", QString::fromStdString(m.name)},
                    {"character", QString::fromStdString(m.character)}, {"portrait", portraits.value(id)},
                    {"score", m.score}});
            }
            publish(position, "ready", {}, matches);
            break;
        case Status::NoMatch:
            publish(position, "empty", tr("No confident cast match in this frame."));
            break;
        case Status::CastUnavailable:
            if (deadline.isActive())
                publish(position, "loading", tr("Loading cast portraits."));
            else
                publish(position, "unavailable", tr("No usable cast portraits."));
            break;
        case Status::ModelMissing:
            publish(position, "unavailable", tr("Local face models are missing."));
            break;
        case Status::InferenceError:
            publish(position, "error", tr("Local face recognition failed."));
            break;
        }
    }
#endif
};

SceneVisual::SceneVisual(QObject *parent) : QObject(parent), d(std::make_unique<State>(this)) {}
SceneVisual::~SceneVisual() { cancel(); }

void SceneVisual::setCacheRoot(const QString &root)
{
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    if (d->cacheRoot != root) {
        cancel();
        d->cacheRoot = root;
    }
#else
    Q_UNUSED(root)
#endif
}

void SceneVisual::cancel()
{
    d->active = false;
    d->unavailable.clear();
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    d->stopLoads();
    d->poll.stop();
    if (d->worker)
        d->worker->cancel();
    d->position = -1;
    d->pending = {};
    d->rows.clear();
    d->portraits.clear();
    d->cast.clear();
    d->next = 0;
    d->end = 0;
    d->started = false;
#endif
}

void SceneVisual::begin(quint64 generation, const QVariantList &credits, bool animated)
{
    QString reason;
    if (animated)
        reason = tr("Face recognition is unavailable for animation.");
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    QVariantList rows;
    QSet<QString> ids;
    if (!animated) {
        for (const auto &entry : credits) {
            const auto row = entry.toMap();
            const auto id = row.value("id").toString().trimmed();
            const auto name = row.value("name").toString().trimmed();
            const auto url = portraitUrl(row.value("portrait").toString());
            if (id.isEmpty() || name.isEmpty() || url.isEmpty() || ids.contains(id))
                continue;
            ids.insert(id);
            rows.append(QVariantMap{{"id", id}, {"name", name}, {"portrait", url.toString()},
                                    {"character", row.value("character").toString()}});
            if (rows.size() == MaxPortraits)
                break;
        }
        if (rows.isEmpty())
            reason = tr("No cast portraits are available for this title.");
    }

    if (reason.isEmpty() && generation != d->generation && rows == d->rows
        && (d->started ? d->worker->seek(generation) : d->deadline.isActive())) {
        d->generation = generation;
        d->poll.stop();
        d->pending = {};
        d->position = -1;
        d->publish(-1, "loading", tr("Waiting for a frame."));
        return;
    }
    const QDir dir(qEnvironmentVariable("COLOSSEUM_SCENE_MODEL_DIR",
        QCoreApplication::applicationDirPath() + "/scene-models"));
    const auto detector = dir.filePath("face_detection_yunet_2023mar.onnx");
    const auto recognizer = dir.filePath("face_recognition_sface_2021dec.onnx");
    if (reason.isEmpty() && (!QFileInfo(detector).isFile() || !QFileInfo(recognizer).isFile()))
        reason = tr("Local face models are missing.");
#else
    Q_UNUSED(credits)
    if (reason.isEmpty())
        reason = tr("Local face recognition is unavailable in this build.");
#endif
    cancel();
    d->generation = generation;
    d->active = true;
    if (!reason.isEmpty()) {
        d->unavailable = reason;
        d->publish(-1, "unavailable", reason);
        return;
    }
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    const auto stamp = [](const QString &path) {
        const QFileInfo file(path);
        return file.absoluteFilePath().toUtf8() + ':' + QByteArray::number(file.size()) + ':'
            + QByteArray::number(file.lastModified().toMSecsSinceEpoch());
    };
    const auto version = stamp(detector) + '\n' + stamp(recognizer);
    if (!d->worker || d->models != version) {
        d->models = version;
        d->worker = std::make_unique<Recognition>(openCvFaces(detector.toStdString(), recognizer.toStdString()));
    }
    d->rows = rows;
    for (const auto &entry : rows) {
        const auto row = entry.toMap();
        const auto id = row.value("id").toString();
        d->portraits.insert(id, row.value("portrait").toString());
    }
    d->loadBatch();
    d->publish(-1, "loading", tr("Loading cast portraits."));
#endif
}

void SceneVisual::submit(quint64 generation, qint64 positionMs, const QImage &frame)
{
    if (!d->active || d->generation != generation || positionMs < 0)
        return;
    if (!d->unavailable.isEmpty()) {
        d->publish(positionMs, "unavailable", d->unavailable);
        return;
    }
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    d->position = positionMs;
    d->pending = packed(frame, 1920);
    if (!d->pending.valid()) {
        d->poll.stop();
        d->position = -1;
        d->publish(positionMs, "error", tr("Could not read this frame."));
        return;
    }
    if (d->started)
        d->scan();
#else
    Q_UNUSED(frame)
#endif
}
