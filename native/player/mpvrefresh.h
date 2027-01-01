#pragma once

#include <cmath>
#include <cstdint>

#ifdef _WIN32
#include <windows.h>
#include <string>
#include <vector>
#endif

namespace MpvRefresh {
#ifdef _WIN32
struct Device {
    std::wstring name, monitor;
    bool operator==(const Device &other) const {
        return name == other.name && monitor == other.monitor;
    }
};

inline bool sameFormat(const DEVMODEW &a, const DEVMODEW &b)
{
    return a.dmPelsWidth == b.dmPelsWidth && a.dmPelsHeight == b.dmPelsHeight
        && a.dmBitsPerPel == b.dmBitsPerPel && a.dmDisplayFlags == b.dmDisplayFlags
        && a.dmDisplayOrientation == b.dmDisplayOrientation
        && a.dmDisplayFixedOutput == b.dmDisplayFixedOutput;
}

inline bool sameMode(const DEVMODEW &a, const DEVMODEW &b)
{
    return sameFormat(a, b) && a.dmPosition.x == b.dmPosition.x && a.dmPosition.y == b.dmPosition.y
        && a.dmDisplayFrequency == b.dmDisplayFrequency;
}

struct Windows {
    static Device identify(const std::wstring &name)
    {
        Device device;
        if (name.empty()) return {};
        for (DWORD i = 0; ; ++i) {
            DISPLAY_DEVICEW monitor{};
            monitor.cb = sizeof monitor;
            if (!EnumDisplayDevicesW(name.c_str(), i, &monitor, EDD_GET_DEVICE_INTERFACE_NAME))
                break;
            if (!(monitor.StateFlags & DISPLAY_DEVICE_ACTIVE)) continue;
            if (!monitor.DeviceID[0] || !device.name.empty()) return {}; // ambiguous clone
            device = {name, monitor.DeviceID};
        }
        return device;
    }

    Device target(std::uintptr_t handle) const
    {
        const auto window = reinterpret_cast<HWND>(handle);
        MONITORINFOEXW info{};
        info.cbSize = sizeof info;
        RECT rect{};
        if (!window || !IsWindowVisible(window) || IsIconic(window)
            || !GetWindowRect(window, &rect)
            || !GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONULL), &info)
            || !EqualRect(&rect, &info.rcMonitor)) return {};
        return identify(info.szDevice);
    }

    bool current(const Device &device, DEVMODEW &mode) const
    {
        mode = {};
        mode.dmSize = sizeof mode;
        return identify(device.name) == device
            && EnumDisplaySettingsExW(device.name.c_str(), ENUM_CURRENT_SETTINGS, &mode, 0);
    }

    std::vector<DEVMODEW> modes(const Device &device) const
    {
        std::vector<DEVMODEW> result;
        for (DWORD i = 0; ; ++i) {
            DEVMODEW mode{};
            mode.dmSize = sizeof mode;
            if (!EnumDisplaySettingsExW(device.name.c_str(), i, &mode, 0)) break;
            result.push_back(mode);
        }
        return result;
    }

    bool change(const Device &device, DEVMODEW mode, bool test) const
    {
        return ChangeDisplaySettingsExW(device.name.c_str(), &mode, nullptr,
                                         test ? CDS_TEST : CDS_FULLSCREEN, nullptr)
            == DISP_CHANGE_SUCCESSFUL;
    }
};

// GDI exposes integer labels. Prefer 23/29/59 for their NTSC cadences,
// accepting the rounded label on drivers without a separate fractional mode.
inline int rank(DWORD hz, double fps)
{
    const double multiple = std::round(hz / fps);
    if (hz < 23 || multiple < 1) return 0;
    const double ideal = multiple * fps;
    if ((hz == 23 || hz == 29 || hz == 59 || hz == 119)
        && std::abs(ideal - (hz + 1) / 1.001) < 0.005) return 2;
    if (std::abs(ideal - hz) < 0.005) return 2;
    return std::abs(ideal - hz) <= ideal * 0.0011 ? 1 : 0;
}

template<class Driver>
class Session {
    Driver driver;
    Device device;
    DEVMODEW original{}, applied{};
    double attemptedFps = 0;
    bool owned = false, attempted = false;

    bool unchanged(const DEVMODEW &expected)
    {
        DEVMODEW live{};
        return driver.current(device, live) && sameMode(live, expected);
    }

public:
    explicit Session(Driver backend = {}) : driver(backend) {}
    Session(const Session &) = delete;
    Session &operator=(const Session &) = delete;
    ~Session() { restore(); }
    bool restorePending() const { return owned && !attempted; }

    bool restore()
    {
        attempted = false;
        if (!owned) return true;
        DEVMODEW live{};
        if (!driver.current(device, live)) return false;
        if (!sameMode(live, applied)) {
            owned = false; // another writer owns this mode now
            return sameMode(live, original);
        }
        if (!driver.change(device, original, true) || !unchanged(applied)) return false;
        driver.change(device, original, false);
        owned = !unchanged(original);
        return !owned;
    }

    void update(bool enabled, bool fullscreen, std::uintptr_t host, double fps)
    {
        if (!enabled || !fullscreen || !host || !(fps >= 20 && fps <= 120)) {
            restore();
            return;
        }
        const auto target = driver.target(host);
        // Never fight a manual change on repeated video reconfigurations.
        if (attempted && target == device) {
            // Rounded and rational reports of the same cadence are common.
            if (std::abs(fps - attemptedFps) < 0.005
                || !unchanged(owned ? applied : original)) return;
        }
        const bool restoring = owned;
        if (!restore() || target.name.empty() || target.monitor.empty()) return;
        // Restoring the previous screen can move the fullscreen window.
        if (restoring && !(driver.target(host) == target)) return;
        device = target;
        if (!driver.current(device, original) || original.dmDisplayFrequency <= 1
            || (original.dmDisplayFlags & DM_INTERLACED)
            || !(original.dmFields & DM_DISPLAYFREQUENCY)) return;

        attempted = true;
        attemptedFps = fps;
        DWORD best = original.dmDisplayFrequency;
        int score = rank(best, fps);
        if (score == 2) return;
        bool canRestore = false;
        for (const auto &mode : driver.modes(device)) {
            if (!(mode.dmFields & DM_DISPLAYFREQUENCY) || !sameFormat(mode, original)) continue;
            const auto hz = mode.dmDisplayFrequency;
            if (hz == original.dmDisplayFrequency) canRestore = true;
            const int quality = rank(hz, fps);
            if (quality > score || (quality && quality == score
                    && best != original.dmDisplayFrequency && hz < best)) {
                best = hz;
                score = quality;
            }
        }
        if (!canRestore || best == original.dmDisplayFrequency) return;
        applied = original; // never copy the enumerated mode's desktop origin
        applied.dmDisplayFrequency = best;
        if (!driver.change(device, original, true) || !driver.change(device, applied, true)
            || !(driver.target(host) == device) || !unchanged(original)) return;
        owned = true;
        if (!driver.change(device, applied, false) || !unchanged(applied)
            || !(driver.target(host) == device)) {
            if (restore()) attempted = true;
        }
    }
};
using Matcher = Session<Windows>;
#else
struct Matcher {
    void update(bool, bool, std::uintptr_t, double) {}
    bool restore() { return true; }
};
#endif
} // namespace MpvRefresh
