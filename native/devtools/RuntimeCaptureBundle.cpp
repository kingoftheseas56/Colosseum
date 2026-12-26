#include "RuntimeCaptureBundle.h"
#include "LanistaEventLog.h"
#include "RuntimeIntrospection.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJSValue>
#include <QMetaObject>
#include <QFont>
#include <QPainter>
#include <QVector>
#include <QColor>
#include <QPen>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTemporaryDir>
#include <QUuid>
#include <algorithm>

namespace {
QString safeTag(const QString &value) {
    static const QRegularExpression tag(QStringLiteral("^[A-Za-z0-9 _.:-]{0,96}$"));
    return tag.match(value).hasMatch() ? value : QStringLiteral("redacted");
}
bool writeBytes(const QString &path, const QByteArray &bytes) {
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.commit();
}
bool writeImage(const QString &path, const QImage &image) {
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && image.save(&file, "PNG") && file.commit();
}
QJsonObject artifact(const QString &path, const QString &role, const QString &name = {}) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return {};
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!hash.addData(&file)) return {};
    return {{QStringLiteral("path"), name.isEmpty() ? QFileInfo(path).fileName() : name},
            {QStringLiteral("sha256"), QString::fromLatin1(hash.result().toHex())},
            {QStringLiteral("bytes"), double(file.size())}, {QStringLiteral("role"), role}};
}
QJsonObject eventDiary(qint64 since, qint64 relative) {
    auto &diary = LanistaEventLog::diary();
    const QJsonArray events = diary.snapshot(since);
    const QJsonObject stats = diary.statistics();
    return {{QStringLiteral("sinceMs"), double(since)},
            {QStringLiteral("relativeToMs"), double(relative)},
            {QStringLiteral("truncated"), stats.value(QStringLiteral("dropped")).toDouble() > 0
                && stats.value(QStringLiteral("oldestMs")).toDouble() > since},
            {QStringLiteral("events"), events}};
}
void stripMarketingDebugData(QJsonObject &metadata) {
    if (metadata.value(QStringLiteral("mode")).toString() != QLatin1String("marketing")) return;
    for (const auto *key : {"context", "contextProvenance", "scene", "endScene", "diary"})
        metadata.remove(QLatin1String(key));
    auto build = metadata.value(QStringLiteral("build")).toObject();
    build.remove(QStringLiteral("sourceFiles"));
    build.remove(QStringLiteral("sourceFilesComplete"));
    metadata.insert(QStringLiteral("build"),build);
}
QRectF box(const QJsonObject &o) {
    return {o.value(QStringLiteral("x")).toDouble(), o.value(QStringLiteral("y")).toDouble(),
            o.value(QStringLiteral("width")).toDouble(), o.value(QStringLiteral("height")).toDouble()};
}
bool covered(const QJsonObject &element) {
    return element.value(QStringLiteral("occlusion")).toString() == QLatin1String("covered");
}
// The named parts of the screen, largest first: enough to pick one to look up.
QVector<QJsonObject> namedElements(const QJsonObject &scene) {
    QVector<QJsonObject> result;
    for (const auto &entry : scene.value(QStringLiteral("elements")).toArray()) {
        const auto element = entry.toObject();
        const QRectF rect = box(element.value(QStringLiteral("rect")).toObject());
        if (element.value(QStringLiteral("sourceFile")).toString().isEmpty()
            || element.value(QStringLiteral("objectName")).toString().isEmpty()
            || covered(element)
            || rect.width() < 20 || rect.height() < 20) continue;
        result.append(element);
    }
    std::stable_sort(result.begin(), result.end(), [](const auto &a, const auto &b) {
        const auto x = box(a.value(QStringLiteral("rect")).toObject());
        const auto y = box(b.value(QStringLiteral("rect")).toObject());
        return x.width()*x.height() > y.width()*y.height();
    });
    if (result.size() > 40) result.resize(40);
    return result;
}
QJsonObject compactScene(const QJsonObject &scene) {
    QJsonArray elements;
    for (const auto &element : namedElements(scene)) {
        const auto rect = box(element.value(QStringLiteral("rect")).toObject());
        const auto line = element.value(QStringLiteral("source")).toObject().value(QStringLiteral("declarationLine"));
        const QString name = element.value(QStringLiteral("objectName")).toString();
        elements.append(QStringLiteral("%1%2 | %3%4 | %5,%6 %7x%8")
            .arg(element.value(QStringLiteral("component")).toString(),
                 name.isEmpty() ? QString() : QLatin1Char('#') + name,
                 element.value(QStringLiteral("sourceFile")).toString(),
                 line.isDouble() ? QLatin1Char(':') + QString::number(line.toInt()) : QString())
            .arg(rect.x()).arg(rect.y()).arg(rect.width()).arg(rect.height()));
    }
    return {{QStringLiteral("elementsInEvidence"), scene.value(QStringLiteral("count"))},
            {QStringLiteral("truncated"), scene.value(QStringLiteral("truncated"))},
            {QStringLiteral("namedElements"), elements}};
}
// capture.json is what an agent reads; everything else stays in the evidence file,
// frozen at capture time, and is looked up by capture ID.
QJsonObject compactIndex(QJsonObject metadata, const QJsonObject &evidence) {
    metadata.insert(QStringLiteral("schema"), QStringLiteral("colosseum.capture.v2"));
    metadata.insert(QStringLiteral("evidence"), evidence);
    metadata.insert(QStringLiteral("lookup"), QStringLiteral("python harness.py capture %1 [--at X,Y] [--find TEXT] [--source PATH]")
        .arg(metadata.value(QStringLiteral("captureId")).toString()));
    auto build = metadata.value(QStringLiteral("build")).toObject();
    build.remove(QStringLiteral("sourceFiles"));
    metadata.insert(QStringLiteral("build"), build);
    auto context = metadata.value(QStringLiteral("context")).toObject();
    const auto shell = context.take(QStringLiteral("shellEscape")).toObject();
    QJsonObject active;
    for (auto it = shell.begin(); it != shell.end(); ++it)
        if (it.value().toVariant().toBool()) active.insert(it.key(), it.value());
    context.insert(QStringLiteral("active"), active);
    metadata.insert(QStringLiteral("context"), context);
    for (const auto *key : {"scene", "endScene"})
        if (metadata.contains(QLatin1String(key)))
            metadata.insert(QLatin1String(key), compactScene(metadata.value(QLatin1String(key)).toObject()));
    auto diary = metadata.value(QStringLiteral("diary")).toObject();
    diary.insert(QStringLiteral("events"), diary.value(QStringLiteral("events")).toArray().size());
    metadata.insert(QStringLiteral("diary"), diary);
    return metadata;
}
}

