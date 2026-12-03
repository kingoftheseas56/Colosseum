#include "devtools/RuntimeDirector.h"
#include "devtools/RuntimeIntrospection.h"

#include <QCryptographicHash>
#include <QEasingCurve>
#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QStringList>
#include <QVariant>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMetaEnum>
#include <QMetaProperty>
#include <QPointer>
#include <QPropertyAnimation>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSet>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <cmath>
#include <memory>

namespace {
using namespace RuntimeDirector;
constexpr const char* kJobName = "_colosseumDirectorJob";

bool integer(const QJsonValue& value, int low, int high, int& output)
{
    if (!value.isDouble() || !std::isfinite(value.toDouble()))
        return false;
    const double d = value.toDouble();
    if (std::floor(d) != d || d < low || d > high)
        return false;
    output = int(d);
    return true;
}

bool visibleIn(QQuickItem* item, QQuickWindow* window)
{
    if (!item || item->window() != window || item->width() <= 0 || item->height() <= 0)
        return false;
    QRectF rect = item->mapRectToScene(item->boundingRect());
    for (auto* parent = item; parent; parent = parent->parentItem()) {
        if (!parent->isVisible() || parent->opacity() <= 0)
            return false;
        if (parent->clip())
            rect = rect.intersected(parent->mapRectToScene(parent->boundingRect()));
    }
    return !rect.intersected(QRectF(0, 0, window->width(), window->height())).isEmpty();
}

QQuickItem* uniqueName(QQuickWindow* window, const QString& name)
{
    if (name == QStringLiteral("window")) return window->contentItem();
    if (name.isEmpty() || name.size() > 256)
        return nullptr;
    QQuickItem* result = nullptr;
    int matches = 0;
    RuntimeIntrospection::walkVisual(window->contentItem(), 0,
        [&](QQuickItem* item, int) {
            if (item->objectName() == name) {
                result = item;
                ++matches;
            }
            return matches > 1;
        });
    return matches == 1 ? result : nullptr;
}

class Job final : public QObject {
public:
    Job(QQuickWindow* w, Success ok, Failure bad)
        : QObject(w), window(w), success(std::move(ok)), failure(std::move(bad))
    {
        setObjectName(QString::fromLatin1(kJobName));
        clock.start();
        connect(w, &QObject::destroyed, this, [this] {
            fail("DIRECTOR_CANCELLED", "The bound window was destroyed.");
        });
    }
    void finish(QJsonObject value)
    {
        if (done) return;
        done = true;
        value.insert(QStringLiteral("elapsedMs"), double(clock.elapsed()));
        success(value);
        deleteLater();
    }
    void fail(const QString& code, const QString& message)
    {
        if (done) return;
        done = true;
        failure(code, message);
        deleteLater();
    }
    QPointer<QQuickWindow> window;
    bool done = false;
    QElapsedTimer clock;
private:
    Success success;
    Failure failure;
};

struct Asset {
    QString object;
    QPointer<QQuickItem> item;
    QByteArray source;
    QByteArray expectedHash;
    int ready = -1;
    int error = -1;
};

void ready(Job* job, const QJsonObject& p)
{
    QJsonArray required = p.value(QStringLiteral("required")).toArray();
    if (required.isEmpty()) {
        const auto json = p.value(QStringLiteral("required_json")).toString().toUtf8();
        if (json.size() > 128 * 1024) {
            job->fail("DIRECTOR_BAD_COHORT", "Image cohort exceeds 128 KiB.");
            return;
        }
        const auto doc = QJsonDocument::fromJson(json);
        if (doc.isArray()) required = doc.array();
    }
    int timeoutMs = 0;
    if (required.isEmpty() || required.size() > 512 ||
        !integer(p.value(QStringLiteral("timeout_ms")), 100, 30000, timeoutMs)) {
        job->fail("DIRECTOR_BAD_COHORT",
                  "Declare 1..512 required images and a timeout_ms of 100..30000.");
        return;
    }
    const QString surfaceName = p.value(QStringLiteral("surface")).toString();
    QPointer<QQuickItem> surface = uniqueName(job->window, surfaceName);
    if (!visibleIn(surface, job->window)) {
        job->fail("DIRECTOR_SURFACE_UNAVAILABLE", "The named shot surface is absent or ambiguous.");
        return;
    }
    auto assets = std::make_shared<QList<Asset>>();
    QSet<QString> names;
    for (const auto& value : required) {
        const auto desc = value.toObject();
        QString name = desc.value(QStringLiteral("object")).toString();
        auto* item = name.isEmpty() ? nullptr : uniqueName(job->window, name);
        const auto selectorHash = desc.value(QStringLiteral("sourceSha256")).toString().toLatin1().toLower();
        if (name.isEmpty() && selectorHash.size() == 64) {
            // An unnamed Image can be selected by its frozen source identity.
            // Repeated artwork is ambiguous; use a named Image for that case.
            int matches = 0;
            RuntimeIntrospection::walkVisual(surface, 0, [&](QQuickItem* candidate, int) {
                if (!candidate->property("sourceSize").isValid()) return false;
                const auto source = candidate->property("source").toUrl().toEncoded();
                if (!source.isEmpty() &&
                    QCryptographicHash::hash(source,QCryptographicHash::Sha256).toHex() == selectorHash) {
                    item = candidate;
                    ++matches;
                }
                return matches > 1;
            });
            if (matches != 1) item = nullptr;
            name = QStringLiteral("sha256:") + QString::fromLatin1(selectorHash);
        }
        bool inSurface = false;
        for (auto* ancestor = item; ancestor; ancestor = ancestor->parentItem())
            if (ancestor == surface) { inSurface = true; break; }
        if (!item || !inSurface || names.contains(name)) {
            job->fail("DIRECTOR_BAD_COHORT",
                      "Each required image must be a unique named descendant of the shot surface.");
            return;
        }
        const int index = item->metaObject()->indexOfProperty("status");
        const auto status = index < 0 ? QMetaProperty() : item->metaObject()->property(index);
        const auto enumeration = status.enumerator();
        const int readyValue = enumeration.keyToValue("Ready");
        const int errorValue = enumeration.keyToValue("Error");
        if (!status.isEnumType() || readyValue < 0 || errorValue < 0 ||
            !item->property("sourceSize").isValid() || !item->property("source").isValid()) {
            job->fail("DIRECTOR_NOT_IMAGE", "A required target does not expose the Qt Image contract.");
            return;
        }
        const auto expected = desc.value(QStringLiteral("sourceSha256")).toString().toLatin1().toLower();
        if (!expected.isEmpty() &&
            (expected.size() != 64 || QByteArray::fromHex(expected).size() != 32)) {
            job->fail("DIRECTOR_BAD_COHORT", "sourceSha256 must be a SHA-256 hex digest.");
            return;
        }
        assets->append({name, item, {}, expected, readyValue, errorValue});
        names.insert(name);
    }
    auto frames = std::make_shared<int>(0);
    auto armed = std::make_shared<bool>(false);
    auto sample = [job, surface, assets, frames, armed](bool presented) {
        if (job->done) return;
        if (!job->window || !visibleIn(surface, job->window)) {
            job->fail("DIRECTOR_CANCELLED", "The shot surface left the bound window.");
            return;
        }
        bool allReady = true;
        for (auto& asset : *assets) {
            if (!asset.item || asset.item->window() != job->window) {
                job->fail("DIRECTOR_CANCELLED", "A required image was destroyed or reparented.");
                return;
            }
            const auto source = asset.item->property("source").toUrl().toEncoded();
            if (source.isEmpty()) {
                job->fail("DIRECTOR_PARTIAL", "A required image has no source.");
                return;
            }
            const auto hash = QCryptographicHash::hash(source, QCryptographicHash::Sha256).toHex();
            if (asset.source.isEmpty()) asset.source = source;
            if (source != asset.source ||
                (!asset.expectedHash.isEmpty() && hash != asset.expectedHash)) {
                job->fail("DIRECTOR_CANCELLED", "A required image source changed during the shot.");
                return;
            }
            const int state = asset.item->property("status").toInt();
            if (state == asset.error) {
                job->fail("DIRECTOR_PARTIAL", "A required image reported Image.Error.");
                return;
            }
            allReady = allReady && state == asset.ready;
        }
        if (!allReady) {
            *frames = 0;
            *armed = false;
        } else if (!*armed) {
            *armed = true;
            *frames = 0;
        } else if (presented) {
            ++*frames;
        }
        if (*frames >= 2) {
            QJsonArray cohort;
            for (const auto& asset : *assets)
                cohort.append(QJsonObject{
                    {"object", asset.object.startsWith(QStringLiteral("sha256:")) ? QString{} : asset.object},
                    {"sourceSha256", QString::fromLatin1(
                         QCryptographicHash::hash(asset.source, QCryptographicHash::Sha256).toHex())}});
            const auto digest = QCryptographicHash::hash(
                QJsonDocument(cohort).toJson(QJsonDocument::Compact), QCryptographicHash::Sha256);
            job->finish({{"state", "settled"}, {"requiredCount", assets->size()},
                         {"framesAfterReady", *frames}, {"cohort", cohort},
                         {"cohortSha256", QString::fromLatin1(digest.toHex())}});
            return;
        }
        job->window->update();
    };
    auto* timer = new QTimer(job);
    timer->setInterval(50);
    QObject::connect(timer, &QTimer::timeout, job, [sample] { sample(false); });
    QObject::connect(job->window, &QQuickWindow::frameSwapped, job,
                     [sample] { sample(true); }, Qt::QueuedConnection);
    QTimer::singleShot(timeoutMs, job, [job] {
        job->fail("DIRECTOR_TIMED_OUT", "The declared image cohort did not settle before its deadline.");
    });
    timer->start();
    sample(false);
}

void glide(Job* job, const QJsonObject& p)
{
    auto* window = job->window.data();
    QPointer<QQuickItem> surface = uniqueName(window, p.value("surface").toString());
    int duration = 0;
    const bool hasOffset = p.contains("offset");
    const bool hasTarget = p.contains("target") && !p.value("target").toString().isEmpty();
    const QHash<QString, QEasingCurve::Type> curves{
        {"linear", QEasingCurve::Linear}, {"inOutCubic", QEasingCurve::InOutCubic},
        {"outCubic", QEasingCurve::OutCubic}, {"inOutSine", QEasingCurve::InOutSine}};
    const QString easing = p.value("easing").toString();
    if (!surface || !visibleIn(surface, window) || hasOffset == hasTarget ||
        !integer(p.value("duration_ms"), 100, 20000, duration) || !curves.contains(easing)) {
        job->fail("DIRECTOR_BAD_GLIDE", "Use a unique visible surface, target or offset, bounded duration and easing.");
        return;
    }
    const int propertyIndex = surface->metaObject()->indexOfProperty("contentY");
    if (propertyIndex < 0 || !surface->metaObject()->property(propertyIndex).isWritable() ||
        !surface->property("contentHeight").isValid()) {
        job->fail("DIRECTOR_NOT_SCROLLABLE", "Surface has no writable contentY/contentHeight.");
        return;
    }
    const double start = surface->property("contentY").toDouble();
    const double origin = surface->property("originY").isValid()
        ? surface->property("originY").toDouble() : 0.0;
    const double contentHeight = surface->property("contentHeight").toDouble();
    const double height = surface->height();
    const double maximum = origin + qMax(0.0, contentHeight - height);
    double raw = 0;
    QPointer<QQuickItem> target;
    QString align = p.value("align").toString(QStringLiteral("start"));
    if (hasTarget) {
        target = uniqueName(window, p.value("target").toString());
        bool descendant = false;
        for (auto* ancestor = target.data(); ancestor; ancestor = ancestor->parentItem())
            if (ancestor == surface) { descendant = true; break; }
        if (!target || !descendant || !QStringList{"start","center","end"}.contains(align)) {
            job->fail("DIRECTOR_BAD_TARGET", "Target must be a unique descendant and align start/center/end.");
            return;
        }
        const auto rect = target->mapRectToItem(surface, target->boundingRect());
        raw = start + rect.top();
        if (align == "center") raw -= (height - rect.height()) / 2.0;
        if (align == "end") raw -= height - rect.height();
    } else {
        if (!p.value("offset").isDouble()) {
            job->fail("DIRECTOR_BAD_GLIDE", "offset must be a finite number.");
            return;
        }
        raw = p.value("offset").toDouble();
        if (raw < origin || raw > maximum) {
            job->fail("DIRECTOR_OFFSET_OUT_OF_RANGE", "Explicit offset is outside the current scroll range.");
            return;
        }
    }
    if (!std::isfinite(raw) || !std::isfinite(start) || !std::isfinite(maximum)) {
        job->fail("DIRECTOR_BAD_GLIDE", "Scroll geometry is not finite.");
        return;
    }
    const double destination = qBound(origin, raw, maximum);
    auto* animation = new QPropertyAnimation(surface, "contentY", job);
    animation->setStartValue(start);
    animation->setEndValue(destination);
    animation->setDuration(duration);
    animation->setEasingCurve(curves.value(easing));
    auto updates = std::make_shared<int>(0);
    QObject::connect(animation, &QPropertyAnimation::valueChanged, job,
        [job,surface,target,hasTarget,contentHeight,height,updates](const QVariant&) {
            ++*updates;
            if (job->done) return;
            if (!surface || surface->window() != job->window || !visibleIn(surface, job->window) ||
                (hasTarget && !target) ||
                std::abs(surface->height() - height) > 0.05 ||
                std::abs(surface->property("contentHeight").toDouble() - contentHeight) > 0.05)
                job->fail("DIRECTOR_CANCELLED", "The scroll surface or target changed during the glide.");
        });
    QObject::connect(animation, &QPropertyAnimation::finished, job,
        [job,surface,start,raw,destination,duration,easing,updates] {
            if (job->done) return;
            if (!surface) {
                job->fail("DIRECTOR_CANCELLED", "The scroll surface was destroyed.");
                return;
            }
            surface->setProperty("contentY", destination);
            const double finalOffset = surface->property("contentY").toDouble();
            if (std::abs(finalOffset - destination) > 0.05) {
                job->fail("DIRECTOR_NOT_SETTLED", "The surface did not retain the requested final offset.");
                return;
            }
            job->finish({{"startOffset",start},{"rawTargetOffset",raw},{"targetOffset",destination},
                         {"finalOffset",finalOffset},{"durationMs",duration},{"easing",easing},
                         {"updates",*updates},{"clamped",raw != destination},
                         {"alreadyAtTarget",std::abs(start-destination)<=0.05}});
        });
    QTimer::singleShot(duration + 2000, job, [job] {
        job->fail("DIRECTOR_TIMED_OUT", "The glide did not finish.");
    });
    animation->start();
}
} // namespace

