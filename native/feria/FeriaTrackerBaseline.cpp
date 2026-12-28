#include "FeriaTrackerBaselineValidation.h"
#include <QDebug>

namespace FeriaRequestRules {
namespace {
struct Baseline { qsizetype expected; QSet<QString> hosts; };
const Baseline &bundled()
{
    static const Baseline baseline = [] {
        static constexpr const char *chunks[] = {
#include "tracker-baseline/TrackerDomains.inc"
        };
        QStringList text;
        for (const auto *chunk : chunks) text.append(QString::fromLatin1(chunk));
        auto result = validateTrackerChunks(text, FERIA_TRACKER_BASELINE_COUNT);
        if (result.isEmpty()) qCritical("Feria bundled tracker list validation failed");
        return Baseline{FERIA_TRACKER_BASELINE_COUNT, std::move(result)};
#undef FERIA_TRACKER_BASELINE_COUNT
    }();
    return baseline;
}
}
const QSet<QString> &trackerBaseline() { return bundled().hosts; }
qsizetype trackerBaselineExpectedCount() { return bundled().expected; }
} // namespace FeriaRequestRules
