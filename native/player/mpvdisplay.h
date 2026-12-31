#pragma once

#include <QVariantMap>

#ifdef Q_OS_WIN
#include <QtCore/qt_windows.h>
#include <cstddef>
#include <vector>
#endif

namespace MpvDisplay {
namespace Detail {
inline QVariantMap unknown()
{
    return {{"displayHdr", QStringLiteral("unknown")}};
}

#ifdef Q_OS_WIN
// wingdi.h gates GET_ADVANCED_COLOR_INFO_2 on the build target, even when
// the running OS supports it. The original packet ends just before mode.
struct ColorInfo {
    DISPLAYCONFIG_DEVICE_INFO_HEADER header;
    UINT32 flags;
    UINT32 encoding;
    UINT32 bitsPerChannel;
    UINT32 mode;
};
constexpr auto colorInfo2 = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(15);
constexpr auto colorInfo1 = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(9);
#if defined(NTDDI_WIN11_GE) && NTDDI_VERSION >= NTDDI_WIN11_GA
static_assert(sizeof(ColorInfo) == sizeof(DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO_2));
static_assert(offsetof(ColorInfo, mode) == sizeof(DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO));
#endif

template<typename GetInfo>
inline QVariantMap forMonitor(const WCHAR *device, const std::vector<DISPLAYCONFIG_PATH_INFO> &paths,
                              GetInfo getInfo)
{
    const DISPLAYCONFIG_PATH_TARGET_INFO *target = nullptr;
    for (const auto &path : paths) {
        const auto &source = path.sourceInfo;
        DISPLAYCONFIG_SOURCE_DEVICE_NAME name{};
        name.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, sizeof(name), source.adapterId, source.id};
        if (getInfo(&name.header) != ERROR_SUCCESS || lstrcmpiW(device, name.viewGdiDeviceName) != 0)
            continue;
        // Cloned displays share a GDI source. The HWND cannot select a sink.
        if (target || !path.targetInfo.targetAvailable)
            return unknown();
        target = &path.targetInfo;
    }
    if (!target)
        return unknown();

    auto result = unknown();
    const auto rate = target->refreshRate;
    if (rate.Numerator && rate.Denominator)
        result.insert("displayHz", double(rate.Numerator) / rate.Denominator);

    ColorInfo info{};
    info.header = {colorInfo2, sizeof(info), target->adapterId, target->id};
    if (getInfo(&info.header) == ERROR_SUCCESS) {
        // activeColorMode is independent of the user's HDR preference.
        constexpr UINT32 sdr = 0, wcg = 1, hdr = 2, hdrSupported = 1u << 4;
        result.insert("displayHdrCapable", bool(info.flags & hdrSupported));
        if (info.mode == hdr)
            result.insert("displayHdr", QStringLiteral("hdr"));
        else if (info.mode == sdr || info.mode == wcg)
            result.insert("displayHdr", QStringLiteral("sdr"));
    } else {
        info = {};
        info.header = {colorInfo1, offsetof(ColorInfo, mode), target->adapterId, target->id};
        if (getInfo(&info.header) != ERROR_SUCCESS)
            return result;
        // Legacy Advanced Color covers both HDR and wide-gamut SDR.
        constexpr UINT32 supported = 1, enabled = 2, wideColorEnforced = 4, forceDisabled = 8;
        if (!(info.flags & enabled) || (info.flags & wideColorEnforced))
            result.insert("displayHdr", QStringLiteral("sdr"));
        if (!(info.flags & (supported | enabled | wideColorEnforced | forceDisabled)))
            result.insert("displayHdrCapable", false);
    }
    if (info.bitsPerChannel)
        result.insert("displayBits", int(info.bitsPerChannel));
    return result;
}
#endif
} // namespace Detail

// Read-only worker-thread snapshot. A missing optional key means no evidence.
inline QVariantMap query(quintptr nativeWindow)
{
#ifdef Q_OS_WIN
    const auto window = reinterpret_cast<HWND>(nativeWindow);
    const auto monitor = window ? MonitorFromWindow(window, MONITOR_DEFAULTTONULL) : nullptr;
    MONITORINFOEXW info{};
    info.cbSize = sizeof(info);
    if (!monitor || !GetMonitorInfoW(monitor, &info))
        return Detail::unknown();

    // A topology change can invalidate the buffer sizes between these calls.
    for (int attempt = 0; attempt < 2; ++attempt) {
        UINT32 pathCount = 0, modeCount = 0;
        if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &pathCount, &modeCount) != ERROR_SUCCESS
            || !pathCount || !modeCount)
            break;
        std::vector<DISPLAYCONFIG_PATH_INFO> paths(pathCount);
        std::vector<DISPLAYCONFIG_MODE_INFO> modes(modeCount);
        const auto status = QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &pathCount, paths.data(),
                                               &modeCount, modes.data(), nullptr);
        if (status == ERROR_INSUFFICIENT_BUFFER)
            continue;
        if (status != ERROR_SUCCESS)
            break;
        paths.resize(pathCount);
        auto result = Detail::forMonitor(info.szDevice, paths, DisplayConfigGetDeviceInfo);
        if (MonitorFromWindow(window, MONITOR_DEFAULTTONULL) == monitor)
            return result;
        break;
    }
#else
    Q_UNUSED(nativeWindow)
#endif
    return Detail::unknown();
}
} // namespace MpvDisplay
