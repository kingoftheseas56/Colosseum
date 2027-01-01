// Standalone C++17 test. Only the fake driver is instantiated on Windows.
#include "../native/player/mpvrefresh.h"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>

#ifdef _WIN32
#include <utility>
using namespace MpvRefresh;
struct Desktop {
    Device device{L"secondary", L"panel"};
    DEVMODEW live{};
    std::vector<DEVMODEW> modes;
    int writes = 0;
    bool rejectTest = false, failAfterChange = false, unreadable = false;
    bool rejectWrite = false;
    bool moveOnRestore = false;
    DWORD rejectHz = 0;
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
    Desktop *second = nullptr;
    Desktop &screen(const Device &device) {
        return second && device == second->device ? *second : d;
    }
    Device target(std::uintptr_t host) {
        if (d.moveOnRestore && d.live.dmDisplayFrequency == 60) return d.device;
        return host == 2 && second ? second->device : d.device;
    }
    bool current(const Device &device, DEVMODEW &mode) {
        auto &s = screen(device);
        mode = s.live;
        return !s.unreadable && device == s.device;
    }
    auto modes(const Device &device) { return screen(device).modes; }
    bool change(const Device &device, DEVMODEW mode, bool test) {
        auto &s = screen(device);
        assert(device == s.device);
        if (test) return !s.rejectTest && mode.dmDisplayFrequency != s.rejectHz;
        ++s.writes;
        if (s.rejectWrite) return false;
        s.live = mode;
        return !s.failAfterChange;
    }
};

static void cadence()
{
    for (const auto &sample : {std::pair<double, DWORD>{24000.0 / 1001, 23},
                               {30000.0 / 1001, 29}, {60000.0 / 1001, 59},
                               {120000.0 / 1001, 119}, {24, 24}, {30, 60}, {60, 60}}) {
        Desktop d;
        for (DWORD hz : {119, 59, 29}) {
            auto mode = d.live;
            mode.dmDisplayFrequency = hz;
            d.modes.push_back(mode);
        }
        Session<Fake> m(Fake{d});
        m.update(true, true, 1, sample.first);
        assert(d.live.dmDisplayFrequency == sample.second);
        assert(m.restore() && d.live.dmDisplayFrequency == 60);
    }
    Desktop d;
    d.modes.erase(d.modes.begin() + 3); // only rounded 24 available
    Session<Fake> m(Fake{d});
    m.update(true, true, 1, 23.976);
    assert(d.live.dmDisplayFrequency == 24);
    m.update(true, true, 1, 24000.0 / 1001);
    assert(d.writes == 1);
    m.update(true, true, 1, 25);
    assert(d.live.dmDisplayFrequency == 50);
    d.live.dmDisplayFrequency = 75; // manual override survives further reconfiguration
    const int before = d.writes;
    m.update(true, true, 1, 24);
    m.update(true, true, 1, 24);
    assert(d.writes == before && d.live.dmDisplayFrequency == 75);
}

static void transfer()
{
    Desktop a, b;
    b.device = {L"primary", L"other"};
    b.live.dmPosition = {};
    const auto first = a.live, second = b.live;
    Session<Fake> m(Fake{a, &b});
    m.update(true, true, 1, 24);
    a.rejectTest = true;
    m.update(true, true, 2, 25);
    assert(a.writes == 1 && !b.writes);
    a.rejectTest = false;
    a.rejectWrite = true;
    m.update(true, true, 2, 25);
    assert(a.live.dmDisplayFrequency == 24 && !b.writes);
    a.rejectWrite = false;
    a.moveOnRestore = true;
    m.update(true, true, 2, 25);
    assert(sameMode(a.live, first) && !b.writes);
    a.moveOnRestore = false;
    m.update(true, true, 2, 25);
    assert(sameMode(a.live, first) && b.live.dmDisplayFrequency == 50);
    m.update(true, true, 1, 24);
    assert(sameMode(b.live, second) && a.live.dmDisplayFrequency == 24);
    m.update(true, true, 0, 24);
    assert(sameMode(a.live, first));
    const int before = a.writes;
    assert(m.restore() && a.writes == before);
}

int main()
{
    transfer();
    cadence();
    for (int i = 0; i < 14; ++i) {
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
        if (i == 10) d.rejectHz = 24;
        if (i == 11) d.live.dmFields = DM_POSITION;
        if (i == 12) d.live.dmDisplayFrequency = 1;
        if (i == 13) d.modes.front().dmFields = DM_POSITION;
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
    assert(m.restorePending());
    d.unreadable = false;
    assert(m.restore() && sameMode(original, d.live));
    assert(!m.restorePending());
}
#else
int main()
{
    MpvRefresh::Matcher matcher;
    matcher.update(true, true, 1, 24);
    assert(matcher.restore());
}
#endif
