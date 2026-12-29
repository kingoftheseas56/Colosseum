#include "ReferenceSync.h"
#include "../subtitlesidecar.h"

#include <QFutureWatcher>
#include <QtConcurrentRun>
#include <algorithm>
#include <array>
#include <vector>

namespace Colosseum::Player {
namespace {
using Times = std::vector<qint64>;
constexpr int limit = 60000;
constexpr int step = 100;
constexpr int windows = 4;

QVariantMap refusal(const QString &reason)
{
    return {{"accepted", false}, {"reason", reason}, {"confidence", 0.0}};
}

Times starts(const QString &text)
{
    Times times;
    for (const auto &cue : parseSidecarSubtitles(text)) {
        // Simultaneous captions must not vote multiple times.
        if (cue.startMs >= 0 && cue.startMs <= 7LL * 86400000
            && (times.empty() || cue.startMs - times.back() >= 400))
            times.push_back(cue.startMs);
    }
    return times;
}

qint64 median(Times &values)
{
    auto mid = values.begin() + values.size() / 2;
    std::nth_element(values.begin(), mid, values.end());
    return *mid;
}
}

QVariantMap referenceDelay(const QString &reference, const QString &external,
                           const std::atomic_bool &cancelled)
{
    if (cancelled) return refusal("cancelled");
    if (reference.size() > 2000000 || external.size() > 2000000)
        return refusal("too-large");
    const Times ref = starts(reference);
    if (cancelled) return refusal("cancelled");
    const Times sub = starts(external);
    if (std::min(ref.size(), sub.size()) < 24 || sub.back() - sub.front() < 90000)
        return refusal("insufficient-coverage");

    // Cross-correlate onset times within one minute. Each vote is a
    // candidate absolute correction, independent of language or line number.
    std::array<int, 2 * limit / step + 1> bins{};
    for (auto t : sub) {
        if (cancelled) return refusal("cancelled");
        auto it = std::lower_bound(ref.begin(), ref.end(), t - limit);
        for (; it != ref.end() && *it <= t + limit; ++it)
            ++bins[(*it - t + limit + step / 2) / step];
    }
    auto support = [&](int i) {
        return bins[i] + (i ? bins[i - 1] : 0)
               + (i + 1 < int(bins.size()) ? bins[i + 1] : 0);
    };
    int best = 0;
    for (int i = 1; i < int(bins.size()); ++i)
        if (support(i) > support(best) ||
            (support(i) == support(best) && bins[i] > bins[best])) best = i;
    int runner = 0;
    for (int i = 0; i < int(bins.size()); ++i)
        if (std::abs(i - best) > 3) runner = std::max(runner, support(i));
    const int peak = support(best);
    if (peak < 16) return refusal("weak");
    if (runner * 4 >= peak * 3) return refusal("ambiguous");

    // Validate a single shift against four disjoint cue windows. Matching
    // radius < half the minimum spacing makes correspondence one-to-one.
    const int shift = best * step - limit;
    Times all;
    Times medians;
    double weakest = 1;
    for (int w = 0; w < windows; ++w) {
        if (cancelled) return refusal("cancelled");
        const auto first = w * sub.size() / windows;
        const auto end = (w + 1) * sub.size() / windows;
        Times offsets;
        for (auto i = first; i < end; ++i) {
            const auto target = sub[i] + shift;
            auto match = std::lower_bound(ref.begin(), ref.end(), target - 180);
            if (match != ref.end() && *match <= target + 180)
                offsets.push_back(*match - sub[i]);
        }
        weakest = std::min(weakest, double(offsets.size()) / (end - first));
        if (offsets.size() < 4 || weakest < 0.65) return refusal("inconsistent-windows");
        medians.push_back(median(offsets));
        all.insert(all.end(), offsets.begin(), offsets.end());
    }
    const auto extremes = std::minmax_element(medians.begin(), medians.end());
    if (*extremes.second - *extremes.first > 100) return refusal("drift");
    if (all.size() * 2 < ref.size()) return refusal("weak-reference");
    const auto delay = median(all);
    if (std::abs(delay) > limit) return refusal("out-of-range");
    // A dense track can have good coverage even with a competing offset.
    // Require a clear margin as well as independent local agreement.
    const double confidence = weakest * (1.0 - double(runner) / peak);
    if (confidence < 0.45) return refusal("low-confidence");
    return {{"accepted", true}, {"delayMs", delay}, {"reason", QString()},
            {"confidence", confidence}};
}

void ReferenceSync::cancel()
{
    if (m_cancelled) *m_cancelled = true;
    m_cancelled.reset();
}

void ReferenceSync::preview(const QString &reference, const QString &external)
{
    cancel();
    auto token = m_cancelled = std::make_shared<std::atomic_bool>(false);
    auto *watcher = new QFutureWatcher<QVariantMap>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, token] {
        watcher->deleteLater();
        if (*token) return;
        m_cancelled.reset();
        Q_EMIT finished(watcher->result());
    });
    watcher->setFuture(QtConcurrent::run([reference, external, token] {
        return referenceDelay(reference, external, *token);
    }));
}
}
