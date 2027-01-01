#pragma once

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>

namespace MpvSourceProfiles {
// ff-index is the container stream index, not mpv's selectable track ID.
// Neither a title tag nor the carrier codec establishes object audio.
inline QMap<int, QString> parse(const QByteArray &json)
{
    const auto root = QJsonDocument::fromJson(json).object();
    QMap<int, QString> labels;
    for (const auto &value : root.value("streams").toArray()) {
        const auto stream = value.toObject();
        const int index = stream.value("index").toInt(-1);
        if (index < 0) continue;
        const auto codec = stream.value("codec_name").toString();
        const auto profile = stream.value("profile").toString();
        if ((codec == "truehd" && profile == "Dolby TrueHD + Dolby Atmos")
            || (codec == "eac3" && profile == "Dolby Digital Plus + Dolby Atmos"))
            labels[index] = QStringLiteral("Dolby Atmos");
        else if (codec == "dts" && (profile == "DTS-HD MA + DTS:X"
                                   || profile == "DTS-HD MA + DTS:X IMAX"))
            labels[index] = QStringLiteral("DTS:X");
    }
    for (const auto &value : root.value("frames").toArray()) {
        const auto frame = value.toObject();
        const int index = frame.value("stream_index").toInt(-1);
        if (index < 0 || labels.contains(index)) continue;
        for (const auto &data : frame.value("side_data_list").toArray()) {
            const auto type = data.toObject().value("side_data_type").toString();
            if (type == "HDR Dynamic Metadata SMPTE2094-40 (HDR10+)"
                || type == "HDR Dynamic Metadata SMPTE2094-40"
                || type == "HDR10+ Dynamic Metadata (SMPTE 2094-40)")
                labels[index] = QStringLiteral("HDR10+");
        }
    }
    return labels;
}
}
