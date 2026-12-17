#pragma once
#include "TransferJournal.h"

// Only the local head can own a waiting admission ticket. Drop that
// ticket when promoting a different job so its stale wake cannot block it.
template<class List, class Job, class Key>
void selectDownloadHead(List &jobs, Job job, Key key)
{
    if (jobs.size() < 2) return;
    auto &journal = TransferJournal::instance();
    const auto order = journal.order();
    if (order.isEmpty()) return;
    qsizetype best = order.size() + 1, chosen = 0;
    for (qsizetype i = 0; i < jobs.size(); ++i) {
        auto id = key(job(jobs[i]));
        if (journal.held(id)) continue;
        const auto rank = order.indexOf(id);
        // Preserve the original position of unjournaled local imports.
        if (rank < 0) {
            if (!i || best > order.size()) chosen = i;
            break;
        }
        if (rank < best) { best = rank; chosen = i; }
        if (!best) break;
    }
    if (chosen) {
        job(jobs.first())->admission.reset();
        jobs.move(chosen, 0);
    }
}
