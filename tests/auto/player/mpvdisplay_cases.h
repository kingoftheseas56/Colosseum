#pragma once

#include "player/mpvdisplay.h"
#include <QTest>

namespace MpvDisplayCases {
inline void run()
{
    const QVariantMap unknown{{"displayHdr", QStringLiteral("unknown")}};
    QCOMPARE(MpvDisplay::query(0), unknown);
#ifdef Q_OS_WIN
    using namespace MpvDisplay::Detail;
    std::vector<DISPLAYCONFIG_PATH_INFO> paths(2);
    // Source and target IDs are adapter-local. Match the second monitor.
    paths[0].sourceInfo.adapterId.LowPart = 1;
    paths[1].sourceInfo.adapterId.LowPart = 2;
    auto &target = paths[1].targetInfo;
    target.adapterId.LowPart = 3;
    target.id = 17;
    target.targetAvailable = TRUE;
    target.refreshRate = {60000, 1001};

    UINT32 packet = 15, flags = 0x33, mode = 2, bits = 10;
    const auto getInfo = [&](DISPLAYCONFIG_DEVICE_INFO_HEADER *header) -> LONG {
        if (header->type == DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME) {
            auto *source = reinterpret_cast<DISPLAYCONFIG_SOURCE_DEVICE_NAME *>(header);
            source->viewGdiDeviceName[0] = header->adapterId.LowPart == 2 ? L'B' : L'A';
            return ERROR_SUCCESS;
        }
        if (UINT32(header->type) != packet || header->adapterId.LowPart != 3 || header->id != 17
            || header->size != sizeof(*header) + (packet == 15 ? 16 : 12))
            return ERROR_NOT_SUPPORTED;
        auto *info = reinterpret_cast<ColorInfo *>(header);
        info->flags = flags;
        info->bitsPerChannel = bits;
        if (packet == 15)
            info->mode = mode;
        return ERROR_SUCCESS;
    };
    const auto read = [&] { return forMonitor(L"B", paths, getInfo); };
    const auto hdr = read();
    QCOMPARE(hdr.value("displayHdr").toString(), "hdr");
    QCOMPARE(hdr.value("displayHdrCapable"), QVariant(true));
    QCOMPARE(hdr.value("displayBits").toInt(), 10);
    QCOMPARE(hdr.value("displayHz").toDouble(), 60000.0 / 1001);
    QCOMPARE(forMonitor(L"C", paths, getInfo), unknown);

    mode = 0; // User enabled HDR, but SDR is active.
    const auto disabled = read();
    QCOMPARE(disabled.value("displayHdr").toString(), "sdr");
    QCOMPARE(disabled.value("displayHdrCapable"), QVariant(true));
    mode = 1;
    flags = 0xc3; // Active WCG only.
    QCOMPARE(read().value("displayHdr").toString(), "sdr");
    QCOMPARE(read().value("displayHdrCapable"), QVariant(false));
    mode = 99;
    QCOMPARE(read().value("displayHdr").toString(), "unknown");

    packet = 9;
    flags = 3; // Legacy Advanced Color alone cannot confirm HDR.
    bits = 0;
    target.refreshRate.Denominator = 0;
    QCOMPARE(read(), unknown);
    flags = 7;
    QCOMPARE(read().value("displayHdr").toString(), "sdr");
    flags = 0;
    QCOMPARE(read().value("displayHdrCapable"), QVariant(false));
    packet = 0; // Neither packet is available.
    QCOMPARE(read(), unknown);

    packet = 15;
    mode = 2;
    flags = 0x33;
    target.targetAvailable = FALSE;
    QCOMPARE(read(), unknown);
    target.targetAvailable = TRUE;
    paths[0].sourceInfo = paths[1].sourceInfo;
    paths[0].targetInfo.targetAvailable = TRUE;
    QCOMPARE(read(), unknown);
#else
    QCOMPARE(MpvDisplay::query(1), unknown);
#endif
}
} // namespace MpvDisplayCases