bool RuntimeCaptureBundle::allowMode(const QString &mode, QString *error, QQuickWindow *window) {
    if (mode == QLatin1String("bug")) return true;
    if (mode != QLatin1String("marketing")) {
        if (error) *error = QStringLiteral("Unknown capture mode");
        return false;
    }
    const auto *app = QCoreApplication::instance();
    if (!app || !app->property("runtimeCaptureDemoProfile").toBool()
        || app->property("runtimeCaptureProfileId").toString().isEmpty()) {
        if (error) *error = QStringLiteral("Marketing capture requires the verified isolated synthetic profile");
        return false;
    }
    if (!window || !window->property("runtimeMarketingCapture").toBool()) {
        if (error) *error = QStringLiteral("Enable clean marketing mode and wait for a presented frame before capture");
        return false;
    }
    return true;
}

QJsonObject RuntimeCaptureBundle::safeContext(const QVariantMap &context) {
    QJsonObject result;
    for (const auto *key : {"world", "surface"})
        result.insert(QLatin1String(key), safeTag(context.value(QLatin1String(key)).toString()));
    // Keep the actual shellEscapeState keys; booleans and its finite route enums
    // are enough to explain navigation without session IDs or media titles.
    QJsonObject shell;
    const QJsonObject supplied = QJsonObject::fromVariantMap(context.value(QStringLiteral("shellEscape")).toMap());
    for (auto it = supplied.begin(); it != supplied.end(); ++it) {
        if (it.key().size() > 64 || safeTag(it.key()) != it.key()) continue;
        if (it.value().isBool()) shell.insert(it.key(), it.value());
        else if (it.value().isString())
            shell.insert(it.key(), safeTag(it.value().toString()));
        else if (it.value().isDouble())
            shell.insert(it.key(), it.value());
    }
    result.insert(QStringLiteral("shellEscape"), shell);
    return result;
}

