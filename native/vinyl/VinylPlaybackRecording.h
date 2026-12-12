#pragma once

#include <QRegularExpression>
#include <QVariantMap>

namespace vinyl {

inline bool isPlaybackVideoId(const QString &id)
{
    static const QRegularExpression pattern(QStringLiteral("\\A[A-Za-z0-9_-]{11}\\z"));
    return pattern.match(id).hasMatch();
}

inline QString playbackRecordingId(const QVariantMap &track)
{
    const auto video = track.value(QStringLiteral("videoId")).toString();
    if (!isPlaybackVideoId(video))
        return {};
    const auto audio = track.value(QStringLiteral("audioVideoId")).toString();
    if (isPlaybackVideoId(audio)
        && !track.value(QStringLiteral("id")).toString().startsWith(QStringLiteral("ytm:video:")))
        return audio;
    return video;
}

} // namespace vinyl
