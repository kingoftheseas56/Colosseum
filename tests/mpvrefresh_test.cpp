// Standalone C++17 test. Only the fake driver is instantiated on Windows.
#include "../native/player/mpvrefresh.h"
#include <cassert>

#ifdef _WIN32
using namespace MpvRefresh;
struct Desktop {
    Device device{L"secondary", L"panel"};
    DEVMODEW live{};
    std::vector<DEVMODEW> modes;
    int writes = 0;
    bool rejectTest = false, failAfterChange = false, unreadable = false;
    Desktop() {
        live.dmSize = sizeof live;
        live.dmFields = DM_DISPLAYFREQUENCY | DM_POSITION;
        live.dmPelsWidth = 1920;
        live.dmPelsHeight = 1080;
        live.dmBitsPerPel = 32;
        live.dmPosition = {-1920, 120};
        live.dmDisplayFrequency = 60;
        for (DWORD hz : {60, 120, 24, 23, 50}) {
            auto mode = live;
            mode.dmPosition = {};
            mode.dmDisplayFrequency = hz;
            modes.push_back(mode);
        }
    }
};

struct Fake {
    Desktop &d;
    Device target(std::uintptr_t) { return d.device; }
    bool current(const Device &device, DEVMODEW &mode) {
        mode = d.live;
        return !d.unreadable && device == d.device;
    }
    auto modes(const Device &) { return d.modes; }
    bool change(const Device &device, DEVMODEW mode, bool test) {
        assert(device == d.device);
        if (test) return !d.rejectTest;
        ++d.writes;
        d.live = mode;
        return !d.failAfterChange;
    }
};

int main()
{
    for (int i = 0; i < 10; ++i) {
        Desktop d;
        Session<Fake> m(Fake{d});
        if (i == 0) d.device.name.clear();
        if (i == 1) d.rejectTest = true;
        if (i == 2) d.modes.erase(d.modes.begin());
        if (i == 3) {
            d.modes[1].dmDisplayOrientation = 1;
            d.modes[2].dmBitsPerPel = 16;
            d.modes[3].dmPelsWidth = 1280;
        }
        if (i == 4) d.live.dmDisplayFlags = DM_INTERLACED;
        if (i == 5) d.device.monitor.clear();
        m.update(i != 6, i != 7, i == 8 ? 0 : 1, i == 9 ? NAN : 24);
        assert(!d.writes);
    }
    Desktop d;
    const auto original = d.live;
    {
        Session<Fake> m(Fake{d});
        m.update(true, true, 1, 30);
        assert(!d.writes);
        m.update(false, true, 1, 30);
        m.update(true, true, 1, 24000.0 / 1001);
        assert(d.live.dmDisplayFrequency == 23 && d.live.dmPosition.x == -1920);
        m.update(true, false, 1, 24);
        assert(sameMode(original, d.live) && d.writes == 2);
        m.update(true, true, 1, 25);
        assert(d.live.dmDisplayFrequency == 50);
    }
    assert(sameMode(original, d.live) && d.writes == 4);
    for (int i = 0; i < 4; ++i) {
        Desktop other;
        Session<Fake> m(Fake{other});
        m.update(true, true, 1, 24);
        assert(other.live.dmDisplayFrequency == 24);
        if (i == 0) other.live.dmPosition.y++;
        if (i == 1) other.live.dmDisplayFrequency = 75;
        if (i == 2) other.device.monitor = L"replacement";
        if (i == 3) other.live.dmPelsHeight++;
        m.update(true, true, 1, 24);
        m.restore();
        assert(other.writes == 1);
    }
    Session<Fake> m(Fake{d});
    d.failAfterChange = true;
    m.update(true, true, 1, 24);
    assert(d.writes == 6 && sameMode(original, d.live));
    m.restore();
    d.failAfterChange = false;
    m.update(true, true, 1, 24);
    d.unreadable = true;
    assert(!m.restore());
    d.unreadable = false;
    assert(m.restore() && sameMode(original, d.live));
}
#else
int main()
{
    MpvRefresh::Matcher matcher;
    matcher.update(true, true, 1, 24);
    assert(matcher.restore());
}
#endif