QJsonObject RuntimeCaptureBundle::manifest(QQuickWindow *window, const QVariantMap &context,
                                           const QString &kind, const QString &mode) {
    const qint64 now = LanistaEventLog::diary().nowMs();
    QJsonObject result{{QStringLiteral("schema"), QStringLiteral("colosseum.capture.v1")},
        {QStringLiteral("kind"), kind}, {QStringLiteral("mode"), mode},
        {QStringLiteral("captureId"), QUuid::createUuid().toString(QUuid::WithoutBraces)},
        {QStringLiteral("capturedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs)},
        {QStringLiteral("startedMonotonicMs"), double(now)},
        {QStringLiteral("pid"), double(QCoreApplication::applicationPid())},
        {QStringLiteral("sessionId"), RuntimeIntrospection::sessionId()},
        {QStringLiteral("build"), RuntimeIntrospection::buildIdentity()}};
    result.insert(QStringLiteral("window"), QJsonObject{
        {QStringLiteral("width"), window ? window->width() : 0},
        {QStringLiteral("height"), window ? window->height() : 0},
        {QStringLiteral("devicePixelRatio"), window ? window->devicePixelRatio() : 1.0},
        {QStringLiteral("coordinateSpace"), QStringLiteral("logical-pixels")}});
    if (mode == QLatin1String("bug")) {
        auto build = result.value(QStringLiteral("build")).toObject();
        const QJsonObject sourceFiles = RuntimeIntrospection::buildFileHashes();
        build.insert(QStringLiteral("sourceFiles"),sourceFiles);
        build.insert(QStringLiteral("sourceFilesComplete"),
            build.value(QStringLiteral("metadataComplete")).toBool() && !sourceFiles.isEmpty()
            && build.value(QStringLiteral("sourceFingerprintScope")).toString() == QLatin1String("colosseum-source-code-v1"));
        result.insert(QStringLiteral("build"),build);
        QVariantMap effectiveContext = context;
        QVariant liveContext;
        const bool live = window && window->metaObject()->indexOfMethod("runtimeCaptureContext()") >= 0
            && QMetaObject::invokeMethod(window,"runtimeCaptureContext",Qt::DirectConnection,Q_RETURN_ARG(QVariant,liveContext));
        if (live) {
            effectiveContext = liveContext.metaType() == QMetaType::fromType<QJSValue>()
                ? liveContext.value<QJSValue>().toVariant().toMap() : liveContext.toMap();
        }
        result.insert(QStringLiteral("contextProvenance"),live ? QStringLiteral("qml-shell") : QStringLiteral("caller"));
        result.insert(QStringLiteral("context"), safeContext(effectiveContext));
        result.insert(QStringLiteral("scene"), RuntimeIntrospection::snapshot(window, 2048, {}, RuntimeIntrospection::kCaptureByteLimit));
        result.insert(QStringLiteral("diary"), eventDiary(qMax<qint64>(0, now - 60000), now));
    }
    return result;
}

QString RuntimeCaptureBundle::diaryText(const QJsonArray &events, qint64 relativeToMs) {
    QString result = QStringLiteral("# Colosseum input and state observations; not assertions of success\n");
    for (const auto &value : events) {
        const auto event = value.toObject();
        const qint64 offset = qint64(event.value(QStringLiteral("atMs")).toDouble()) - relativeToMs;
        result += QStringLiteral("%1%2.%3s %4 %5\n")
            .arg(offset < 0 ? QStringLiteral("-") : QStringLiteral("+"))
            .arg(qAbs(offset) / 1000).arg(qAbs(offset) % 1000, 3, 10, QLatin1Char('0'))
            .arg(event.value(QStringLiteral("kind")).toString(),
                 QString::fromUtf8(QJsonDocument(event.value(QStringLiteral("fields")).toObject())
                                   .toJson(QJsonDocument::Compact)));
    }
    return result;
}

QImage RuntimeCaptureBundle::labeledImage(const QImage &image, const QJsonObject &scene) {
    QImage labeled = image.convertToFormat(QImage::Format_ARGB32);
    labeled.setDevicePixelRatio(1.0); // all drawing below uses image pixels explicitly
    const auto viewport = scene.value(QStringLiteral("window")).toObject();
    const double width = viewport.value(QStringLiteral("width")).toDouble();
    const double height = viewport.value(QStringLiteral("height")).toDouble();
    if (width <= 0 || height <= 0) return labeled;
    QVector<QJsonObject> candidates;
    for (const auto &entry : scene.value(QStringLiteral("elements")).toArray()) {
        const auto element = entry.toObject();
        if (element.value(QStringLiteral("sourceFile")).toString().isEmpty()) continue;
        const QRectF rect = box(element.value(QStringLiteral("rect")).toObject());
        // Page-sized boxes say nothing about where a part is, and hidden ones mislead.
        const bool inner = element.value(QStringLiteral("source")).toObject().value(QStringLiteral("kind")).toString()
            == QLatin1String("ancestor-component");
        if (inner && element.value(QStringLiteral("objectName")).toString().isEmpty()) continue;
        if (covered(element) || rect.width() < 20 || rect.height() < 20
            || rect.width()*rect.height() > width*height*.5) continue;
        candidates.append(element);
    }
    std::stable_sort(candidates.begin(), candidates.end(), [](const auto &a, const auto &b) {
        const auto x = box(a.value(QStringLiteral("rect")).toObject());
        const auto y = box(b.value(QStringLiteral("rect")).toObject());
        return x.width()*x.height() > y.width()*y.height();
    });
    QPainter painter(&labeled);
    painter.scale(image.width()/width, image.height()/height);
    painter.setPen(QPen(QColor(255, 205, 75), 2));
    painter.setFont(QFont(QStringLiteral("Sans Serif"), 10));
    QVector<QRectF> kept, labels;
    for (const auto &candidate : candidates) {
        if (kept.size() >= 48) break;
        const QRectF rect = box(candidate.value(QStringLiteral("rect")).toObject());
        // A part and its own background share a box: one label is enough.
        const auto same = [&](const QRectF &prior) {
            return qAbs(prior.x()-rect.x()) < 6 && qAbs(prior.y()-rect.y()) < 6
                && qAbs(prior.right()-rect.right()) < 6 && qAbs(prior.bottom()-rect.bottom()) < 6;
        };
        if (std::any_of(kept.cbegin(),kept.cend(),same)) continue;
        const QString objectName = candidate.value(QStringLiteral("objectName")).toString();
        const QString name = (objectName.isEmpty() ? candidate.value(QStringLiteral("component")).toString() : objectName).left(40);
        const QRectF textBox = painter.fontMetrics().boundingRect(name).adjusted(-4,-3,4,3);
        const double labelWidth = qMin(textBox.width(), width);
        const double left = qBound(0.0,rect.x(),qMax(0.0,width-labelWidth));
        const auto free = [&](const QRectF &spot) {
            return spot.bottom() <= height && std::none_of(labels.cbegin(),labels.cend(),
                [&](const QRectF &prior) { return prior.intersects(spot); });
        };
        QRectF label(left,qMax(0.0,rect.y()-textBox.height()),labelWidth,textBox.height());
        if (!free(label)) label.moveTop(rect.bottom());
        if (!free(label)) continue;
        kept.append(rect);
        labels.append(label);
        painter.setBrush(Qt::NoBrush);
        painter.drawRect(rect);
        painter.fillRect(label,QColor(20,20,20,225));
        painter.drawText(label,Qt::AlignCenter,name);
    }
    return labeled;
}

void RuntimeCaptureBundle::SavedPaths::copyToClipboard() const {
    const auto nativePath = [](const QString &path) {
        return QDir::toNativeSeparators(QFileInfo(path).absoluteFilePath());
    };
    QStringList paths{nativePath(media), nativePath(manifest)};
    if (!diary.isEmpty())
        paths.append(nativePath(diary));
    if (auto *clipboard = QGuiApplication::clipboard())
        clipboard->setText(paths.join(u'\n'));
}

RuntimeCaptureBundle::SavedPaths RuntimeCaptureBundle::saveScreenshot(
    const QImage &image, QJsonObject metadata, const QString &picturesDirectory) {
    if (image.isNull() || picturesDirectory.isEmpty()) return {};
    stripMarketingDebugData(metadata);
    const QDir parent(QDir(picturesDirectory).filePath(QStringLiteral("Colosseum")));
    if (!parent.mkpath(QStringLiteral("."))) return {};
    QTemporaryDir staging(parent.filePath(QStringLiteral(".capture-XXXXXX")));
    if (!staging.isValid()) return {};
    const auto path = [&](const QString &file) { return QDir(staging.path()).filePath(file); };
    QJsonArray artifacts;
    const QString imageName = QStringLiteral("screenshot.png");
    const QString diaryName = QStringLiteral("diary.txt");
    const QString manifestName = QStringLiteral("capture.json");
    if (!writeImage(path(imageName),image)) return {};
    artifacts.append(artifact(path(imageName),QStringLiteral("screenshot")));
    metadata.insert(QStringLiteral("image"), QJsonObject{{QStringLiteral("width"),image.width()},
        {QStringLiteral("height"),image.height()},{QStringLiteral("coordinateSpace"),QStringLiteral("image-pixels")}});
    const bool bug = metadata.value(QStringLiteral("mode")).toString() == QLatin1String("bug");
    if (bug) {
        if (!writeImage(path(QStringLiteral("labeled.png")),labeledImage(image,metadata.value(QStringLiteral("scene")).toObject())))
            return {};
        artifacts.append(artifact(path(QStringLiteral("labeled.png")),QStringLiteral("labeled")));
        const auto diary = metadata.value(QStringLiteral("diary")).toObject();
        if (!writeBytes(path(diaryName),diaryText(diary.value(QStringLiteral("events")).toArray(),
            qint64(diary.value(QStringLiteral("relativeToMs")).toDouble())).toUtf8())) return {};
        artifacts.append(artifact(path(diaryName),QStringLiteral("diary")));
    }
    for (const auto &entry : artifacts) if (entry.toObject().isEmpty()) return {};
    metadata.insert(QStringLiteral("artifacts"),artifacts);
    if (bug) {
        const QString evidenceName = QStringLiteral("evidence.json");
        if (!writeBytes(path(evidenceName),QJsonDocument(metadata).toJson(QJsonDocument::Compact))) return {};
        const auto evidence = artifact(path(evidenceName),QStringLiteral("evidence"));
        if (evidence.isEmpty()) return {};
        metadata = compactIndex(metadata,evidence);
    }
    if (!writeBytes(path(manifestName),QJsonDocument(metadata).toJson(QJsonDocument::Indented))) return {};
    const QString name = QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz"))
        + QLatin1Char('-') + metadata.value(QStringLiteral("captureId")).toString();
    const QString destination = parent.filePath(name);
    if (!QDir().rename(staging.path(),destination)) return {};
    staging.setAutoRemove(false);
    const QDir published(destination);
    return {published.filePath(imageName), published.filePath(manifestName),
            bug ? published.filePath(diaryName) : QString()};
}

RuntimeCaptureBundle::SavedPaths RuntimeCaptureBundle::saveVideo(
    const QString &temporaryVideo, const QString &destination, QJsonObject metadata, QString *error) {
    stripMarketingDebugData(metadata);
    const QString manifestPath = destination + QStringLiteral(".capture.json");
    const QString diaryPath = destination + QStringLiteral(".diary.txt");
    const QString evidencePath = destination + QStringLiteral(".evidence.json");
    if (QFile::exists(destination) || QFile::exists(manifestPath) || QFile::exists(diaryPath)
        || QFile::exists(evidencePath)) {
        if (error) *error = QStringLiteral("Capture destination already exists");
        return {};
    }
    QJsonArray artifacts;
    const auto video = artifact(temporaryVideo,QStringLiteral("video"),QFileInfo(destination).fileName());
    if (video.isEmpty()) { if (error) *error = QStringLiteral("Could not hash completed video"); return {}; }
    artifacts.append(video);
    const bool bug = metadata.value(QStringLiteral("mode")).toString() == QLatin1String("bug");
    if (bug) {
        const auto diary = metadata.value(QStringLiteral("diary")).toObject();
        if (!writeBytes(diaryPath,diaryText(diary.value(QStringLiteral("events")).toArray(),
            qint64(diary.value(QStringLiteral("relativeToMs")).toDouble())).toUtf8())) {
            if (error) *error = QStringLiteral("Could not save video diary");
            return {};
        }
        const auto entry = artifact(diaryPath,QStringLiteral("diary"));
        if (entry.isEmpty()) { QFile::remove(diaryPath); return {}; }
        artifacts.append(entry);
    }
    metadata.insert(QStringLiteral("artifacts"),artifacts);
    if (bug) {
        QJsonObject evidence;
        if (writeBytes(evidencePath,QJsonDocument(metadata).toJson(QJsonDocument::Compact)))
            evidence = artifact(evidencePath,QStringLiteral("evidence"));
        if (evidence.isEmpty()) {
            QFile::remove(diaryPath); QFile::remove(evidencePath);
            if (error) *error = QStringLiteral("Could not save video evidence");
            return {};
        }
        metadata = compactIndex(metadata,evidence);
    }
    // Unique names + commit marker avoid admitting a partial clip as evidence.
    if (!QFile::rename(temporaryVideo,destination)) {
        if (bug) { QFile::remove(diaryPath); QFile::remove(evidencePath); }
        if (error) *error = QStringLiteral("Could not publish video");
        return {};
    }
    if (!writeBytes(manifestPath,QJsonDocument(metadata).toJson(QJsonDocument::Indented))) {
        QFile::remove(destination);
        if (bug) { QFile::remove(diaryPath); QFile::remove(evidencePath); }
        if (error) *error = QStringLiteral("Could not publish video capture manifest");
        return {};
    }
    return {destination, manifestPath, bug ? diaryPath : QString()};
}
