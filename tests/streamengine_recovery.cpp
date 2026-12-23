// Build as a standalone executable with the same defines and libraries as colosseum-stream.
#include <future>
#define main stream_engine_entry
#include "../native/streamengine/main.cpp"
#undef main

static void require(bool result, const char *message) {
    if (!result) throw std::runtime_error(message);
}

static void diskPressure(asio::io_context &io) {
    auto writer = std::make_shared<Engine>(io.get_executor(), "writer");
    auto reader = std::make_shared<Engine>(io.get_executor(), "reader");
    g_engines.emplace(writer->ih, writer);
    g_engines.emplace(reader->ih, reader);
    writer->ready = reader->ready = true;
    g_cache.open = true;
    g_cache.pending = Cache::MAX_PENDING + 2;
    reader->update();
    require(reader->waitingForDisk, "reader should be paused");
    g_cache.finishWrite(1);
    require(!reader->scheduled, "early resume while congested");
    g_cache.finishWrite(1);
    require(reader->scheduled && !writer->scheduled, "missed cross-engine wake");
    io.poll();
    require(!reader->waitingForDisk, "reader did not resume");
    g_cache.pending = 0;
    g_cache.open = false;
    g_engines.clear();
    std::cout << "PASS shared disk wake\n";
}

static void recovery(asio::io_context &io) {
    auto e = std::make_shared<Engine>(io.get_executor(), "test");
    const tcp::endpoint peer(asio::ip::address_v4::loopback(), 1234);
    const tcp::endpoint bad(asio::ip::address_v4::loopback(), 5678);
    g_connections = 0; // inspect queue transitions without opening network connections
    e->add(peer);
    e->queue.clear();
    auto &state = e->known.at(peer);
    state.retries = 3;
    e->retry(peer, "lost");
    e->add(peer);
    require(e->queue.empty() && state.eligible != NEVER, "missing cooldown");
    state.eligible = Clock::now();
    e->add(peer);
    e->add(peer);
    require(e->queue.size() == 1 && !state.retries, "rediscovery or deduplication failed");

    const string block(BLOCK, 'x'), wrong(BLOCK, 'y');
    const tcp::endpoint liar(asio::ip::address_v4::loopback(), 9012);
    e->onMetadata("d6:lengthi65536e4:name1:x12:piece lengthi32768e6:pieces40:" + sha1(block + block) + sha1(block + block) + "e");
    // Two peers filled the bad copy: nobody is blamed until a good copy shows whose half was wrong.
    for (int i = 0; i < 8; ++i) {
        auto piece = e->pieces[0];
        piece->put(0, wrong, bad);
        piece->put(1, block, peer);
        e->pieceDone(0, *piece);
    }
    require(e->failed.size() == 1 && e->failed.front().digests.size() == 40, "unbounded bad copies");
    require(e->banned.empty() && e->repairs.count(0) && e->repairs[0].suspects.size() == 2, "blamed too early");
    state.retries = 3;
    auto good = e->pieces[0];
    good->put(0, block, peer);
    good->put(1, block, peer);
    e->pieceDone(0, *good);
    require(!state.retries && e->failed.empty() && e->repairs.empty(), "verified progress not recorded");
    require(e->banned.count(bad) && !e->banned.count(peer), "wrong peer blamed");
    // One peer filled all of it, so the first failure names it.
    auto alone = e->pieces[1];
    alone->put(0, wrong, liar);
    alone->put(1, block, liar);
    e->pieceDone(1, *alone);
    require(e->banned.count(liar) && e->failed.empty() && !e->have[1], "sole sender not blamed");
    e->add(bad);
    require(e->queue.size() == 1, "banned endpoint reappeared");
    e->close();
    g_connections = 55;
    std::cout << "PASS cooldown, recovery, verified reset and corrupt block attribution\n";
}

static void seeks(asio::io_context &io) {
    auto e = std::make_shared<Engine>(io.get_executor(), "seek");
    e->plen = 8 << 20;
    e->npieces = 16;
    e->total = e->npieces * e->plen;
    e->pieces.resize(16);
    e->store.resize(16);
    e->reservations.resize(16);
    e->have.resize(16);
    for (int i = 0; i < 16; ++i) e->forget(i);
    auto reader = std::make_shared<Reader>();
    reader->last = 15;
    e->readers.push_back(reader);
    auto w = std::make_shared<Wire>(*e, tcp::endpoint{}, std::make_shared<PeerSocket>(io.get_executor()));
    w->writing = true; // capture reservations without a real socket write
    e->prime({"clip", 1024, e->plen + 42});
    require(e->opening.first == 1 && e->opening.headEnd == 1 && e->opening.tailStart == 1 &&
            e->opening.last == 1, "short file prefetch escaped file");
    e->prime({"episode", e->total - 1024, 512});
    require(e->opening.headEnd == 1 && e->opening.tailStart == 15, "unaligned opening ranges");
    w->hasPieces = true;
    w->peerChoking = false;
    w->pieces.resize(16, 1);
    e->wires.push_back(w);
    e->adaptive();
    require(w->requests.size() == 1 && w->requests.front().piece == 1, "unmeasured peer probe");
    w->downloaded = BLOCK;
    e->adaptive();
    require(e->assembling.count(0) && e->assembling.count(15), "head and tail not requested together");
    e->opening = {};
    e->wires.clear();
    w->requests.clear();
    for (int i : {0, 1, 15}) e->forget(i);
    e->assembling.clear();
    for (int i = 1; i <= 8; ++i) require(e->onRequest(w, i), "speculation rejected");
    require(!e->onRequest(w, 9), "speculation over budget");
    require(e->onRequest(w, 0), "blocked current piece");
    string data(BLOCK, 'x');
    e->pieces[0]->put(0, data, w->addr);
    Request stale = w->requests.back();
    w->requests.pop_back(); // simulate delivery after eviction
    reader->cur = 12;
    e->discardObsolete();
    require(stale.buf.expired() && e->assembling.empty(), "obsolete payload retained");
    reader->cur = 0;
    require(e->onRequest(w, 0), "could not revisit");
    string_view bytes(data);
    e->requestDone(w, stale, &bytes);
    require(e->reservations[0][0] == w && e->pieces[0]->data.empty(), "stale block touched replacement");
    e->readers.clear();
    e->discardObsolete();
    e->plen = 256ll << 20;
    require(e->window() == 0, "oversized protected window");
    std::cout << "PASS seek eviction, admission limit, late reply and large-piece window\n";
}

