#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QString>

namespace LanistaPlayback {

static inline QJsonArray commands()
{
    return {
        QJsonObject{
            {QStringLiteral("name"), QStringLiteral("playback.open")},
            {QStringLiteral("description"), QStringLiteral("Open a video in the isolated test player.")},
            {QStringLiteral("arguments"), QJsonObject{
                {QStringLiteral("path"), QStringLiteral("Required absolute path to a local video under the configured media root.")}}},
            {QStringLiteral("returns"), QStringLiteral("accepted and a new playback sessionId. Use playback.state to check readiness.")}
        },
        QJsonObject{
            {QStringLiteral("name"), QStringLiteral("playback.state")},
            {QStringLiteral("description"), QStringLiteral("Read state for playback opened through Lanista.")},
            {QStringLiteral("arguments"), QJsonObject{
                {QStringLiteral("sessionId"), QStringLiteral("Optional playback session ID to verify.")}}},
            {QStringLiteral("returns"), QStringLiteral("sessionId, status, positionSeconds, and durationSeconds.")}
        },
        QJsonObject{
            {QStringLiteral("name"), QStringLiteral("playback.pause")},
            {QStringLiteral("description"), QStringLiteral("Pause the active playback session.")},
            {QStringLiteral("arguments"), QJsonObject{
                {QStringLiteral("sessionId"), QStringLiteral("Required playback session ID.")}}},
            {QStringLiteral("returns"), QStringLiteral("accepted. Use playback.state to confirm paused status.")}
        },
        QJsonObject{
            {QStringLiteral("name"), QStringLiteral("playback.resume")},
            {QStringLiteral("description"), QStringLiteral("Resume the active playback session.")},
            {QStringLiteral("arguments"), QJsonObject{
                {QStringLiteral("sessionId"), QStringLiteral("Required playback session ID.")}}},
            {QStringLiteral("returns"), QStringLiteral("accepted. Use playback.state to confirm playing status.")}
        },
        QJsonObject{
            {QStringLiteral("name"), QStringLiteral("playback.seek")},
            {QStringLiteral("description"), QStringLiteral("Seek within the active playback session.")},
            {QStringLiteral("arguments"), QJsonObject{
                {QStringLiteral("sessionId"), QStringLiteral("Required playback session ID.")},
                {QStringLiteral("seconds"), QStringLiteral("Required position in seconds, at least zero and below the video duration.")}}},
            {QStringLiteral("returns"), QStringLiteral("accepted. Use playback.state to check the resulting position.")}
        }
    };
}

} // namespace LanistaPlayback
