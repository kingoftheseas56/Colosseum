// Standalone engine fixture. Compile with the colosseum-stream flags and
// libraries. Never call Engine::start(), which would enable peer discovery.
#define main streamEngineMain
#include "../../../../native/streamengine/main.cpp"
#undef main

static awaitable<void> checkRanges(asio::io_context &io)
{
    Engine engine(io.get_executor(), string(20, 'a'));
    engine.ready = true;
    engine.plen = 4;
    engine.total = 10;
    engine.npieces = 3;
    engine.have = {1, 1, 1};
    engine.store = {std::make_shared<string>("abcd"), std::make_shared<string>("efgh"),
                    std::make_shared<string>("ij")};
    const File file{"film", 7, 2};
    auto expect = [](const string &actual, const string &expected) {
        if (actual != expected) throw std::runtime_error("unexpected preview bytes");
    };
    expect(co_await engine.previewRange(file, 0, 32), "cdefghi");
    expect(co_await engine.previewRange(file, 1, 3), "def");
    expect(co_await engine.previewRange(file, 7, 1), "");
    expect(co_await engine.previewRange(file, 0, (16 << 20) + 1), "");
    engine.have[1] = 0;
    expect(co_await engine.previewRange(file, 0, 7), "cd");
    expect(co_await engine.previewRange(file, 2, 2), "");
    expect(co_await engine.previewRange(file, 6, 1), "i");
    engine.have[1] = 1;
    engine.store[1].reset();
    expect(co_await engine.previewRange(file, 0, 7), "cd");
    engine.hashes = sha1("abcd") + sha1("efgh") + sha1("ij");
    g_cache.root = fs::temp_directory_path() / ("preview-" + std::to_string(Clock::now().time_since_epoch().count()));
    if (!fs::create_directory(g_cache.root)) throw std::runtime_error("cache fixture");
    const auto dir = g_cache.dir(engine.ih);
    fs::create_directory(dir);
    g_cache.open = true;
    if (!Cache::write(dir / "1", "bad!")) throw std::runtime_error("corrupt fixture");
    expect(co_await engine.previewRange(file, 2, 4), "");
    if (!Cache::write(dir / "1", "efgh")) throw std::runtime_error("verified fixture");
    expect(co_await engine.previewRange(file, 2, 4), "efgh");
    fs::remove(dir / "1");
    fs::remove(dir);
    fs::remove(g_cache.root);
    // Two verified islands separated by 16 missing MiB. No reader may
    // bridge the gap, schedule a piece or alter the bitfield.
    engine.plen = 1 << 20;
    engine.npieces = 18;
    engine.total = 18 * engine.plen;
    engine.have.assign(18, 0);
    engine.store.clear();
    engine.store.resize(18);
    engine.have[0] = engine.have[17] = 1;
    engine.store[0] = std::make_shared<string>(engine.plen, 'h');
    engine.store[17] = std::make_shared<string>(engine.plen, 'k');
    const File movie{"movie", engine.total, 0};
    const auto before = engine.have;
    expect(co_await engine.previewRange(movie, engine.plen - 2, 4), "hh");
    expect(co_await engine.previewRange(movie, 16 << 20, 4), "");
    expect(co_await engine.previewRange(movie, 17 << 20, 4), "kkkk");
    if (engine.have != before || !engine.readers.empty() || engine.reads || engine.scheduled || engine.downloaded)
        throw std::runtime_error("preview changed demand");
}

int main()
{
    asio::io_context io;
    asio::co_spawn(io, checkRanges(io), [](std::exception_ptr error) {
        if (error) std::rethrow_exception(error);
    });
    io.run();
    std::cout << "PASS verified range boundaries, holes and zero demand\n";
}
