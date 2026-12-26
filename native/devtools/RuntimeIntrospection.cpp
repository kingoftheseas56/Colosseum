#include "devtools/RuntimeIntrospection.h"
#include "devtools/LanistaEventLog.h"

#include <QColor>
#include <QCoreApplication>
#include <QDateTime>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJSValue>
#include <QMetaObject>
#include <QQmlListReference>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSet>
#include <QThread>
#include <QTransform>
#include <QUuid>
#include <QVariant>
#include <algorithm>
#include <cmath>

#if __has_include("RuntimeSourceIndexData.h")
#include "RuntimeSourceIndexData.h"
#define COLOSSEUM_HAS_RUNTIME_SOURCE_INDEX 1
#endif
#if __has_include("RuntimeBuildIdentityData.h")
#include "RuntimeBuildIdentityData.h"
#define COLOSSEUM_HAS_RUNTIME_BUILD_IDENTITY 1
#endif
#ifndef COLOSSEUM_RUNTIME_METADATA_COMPLETE
#define COLOSSEUM_RUNTIME_METADATA_COMPLETE 0
#endif
#ifndef COLOSSEUM_RUNTIME_REVISION
#define COLOSSEUM_RUNTIME_REVISION "unknown"
#endif
#ifndef COLOSSEUM_RUNTIME_SOURCE_FINGERPRINT
#define COLOSSEUM_RUNTIME_SOURCE_FINGERPRINT ""
#endif
#ifndef COLOSSEUM_RUNTIME_DIRTY_STATE
#define COLOSSEUM_RUNTIME_DIRTY_STATE "unknown"
#endif
#ifndef COLOSSEUM_RUNTIME_FINGERPRINT_SCOPE
#define COLOSSEUM_RUNTIME_FINGERPRINT_SCOPE "unknown"
#endif

namespace {
QString componentName(const char* raw)
{
    QString name = QString::fromLatin1(raw);
    const qsizetype type = name.indexOf(QStringLiteral("_QMLTYPE_"));
    const qsizetype derived = name.indexOf(QStringLiteral("_QML_"));
    const qsizetype cut = type >= 0 ? type : derived;
    if (cut >= 0) name.truncate(cut);
    return name;
}

struct SourceIndex {
    QHash<QString, QJsonArray> byName;
    SourceIndex() {
#ifdef COLOSSEUM_HAS_RUNTIME_SOURCE_INDEX
        for (const auto& entry : RuntimeSourceIndexData::entries) {
            if (!entry.component[0] || !entry.path[0]) continue;
            QJsonArray& values = byName[QString::fromUtf8(entry.component)];
            const QJsonObject source{{QStringLiteral("path"), QString::fromUtf8(entry.path)},
                                     {QStringLiteral("sha256"), QString::fromLatin1(entry.sha256)}};
            if (!values.contains(source)) values.append(source);
        }
#endif
    }
};

const SourceIndex& sourceIndex()
{
    static const SourceIndex index;
    return index;
}

QJsonObject ownSource(QQuickItem* item)
{
    for (const QMetaObject* meta = item->metaObject(); meta; meta = meta->superClass()) {
        const QString name = componentName(meta->className());
        const auto found = sourceIndex().byName.constFind(name);
        if (found == sourceIndex().byName.constEnd()) continue;
        const QJsonArray records = found.value();
        QJsonArray candidates;
        for (const auto& record : records)
            candidates.append(record.toObject().value(QStringLiteral("path")));
        return {{QStringLiteral("status"), records.size() == 1
                    ? QStringLiteral("resolved") : QStringLiteral("ambiguous")},
                {QStringLiteral("kind"), QStringLiteral("component-definition")},
                {QStringLiteral("resolution"), QStringLiteral("class-name-index")},
                {QStringLiteral("loadedDeclarationVerified"), false},
                {QStringLiteral("component"), name},
                {QStringLiteral("candidates"), candidates},
                {QStringLiteral("records"), records},
                {QStringLiteral("file"), records.size() == 1
                    ? records.first().toObject().value(QStringLiteral("path")) : QJsonValue()},
                {QStringLiteral("declarationLine"), QJsonValue()}};
    }
    return {};
}

QJsonObject rectJson(const QRectF& r)
{
    return {{QStringLiteral("x"), r.x()}, {QStringLiteral("y"), r.y()},
            {QStringLiteral("width"), r.width()}, {QStringLiteral("height"), r.height()}};
}

QJsonObject envelope(QQuickWindow* window)
{
    QJsonObject result{{QStringLiteral("schema"), QStringLiteral("colosseum.runtime.v1")},
                       {QStringLiteral("pid"), QCoreApplication::applicationPid()},
                       {QStringLiteral("sessionId"), RuntimeIntrospection::sessionId()},
                       {QStringLiteral("build"), RuntimeIntrospection::buildIdentity()},
                       {QStringLiteral("atMs"), RuntimeIntrospection::nowMs()},
                       {QStringLiteral("monotonicMs"), RuntimeIntrospection::nowMs()}};
    if (window) {
        result.insert(QStringLiteral("window"), QJsonObject{
            {QStringLiteral("width"), window->width()},
            {QStringLiteral("height"), window->height()},
            {QStringLiteral("devicePixelRatio"), window->devicePixelRatio()},
            {QStringLiteral("visible"), window->isVisible()},
            {QStringLiteral("coordinateSpace"), QStringLiteral("logical-pixels")}});
    } else {
        result.insert(QStringLiteral("window"), QJsonValue());
    }
    return result;
}

bool interactive(QQuickItem* item)
{
    for (const QMetaObject* meta = item->metaObject(); meta; meta = meta->superClass()) {
        const QByteArray name(meta->className());
        if (name.contains("MouseArea") || name.contains("Flickable")
            || name.contains("TextInput") || name.contains("TextEdit")
            || name.contains("AbstractButton") || name.contains("Button"))
            return true;
    }
    return false;
}

// A plain, fully opaque rectangle hides whatever is painted before it. Images and
// effects may be see-through, so they never count: a doubtful part stays "not-covered".
bool opaque(QQuickItem* item)
{
    if (!item->inherits("QQuickRectangle")) return false;
    const QObject* gradient = item->property("gradient").value<QJSValue>().toQObject();
    if (gradient) {
        const QQmlListReference stops(const_cast<QObject*>(gradient), "stops");
        if (!stops.isValid() || stops.count() == 0) return false;
        for (qsizetype i = 0; i < stops.count(); ++i)
            if (stops.at(i)->property("color").value<QColor>().alpha() != 255) return false;
    } else if (item->property("color").value<QColor>().alpha() != 255
               || !item->property("gradient").value<QJSValue>().isUndefined()
                  && !item->property("gradient").value<QJSValue>().isNull()) {
        return false; // a preset gradient cannot be checked
    }
    if (item->itemTransform(nullptr, nullptr).type() > QTransform::TxScale) return false;
    for (QQuickItem* at = item; at; at = at->parentItem()) {
        if (at->opacity() < 1) return false;
        const QObject* layer = at->property("layer").value<QObject*>();
        if (layer && layer->property("enabled").toBool()
            && layer->property("effect").value<QObject*>()) return false;
    }
    return true;
}

struct Cover { int order; QRectF rect; };
struct PaintOrder {
    QHash<QQuickItem*, int> end; // first paint position after the item and all its children
    QList<Cover> covers;
    int next = 0;

