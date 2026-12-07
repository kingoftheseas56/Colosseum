#pragma once

#include "VaultKit.h"

namespace VaultEpisodeMatcher {

// The caller has already identified the show. Each input path gets one decision
// in the same order. A matched decision always identifies a canonical season
// and episode, including when the filename uses series-wide numbering.
QList<VaultKit::SeasonEpisode> matchEpisodes(const QStringList& paths, const QString& imdb,
                                            const QString& showTitle, const QVariantList& videos);

} // namespace VaultEpisodeMatcher