void RuntimeDirector::execute(const QString& command, const QJsonObject& payload,
                              QQuickWindow* window, const Resolver& resolve,
                              const Success& success, const Failure& failure)
{
    Q_UNUSED(resolve); // Names are resolved uniquely with the shared walker, never by first-match.
    if (!window || QThread::currentThread() != window->thread() ||
        !window->isVisible() || window->visibility() == QWindow::Minimized) {
        failure("DIRECTOR_WINDOW_UNAVAILABLE", "Director requires its visible bound window on the GUI thread.");
        return;
    }
    if (window->findChild<QObject*>(QString::fromLatin1(kJobName), Qt::FindDirectChildrenOnly)) {
        failure("DIRECTOR_BUSY", "A Director operation is already active for this window.");
        return;
    }
    auto* job = new Job(window, success, failure);
    if (command == "director-ready") {
        ready(job, payload);
    } else if (command == "director-glide") {
        glide(job, payload);
    } else if (command == "director-hold") {
        int duration = 0;
        if (!integer(payload.value("duration_ms"), 0, 20000, duration)) {
            job->fail("DIRECTOR_BAD_DURATION", "duration_ms must be an integer between 0 and 20000.");
            return;
        }
        QTimer::singleShot(duration, job, [job,duration] {
            job->finish({{"state","held"},{"durationMs",duration}});
        });
    } else {
        job->fail("DIRECTOR_UNKNOWN_COMMAND", "Unknown Director command.");
    }
}
