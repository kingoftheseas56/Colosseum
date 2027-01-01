#include "player/mpvsourceprofiles.h"
#include <QDebug>

// Standalone QtCore test. Compile with native/ on the include path.
int main()
{
    const auto labels = MpvSourceProfiles::parse(R"json({
        "streams":[
            {"index":9,"codec_name":"truehd","profile":"Dolby TrueHD + Dolby Atmos"},
            {"index":3,"codec_name":"eac3","profile":"Dolby Digital Plus + Dolby Atmos"},
            {"index":4,"codec_name":"dts","profile":"DTS-HD MA + DTS:X"},
            {"index":6,"codec_name":"dts","profile":"DTS-HD MA + DTS:X IMAX"},
            {"index":7,"codec_name":"dts","profile":"DTS-HD MA","tags":{"title":"DTS:X"}},
            {"index":8,"codec_name":"truehd","profile":"TrueHD","tags":{"title":"Dolby Atmos"}},
            {"index":10,"codec_name":"eac3","profile":"No Dolby Atmos"},
            {"index":11,"codec_name":"dts","profile":"DTS-HD MA + DTS:Xylophone"},
            {"index":12,"codec_name":"aac","profile":"Dolby TrueHD + Dolby Atmos"},
            {"index":13,"codec_name":"truehd","profile":"Dolby Digital Plus + Dolby Atmos"},
            {"codec_name":"dts","profile":"DTS-HD MA + DTS:X"}
        ],
        "frames":[
            {"stream_index":0,"side_data_list":[{"side_data_type":"Mastering display metadata"}]},
            {"stream_index":0,"side_data_list":[{"side_data_type":"HDR Dynamic Metadata SMPTE2094-40 (HDR10+)"}]},
            {"stream_index":1,"side_data_list":[{"side_data_type":"HDR Dynamic Metadata SMPTE2094-40"}]},
            {"stream_index":2,"side_data_list":[{"side_data_type":"HDR10+ Dynamic Metadata (SMPTE 2094-40)"}]},
            {"stream_index":5,"side_data_list":[{"side_data_type":"HDR Dynamic Metadata SMPTE2094-400"},
                {"side_data_type":"No HDR10+"},{"side_data_type":"HDR Dynamic Metadata SMPTE2094-10"},
                {"side_data_type":"Content light level metadata"}]},
            {"stream_index":9,"side_data_list":[{"side_data_type":"HDR Dynamic Metadata SMPTE2094-40"}]},
            {"side_data_list":[{"side_data_type":"HDR Dynamic Metadata SMPTE2094-40"}]}
        ]
    })json");
    const QMap<int, QString> expected{{0,"HDR10+"}, {1,"HDR10+"}, {2,"HDR10+"},
        {3,"Dolby Atmos"}, {4,"DTS:X"}, {6,"DTS:X"}, {9,"Dolby Atmos"}};
    if (labels != expected || !MpvSourceProfiles::parse("{").isEmpty()
        || !MpvSourceProfiles::parse("{}").isEmpty()) {
        qCritical() << labels;
        return 1;
    }
    qInfo() << labels;
}