    void walk(QQuickItem* item, int depth)
    {
        if (depth > RuntimeIntrospection::kVisualTreeDepthLimit || !item->isVisible()) return;
        QList<QQuickItem*> children = item->childItems();
        std::stable_sort(children.begin(), children.end(),
                         [](QQuickItem* a, QQuickItem* b) { return a->z() < b->z(); });
        qsizetype i = 0;
        for (; i < children.size() && children.at(i)->z() < 0; ++i) walk(children.at(i), depth + 1);
        const int own = next++;
        if (item->width() >= 40 && item->height() >= 40 && opaque(item)) {
            const double inset = item->property("radius").toDouble();
            const QRectF rect = RuntimeIntrospection::visibleRect(item).adjusted(inset, inset, -inset, -inset);
            if (rect.isValid()) covers.append({own, rect});
        }
        for (; i < children.size(); ++i) walk(children.at(i), depth + 1);
        end.insert(item, next);
    }
    bool covered(QQuickItem* item, const QRectF& rect) const
    {
        const int after = end.value(item, next);
        return std::any_of(covers.cbegin(), covers.cend(), [&](const Cover& cover) {
            return cover.order >= after && cover.rect.contains(rect);
        });
    }
};
}

namespace RuntimeIntrospection {
bool walkVisual(QQuickItem* item, int depth, const Visitor& visitor)
{
    if (!item || depth > kVisualTreeDepthLimit) return false;
    if (visitor(item, depth)) return true;
    const QList<QQuickItem*> children = item->childItems();
    for (QQuickItem* child : children)
        if (walkVisual(child, depth + 1, visitor)) return true;
    return false;
}

QJsonObject sourceFor(QQuickItem* item)
{
    if (!item) return {{QStringLiteral("status"), QStringLiteral("unknown")},
                       {QStringLiteral("candidates"), QJsonArray()}};
    QJsonObject source = ownSource(item);
    if (!source.isEmpty()) return source;
    for (QQuickItem* parent = item->parentItem(); parent; parent = parent->parentItem()) {
        source = ownSource(parent);
        if (!source.isEmpty()) {
            source.insert(QStringLiteral("kind"), QStringLiteral("ancestor-component"));
            return source;
        }
    }
    return {{QStringLiteral("status"), QStringLiteral("unknown")},
            {QStringLiteral("kind"), QStringLiteral("unknown")},
            {QStringLiteral("candidates"), QJsonArray()},
            {QStringLiteral("file"), QJsonValue()},
            {QStringLiteral("declarationLine"), QJsonValue()}};
}

QRectF visibleRect(QQuickItem* item)
{
    if (!item || !item->window() || !item->isVisible()
        || item->width() <= 0 || item->height() <= 0)
        return {};
    QQuickWindow* window = item->window();
    if (!window->isVisible() || window->visibility() == QWindow::Minimized) return {};
    QRectF rect = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
    rect = rect.intersected(QRectF(0, 0, window->width(), window->height()));
    for (QQuickItem* ancestor = item; ancestor; ancestor = ancestor->parentItem()) {
        if (!ancestor->isVisible() || ancestor->opacity() <= 0)
            return {};
        if (ancestor != item && ancestor->clip())
            rect = rect.intersected(ancestor->mapRectToScene(
                QRectF(0, 0, ancestor->width(), ancestor->height())));
    }
    if (!std::isfinite(rect.x()) || !std::isfinite(rect.y())
        || !std::isfinite(rect.width()) || !std::isfinite(rect.height()))
        return {};
    return rect;
}

QString sessionId()
{
    static const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    return id;
}

qint64 nowMs() { return LanistaEventLog::diary().nowMs(); }

QJsonObject buildFileHashes()
{
    QJsonObject hashes;
#ifdef COLOSSEUM_HAS_RUNTIME_BUILD_IDENTITY
    for (const auto& source : ColosseumRuntimeBuildData::files)
        if (source.path[0]) hashes.insert(QString::fromUtf8(source.path),
                                         QString::fromLatin1(source.sha256));
#endif
    return hashes;
}

QJsonObject buildIdentity()
{
    const QString revision = QString::fromLatin1(COLOSSEUM_RUNTIME_REVISION);
    const QString fingerprint = QString::fromLatin1(COLOSSEUM_RUNTIME_SOURCE_FINGERPRINT);
    const QString dirty = QString::fromLatin1(COLOSSEUM_RUNTIME_DIRTY_STATE);
    QJsonObject build{
        {QStringLiteral("revision"), revision},
        {QStringLiteral("appVersion"), QCoreApplication::applicationVersion()},
        {QStringLiteral("sourceFingerprint"), fingerprint},
        {QStringLiteral("sourceFingerprintScope"), QString::fromLatin1(COLOSSEUM_RUNTIME_FINGERPRINT_SCOPE)},
        {QStringLiteral("dirtyState"), dirty},
        {QStringLiteral("metadataComplete"), bool(COLOSSEUM_RUNTIME_METADATA_COMPLETE)
            && revision != QStringLiteral("unknown")
            && !fingerprint.isEmpty()
            && (dirty == QStringLiteral("clean") || dirty == QStringLiteral("dirty"))}};
    QObject* app = QCoreApplication::instance();
    const bool demo = app && app->property("runtimeCaptureDemoProfile").toBool();
    build.insert(QStringLiteral("demoProfile"), demo);
    build.insert(QStringLiteral("profileKind"), demo
        ? app->property("runtimeCaptureProfileId").toString() : QStringLiteral("user"));
    return build;
}

QJsonObject snapshot(QQuickWindow* window, int maxElements, const HandleFor& handleFor,
                     qsizetype byteLimit)
{
    QJsonObject result = envelope(window);
    QJsonArray elements;
    if (!window || QThread::currentThread() != window->thread()) {
        result.insert(QStringLiteral("errorCode"), window
            ? QStringLiteral("WRONG_THREAD") : QStringLiteral("NO_WINDOW"));
        result.insert(QStringLiteral("elements"), elements);
        result.insert(QStringLiteral("truncated"), false);
        return result;
    }
    struct Row { QQuickItem* item; QJsonObject data; qsizetype cost; bool covered; bool kept = false; };
    PaintOrder paint;
    paint.walk(window->contentItem(), 0);
    QList<Row> rows;
    QHash<QString, int> names;
    int visited = 0;
    bool truncated = false;
    bool depthTruncated = false;
    maxElements = qBound(1, maxElements, 2048);
    constexpr int scanLimit = 50000;
    walkVisual(window->contentItem(), 0, [&](QQuickItem* item, int depth) {
        if (++visited > scanLimit) { truncated = true; return true; }
        if (depth >= kVisualTreeDepthLimit && !item->childItems().isEmpty()) {
            depthTruncated = true;
            truncated = true;
        }
        const QString name = item->objectName();
        // Lanista name resolution prefers any visible property match, including
        // off-screen retained items, so uniqueness must use that same census.
        if (!name.isEmpty() && item->isVisible()) ++names[name];
        const QRectF visible = visibleRect(item);
        if (visible.isEmpty()) return false;
        const QJsonObject source = sourceFor(item);
        const bool component = source.value(QStringLiteral("kind")).toString()
            == QStringLiteral("component-definition");
        const bool canAct = interactive(item);
        // Keep own pieces and actionable/named controls, excluding anonymous
        // Rectangle/Row/Loader scaffolding from the agent/capture map.
        if (!(component || canAct || !name.isEmpty())) return false;
        const bool covered = paint.covered(item, visible);
        QJsonObject row{
            {QStringLiteral("component"), source.value(QStringLiteral("component")).toString(
                componentName(item->metaObject()->className()))},
            {QStringLiteral("class"), QString::fromLatin1(item->metaObject()->className())},
            {QStringLiteral("objectName"), name},
            {QStringLiteral("sourceFile"), source.value(QStringLiteral("file"))},
            {QStringLiteral("source"), source},
            {QStringLiteral("rect"), rectJson(visible)},
            {QStringLiteral("depth"), depth},
            {QStringLiteral("z"), item->z()},
            {QStringLiteral("enabled"), item->isEnabled()},
            {QStringLiteral("interactive"), canAct},
            {QStringLiteral("geometry"), QStringLiteral("clipped-axis-aligned-bounds")},
            {QStringLiteral("occlusion"), covered ? QStringLiteral("covered") : QStringLiteral("not-covered")}};
        const qsizetype cost = QJsonDocument(row).toJson(QJsonDocument::Compact).size() + 256;
        rows.append({item, row, cost, covered});
        // Continue names census even when response budget is full; don't call
        // a name unique merely because its duplicate was beyond the page.
        return false;
    });
    const bool censusComplete = visited <= scanLimit && !depthTruncated;
    // Spend the budget on what can be seen, then on what is behind it.
    qsizetype bytes = 0;
    int kept = 0;
    for (const bool covered : {false, true}) {
        for (Row& row : rows) {
            if (row.covered != covered) continue;
            if (kept < maxElements && bytes + row.cost <= byteLimit) {
                row.kept = true;
                bytes += row.cost;
                ++kept;
            } else {
                truncated = true;
            }
        }
    }
    for (Row& row : rows) {
        if (!row.kept) continue;
        const QString name = row.item->objectName();
        const bool unique = censusComplete && !name.isEmpty() && names.value(name) == 1;
        row.data.insert(QStringLiteral("selector"), QJsonObject{
            {QStringLiteral("objectName"), name}, {QStringLiteral("unique"), unique}});
        row.data.insert(QStringLiteral("stableId"), unique ? QJsonValue(name) : QJsonValue());
        if (handleFor) row.data.insert(QStringLiteral("handle"), handleFor(row.item));
        elements.append(row.data);
    }
    result.insert(QStringLiteral("elements"), elements);
    result.insert(QStringLiteral("count"), elements.size());
    result.insert(QStringLiteral("visited"), visited);
    result.insert(QStringLiteral("truncated"), truncated);
    result.insert(QStringLiteral("selectorCensusComplete"), censusComplete);
    result.insert(QStringLiteral("occlusion"), QStringLiteral("opaque-rectangles"));
    return result;
}

QJsonObject ownerAt(QQuickWindow* window, const QPointF& point)
{
    QJsonObject result = snapshot(window);
    QJsonArray candidates;
    for (const auto& value : result.value(QStringLiteral("elements")).toArray()) {
        const QJsonObject row = value.toObject();
        const QJsonObject r = row.value(QStringLiteral("rect")).toObject();
        const QRectF rect(r.value(QStringLiteral("x")).toDouble(),
                          r.value(QStringLiteral("y")).toDouble(),
                          r.value(QStringLiteral("width")).toDouble(),
                          r.value(QStringLiteral("height")).toDouble());
        if (rect.contains(point)) candidates.append(row);
    }
    result.remove(QStringLiteral("elements"));
    result.insert(QStringLiteral("candidates"), candidates);
    result.insert(QStringLiteral("count"), candidates.size());
    result.insert(QStringLiteral("hitTest"), QStringLiteral("bounding-box-candidates"));
    result.insert(QStringLiteral("ambiguous"), candidates.size() != 1
        || result.value(QStringLiteral("truncated")).toBool());
    result.insert(QStringLiteral("owner"), candidates.size() == 1
        && !result.value(QStringLiteral("truncated")).toBool() ? candidates.first() : QJsonValue());
    return result;
}
}
