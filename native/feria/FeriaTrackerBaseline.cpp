#include "FeriaRequestRules.h"

namespace FeriaRequestRules {
// The build carries a validated, immutable wildcard-domain snapshot. No
// network or disk access on the request path. Each independently configured
// profile shares the same immutable source, not its site exceptions or counts.
const QSet<QString> &trackerBaseline()
{
    static const QSet<QString> baseline = [] {
        static constexpr const char *chunks[] = {
#include "tracker-baseline/TrackerDomains.inc"
        };
        QSet<QString> hosts;
        hosts.reserve(110000);
        for (const auto *chunk : chunks) {
            const auto lines = QString::fromLatin1(chunk).split(u'\n', Qt::SkipEmptyParts);
            for (const auto &host : lines) {
                if (!validHost(host) || host == u"localhost" || hosts.contains(host)
                    || (host.back().isDigit() && !QHostAddress(host).isNull())) return QSet<QString>{};
                hosts.insert(host);
            }
        }
        if (hosts.size() < 50000 || hosts.size() > 150000) return QSet<QString>{};
        return hosts;
    }();
    return baseline;
}

} // namespace FeriaRequestRules