static awaitable<void> silentConnect(asio::io_context &io) {
    udp::socket silent(io, udp::endpoint(asio::ip::address_v4::loopback(), 0));
    auto client = std::make_shared<PeerSocket>(io.get_executor());
    const auto start = Clock::now();
    try {
        co_await client->connect({silent.local_endpoint().address(), silent.local_endpoint().port()}, true);
        throw std::runtime_error("silent endpoint connected");
    } catch (const boost::system::system_error &err) {
        require(err.code() == asio::error::operation_aborted, "unexpected timeout error");
    }
    require(Clock::now() - start < CONNECT_TIMEOUT + 1s, "uTP deadline missed");
    std::cout << "PASS silent uTP deadline\n";
}

// Return a BEP 29 STATE acknowledgement, then leave the client's read pending.
static awaitable<void> acknowledgeSyn(udp::socket &peer) {
    udp::endpoint remote;
    std::array<char, 1500> packet{};
    const auto n = co_await peer.async_receive_from(asio::buffer(packet), remote, asio::use_awaitable);
    require(n >= 20 && packet[0] == 0x41, "expected uTP SYN");
    string ack(20, 0);
    ack[0] = 0x21;
    std::memcpy(&ack[2], &packet[2], 2);
    ack[13] = 1; // 64 KiB window
    ack[17] = 42;
    std::memcpy(&ack[18], &packet[16], 2);
    peer.send_to(asio::buffer(ack), remote);
}

static awaitable<void> cancelRead(asio::io_context &io) {
    auto peer = std::make_shared<udp::socket>(io, udp::endpoint(asio::ip::address_v4::loopback(), 0));
    asio::co_spawn(io, acknowledgeSyn(*peer), [peer](std::exception_ptr error) {
        if (error) std::rethrow_exception(error);
    });
    auto client = std::make_shared<PeerSocket>(io.get_executor());
    co_await client->connect({peer->local_endpoint().address(), peer->local_endpoint().port()}, true);
    require(client->connected(), "connection unexpectedly closed");
    asio::post(io, [client] { client->close(); });
    std::array<char, 4> bytes{};
    auto [ec, n] = co_await asio::async_read(*client, asio::buffer(bytes), quiet);
    require(ec == asio::error::operation_aborted && n == 0, "pending read survived removal");
    std::cout << "PASS connected uTP read cancellation\n";
}

// A book of three chapters: the next ones are fetched behind the one being read, and kept until the list changes.
static void nextFiles(asio::io_context &io) {
    auto e = std::make_shared<Engine>(io.get_executor(), "book");
    e->plen = BLOCK;
    e->npieces = 6;
    e->total = e->npieces * e->plen;
    e->pieces.resize(6);
    e->store.resize(6);
    e->reservations.resize(6);
    e->have.resize(6);
    for (int i = 0; i < 6; ++i) e->forget(i);
    auto w = std::make_shared<Wire>(*e, tcp::endpoint{}, std::make_shared<PeerSocket>(io.get_executor()));
    w->writing = true;
    w->hasPieces = true;
    w->peerChoking = false;
    w->pieces.resize(6, 1);
    w->downloaded = BLOCK;
    w->depth = 1;
    e->wires.push_back(w);
    auto reader = std::make_shared<Reader>(Reader{0, 1, 0, nullptr});
    e->readers.push_back(reader);
    e->select(0, 1, 1, std::make_shared<Event>(io.get_executor()), reader);
    e->upNext({{"2.mp3", 2 * BLOCK, 2 * BLOCK}, {"3.mp3", 2 * BLOCK, 4 * BLOCK}});
    w->requests.clear();
    for (int i = 0; i < 6; ++i) e->forget(i);
    e->assembling.clear();
    w->depth = 6;
    e->adaptive();
    std::vector<int> asked;
    for (auto &q : w->requests) asked.push_back(q.piece);
    require(asked == std::vector<int>({0, 1, 2, 3, 4, 5}), "next files out of order");
    e->readers.clear();
    std::erase_if(e->selection, [](auto &s) { return s->priority; });
    e->discardObsolete();
    require(e->listening && !e->wantedSoon(0) && e->wantedSoon(2) && e->wantedSoon(5), "next files dropped between chapters");
    e->upNext({});
    require(!e->listening && e->selection.empty() && !e->wantedSoon(2) && e->assembling.empty(), "list not cleared");
    std::cout << "PASS next files wait behind the current one\n";
}

int main() {
    asio::io_context io(1);
    diskPressure(io);
    io.restart();
    recovery(io);
    seeks(io);
    nextFiles(io);
    if (!HAS_UTP) return 0;   // the rest is about uTP connections
    auto result = asio::co_spawn(io, silentConnect(io), asio::use_future);
    auto reading = asio::co_spawn(io, cancelRead(io), asio::use_future);
    io.run_for(5s);
    require(reading.wait_for(0s) == std::future_status::ready, "read still pending");
    reading.get();
    require(result.wait_for(0s) == std::future_status::ready, "connect still pending");
    result.get();
}
