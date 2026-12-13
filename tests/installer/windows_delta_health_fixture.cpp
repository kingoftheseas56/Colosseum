// Disposable process used by the Windows delta rehearsal.
#include <windows.h>

#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <string_view>

#ifndef COLOSSEUM_DELTA_FIXTURE_VERSION
#error Set a fixture version when compiling this test program.
#endif

namespace {

std::wstring environment(const wchar_t* name)
{
    const DWORD length = GetEnvironmentVariableW(name, nullptr, 0);
    if (length < 2)
        return {};
    std::wstring value(length, L'\0');
    const DWORD written = GetEnvironmentVariableW(name, value.data(), length);
    if (written == 0 || written >= length)
        return {};
    value.resize(written);
    return value;
}

} // namespace

int wmain(int argc, wchar_t** argv)
{
    constexpr std::wstring_view prefix = L"--windows-update-health=";
    constexpr std::wstring_view eventPrefix = L"Local\\ColosseumDeltaHealth-";
    std::wstring eventName;
    for (int index = 1; index < argc; ++index) {
        const std::wstring_view argument = argv[index];
        if (argument == L"--fixture-version") {
            std::cout << COLOSSEUM_DELTA_FIXTURE_VERSION << '\n';
            return 0;
        }
        if (argument.starts_with(prefix))
            eventName = argument.substr(prefix.size());
    }

    const auto logPath = environment(L"COLOSSEUM_DELTA_FIXTURE_LOG");
    if (logPath.empty())
        return 20;
    {
        std::ofstream log(std::filesystem::path(logPath), std::ios::app);
        log << COLOSSEUM_DELTA_FIXTURE_VERSION << ' '
            << (eventName.empty() ? "normal" : "health") << ' '
            << GetCurrentProcessId() << '\n';
        if (!log)
            return 21;
    }
    if (eventName.empty())
        return 0;

    if (!eventName.starts_with(eventPrefix) || eventName.size() != eventPrefix.size() + 32)
        return 22;
    const auto mode = environment(L"COLOSSEUM_DELTA_FIXTURE_MODE");
    if (mode == L"fail")
        return 23;
    if (mode == L"hold") {
        const auto control = environment(L"COLOSSEUM_DELTA_FIXTURE_RELEASE");
        if (control.empty())
            return 24;
        for (int attempt = 0; attempt < 300; ++attempt) {
            if (GetFileAttributesW(control.c_str()) != INVALID_FILE_ATTRIBUTES)
                return 23;
            Sleep(100);
        }
        return 25;
    }
    if (mode != L"ack")
        return 26;

    const HANDLE event = OpenEventW(EVENT_MODIFY_STATE, FALSE, eventName.c_str());
    if (!event)
        return 27;
    const BOOL acknowledged = SetEvent(event);
    CloseHandle(event);
    return acknowledged ? 0 : 28;
}
