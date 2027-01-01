// Small torrent streaming engine: Stremio's request rules (torrent-stream as shipped in server.js 4.21.1),
// talking to peers directly. One thread, one event loop, no locks. StreamServer runs it.
// Not here yet: uploads, IPv6.
//
// usage: colosseum-stream --port N [--trackers FILE] [--cache DIR] [--cache-size BYTES] [--log DIR]
#include <boost/asio.hpp>
#include <boost/asio/ssl.hpp>
#include <openssl/evp.h>
#include <openssl/bn.h>
#include <openssl/rc4.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <deque>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <map>
#include <memory>
#include <optional>
#include <random>
#include <regex>
#include <set>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>
#ifdef __ANDROID__
#include <signal.h>
#include <sys/prctl.h>
#include <unistd.h>
#endif

namespace asio = boost::asio;
using asio::awaitable;
using tcp = asio::ip::tcp;
using udp = asio::ip::udp;
using Clock = std::chrono::steady_clock;
using namespace std::chrono_literals;
namespace fs = std::filesystem;
using std::string;
using std::string_view;
using i64 = std::int64_t;
constexpr auto quiet = asio::as_tuple(asio::use_awaitable);   // errors come back as values

constexpr int BLOCK = 16384;
constexpr double SPEED_THRESHOLD = 3 * BLOCK;   // Stremio's line between slow and fast peers
constexpr auto REQUEST_TIMEOUT = 4s;      // Stremio's opts.timeout
constexpr auto CONNECT_TIMEOUT = 3s;
constexpr auto HANDSHAKE_TIMEOUT = 20s;
constexpr auto IDLE_TIMEOUT = 120s;       // Stremio's ENGINE_TIMEOUT: a torrent nobody reads is let go
constexpr auto LISTEN_TIMEOUT = 2h;       // the same while a book or album has files queued: a chapter plays long after it arrived
constexpr int RECONNECT_WAIT[] = {1, 5, 15};
constexpr std::uint32_t MAX_MESSAGE = 2 << 20;
constexpr i64 MAX_METADATA = 16 << 20;
constexpr i64 BIG_PIECE = 512 << 10;      // above this, fetch from where the player landed, not from the start of the piece
constexpr int CLAIMED_PORT = 6881;        // sent to trackers; nothing listens there

#include "peer_socket.hpp"

static int g_connections = 55;
static std::vector<string> g_trackers = {  // the list Stremio ships
    "udp://tracker.opentrackr.org:1337/announce",
    "udp://open.demonii.com:1337/announce",
    "udp://open.stealth.si:80/announce",
    "https://torrent.tracker.durukanbal.com:443/announce",
    "udp://wepzone.net:6969/announce",
    "udp://tracker.wepzone.net:6969/announce",
    "udp://tracker.torrent.eu.org:451/announce",
    "udp://tracker.theoks.net:6969/announce",
    "udp://tracker.t-1.org:6969/announce",
    "udp://tracker.darkness.services:6969/announce",
    "udp://tracker-udp.gbitt.info:80/announce",
    "udp://t.overflow.biz:6969/announce",
    "udp://open.dstud.io:6969/announce",
    "udp://explodie.org:6969/announce",
    "udp://exodus.desync.com:6969/announce",
    "udp://bittorrent-tracker.e-n-c-r-y-p-t.net:1337/announce",
    "https://tracker.zhuqiy.com:443/announce",
    "https://tracker.pmman.tech:443/announce",
    "https://tracker.moeblog.cn:443/announce",
    "https://tracker.bt4g.com:443/announce",
};
static std::map<string, std::vector<string>> g_extraTrackers;   // from magnets, by info hash
static std::mt19937_64 g_rng{std::random_device{}()};
static string randomBytes(int n) { string s(size_t(n), 0); for (auto &c : s) c = char(g_rng()); return s; }
static const string PEER_ID = "-PS0002-" + randomBytes(12);

// ---------- bytes ----------
static std::uint32_t rd32(const char *p) {
    auto u = reinterpret_cast<const unsigned char *>(p);
    return std::uint32_t(u[0]) << 24 | std::uint32_t(u[1]) << 16 | std::uint32_t(u[2]) << 8 | u[3];
}
static std::uint16_t rd16(const char *p) {
    auto u = reinterpret_cast<const unsigned char *>(p);
    return std::uint16_t(u[0] << 8 | u[1]);
}
static void wr32(string &s, std::uint32_t v) { for (int k = 24; k >= 0; k -= 8) s += char(v >> k); }
static void wr64(string &s, std::uint64_t v) { wr32(s, std::uint32_t(v >> 32)); wr32(s, std::uint32_t(v)); }
static string sha1(string_view d) {
    string out(20, 0);
    unsigned n = 20;
    EVP_Digest(d.data(), d.size(), reinterpret_cast<unsigned char *>(out.data()), &n, EVP_sha1(), nullptr);
    return out;
}
static string hex(string_view b) {
    string s;
    for (unsigned char c : b) { s += "0123456789abcdef"[c >> 4]; s += "0123456789abcdef"[c & 15]; }
    return s;
}
static string json(string_view v) {
    string s = "\"";
    for (unsigned char c : v) {
        if (c == '"' || c == '\\') { s += '\\'; s += char(c); }
        else if (c < 32) { char b[8]; std::snprintf(b, sizeof b, "\\u%04x", c); s += b; }
        else s += char(c);
    }
    return s + '"';
}

// ---------- bencode (input is untrusted: every failure throws) ----------
struct Ben {
    enum Kind { None, Int, Str, List, Dict } kind = None;
    i64 num = 0;
    string str;
    std::vector<Ben> list;
    std::map<string, Ben> dict;
    const Ben &operator[](const string &k) const {
        static const Ben none;
        auto it = dict.find(k);
        return it == dict.end() ? none : it->second;
    }
};
static Ben bdecode(string_view b, size_t &i, int depth = 0) {
    auto need = [&](bool ok) { if (!ok) throw std::runtime_error("bencode"); };
    need(depth <= 32 && i < b.size());
    auto number = [&](char stop) {
        need(i < b.size());
        const bool neg = b[i] == '-';
        if (neg) ++i;
        i64 v = 0;
        int digits = 0;
        for (; i < b.size() && b[i] != stop; ++i, ++digits) {
            need(b[i] >= '0' && b[i] <= '9' && digits < 18);
            v = v * 10 + (b[i] - '0');
        }
        need(i < b.size() && digits);
        ++i;
        return neg ? -v : v;
    };
    auto text = [&] {
        need(b[i] >= '0' && b[i] <= '9');
        const i64 n = number(':');
        need(n <= i64(b.size() - i));
        string s(b.substr(i, size_t(n)));
        i += size_t(n);
        return s;
    };
    Ben v;
    if (b[i] == 'i') { ++i; v.kind = Ben::Int; v.num = number('e'); }
    else if (b[i] == 'l') {
        ++i; v.kind = Ben::List;
        while (i < b.size() && b[i] != 'e') v.list.push_back(bdecode(b, i, depth + 1));
        need(i < b.size()); ++i;
    } else if (b[i] == 'd') {
        ++i; v.kind = Ben::Dict;
        while (i < b.size() && b[i] != 'e') { string k = text(); v.dict[k] = bdecode(b, i, depth + 1); }
        need(i < b.size()); ++i;
    } else { v.kind = Ben::Str; v.str = text(); }
    return v;
}

// ---------- speedometer (5 s window; before it fills, the running total, as Stremio's does) ----------
struct Speed {
    Clock::time_point t0 = Clock::now();
    std::array<std::pair<i64, i64>, 5> b{};   // {second, bytes}
    static i64 sec() { return std::chrono::duration_cast<std::chrono::seconds>(Clock::now().time_since_epoch()).count(); }
    void add(i64 n) {
        const i64 s = sec();
        auto &x = b[size_t(s % 5)];
        if (x.first != s) x = {s, 0};
        x.second += n;
    }
    double operator()() const {
        const i64 s = sec();
        i64 tot = 0;
        for (auto &x : b) if (x.first > s - 5) tot += x.second;
        return Clock::now() - t0 < 5s ? double(tot) : double(tot) / 5.0;
    }
};

// ---------- wakeup for one waiting coroutine ----------
struct Event {
    asio::steady_timer t;
    bool set = false;
    explicit Event(asio::any_io_executor ex) : t(ex) {}
    void fire() { set = true; t.cancel(); }
    awaitable<void> wait(Clock::duration limit) {
        if (!set) { t.expires_after(limit); co_await t.async_wait(quiet); }
        set = false;
    }
};
using EventP = std::shared_ptr<Event>;
static awaitable<void> sleepFor(Clock::duration d) {
    asio::steady_timer t(co_await asio::this_coro::executor, d);
    co_await t.async_wait(quiet);
}

// ---------- a piece being assembled ----------
struct PieceBuffer {
    int length, parts, buffered = 0;
    int first = 0;                            // where the player landed: blocks before this can wait
    i64 missing;
    std::vector<char> state;                  // 0 free, 1 reserved, 2 set
    string data;
    std::vector<tcp::endpoint> from;          // who sent each block
    explicit PieceBuffer(int len) : length(len), parts((len + BLOCK - 1) / BLOCK), missing(len), state(size_t(parts), 0), from(size_t(parts)) {}
    int size(int i) const { return std::min(BLOCK, length - i * BLOCK); }
    int reserve(const auto &allowed) {
        for (int i = first; i < parts; ++i) if (!state[size_t(i)] && allowed(i)) { state[size_t(i)] = 1; return i; }
        for (int i = 0; i < first; ++i)
            if (!state[size_t(i)] && allowed(i)) { state[size_t(i)] = 1; return i; }
        return -1;
    }
    void cancel(int i) { if (state[size_t(i)] == 1) state[size_t(i)] = 0; }
    bool put(int i, string_view d, const tcp::endpoint &who) {
        if (state[size_t(i)] != 2) {
            if (data.empty()) data.resize(size_t(length));
            std::memcpy(&data[size_t(i) * BLOCK], d.data(), d.size());
            state[size_t(i)] = 2; from[size_t(i)] = who; ++buffered; missing -= i64(d.size());
        }
        return buffered == parts;
    }
};

// ---------- disk cache: DIR/<infohash>/<piece number>, plus DIR/<infohash>/info ----------
// One size limit for every torrent; least recently used pieces go first, never the stretch a reader is about to
// play. Files are only trusted after their hash is checked on the way back in. If the drive fails or disappears,
// pieces stay in memory under a small limit instead, and the next torrent opened tries the drive again.
using Blob = std::shared_ptr<string>;
struct Cache {
    static constexpr i64 SMALLEST = 256ll << 20, KEEP_FREE = 500ll << 20, MAX_PENDING = 64ll << 20;
    using Key = std::pair<string, int>;       // infohash, piece
    struct Entry { i64 size; std::uint64_t used; };
    asio::thread_pool disk{1};                // one thread, so writes, reads and deletes stay in order
    fs::path root;
    bool open = false;
    i64 wanted = 2ll << 30;                   // the cacheSize setting; negative is unlimited
    i64 total = 0, pending = 0, budget = std::numeric_limits<i64>::max();   // budget: what the drive has room for
    std::uint64_t clock = 0;
    int readers = 0;
    std::map<Key, Entry> entries;
    std::map<std::uint64_t, Key> order;       // oldest first

    template <class F> auto onDisk(F f) -> awaitable<decltype(f())> {   // run f on the disk thread, resume here
        co_return co_await asio::co_spawn(disk, [f = std::move(f)]() mutable -> awaitable<decltype(f())> { co_return f(); }, asio::use_awaitable);
    }
    fs::path dir(const string &ih) const { return root / hex(ih); }
    i64 limit() const {
        if (!open) return SMALLEST;
        const i64 w = wanted < 0 ? std::numeric_limits<i64>::max() : std::max(wanted, SMALLEST);
        return std::max(std::min(w, budget), SMALLEST / 4);
    }
    i64 ahead() const { return std::min<i64>(limit() / 2, 8ll << 30) / std::max(readers, 1); }   // read-ahead per reader
    void measured(i64 freeBytes) { if (freeBytes >= 0) budget = total - pending + freeBytes - KEEP_FREE; }
    static i64 freeSpace(const fs::path &at) {
        std::error_code e;
        const auto sp = fs::space(at, e);
        return e ? -1 : i64(sp.available);
    }
    void touch(const Key &k) {
        auto it = entries.find(k);
        if (it == entries.end()) return;
        order.erase(it->second.used);
        it->second.used = ++clock;
        order[clock] = k;
    }
    void insert(const Key &k, i64 size) {
        erase(k);
        entries[k] = {size, ++clock};
        order[clock] = k;
        total += size;
    }
    void erase(const Key &k) {
        auto it = entries.find(k);
        if (it == entries.end()) return;
        order.erase(it->second.used);
        total -= it->second.size;
        entries.erase(it);
    }
    bool holds(const string &ih) const { auto it = entries.lower_bound({ih, 0}); return it != entries.end() && it->first.first == ih; }
    void removeFile(const Key &k);
    void trim();
    void finishWrite(i64 bytes);
    void failed(const string &why);
    awaitable<void> ensureOpen();
    static bool write(const fs::path &file, const string &data) {
        std::error_code e;
        fs::create_directories(file.parent_path(), e);
        std::ofstream f(file, std::ios::binary | std::ios::trunc);
        f.write(data.data(), std::streamsize(data.size()));
        f.close();
        return !f.fail();
    }
    static Blob read(const fs::path &file, i64 most) {
        std::error_code e;
        const auto n = fs::file_size(file, e);
        if (e || i64(n) > most) return nullptr;
        auto b = std::make_shared<string>(size_t(n), char(0));
        std::ifstream f(file, std::ios::binary);
        f.read(b->data(), std::streamsize(n));
        return f && f.gcount() == std::streamsize(n) ? b : nullptr;
    }
};
static Cache g_cache;

struct Engine;
struct Wire;
using EngineP = std::shared_ptr<Engine>;
using WireP = std::shared_ptr<Wire>;
using PieceP = std::shared_ptr<PieceBuffer>;
struct Request { int piece, offset, length, block; size_t slot; std::weak_ptr<PieceBuffer> buf; Clock::time_point sent{}; };
constexpr auto NEVER = Clock::time_point::max();

// BitTorrent Message Stream Encryption (MSE) for outgoing connections.
// The legacy RC4 stream is protocol obfuscation. Piece hashes still check the data.
struct PeerCipher {
    RC4_KEY incoming{}, outgoing{};

    static void apply(RC4_KEY &key, char *data, size_t size) {
        auto bytes = reinterpret_cast<unsigned char *>(data);
        RC4(&key, size, bytes, bytes);
    }
    static void init(RC4_KEY &key, const string &digest) {
        RC4_set_key(&key, int(digest.size()), reinterpret_cast<const unsigned char *>(digest.data()));
        std::array<char, 1024> discard{};
        apply(key, discard.data(), discard.size());
    }

    awaitable<void> handshake(PeerSocket &socket, const string &ih, const string &hello,
                              std::array<char, 68> &reply) {
        const auto until = Clock::now() + HANDSHAKE_TIMEOUT;
        auto timed = [&] { return asio::cancel_at(until, asio::use_awaitable); };
        // Fixed 768-bit group and big-endian field widths specified by MSE.
        constexpr char prime[] =
            "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74"
            "020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F1437"
            "4FE1356D6D51C245E485B576625E7EC6F44C42E9A63A36210000000000090563";
        using Number = std::unique_ptr<BIGNUM, decltype(&BN_clear_free)>;
        Number modulus(BN_new(), BN_clear_free), exponent(BN_new(), BN_clear_free);
        Number base(BN_new(), BN_clear_free), value(BN_new(), BN_clear_free);
        std::unique_ptr<BN_CTX, decltype(&BN_CTX_free)> ctx(BN_CTX_new(), BN_CTX_free);
        BIGNUM *p = modulus.get();
        if (!ctx || !p || !exponent || !base || !value || BN_hex2bn(&p, prime) != 192 ||
            !BN_set_word(base.get(), 2) || !BN_priv_rand(exponent.get(), 256, BN_RAND_TOP_ONE, BN_RAND_BOTTOM_ANY))
            throw std::runtime_error("MSE initialization");
        auto power = [&] {
            string bytes(96, 0);
            if (!BN_mod_exp_mont_consttime(value.get(), base.get(), exponent.get(), p, ctx.get(), nullptr) ||
                BN_bn2binpad(value.get(), reinterpret_cast<unsigned char *>(bytes.data()), 96) != 96)
                throw std::runtime_error("MSE key exchange");
            return bytes;
        };
        string offer = power();
        co_await asio::async_write(socket, asio::buffer(offer), timed());
        std::array<unsigned char, 96> remote{};
        co_await asio::async_read(socket, asio::buffer(remote), timed());
        if (!BN_bin2bn(remote.data(), int(remote.size()), base.get()) ||
            !BN_copy(value.get(), p) || !BN_sub_word(value.get(), 1) ||
            BN_cmp(base.get(), BN_value_one()) <= 0 || BN_cmp(base.get(), value.get()) >= 0)
            throw std::runtime_error("MSE invalid public key");
        const string secret = power();
        init(outgoing, sha1("keyA" + secret + ih));
        init(incoming, sha1("keyB" + secret + ih));
        string request = sha1("req1" + secret) + sha1("req2" + ih);
        const string mask = sha1("req3" + secret);
        for (size_t i = 0; i < mask.size(); ++i) request[20 + i] ^= mask[i];
        string payload(8, 0);                    // verification constant
        wr32(payload, 2);                        // RC4
        payload.append(3, 0);                    // no PadC, initial payload length high byte
        payload += char(hello.size());
        payload += hello;
        apply(outgoing, payload.data(), payload.size());
        request += payload;
        co_await asio::async_write(socket, asio::buffer(request), timed());

        // Find the encrypted verification constant after 0..512 bytes of PadB.
        // Read at most one handshake per step so we never consume a peer message.
        string marker(8, 0), response;
        apply(incoming, marker.data(), marker.size());
        auto fill = [&](size_t size) -> awaitable<void> {
            size_t have = response.size();
            if (have >= size) co_return;
            response.resize(size);
            co_await asio::async_read(socket, asio::buffer(response.data() + have, size - have), timed());
        };
        size_t pos;
        while ((pos = response.find(marker)) == string::npos) {
            if (response.size() >= 512 + marker.size()) throw std::runtime_error("MSE missing marker");
            co_await fill(response.size() + reply.size());
        }
        if (pos > 512) throw std::runtime_error("MSE excessive padding");
        pos += marker.size();
        co_await fill(pos + 6);
        apply(incoming, response.data() + pos, 6);
        const auto pad = rd16(response.data() + pos + 4);
        if (rd32(response.data() + pos) != 2 || pad > 512) throw std::runtime_error("MSE invalid selection");
        pos += 6;
        co_await fill(pos + pad + reply.size());
        apply(incoming, response.data() + pos, pad + reply.size());
        std::memcpy(reply.data(), response.data() + pos + pad, reply.size());
    }
};

// ---------- one peer connection ----------
struct Wire : std::enable_shared_from_this<Wire> {
    Engine &eng;                              // every coroutine using a wire also holds the engine
    tcp::endpoint addr;
    std::shared_ptr<PeerSocket> s;
    std::unique_ptr<PeerCipher> cipher;
    bool peerChoking = true, amInterested = false, haveAll = false, closed = false, writing = false, hasPieces = false;
    std::vector<Request> requests;
    i64 downloaded = 0;
    Speed speed;
    std::vector<char> pieces;
    string rawBits, out;
    std::set<int> haves;
    Clock::time_point deadline = NEVER, chokeCheck = NEVER;
    Clock::time_point progress{}, restUntil{};
    int depth = 6;
    int timely = 0;
    Clock::time_point newerReply{}, sampleStart{};
    int samples = 0;
    Clock::duration turnaround{};
    int utMetadata = 0;
    i64 metadataSize = 0;
    std::map<int, string> metaParts;

    Wire(Engine &e, tcp::endpoint a, std::shared_ptr<PeerSocket> so) : eng(e), addr(a), s(std::move(so)) {}
    // A peer is only silent if it pauses well past its own pace; most of a public crowd is slower than 100 ms a block.
    Clock::duration patience(Clock::duration least) {
        const double sp = speed();
        const auto own = std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(sp > 0 ? 3 * BLOCK / sp : 1.5));
        return std::clamp<Clock::duration>(own, least, 1500ms);
    }
    void send(int id, string_view payload = {});
    void interested() { if (!amInterested) { amInterested = true; send(2); } }
    void uninterested() { if (amInterested) { amInterested = false; send(3); } }
    void request(Request r) {
        string p;
        wr32(p, std::uint32_t(r.piece)); wr32(p, std::uint32_t(r.offset)); wr32(p, std::uint32_t(r.length));
        r.sent = Clock::now();
        if (requests.empty()) {
            sampleStart = progress = r.sent;
            samples = 0;
            turnaround = {};
        }
        requests.push_back(std::move(r));
        if (deadline == NEVER) deadline = Clock::now() + REQUEST_TIMEOUT;
        send(6, p);
    }
    std::optional<Request> take(int piece, int offset, int length);
    void failAll();
    void buildPieces(int n);
    void destroy(const string &why);
    void message(string_view m);
    void extended(string_view p);
    awaitable<void> run(EngineP keep);
    awaitable<void> flush(EngineP keep);
};

// Audiobooks can be hours long in a single file. Keep their lookahead tied to
// the active HTTP reader, independently of video and downloads in the same swarm.
constexpr i64 AUDIO_LOOKAHEAD = 512 * 1024;
struct Reader {
    int cur = 0, last = 0, block = 0;
    EventP ev;
    int audioFile = -1;
    Clock::time_point nextNotice = Clock::now() + 5s;
};
using ReaderP = std::shared_ptr<Reader>;
struct Selection { int from = 0, to = 0, offset = 0, priority = 0; EventP notify; ReaderP reader; };
using SelP = std::shared_ptr<Selection>;
struct File { string path; i64 length = 0, offset = 0; };

// ---------- diagnostics: one JSON-lines file per torrent, only with --log ----------
static fs::path g_logs;
struct Log {
    static constexpr size_t KEEP = 60;         // files
    static constexpr size_t LINES = 40000;     // per file: about 11 hours of reading
    fs::path file;
    string pending;
    size_t lines = 0;
    const Clock::time_point began = Clock::now();
    Clock::time_point sampled{};

    void open(const string &ih) {
        if (g_logs.empty()) return;
        const auto t = std::chrono::duration_cast<std::chrono::seconds>(std::chrono::system_clock::now().time_since_epoch()).count();
        file = g_logs / (std::to_string(t) + "-" + hex(ih) + ".jsonl");
        asio::post(g_cache.disk, [dir = g_logs] {
            std::error_code e;
            fs::create_directories(dir, e);
            std::vector<fs::path> old;
            for (auto &f : fs::directory_iterator(dir, e)) if (f.path().extension() == ".jsonl") old.push_back(f.path());
            std::sort(old.begin(), old.end());  // names start with the time
            for (size_t i = 0; i + KEEP <= old.size(); ++i) fs::remove(old[i], e);
        });
    }
    // `fields` is JSON without its braces.
    void add(const char *event, const string &fields = {}) {
        if (file.empty() || lines >= LINES) return;
        ++lines;
        const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - began).count();
        pending += "{\"ms\":" + std::to_string(ms) + ",\"event\":\"" + event + "\"" + (fields.empty() ? "" : "," + fields) + "}\n";
    }
    void flush() {
        if (pending.empty()) return;
        asio::post(g_cache.disk, [file = file, text = std::move(pending)] { std::ofstream(file, std::ios::binary | std::ios::app) << text; });
        pending.clear();
    }
};

// ---------- engine: swarm, piece rules, readers ----------
struct Engine : std::enable_shared_from_this<Engine> {
    asio::any_io_executor ex;
    string ih;
    bool closed = false, ready = false, scheduled = false;
    // swarm
    std::deque<tcp::endpoint> queue;
    struct PeerState {
        int retries = 0;
        Clock::time_point eligible = NEVER;
        bool encrypted = false, utp = false;
        bool tried[2][2]{};  // indexed by transport and encryption
    };
    std::map<tcp::endpoint, PeerState> known;
    std::set<std::shared_ptr<PeerSocket>> connecting;
    bool waitingForDisk = false;
    std::vector<WireP> wires;
    Speed speed;
    i64 downloaded = 0;
    std::map<string, int> gone;
    int dhtFound = 0, swaps = 0;
    Log log;
    int reads = 0;
    // torrent
    string name, hashes;
    std::vector<File> files;
    i64 plen = 0, total = 0;
    int npieces = 0;
    std::vector<PieceP> pieces;               // null while we have the piece
    std::vector<std::vector<WireP>> reservations;
    std::vector<char> have;
    std::vector<Blob> store;                  // pieces still in memory: not yet written, or no working drive
    std::vector<ReaderP> readers;
    bool listening = false;                    // the player told us which files come next
    struct Opening {
        int first = -1, headEnd = -1, tailStart = -1, last = -1;
        Clock::time_point began{}, until{};
        unsigned turn = 0, tailTurn = 0;
        bool contains(int i) const {
            return (first <= i && i <= headEnd) || (tailStart <= i && i <= last);
        }
        bool urgent(int i) const {
            return contains(i) && (i <= first + 1 || i >= last - 1);
        }
    } opening;
    void prime(const File &f) {
        if (f.length <= 0) return;
        auto now = Clock::now();
        const i64 end = f.offset + f.length;
        const int first = int(f.offset / plen), last = int((end - 1) / plen);
        if (now < opening.until && opening.first == first && opening.last == last) return;
        opening = {first, int((std::min(end, f.offset + (i64(8) << 20)) - 1) / plen),
                   int(std::max(f.offset, end - (i64(2) << 20)) / plen), last, now, now + 30s};
    }
    std::vector<SelP> selection;
    std::set<EventP> waiters;
    static constexpr i64 PARTIAL_BUDGET = 64ll << 20;
    std::set<int> assembling;
    struct FailedPiece {
        int index;
        std::vector<tcp::endpoint> from;
        string digests;
    };
    std::deque<FailedPiece> failed;                   // at most one per piece
    // A piece that failed its check is fetched again from one peer, so another failure names the liar.
    struct Repair {
        std::weak_ptr<Wire> source;
        Clock::time_point progress{};
        std::set<tcp::endpoint> suspects;             // sent part of a failed copy
    };
    std::map<int, Repair> repairs;
    std::set<tcp::endpoint> banned;

    Engine(asio::any_io_executor e, string h) : ex(e), ih(std::move(h)) {}
    void start();
    void spawn(awaitable<void> a) { asio::co_spawn(ex, std::move(a), asio::detached); }

    // --- swarm ---
    void add(const tcp::endpoint &a) {
        if (closed || !a.port() || a.address().is_unspecified() || banned.count(a)) return;
        auto [it, fresh] = known.try_emplace(a);
        if (!fresh && Clock::now() < it->second.eligible) return;
        it->second = PeerState{};
        queue.push_back(a);
        drain();
    }
    void drain() {
        while (!closed && !queue.empty() && int(wires.size() + connecting.size()) < g_connections) {
            auto a = queue.front();
            queue.pop_front();
            auto socket = std::make_shared<PeerSocket>(ex);
            connecting.insert(socket);
            spawn(connect(shared_from_this(), a, std::move(socket)));
        }
    }
    awaitable<void> connect(EngineP self, tcp::endpoint a, std::shared_ptr<PeerSocket> socket) {
        if (closed) { connecting.erase(socket); co_return; }
        auto &s = *socket;
        string why;
        std::array<char, 68> hs{};
        std::unique_ptr<PeerCipher> cipher;
        auto &peer = known.at(a);
        peer.tried[peer.utp][peer.encrypted] = true;
        try {
            co_await s.connect(a, peer.utp);
        } catch (const boost::system::system_error &) {
            why = peer.utp ? "uTP connect failed" : "TCP connect failed";
            peer.utp = HAS_UTP && !peer.utp;
        }
        if (why.empty() && !closed) {
            string reserved(8, 0);
            reserved[5] = 0x10;                // extension protocol
            reserved[7] = 0x04;                // fast extension
            const string h = "\x13" "BitTorrent protocol" + reserved + ih + PEER_ID;
            try {
                if (peer.encrypted) {
                    cipher = std::make_unique<PeerCipher>();
                    co_await cipher->handshake(s, ih, h, hs);
                } else {
                    co_await asio::async_write(s, asio::buffer(h), asio::cancel_after(HANDSHAKE_TIMEOUT, asio::use_awaitable));
                    co_await asio::async_read(s, asio::buffer(hs), asio::cancel_after(HANDSHAKE_TIMEOUT, asio::use_awaitable));
                }
                if (std::memcmp(hs.data(), h.data(), 20) || std::memcmp(hs.data() + 28, ih.data(), 20)) why = "wrong hash";
            } catch (const std::exception &) {
                why = peer.encrypted ? "MSE handshake failed" : "plain handshake failed";
                if (peer.encrypted) peer.utp = HAS_UTP && !peer.utp;
                peer.encrypted = !peer.encrypted;
            }
        }
        connecting.erase(socket);
        if (closed) co_return;
        if (!why.empty()) { retry(a, why); co_return; }
        if (!s.connected()) { retry(a, "handshake timeout"); co_return; }
        auto w = std::make_shared<Wire>(*this, a, std::move(socket));
        w->cipher = std::move(cipher);
        wires.push_back(w);
        if (hs[25] & 0x10) w->send(20, string(1, 0) + "d1:md11:ut_metadatai1ee1:v15:Colosseum 0.0.1e");
        if (hs[27] & 0x04) w->send(15);        // have none
        if (ready) w->buildPieces(npieces);
        if (!selection.empty() || (Clock::now() < opening.until && !readers.empty())) w->interested();
        w->chokeCheck = Clock::now() + 5s;
        co_await w->run(self);
    }
    static awaitable<void> requeue(EngineP self, tcp::endpoint a, int wait) {
        co_await sleepFor(std::chrono::seconds(wait));
        if (!self->closed) { self->queue.push_back(a); self->drain(); }
    }
    void retry(const tcp::endpoint &a, const string &why) {
        ++gone[why];
        auto &peer = known.at(a);
        if (peer.retries < 3 && !closed && !banned.count(a)) {
            // Back off on repeated attempts, but try a fresh mode without the reconnect penalty.
            const int wait = RECONNECT_WAIT[peer.retries++];
            if (peer.tried[peer.utp][peer.encrypted]) spawn(requeue(shared_from_this(), a, wait));
            else queue.push_back(a);
        } else if (!closed && !banned.count(a)) {
            // Allow rediscovery before the next 40-second tracker refresh.
            peer.eligible = Clock::now() + 15s;
        }
        drain();
    }

    // --- metadata ---
    void wantMetadata(Wire &w) {
        if (ready || w.utMetadata <= 0 || w.utMetadata > 255 || w.metadataSize <= 0 || w.metadataSize > MAX_METADATA) return;
        for (int i = 0; i64(i) * BLOCK < w.metadataSize; ++i)
            w.send(20, string(1, char(w.utMetadata)) + "d8:msg_typei0e5:piecei" + std::to_string(i) + "ee");
    }
    void metadataPiece(Wire &w, i64 i, string_view d) {
        const i64 n = (w.metadataSize + BLOCK - 1) / BLOCK;
        if (ready || w.metadataSize > MAX_METADATA || i < 0 || i >= n || d.size() > size_t(BLOCK)) return;
        w.metaParts[int(i)] = string(d);
        if (i64(w.metaParts.size()) < n) return;
        string raw;
        for (auto &p : w.metaParts) raw += p.second;
        w.metaParts.clear();
        if (sha1(raw) != ih) return;
        onMetadata(raw);
        known.at(w.addr).retries = 0;
        if (g_cache.open) asio::post(g_cache.disk, [file = g_cache.dir(ih) / "info", raw] { Cache::write(file, raw); });
    }
    void onMetadata(const string &raw) {
        size_t at = 0;
        const Ben info = bdecode(raw, at);
        std::vector<File> fs;
        i64 off = 0;
        auto addFile = [&](string n, i64 len) {
            if (len < 0 || len > (i64(1) << 45)) throw std::runtime_error("file length");
            fs.push_back({std::move(n), len, off});
            off += len;
        };
        if (info["files"].kind == Ben::List) {
            for (auto &f : info["files"].list) {
                string p = info["name"].str;     // paths start with the torrent's own folder, as Stremio's do
                for (auto &x : f["path"].list) p += '/' + x.str;
                addFile(p, f["length"].num);
            }
        } else addFile(info["name"].str, info["length"].num);
        const i64 pl = info["piece length"].num;
        const string &h = info["pieces"].str;
        if (pl <= 0 || pl > (1 << 28) || off <= 0 || h.size() % 20 || i64(h.size() / 20) != (off + pl - 1) / pl) throw std::runtime_error("bad torrent");
        name = info["name"].str; files = std::move(fs); total = off; plen = pl; hashes = h; npieces = int(h.size() / 20);
        for (int i = 0; i < npieces; ++i) pieces.push_back(std::make_shared<PieceBuffer>(pieceLen(i)));
        reservations.resize(size_t(npieces));
        store.resize(size_t(npieces));
        have.resize(size_t(npieces));
        std::vector<Cache::Key> wrong;
        for (auto it = g_cache.entries.lower_bound({ih, 0}); it != g_cache.entries.end() && it->first.first == ih; ++it) {
            const int i = it->first.second;
            if (i >= npieces || it->second.size != pieceLen(i)) { wrong.push_back(it->first); continue; }
            have[size_t(i)] = 1;
            pieces[size_t(i)].reset();
        }
        for (auto &k : wrong) { g_cache.erase(k); g_cache.removeFile(k); }
        ready = true;
        log.add("metadata", "\"pieces\":" + std::to_string(npieces) + ",\"pieceLength\":" + std::to_string(plen) + ",\"size\":" + std::to_string(total));
        for (auto &w : wires) w->buildPieces(npieces);
        wake();
        tick();
    }
    int pieceLen(int i) const { return int(i < npieces - 1 ? plen : total - plen * (npieces - 1)); }
    void wake() { auto ws = waiters; for (auto &w : ws) w->fire(); }

    void retire();
    awaitable<void> timers(EngineP self) {
        auto used = Clock::now();
        while (!closed) {
            co_await sleepFor(!readers.empty() ? 25ms : 100ms);
            const auto now = Clock::now();
            if (!readers.empty() || !waiters.empty()) used = now;
            else if (now - used > (listening ? asio::steady_timer::duration(LISTEN_TIMEOUT) : IDLE_TIMEOUT)) { retire(); co_return; }
            auto ws = wires;
            for (auto &w : ws) {
                if (w->closed) continue;
                if (now > w->deadline) { w->destroy("request timeout"); continue; }
                if (w->peerChoking && now > w->chokeCheck) {
                    if (int(queue.size()) > 2 * (g_connections - int(wires.size())) && w->amInterested) w->destroy("choke timeout");
                    else w->chokeCheck = now + 5s;
                }
            }
            if (opening.first >= 0 && now >= opening.until) {
                opening = {};
                interest(); tick();
            }
            if (!readers.empty() || !selection.empty()) tick();
            if (!log.file.empty() && (!readers.empty() || !ready) && now - log.sampled >= 1s) {
                log.sampled = now;
                log.add("sample", sample());
                if (log.lines % 5 == 0) log.flush();   // Colosseum ends this process without warning
            }
        }
    }
    // Where each reader is and how many whole pieces it has in hand, plus the usual counters.
    string sample() const {
        string at;
        for (auto &r : readers) {
            int ahead = 0;
            while (r->cur + ahead <= r->last && have[size_t(r->cur + ahead)]) ++ahead;
            at += (at.empty() ? "" : ",") + ("[" + std::to_string(r->cur) + "," + std::to_string(ahead)) + "]";
        }
        return "\"readers\":[" + at + "],\"stats\":" + stats(-1);
    }

    // --- selections ---
    int window(bool audiobook = false) const {
        // Count the current piece against the byte allowance too.
        const i64 bytes = audiobook ? std::min(g_cache.ahead(), AUDIO_LOOKAHEAD) : g_cache.ahead();
        return int(std::clamp<i64>(bytes / plen - 1, 0, npieces));
    }
    void discardObsolete(bool cancelPending = false) {
        for (auto it = assembling.begin(); it != assembling.end();) {
            const int i = *it;
            if (wantedSoon(i)) { ++it; continue; }
            // An audiobook seek or stop can abandon part of a large piece.
            // Release its wire slots too. Keep anything another reader needs.
            if (cancelPending) {
                for (const auto &peer : wires) {
                    for (size_t n = peer->requests.size(); n > 0; --n) {
                        const auto &q = peer->requests[n - 1];
                        if (q.piece == i) cancelCopy(peer, i, q.block, pieces[size_t(i)]);
                    }
                }
            }
            // Late replies hold only a weak reference to the old assembly.
            reservations[size_t(i)].clear();
            if (!have[size_t(i)]) forget(i);
            it = assembling.erase(it);
        }
    }
    int reach(const Selection &s) const { return std::min(s.to, s.reader->cur + window(s.reader->audioFile >= 0)); }
    bool wantedSoon(int i) const {
        if (opening.contains(i) && Clock::now() < opening.until) return true;
        if (std::any_of(selection.begin(), selection.end(), [i](auto &s) { return !s->priority && i >= s->from && i <= s->to; })) return true;
        return std::any_of(readers.begin(), readers.end(), [&](auto &r) {
            return i >= r->cur && i <= std::min(r->last, r->cur + window(r->audioFile >= 0));
        });
    }
    void forget(int i) {                       // the piece is gone from the cache
        const size_t u = size_t(i);
        have[u] = 0; store[u].reset();
        pieces[u] = std::make_shared<PieceBuffer>(pieceLen(i));
    }
    void select(int from, int to, int priority, EventP notify, ReaderP reader) {
        auto s = std::make_shared<Selection>();
        s->reader = std::move(reader);
        s->from = from; s->to = to; s->priority = priority; s->notify = std::move(notify);
        selection.push_back(s);
        std::stable_sort(selection.begin(), selection.end(), [](auto &a, auto &b) { return a->priority > b->priority; });
        refresh();
    }
    // The files the player will want after this one, in order. They wait behind anything being read.
    void upNext(const std::vector<File> &files, bool audiobook = false) {
        listening = !files.empty();
        std::erase_if(selection, [](auto &s) { return !s->priority; });
        i64 room = g_cache.ahead() / 2;
        if (audiobook) room = std::min(room, AUDIO_LOOKAHEAD);
        for (auto &f : files) {
            if (f.length <= 0) continue;
            if (room <= 0) break;
            const int from = int(f.offset / plen), to = int((f.offset + std::min(f.length, room) - 1) / plen);
            room -= f.length;
            select(from, to, 0, std::make_shared<Event>(ex), std::make_shared<Reader>(Reader{from, to, 0, nullptr}));
        }
        discardObsolete(audiobook);
        refresh();
    }
    void refresh() { gc(); interest(); tick(); }
    void interest() {
        const bool active = listening || !selection.empty() || (!readers.empty() && Clock::now() < opening.until);
        for (auto &w : wires) active ? w->interested() : w->uninterested();
    }
    void gc() {                                // move past finished pieces; drop finished selections
        for (size_t i = 0; i < selection.size();) {
            auto s = selection[i];
            const int old = s->offset;
            while (!pieces[size_t(s->from + s->offset)] && s->from + s->offset < s->to) ++s->offset;
            if (old != s->offset) s->notify->fire();
            if (s->to == s->from + s->offset && !pieces[size_t(s->to)]) {
                selection.erase(selection.begin() + i64(i));
                s->notify->fire();
                interest();
                continue;
            }
            ++i;
        }
    }

    // --- requesting ---
    void tick() {
        if (scheduled || !ready || closed) return;
        scheduled = true;
        asio::post(ex, [self = shared_from_this()] { self->update(); });
    }
    void update() {
        scheduled = false;
        if (closed) return;
        discardObsolete();
        waitingForDisk = g_cache.open && g_cache.pending > Cache::MAX_PENDING;
        if (waitingForDisk) return;
        adaptive();
    }
    int requestsNumber() const {               // one budget: many blocks each for few peers, few each for many
        int un = 0;
        for (auto &w : wires) un += !w->peerChoking;
        const double nr = 1 - std::clamp((un - 1) / 29.0, 0.0, 1.0);
        return int(std::lround(45 * nr * nr * nr * nr + 5));
    }
    static auto pendingBlock(const WireP &w, int piece, int block) {
        return std::find_if(w->requests.begin(), w->requests.end(), [&](const Request &q) {
            return q.piece == piece && q.block == block;
        });
    }
    bool blockHeld(int piece, int block, const PieceP &p) const {
        const auto &r = reservations[size_t(piece)];
        for (const auto &w : wires) {
            const auto q = pendingBlock(w, piece, block);
            if (q != w->requests.end() && q->buf.lock() == p && q->slot < r.size() && r[q->slot] == w)
                return true;
        }
        return false;
    }
    static bool canHedge(const WireP &w, int piece, int limit) {
        return !w->closed && !w->peerChoking && w->hasPieces && w->pieces[size_t(piece)] &&
            int(w->requests.size()) < limit;
    }
    void issue(const WireP &w, int piece, int block, const PieceP &p) {
        auto &r = reservations[size_t(piece)];
        size_t k = 0;
        while (k < r.size() && r[k]) ++k;
        if (k == r.size()) r.push_back(w); else r[k] = w;
        assembling.insert(piece);
        w->request({piece, block * BLOCK, p->size(block), block, k, p});
    }
    static double eta(const WireP &w, int extra = 0) {
        const double rate = w->speed();
        if (rate <= 0) return std::numeric_limits<double>::infinity();
        i64 bytes = extra;
        for (const auto &q : w->requests) bytes += q.length;
        return double(bytes) / rate;
    }
    void chooseRepairs(Clock::time_point now) {
        for (auto it = repairs.begin(); it != repairs.end();) {
            const int i = it->first;
            if (!wantedSoon(i)) { it = repairs.erase(it); continue; }
            auto &job = (it++)->second;
            const auto old = job.source.lock();
            auto usable = [i](const WireP &w) {
                return w && !w->closed && !w->peerChoking && w->hasPieces && w->pieces[size_t(i)];
            };
            // Whoever would finish the piece soonest gets it, counting what they already owe. Peers with a part in
            // the failure have to be twice as fast.
            const auto &p = pieces[size_t(i)];
            const bool moving = usable(old) && now - job.progress < 1500ms;
            WireP best;
            double soonest = 0;
            for (const auto &w : wires) {
                if (!usable(w) || w == old) continue;
                const double t = eta(w, int(p->missing)) * (job.suspects.count(w->addr) ? 2 : 1);
                if (!best || t < soonest) { best = w; soonest = t; }
            }
            // Changing hands costs a round trip, so only for a clear gain.
            if ((moving && !(2 * soonest + 0.5 < eta(old))) || (!best && usable(old))) continue;
            if (old && !old->closed) {
                for (int k = 0; k < p->parts; ++k) {
                    if (p->state[size_t(k)] != 1) continue;
                    cancelCopy(old, i, k, p);
                    if (!blockHeld(i, k, p)) p->cancel(k);
                }
            }
            job.source = best;
            job.progress = now;
        }
    }
    void adaptive() {
        const auto now = Clock::now();
        chooseRepairs(now);
        const bool openingNow = now < opening.until && !readers.empty();
        const int cap = openingNow ? std::max(12, requestsNumber()) : requestsNumber();
        auto eligible = [](const WireP &w) {
            return !w->closed && !w->peerChoking && w->hasPieces;
        };
        // Silence only counts while the peer owes us a block. Keep slow peers
        // available for rare pieces and automatically retry them after a pause.
        for (auto &w : wires) {
            if (!eligible(w) || w->requests.empty() || now - w->progress < w->patience(openingNow ? 375ms : 100ms)) continue;
            if (w->restUntil <= now) {
                w->restUntil = now + 4s;
                w->timely = 0;
            }
        }
        auto alternate = [&](int i, const WireP &skip) {
            return std::any_of(wires.begin(), wires.end(), [&](const WireP &w) {
                return w != skip && eligible(w) && w->pieces[size_t(i)] && w->restUntil <= now;
            });
        };
        // Look at actual outstanding requests. A peer can be healthy overall
        // while a single missing reply still holds up a verified piece.
        for (auto &src : wires) {
            if (!eligible(src)) continue;
            for (const auto &q : src->requests) {
                if (repairs.count(q.piece)) continue;
                // Age alone is misleading behind a busy queue. Race on silence,
                // a later request overtaking this one, or a long absolute timeout.
                const bool quiet = src->restUntil > now;
                if (now - q.sent < (quiet ? 75ms : 165ms)) continue;
                if (!quiet && src->newerReply <= q.sent && now - q.sent < 450ms) continue;
                const auto p = q.buf.lock();
                const int i = q.piece;
                if (!p || p != pieces[size_t(i)] || p->state[size_t(q.block)] != 1) continue;
                if (!(openingNow && opening.urgent(i)) && std::none_of(readers.begin(), readers.end(), [&](auto &r) {
                    return i >= r->cur && i <= r->last && i - r->cur <= 2;
                })) continue;
                WireP best;
                double cost = 0;
                bool raced = false;
                WireP expired;
                for (const auto &w : wires) {
                    if (w == src) continue;
                    auto other = pendingBlock(w, i, q.block);
                    if (other != w->requests.end()) {
                        if (other->buf.lock() == p) {
                            if (openingNow && quiet && w->restUntil > now &&
                                now - other->sent >= 900ms && other->sent < q.sent)
                                expired = w;
                            else { raced = true; break; }
                        }
                        continue;
                    }
                    if (w->restUntil > now || !canHedge(w, i, std::min(cap, w->depth + 2))) continue;
                    if (openingNow && !w->downloaded && !w->requests.empty()) continue;
                    const double e = eta(w, q.length);
                    if (!best || e < cost) { cost = e; best = w; }
                }
                if (!raced && best) {
                    if (expired) {
                        if (!best->downloaded) continue;
                        cancelCopy(expired,i,q.block,p);
                    }
                    issue(best, i, q.block, p);
                    ++swaps;
                }
            }
        }
        // Give each eligible peer one block before another round. Service
        // faster wires as replies arrive. Keep ordinary depth below the ceiling
        // to leave room for urgent requests.
        // Slow peers leave a piece alone when faster peers holding it would finish it first (Stremio's rule).
        std::vector<std::pair<const Wire *, double>> ranked;
        for (auto &w : wires) if (eligible(w)) if (const double sp = w->speed(); sp >= SPEED_THRESHOLD) ranked.push_back({w.get(), sp});
        std::sort(ranked.begin(), ranked.end(), [](auto &a, auto &b) { return a.second > b.second; });
        auto leave = [&](const WireP &w, int i, double mine, double &ahead) {
            if (mine >= 256 * 1024) return false;
            const double secs = double(w->requests.size() + 1) * BLOCK / std::max(mine, 1.0);
            double can = 0;
            for (auto &[o, sp] : ranked) { if (sp < 2 * mine) break; if (o != w.get() && o->pieces[size_t(i)]) can += sp * secs; }
            ahead += double(pieces[size_t(i)]->missing);
            return can >= ahead;               // they would finish this and everything before it sooner
        };
        for (int pass = 0; pass < cap; ++pass) {
            bool progress = false;
            for (auto &w : wires) {
                if (!eligible(w)) continue;
                const int depth = openingNow && !w->downloaded ? 1 : std::min(cap,w->depth);
                if (int(w->requests.size()) >= depth) continue;
                // A repair the player is waiting for goes ahead of this peer's other work.
                if (std::any_of(readers.begin(), readers.end(), [&](const auto &x) {
                    return repairs.count(x->cur) && onRequest(w, x->cur);
                })) { progress = true; continue; }
                if (openingNow) {
                    // First probe an unmeasured peer outside the blocking piece.
                    // Keep both ends alive as the player closes and reopens ranges.
                    auto take = [&](int i) {
                        if (i < 0 || i >= npieces || !pieces[size_t(i)] || !w->pieces[size_t(i)]) return false;
                        if (w->restUntil > now && alternate(i,w)) return false;
                        return onRequest(w, i);
                    };
                    auto &o = opening;
                    bool sent = false;
                    // Probe untested peers on useful but non-blocking head data.
                    if (!w->downloaded && o.headEnd > o.first && now - o.began < 3s)
                        sent = take(o.headEnd);
                    auto tail = [&] {
                        const int n = std::min(2, o.last-o.tailStart+1);
                        for (int j = 0; j < n; ++j) {
                            const int piece = o.last - int(o.tailTurn++ % n);
                            if (take(piece)) return true;
                        }
                        return false;
                    };
                    // Give the final two pieces alternating turns, in parallel
                    // with the head. Never put speculative work ahead of a seek.
                    const bool starting = readers.size() == 1 && readers.front()->cur == o.first;
                    if (!sent && starting && (++o.turn % 2 == 0)) sent = tail();
                    for (const auto &r : readers)
                        if (!sent && r->cur <= r->last) sent = take(r->cur);
                    if (!sent) sent = take(o.first);
                    if (!sent) sent = tail();
                    for (int i = o.last-2; !sent && i >= o.tailStart; --i) sent = take(i);
                    for (int i = o.first+1; !sent && i <= o.headEnd; ++i) sent = take(i);
                    if (sent) { progress = true; continue; }
                }
                for (size_t j = 0; j < selection.size(); ++j) {
                    auto &s = selection[j];
                    const int end = reach(*s);
                    bool issued = false;
                    double ahead = 0;
                    int passes = 10;           // as in Stremio, so nobody is left without work
                    const double mine = w->speed();
                    for (int i = std::max(s->reader->cur, s->from + s->offset); i <= end; ++i) {
                        if (!pieces[size_t(i)] || !w->pieces[size_t(i)]) continue;
                        if (w->restUntil > now && alternate(i,w)) continue;
                        if (mine > 0 && passes && leave(w, i, mine, ahead)) { --passes; continue; }   // no recent speed: idle, not slow
                        if (onRequest(w, i)) { issued = true; break; }
                    }
                    if (!issued) continue;
                    progress = true;
                    if (s->priority) {
                        size_t last = j;
                        while (last + 1 < selection.size() && selection[last+1]->priority) ++last;
                        std::rotate(selection.begin()+j, selection.begin()+j+1, selection.begin()+last+1);
                    }
                    break;
                }
            }
            if (!progress) break;
        }
    }
    void cancelCopy(const WireP &peer, int i, int b, const PieceP &p) {
        auto q = pendingBlock(peer, i, b);
        if (q == peer->requests.end() || q->buf.lock() != p) return;
        auto &slots = reservations[size_t(i)];
        if (q->slot < slots.size() && slots[q->slot] == peer) slots[q->slot].reset();
        string cancel;
        wr32(cancel, std::uint32_t(q->piece));
        wr32(cancel, std::uint32_t(q->offset));
        wr32(cancel, std::uint32_t(q->length));
        peer->requests.erase(q);
        if (peer->requests.empty()) peer->deadline = NEVER;
        peer->send(8, cancel);
    }
    void cancelSibling(const Request &won, const PieceP &p) {
        for (auto &peer : wires) cancelCopy(peer,won.piece,won.block,p);
    }
    bool onRequest(const WireP &w, int index) {
        if (auto job = repairs.find(index); job != repairs.end() && job->second.source.lock() != w) return false;
        auto p = pieces[size_t(index)];
        if (!p) return false;
        // Reserve before requesting. A reader must be able to finish its current
        // piece even when one piece alone exceeds the speculative budget.
        if (!assembling.count(index) && i64(assembling.size() + 1) * plen > PARTIAL_BUDGET &&
            std::none_of(readers.begin(), readers.end(), [index](const auto &r) { return r->cur == index; }))
            return false;
        const auto allowed = [&](int b) {
            return pendingBlock(w, index, b) == w->requests.end();
        };
        int b = p->reserve(allowed);
        if (b < 0) return false;
        issue(w, index, b, p);
        return true;
    }
    void requestDone(const WireP &w, const Request &q, const string_view *data) {   // data is null when it failed
        if (closed) return;
        if (auto buf = q.buf.lock(); buf && buf == pieces[size_t(q.piece)]) {
            auto &r = reservations[size_t(q.piece)];
            if (q.slot < r.size() && r[q.slot] == w) r[q.slot].reset();
            if (!data) {
                if (!blockHeld(q.piece, q.block, buf))
                    buf->cancel(q.block);
            } else if (buf->state[size_t(q.block)] != 2) {
                cancelSibling(q, buf);
                // The decoder may need more than one piece before it can
                // produce sound (e.g. an M4B's index is at the end). Signal
                // only new blocks the reader needs. HTTP stays hash-checked.
                for (const auto &reader : readers) {
                    if (reader->audioFile < 0 || reader->cur != q.piece || Clock::now() < reader->nextNotice) continue;
                    reader->nextNotice = Clock::now() + 5s;
                    std::cout << "Audio buffering " << hex(ih) << "/" << reader->audioFile << std::endl;
                }
                if (auto job = repairs.find(q.piece); job != repairs.end()) job->second.progress = Clock::now();
                if (buf->put(q.block, *data, w->addr)) pieceDone(q.piece, *buf);
            }
        }
        tick();
    }
    void pieceDone(int i, PieceBuffer &b) {
        assembling.erase(i);
        const size_t u = size_t(i);
        reservations[u].clear();
        if (string_view(hashes).substr(u * 20, 20) != sha1(b.data)) {
            pieces[u] = std::make_shared<PieceBuffer>(pieceLen(i));
            ++gone["bad piece"];
            auto &job = repairs[i];
            job.source.reset();
            job.suspects.insert(b.from.begin(), b.from.end());
            if (std::all_of(b.from.begin(), b.from.end(), [&](const auto &a) { return a == b.from.front(); })) {
                exclude(b.from.front());       // it sent the whole piece, so nobody else can be at fault
                return;
            }
            if (std::any_of(failed.begin(), failed.end(), [i](const auto &f) { return f.index == i; })) return;
            // Keep attribution without retaining entire corrupt payloads.
            if (failed.size() == 32) failed.pop_front();
            auto &bad = failed.emplace_back(FailedPiece{i, std::move(b.from), {}});
            bad.digests.reserve(size_t(b.parts) * 20);
            for (int k = 0; k < b.parts; ++k)
                bad.digests += sha1(string_view(b.data).substr(size_t(k) * BLOCK, b.size(k)));
            return;
        }
        repairs.erase(i);
        blame(i, b);
        for (const auto &a : b.from) if (!banned.count(a)) known.at(a).retries = 0;
        store[u] = std::make_shared<string>(std::move(b.data));
        have[u] = 1;
        pieces[u].reset();
        g_cache.insert({ih, i}, i64(store[u]->size()));
        if (g_cache.open) spawn(save(shared_from_this(), i, store[u]));
        g_cache.trim();
        string p;
        wr32(p, std::uint32_t(i));
        for (auto &w : wires) w->send(4, p);
        gc();
        wake();
    }

    void exclude(const tcp::endpoint &addr) {
        if (!banned.insert(addr).second) return;
        std::cerr << "wrong data from " << addr << ", banned" << std::endl;
        auto ws = wires;
        for (auto &w : ws) if (w->addr == addr) w->destroy("sent bad data");
        for (int i : assembling) {             // drop what it put into other unfinished pieces
            auto &p = *pieces[size_t(i)];
            for (int k = 0; k < p.parts; ++k) {
                if (p.state[size_t(k)] != 2 || p.from[size_t(k)] != addr) continue;
                p.state[size_t(k)] = 0;
                --p.buffered;
                p.missing += p.size(k);
            }
        }
    }
    void blame(int i, const PieceBuffer &good) {
        for (auto &bad : failed) {
            if (bad.index != i) continue;
            for (int k = 0; k < good.parts; ++k) {
                const auto block = string_view(good.data).substr(size_t(k) * BLOCK, good.size(k));
                const auto &addr = bad.from[size_t(k)];
                if (string_view(bad.digests).substr(size_t(k) * 20, 20) == sha1(block)) continue;
                exclude(addr);
            }
        }
        std::erase_if(failed, [i](const auto &bad) { return bad.index == i; });
    }

    awaitable<void> save(EngineP self, int i, Blob data) {
        const i64 n = i64(data->size());
        g_cache.pending += n;
        const auto root = g_cache.root, file = g_cache.dir(ih) / std::to_string(i);
        const i64 left = co_await g_cache.onDisk([root, file, data] { return Cache::write(file, *data) ? std::max<i64>(Cache::freeSpace(root), 0) : i64(-1); });
        g_cache.finishWrite(n);
        if (left < 0) g_cache.failed("write failed");
        else {
            if (store[size_t(i)] == data && g_cache.open) store[size_t(i)].reset();
            g_cache.measured(left);
            g_cache.trim();
        }
        if (closed && !g_cache.open) g_cache.erase({ih, i});
        tick();
    }
    awaitable<Blob> load(int i) {              // null when the file is missing or damaged
        const auto root = g_cache.root, file = g_cache.dir(ih) / std::to_string(i);
        const string want = hashes.substr(size_t(i) * 20, 20);
        const i64 len = pieceLen(i);
        auto [b, alive] = co_await g_cache.onDisk([root, file, want, len] {
            auto d = Cache::read(file, len);
            if (d && sha1(*d) != want) d.reset();
            std::error_code e;
            if (d) fs::last_write_time(file, fs::file_time_type::clock::now(), e);   // so a restart knows what was used last
            return std::pair<Blob, bool>(d, d || fs::exists(root, e));
        });
        if (!alive) g_cache.failed("drive is gone");
        co_return b;
    }

    // A snapshot may stop at a hole. Never register a reader, select a piece,
    // or let a damaged disk entry trigger the normal refetch path.
    awaitable<string> previewRange(File f, i64 start, i64 limit) {
        string bytes;
        if (start < 0 || start >= f.length || limit <= 0 || limit > (16 << 20)
            || plen <= 0 || plen > (16 << 20)) co_return bytes;
        const i64 end = f.offset + start + std::min(limit, f.length - start);
        i64 pos = f.offset + start;
        for (int reads = 0; pos < end && reads < 128; ++reads) {
            const auto i = size_t(pos / plen);
            if (closed || !have[i]) break;
            Blob data = store[i]; // published only after the whole piece passed SHA-1
            if (!data && g_cache.open) {
                const auto file = g_cache.dir(ih) / std::to_string(i);
                const auto digest = hashes.substr(i * 20, 20);
                const auto len = pieceLen(int(i));
                data = co_await g_cache.onDisk([file, digest, len] {
                    auto d = Cache::read(file, len);
                    if (d && sha1(*d) != digest) d.reset();
                    return d;
                });
            }
            if (closed || !have[i] || !data || data->size() != size_t(pieceLen(int(i)))) break;
            const i64 n = std::min(end - pos, plen - pos % plen);
            bytes.append(*data, size_t(pos % plen), size_t(n));
            pos += n;
        }
        if (closed) bytes.clear();
        co_return bytes;
    }

    void aim(int piece) {                      // fetch from where the players are, not from the start of the piece
        if (plen <= BIG_PIECE || !pieces[size_t(piece)]) return;
        int b = std::numeric_limits<int>::max();
        for (auto &x : readers) if (x->cur == piece) b = std::min(b, x->block);
        pieces[size_t(piece)]->first = b;
    }

    // --- reading: pieces in order ---
    awaitable<void> read(int fileIdx, i64 start, i64 end, std::shared_ptr<tcp::socket> out, std::shared_ptr<bool> playerGone, EventP ev, bool audiobook) {
        const auto &f = files[size_t(fileIdx)];
        if (start == 0 && !audiobook) prime(f);
        const int id = ++reads;
        log.add("read", "\"id\":" + std::to_string(id) + ",\"from\":" + std::to_string(start) + ",\"to\":" + std::to_string(end));
        const i64 off = start + f.offset;
        int piece = int(off / plen);
        const int last = int((end + f.offset) / plen);
        i64 skip = off - piece * plen, missing = end - start + 1;
        auto me = std::make_shared<Reader>(Reader{piece, last, int(skip / BLOCK), ev, audiobook ? fileIdx : -1});
        readers.push_back(me);
        ++g_cache.readers;
        waiters.insert(ev);
        aim(piece);
        select(piece, last, 1, ev, me);
        const auto asked = Clock::now();
        auto stuck = NEVER;                    // when this reader last ran out of data
        auto since = [](Clock::time_point t) { return std::to_string(std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - t).count()); };
        bool started = false;
        while (missing > 0 && !*playerGone && !closed) {
            me->cur = piece;
            me->block = int(skip / BLOCK);
            if (!have[size_t(piece)]) {
                if (stuck == NEVER) stuck = Clock::now();
                aim(piece);
                if (std::none_of(selection.begin(), selection.end(), [&](auto &s) { return s->priority && s->from + s->offset <= piece && piece <= s->to; }))
                    select(piece, last, 1, ev, me);
                refresh();
                ev->set = false;               // nothing can arrive between here and the wait: one thread
                co_await ev->wait(24h);
                continue;
            }
            auto hold = store[size_t(piece)];
            if (!hold) {
                hold = co_await load(piece);
                if (*playerGone || closed) break;
                if (!hold) {                   // fetch it again
                    if (have[size_t(piece)] && !store[size_t(piece)]) { g_cache.erase({ih, piece}); forget(piece); }
                    continue;
                }
            }
            if (!started) log.add("first", "\"id\":" + std::to_string(id) + ",\"took\":" + since(asked));
            else if (stuck != NEVER && Clock::now() - stuck >= 100ms) log.add("wait", "\"id\":" + std::to_string(id) + ",\"piece\":" + std::to_string(piece) + ",\"took\":" + since(stuck));
            started = true;
            stuck = NEVER;
            g_cache.touch({ih, piece});
            tick();                            // the reader moved, so the window did too
            const i64 n = std::min(missing, i64(hold->size()) - skip);
            auto [e, wrote] = co_await asio::async_write(*out, asio::buffer(hold->data() + skip, size_t(n)), quiet);
            if (e) break;
            skip = 0; missing -= n; ++piece;
        }
        log.add("end", "\"id\":" + std::to_string(id) + ",\"unsent\":" + std::to_string(missing) + ",\"started\":" + (started ? "true" : "false"));
        log.flush();
        waiters.erase(ev);
        std::erase(readers, me);
        --g_cache.readers;
        if (!closed) interest();
        discardObsolete(audiobook);
        g_cache.trim();
        if (std::erase_if(selection, [&](auto &s) { return s->notify == ev; }) && !closed) refresh();
    }

    string stats(int idx) const {
        int un = 0;
        for (auto &w : wires) un += !w->peerChoking;
        string why;
        for (auto &g : gone) why += (why.empty() ? "" : ",") + json(g.first) + ":" + std::to_string(g.second);
        string s = "{\"peers\":" + std::to_string(wires.size()) + ",\"unchoked\":" + std::to_string(un) + ",\"queued\":" + std::to_string(queue.size()) +
            ",\"downloaded\":" + std::to_string(downloaded) + ",\"downloadSpeed\":" + std::to_string(speed()) + ",\"hotswaps\":" + std::to_string(swaps) +
            ",\"dht_found\":" + std::to_string(dhtFound) + ",\"known\":" + std::to_string(known.size()) +
            ",\"cacheUsed\":" + std::to_string(g_cache.total) + ",\"cacheLimit\":" + std::to_string(g_cache.limit()) + ",\"cacheOnDisk\":" + (g_cache.open ? "true" : "false") +
            ",\"closed_why\":{" + why + "}";
        if (ready && idx >= 0 && idx < int(files.size()) && files[size_t(idx)].length > 0) {
            auto &f = files[size_t(idx)];
            const int a = int(f.offset / plen), z = int((f.offset + f.length - 1) / plen);
            int got = 0;
            for (int i = a; i <= z; ++i) got += have[size_t(i)];
            s += ",\"streamLen\":" + std::to_string(f.length) + ",\"streamProgress\":" + std::to_string(double(got) / (z - a + 1));
        }
        return s + "}";
    }
    void close() {
        log.add("close", "\"stats\":" + stats(-1));
        log.flush();
        closed = true;
        for (auto &socket : connecting) socket->close();
        auto ws = wires;
        for (auto &w : ws) w->destroy("removed");
        queue.clear();
        assembling.clear();
        pieces.clear();
        failed.clear();
        for (auto &r : reservations) r.clear();
        for (auto &p : store) p.reset();       // a reader or a disk write holds its own reference to its piece
        if (!g_cache.open) for (int i = 0; i < npieces; ++i) g_cache.erase({ih, i});
        wake();
    }

    // --- finding peers ---
    void compact(string_view b) {
        for (size_t i = 0; i + 6 <= b.size(); i += 6) add({asio::ip::address_v4(rd32(&b[i])), rd16(&b[i + 4])});
    }
    static awaitable<size_t> askTracker(udp::socket &s, udp::endpoint to, string pkt, std::uint32_t tid, std::array<char, 4096> &buf) {
        for (int k = 0; k < 2; ++k) {
            co_await s.async_send_to(asio::buffer(pkt), to, quiet);
            udp::endpoint from;
            auto [e, n] = co_await s.async_receive_from(asio::buffer(buf), from, asio::cancel_after(3s, quiet));
            if (!e && from == to && n >= 16 && rd32(&buf[4]) == tid) co_return n;
        }
        co_return 0;
    }
    awaitable<void> announceUdp(EngineP self, string host, string port) {
        udp::resolver res(ex);
        auto [er, eps] = co_await res.async_resolve(udp::v4(), host, port, asio::cancel_after(5s, quiet));
        if (er || eps.empty()) co_return;
        udp::socket s(ex, udp::v4());
        const udp::endpoint to = *eps.begin();
        std::array<char, 4096> buf;
        auto tid = std::uint32_t(g_rng());
        string p;
        wr64(p, 0x41727101980ull); wr32(p, 0); wr32(p, tid);
        if (!co_await askTracker(s, to, p, tid, buf) || rd32(&buf[0]) != 0) co_return;
        string q(&buf[8], 8);
        tid = std::uint32_t(g_rng());
        wr32(q, 1); wr32(q, tid); q += ih + PEER_ID;
        wr64(q, 0); wr64(q, 1ull << 30); wr64(q, 0);
        wr32(q, 2); wr32(q, 0); wr32(q, tid); wr32(q, 200);
        q += char(CLAIMED_PORT >> 8); q += char(CLAIMED_PORT & 255);
        const size_t n = co_await askTracker(s, to, q, tid, buf);
        if (n >= 26 && rd32(&buf[0]) == 1 && !closed) compact({&buf[20], n - 20});
    }
    awaitable<void> announceHttps(EngineP self, string host, string port, string path) {
        // Certificates are not checked: a tracker only suggests addresses, and every piece is hash-checked.
        asio::ssl::context ctx(asio::ssl::context::tls_client);
        asio::ssl::stream<tcp::socket> s(ex, ctx);
        tcp::resolver res(ex);
        auto [er, eps] = co_await res.async_resolve(tcp::v4(), host, port, asio::cancel_after(5s, quiet));
        if (er) co_return;
        auto [ec, ep] = co_await asio::async_connect(s.next_layer(), eps, asio::cancel_after(5s, quiet));
        if (ec) co_return;
        SSL_set_tlsext_host_name(s.native_handle(), host.c_str());
        auto [eh] = co_await s.async_handshake(asio::ssl::stream_base::client, asio::cancel_after(5s, quiet));
        if (eh) co_return;
        auto esc = [](string_view b) {
            string o;
            for (unsigned char c : b) { o += '%'; o += "0123456789ABCDEF"[c >> 4]; o += "0123456789ABCDEF"[c & 15]; }
            return o;
        };
        const string rq = "GET " + path + "?info_hash=" + esc(ih) + "&peer_id=" + esc(PEER_ID) + "&port=" + std::to_string(CLAIMED_PORT) +
            "&uploaded=0&downloaded=0&left=1073741824&compact=1&numwant=200&event=started HTTP/1.0\r\nHost: " + host + "\r\n\r\n";
        co_await asio::async_write(s, asio::buffer(rq), quiet);
        string body;
        co_await asio::async_read(s, asio::dynamic_buffer(body, 1 << 20), asio::cancel_after(8s, quiet));
        const auto at = body.find("\r\n\r\n");
        if (at == string::npos || closed) co_return;
        try {
            size_t i = at + 4;
            const Ben d = bdecode(body, i);
            auto &ps = d["peers"];
            if (ps.kind == Ben::Str) compact(ps.str);
            else for (auto &x : ps.list) {
                boost::system::error_code e;
                auto a = asio::ip::make_address_v4(x["ip"].str, e);
                if (!e) add({a, std::uint16_t(x["port"].num)});
            }
        } catch (const std::exception &) {}
    }

    using NodeId = std::array<unsigned char, 20>;
    struct Lookup {
        udp::socket s;
        Event round;
        std::map<udp::endpoint, NodeId> cand;  // distance to the torrent
        std::set<udp::endpoint> asked;
        std::map<string, udp::endpoint> wait;
        bool over = false;
        explicit Lookup(asio::any_io_executor e) : s(e, udp::endpoint(udp::v4(), 0)), round(e) {}
    };
    static awaitable<void> dhtListen(EngineP self, std::shared_ptr<Lookup> L) {
        std::array<char, 4096> b;
        udp::endpoint from;
        while (!L->over && !self->closed) {
            auto [e, n] = co_await L->s.async_receive_from(asio::buffer(b), from, quiet);
            if (L->over || e == asio::error::operation_aborted) co_return;
            if (e) continue;                   // "port unreachable" from one node; keep listening
            try {
                size_t i = 0;
                const Ben m = bdecode({b.data(), n}, i);
                auto w = L->wait.find(m["t"].str);
                if (w == L->wait.end() || w->second != from) continue;
                L->wait.erase(w);
                auto &r = m["r"];
                for (auto &v : r["values"].list) if (v.str.size() == 6) { self->compact(v.str); ++self->dhtFound; }
                const string &ns = r["nodes"].str;
                for (size_t k = 0; k + 26 <= ns.size(); k += 26) {
                    const udp::endpoint a(asio::ip::address_v4(rd32(&ns[k + 20])), rd16(&ns[k + 24]));
                    NodeId d;
                    for (size_t j = 0; j < 20; ++j) d[j] = static_cast<unsigned char>(ns[k + j] ^ self->ih[j]);
                    if (a.port() && !L->asked.count(a)) L->cand[a] = d;
                }
            } catch (const std::exception &) {}
            if (L->wait.empty()) L->round.fire();
        }
    }
    awaitable<void> dhtLookup(EngineP self) {  // BEP 5 get_peers, read-only (BEP 43)
        static const std::pair<const char *, const char *> routers[] = {{"router.bittorrent.com", "6881"}, {"dht.transmissionbt.com", "6881"},
                                                                        {"router.utorrent.com", "6881"}, {"dht.libtorrent.org", "25401"}};
        auto L = std::make_shared<Lookup>(ex);
        const string me = randomBytes(20);
        udp::resolver res(ex);
        NodeId farthest;
        farthest.fill(255);
        for (auto &r : routers) {
            auto [e, eps] = co_await res.async_resolve(udp::v4(), r.first, r.second, asio::cancel_after(3s, quiet));
            if (!e) for (auto &x : eps) L->cand[x.endpoint()] = farthest;
        }
        spawn(dhtListen(self, L));
        for (int rounds = 0; !closed && rounds < 40; ++rounds) {
            std::vector<std::pair<NodeId, udp::endpoint>> near_;
            for (auto &c : L->cand) near_.push_back({c.second, c.first});
            std::sort(near_.begin(), near_.end());
            const auto closest = near_.begin() + i64(std::min<size_t>(8, near_.size()));
            if (rounds > 6 && std::all_of(near_.begin(), closest, [&](auto &x) { return L->asked.count(x.second) > 0; })) break;
            int sent = 0;
            L->wait.clear();
            L->round.set = false;
            for (auto &x : near_) {
                if (sent == 16) break;
                if (!L->asked.insert(x.second).second) continue;
                const string t = randomBytes(2);
                L->wait[t] = x.second;
                ++sent;
                const string q = "d1:ad2:id20:" + me + "9:info_hash20:" + ih + "e1:q9:get_peers2:roi1e1:t2:" + t + "1:y1:qe";
                boost::system::error_code e;
                L->s.send_to(asio::buffer(q), x.second, 0, e);
            }
            if (!sent) break;
            co_await L->round.wait(2s);
        }
        L->over = true;
        boost::system::error_code e;
        L->s.close(e);
    }
    awaitable<void> restore(EngineP self) {    // anything kept from last time
        co_await g_cache.ensureOpen();
        if (!g_cache.open) co_return;
        const auto raw = co_await g_cache.onDisk([file = g_cache.dir(ih) / "info"] { return Cache::read(file, MAX_METADATA); });
        if (!raw || closed || ready || sha1(*raw) != ih) co_return;
        try { onMetadata(*raw); } catch (const std::exception &) {}
    }
    void announce(const string &url) {
        static const std::regex re(R"((udp|https)://([^:/]+):(\d+)(/.*)?)");
        std::smatch m;
        if (!std::regex_match(url, m, re)) return;
        if (m[1] == "udp") spawn(announceUdp(shared_from_this(), m[2], m[3]));
        else spawn(announceHttps(shared_from_this(), m[2], m[3], m[4]));
    }
    awaitable<void> search(EngineP self) {
        spawn(restore(self));                  // reading the drive must not delay finding peers
        while (!closed) {
            spawn(dhtLookup(self));
            for (auto &u : g_trackers) announce(u);
            for (auto &u : g_extraTrackers[ih]) announce(u);
            // Short sleeps, so a removed engine is freed promptly.
            for (int k = 0; k < 40 && !closed; ++k) co_await sleepFor(1s);
            for (int k = 0; k < 90 && !closed && queue.size() >= 40; ++k) co_await sleepFor(1s);
        }
    }
};

static std::map<string, EngineP> g_engines;

void Engine::retire() {
    close();
    g_engines.erase(ih);                       // pieces on disk stay for next time
}

// ---------- disk cache, the parts that know about engines ----------
void Cache::removeFile(const Key &k) {
    if (!open) return;
    const bool last = !holds(k.first) && !g_engines.count(k.first);
    asio::post(disk, [d = dir(k.first), i = k.second, last] {
        std::error_code e;
        fs::remove(d / std::to_string(i), e);
        if (last) { fs::remove(d / "info", e); fs::remove(d, e); }
    });
}
void Cache::finishWrite(i64 bytes) {
    const bool congested = pending > MAX_PENDING;
    pending -= bytes;
    if (congested && pending <= MAX_PENDING) {
        for (auto &[hash, engine] : g_engines)
            if (engine->waitingForDisk) engine->tick();
    }
}

void Cache::trim() {
    for (auto it = order.begin(); it != order.end() && total > limit();) {
        const Key k = (it++)->second;
        auto g = g_engines.find(k.first);
        const bool live = g != g_engines.end() && g->second->ready;
        if (live && g->second->wantedSoon(k.second)) continue;
        erase(k);
        if (live) g->second->forget(k.second);
        removeFile(k);
    }
}
void Cache::failed(const string &why) {
    if (!open) return;
    open = false;
    std::cerr << "cache: " << why << ", keeping pieces in memory" << std::endl;
    std::vector<Key> gone;
    for (auto &x : entries) {
        auto g = g_engines.find(x.first.first);
        if (g == g_engines.end() || !g->second->ready || !g->second->store[size_t(x.first.second)]) gone.push_back(x.first);
    }
    for (auto &k : gone) {
        erase(k);
        auto g = g_engines.find(k.first);
        if (g != g_engines.end() && g->second->ready) g->second->forget(k.second);
    }
    trim();
    for (auto &g : g_engines) if (g.second->ready) { g.second->wake(); g.second->refresh(); }
}
awaitable<void> Cache::ensureOpen() {
    if (open || root.empty()) co_return;
    struct Found { fs::file_time_type at; Key key; i64 size; };
    struct Scan { bool ok = false; i64 left = -1; std::vector<Found> found; };
    Scan sc = co_await onDisk([root = root] {
        Scan sc;
        std::error_code e;
        fs::create_directories(root, e);
        if (!write(root / "probe", "ok")) return sc;
        fs::remove(root / "probe", e);
        for (auto &d : fs::directory_iterator(root, e)) {
            const string h = d.path().filename().string();
            if (h.size() != 40 || h.find_first_not_of("0123456789abcdef") != string::npos || !d.is_directory(e)) continue;
            string ih;
            for (size_t i = 0; i < 40; i += 2) ih += char(std::stoi(h.substr(i, 2), nullptr, 16));
            for (auto &f : fs::directory_iterator(d.path(), e)) {
                const string name = f.path().filename().string();
                if (name.empty() || name.size() > 8 || name.find_first_not_of("0123456789") != string::npos) continue;
                std::error_code bad;
                const auto size = f.file_size(bad);
                const auto at = f.last_write_time(bad);
                if (!bad) sc.found.push_back({at, {ih, std::stoi(name)}, i64(size)});
            }
        }
        std::sort(sc.found.begin(), sc.found.end(), [](auto &a, auto &b) { return a.at < b.at; });
        sc.left = freeSpace(root);
        sc.ok = true;
        return sc;
    });
    if (!sc.ok || open) co_return;             // or another torrent opened it meanwhile
    open = true;
    for (auto &f : sc.found) {
        auto g = g_engines.find(f.key.first);
        if (entries.count(f.key)) continue;
        if (g != g_engines.end() && g->second->ready) {   // running from memory since the drive failed: take the file back
            if (f.key.second >= g->second->npieces || f.size != g->second->pieceLen(f.key.second)) continue;
            g->second->have[size_t(f.key.second)] = 1;
            g->second->pieces[size_t(f.key.second)].reset();
            g->second->assembling.erase(f.key.second);
        }
        insert(f.key, f.size);
    }
    for (auto &g : g_engines) if (g.second->ready) {
        for (int i = 0; i < g.second->npieces; ++i) if (g.second->store[size_t(i)]) g.second->spawn(g.second->save(g.second, i, g.second->store[size_t(i)]));
        g.second->refresh();
        g.second->wake();
    }
    measured(sc.left);
    trim();
}

void Engine::start() {
    log.open(ih);
    spawn(search(shared_from_this()));
    spawn(timers(shared_from_this()));
}

// ---------- wire ----------
void Wire::send(int id, string_view p) {
    if (closed) return;
    wr32(out, std::uint32_t(p.size() + 1));
    out += char(id);
    out += p;
    if (!writing) { writing = true; eng.spawn(flush(eng.shared_from_this())); }
}
awaitable<void> Wire::flush(EngineP keep) {
    auto self = shared_from_this();
    string cur;
    while (!closed && !out.empty()) {
        cur.swap(out);
        out.clear();
        if (cipher) PeerCipher::apply(cipher->outgoing, cur.data(), cur.size());
        auto [e, n] = co_await asio::async_write(*s, asio::buffer(cur), quiet);
        if (e) { destroy("write failed"); co_return; }
    }
    writing = false;
}
std::optional<Request> Wire::take(int piece, int offset, int length) {
    for (auto it = requests.begin(); it != requests.end(); ++it) {
        if (it->piece != piece || it->offset != offset || it->length != length) continue;
        Request q = *it;
        requests.erase(it);
        return q;
    }
    return std::nullopt;
}
void Wire::failAll() {
    auto rq = std::move(requests);
    requests.clear();
    deadline = NEVER;
    auto self = shared_from_this();
    for (auto &q : rq) eng.requestDone(self, q, nullptr);
}
void Wire::buildPieces(int n) {
    pieces.assign(size_t(n), haveAll ? 1 : 0);
    hasPieces = true;
    for (int i = 0; i < n && size_t(i >> 3) < rawBits.size(); ++i)
        if (static_cast<unsigned char>(rawBits[size_t(i >> 3)]) >> (7 - (i & 7)) & 1) pieces[size_t(i)] = 1;
    for (int i : haves) if (i < n) pieces[size_t(i)] = 1;
}
void Wire::destroy(const string &why) {
    if (closed) return;
    closed = true;
    auto self = shared_from_this();
    s->close();
    failAll();
    std::erase(eng.wires, self);
    eng.tick();
    eng.retry(addr, why);
}
void Wire::message(string_view m) {
    const int id = static_cast<unsigned char>(m[0]);
    const string_view p = m.substr(1);
    auto self = shared_from_this();
    switch (id) {
    case 0: peerChoking = true; failAll(); chokeCheck = Clock::now() + 5s; break;
    case 1: peerChoking = false; chokeCheck = NEVER; eng.tick(); break;
    case 4: {                                  // have
        if (p.size() != 4) break;
        const std::uint32_t i = rd32(p.data());
        if (hasPieces) { if (i < pieces.size()) pieces[i] = 1; }
        else if (i < (1u << 24) && haves.size() < 100000) haves.insert(int(i));
        eng.tick();
        break;
    }
    case 5: rawBits = p; if (eng.ready) buildPieces(eng.npieces); eng.tick(); break;
    case 14: haveAll = true; if (eng.ready) buildPieces(eng.npieces); eng.tick(); break;
    case 7: {                                  // block; one we did not ask for is dropped
        if (p.size() <= 8) break;
        const string_view blk = p.substr(8);
        auto q = take(int(rd32(p.data())), int(rd32(p.data() + 4)), int(blk.size()));
        if (!q) break;
        const i64 n = i64(blk.size());
        deadline = requests.empty() ? NEVER : Clock::now() + REQUEST_TIMEOUT;
        {
            const auto now = Clock::now();
            const auto gap = now - progress;
            newerReply = std::max(newerReply, q->sent);
            // Estimate requests in flight across a batch, not from one burst.
            // Only grow on sustained high occupancy and long turnaround.
            turnaround += now - q->sent;
            if (++samples >= 12) {
                const auto elapsed = now - sampleStart;
                if (elapsed > 0ms && turnaround > (depth - 1) * elapsed &&
                    turnaround / samples > 50ms && restUntil <= now)
                    depth = std::min(40, depth + 2);
                samples = 0;
                turnaround = {};
                sampleStart = now;
            }
            const auto quick = patience(40ms);
            if (gap < quick && ++timely >= 4) restUntil = {};
            if (gap >= quick) timely = 0;
            progress = now;
        }
        downloaded += n; speed.add(n); eng.speed.add(n); eng.downloaded += n;
        eng.requestDone(self, *q, &blk);
        break;
    }
    case 16: {                                 // rejected
        if (p.size() != 12) break;
        auto q = take(int(rd32(p.data())), int(rd32(p.data() + 4)), int(rd32(p.data() + 8)));
        if (!q) break;
        if (requests.empty()) deadline = NEVER;
        eng.requestDone(self, *q, nullptr);
        break;
    }
    case 20: if (!p.empty()) extended(p); break;
    }
}
void Wire::extended(string_view p) {
    const int id = static_cast<unsigned char>(p[0]);
    const string_view b = p.substr(1);
    size_t at = 0;
    if (id == 0) {
        const Ben d = bdecode(b, at);
        utMetadata = int(d["m"]["ut_metadata"].num);
        metadataSize = d["metadata_size"].num;
        eng.wantMetadata(*this);
    } else if (id == 1) {
        const Ben d = bdecode(b, at);
        if (d["msg_type"].kind != Ben::Int) return;
        if (d["msg_type"].num == 1) eng.metadataPiece(*this, d["piece"].num, b.substr(at));
        else if (d["msg_type"].num == 0 && utMetadata > 0)   // we have nothing to give
            send(20, string(1, char(utMetadata)) + "d8:msg_typei2e5:piecei" + std::to_string(d["piece"].num) + "ee");
    }
}
awaitable<void> Wire::run(EngineP keep) {
    auto self = shared_from_this();
    std::array<char, 4> h;
    string m;
    while (!closed) {
        auto [e, n] = co_await asio::async_read(*s, asio::buffer(h), quiet);
        if (e) { destroy("peer closed"); co_return; }
        if (cipher) PeerCipher::apply(cipher->incoming, h.data(), h.size());
        const auto len = rd32(h.data());
        if (!len) continue;
        if (len > MAX_MESSAGE) { destroy("oversized message"); co_return; }
        m.resize(len);
        auto [e2, n2] = co_await asio::async_read(*s, asio::buffer(m), quiet);
        if (e2) { destroy("peer closed"); co_return; }
        if (closed) co_return;
        if (cipher) PeerCipher::apply(cipher->incoming, m.data(), m.size());
        try { message(m); }
        catch (const std::exception &x) { destroy(string("bad message: ") + x.what()); co_return; }
    }
}

// ---------- HTTP (the routes Theatre uses) ----------
static awaitable<void> watchPlayer(std::shared_ptr<tcp::socket> s, std::shared_ptr<bool> gone, EventP ev) {
    char c;
    co_await s->async_read_some(asio::buffer(&c, 1), quiet);
    *gone = true;                              // the player hung up: stop the read
    boost::system::error_code e;
    s->close(e);
    ev->fire();
}

// Trackers named by the magnet in {"torrent":"magnet:?..."}.
static std::vector<string> magnetTrackers(const string &body) {
    static const std::regex tr(R"re([?&]tr=([^&"\\]{1,500}))re");
    std::vector<string> out;
    if (body.find("\"magnet:?") == string::npos) return out;
    for (std::sregex_iterator it(body.begin(), body.end(), tr), end; it != end && out.size() < 50; ++it) {
        const string enc = (*it)[1];
        string u;
        for (size_t i = 0; i < enc.size(); ++i) {
            if (enc[i] == '%' && i + 2 < enc.size() && std::isxdigit(static_cast<unsigned char>(enc[i + 1])) && std::isxdigit(static_cast<unsigned char>(enc[i + 2]))) {
                u += char(std::stoi(enc.substr(i + 1, 2), nullptr, 16));
                i += 2;
            } else u += enc[i];
        }
        if (u.find_first_of("\r\n ") == string::npos) out.push_back(u);
    }
    return out;
}

static awaitable<void> serve(tcp::socket sock) {
    auto ex = co_await asio::this_coro::executor;
    auto s = std::make_shared<tcp::socket>(std::move(sock));
    static const auto ci = std::regex::icase;
    string in;
    auto [e, hn] = co_await asio::async_read_until(*s, asio::dynamic_buffer(in, 1 << 20), "\r\n\r\n", asio::cancel_after(30s, quiet));
    if (e) co_return;
    const string head = in.substr(0, hn);
    string body = in.substr(hn);
    auto header = [&](const char *name) {
        std::smatch m;
        return std::regex_search(head, m, std::regex(string("\r\n") + name + ":[ \t]*([^\r\n]*)", ci)) ? m[1].str() : string();
    };
    auto count = [](const string &t) {         // -1 when it is not a plain number
        return t.empty() || t.size() > 15 || t.find_first_not_of("0123456789") != string::npos ? i64(-1) : i64(std::stoll(t));
    };
    auto reply = [s](int code, string b) -> awaitable<void> {
        const string h = "HTTP/1.1 " + std::to_string(code) + " X\r\nContent-Type: application/json\r\nContent-Length: " + std::to_string(b.size()) +
            "\r\nConnection: close\r\n\r\n" + b;
        co_await asio::async_write(*s, asio::buffer(h), quiet);
    };
    const size_t want = size_t(std::clamp<i64>(count(header("Content-Length")), 0, 1 << 20));
    if (const size_t had = body.size(); had < want) {
        body.resize(want);
        auto [eb, bn] = co_await asio::async_read(*s, asio::buffer(&body[had], want - had), asio::cancel_after(30s, quiet));
        if (eb) co_return;
    }
    static const std::regex line(R"(^(\w+) ([^ ?]*)(\?[^ ]*)? )");
    std::smatch m;
    if (!std::regex_search(head, m, line)) co_return;
    const string method = m[1], path = m[2];
    const bool audiobook = m[3] == "?audiobook=1";
    if (path == "/settings") {
        static const std::regex conns(R"re("btMaxConnections"\s*:\s*(\d{1,4})\b)re");
        std::smatch v;
        if (method == "POST" && std::regex_search(body, v, conns)) g_connections = std::max(1, std::stoi(v[1]));
        static const std::regex size(R"re("cacheSize"\s*:\s*(null|\d{1,15})\b)re");   // null is unlimited
        if (method == "POST" && std::regex_search(body, v, size)) { g_cache.wanted = v[1] == "null" ? -1 : std::stoll(v[1]); g_cache.trim(); }
        co_await reply(200, "{\"values\":{\"btMaxConnections\":" + std::to_string(g_connections) + ",\"cacheSize\":" +
            (g_cache.wanted < 0 ? string("null") : std::to_string(g_cache.wanted)) + "},\"success\":true}");
        co_return;
    }
    // Deliberately outside the playback namespace, including on older engines.
    static const std::regex preview(R"(^/preview/([0-9a-f]{40})/(\d{1,6})/(\d{1,15})/(\d{1,8})$)");
    if (method == "GET" && std::regex_match(path, m, preview)) {
        string key;
        for (size_t i = 0; i < 40; i += 2) key += char(std::stoi(m[1].str().substr(i, 2), nullptr, 16));
        const auto it = g_engines.find(key);
        const auto index = size_t(count(m[2]));
        const EngineP owner = it == g_engines.end() ? nullptr : it->second;
        if (!owner || !owner->ready || owner->closed || index >= owner->files.size()) {
            co_await reply(404, "{}");
            co_return;
        }
        auto bytes = co_await owner->previewRange(owner->files[index], count(m[3]), count(m[4]));
        const auto current = g_engines.find(key);
        if (bytes.empty() || owner->closed || current == g_engines.end() || current->second != owner) {
            co_await reply(404, "{}");
            co_return;
        }
        const string h = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: "
            + std::to_string(bytes.size()) + "\r\nConnection: close\r\n\r\n";
        const std::array<asio::const_buffer, 2> buffers{asio::buffer(h), asio::buffer(bytes)};
        co_await asio::async_write(*s, buffers, asio::cancel_after(2s, quiet));
        co_return;
    }
    static const std::regex route(R"(^/([0-9a-fA-F]{40})/(create|remove|next|\d{1,6})(/stats\.json)?$)");
    if (!std::regex_match(path, m, route)) { co_await reply(404, "{}"); co_return; }
    string ih;
    for (size_t i = 0; i < 40; i += 2) ih += char(std::stoi(m[1].str().substr(i, 2), nullptr, 16));
    const string what = m[2];
    const bool wantStats = m[3].matched;
    if (what == "remove") {
        auto it = g_engines.find(ih);
        if (it != g_engines.end()) { it->second->close(); g_engines.erase(it); }
        co_await reply(200, "{}");
        co_return;
    }
    if (wantStats) {                           // answers at once, even while the file list is still loading
        auto it = g_engines.find(ih);
        const string st = it == g_engines.end() ? string("null") : it->second->stats(int(count(what)));
        co_await reply(200, st);
        co_return;
    }
    if (what == "create") for (auto &u : magnetTrackers(body)) {
        auto &known = g_extraTrackers[ih];
        if (std::find(known.begin(), known.end(), u) != known.end() || std::find(g_trackers.begin(), g_trackers.end(), u) != g_trackers.end()) continue;
        known.push_back(u);
        auto it = g_engines.find(ih);
        if (it != g_engines.end()) it->second->announce(u);   // a new torrent announces when it starts
    }
    if (what == "next" && !g_engines.count(ih)) { co_await reply(404, "{}"); co_return; }   // never wakes a torrent
    auto &slot = g_engines[ih];
    if (!slot) { slot = std::make_shared<Engine>(ex, ih); slot->start(); }
    const EngineP eng = slot;
    auto ev = std::make_shared<Event>(ex);
    const auto until = Clock::now() + 120s;
    eng->waiters.insert(ev);
    while (!eng->ready && !eng->closed && Clock::now() < until) co_await ev->wait(until - Clock::now());
    eng->waiters.erase(ev);
    if (!eng->ready || eng->closed) { co_await reply(504, "{}"); co_return; }
    if (what == "create") {
        string fs;
        for (auto &f : eng->files) fs += (fs.empty() ? "" : ",") + string("{\"name\":") + json(f.path.substr(f.path.rfind('/') + 1)) + ",\"path\":" + json(f.path) +
            ",\"length\":" + std::to_string(f.length) + ",\"offset\":" + std::to_string(f.offset) + "}";
        co_await reply(200, "{\"infoHash\":\"" + hex(ih) + "\",\"name\":" + json(eng->name) + ",\"files\":[" + fs + "]}");
        co_return;
    }
    if (what == "next") {                      // {"files":[4,5]}: what plays after the current file; [] when the player stops
        static const std::regex list(R"re("files"\s*:\s*\[([\d\s,]*)\])re"), number(R"(\d{1,6})");
        std::smatch v;
        if (method != "POST" || !std::regex_search(body, v, list)) { co_await reply(400, "{}"); co_return; }
        const string ids = v[1];
        std::vector<File> files;
        for (std::sregex_iterator it(ids.begin(), ids.end(), number), end; it != end; ++it)
            if (const size_t i = std::stoul(it->str()); i < eng->files.size()) files.push_back(eng->files[i]);
        eng->upNext(files, audiobook);
        co_await reply(200, "{}");
        co_return;
    }
    const int idx = std::stoi(what);
    if (idx >= int(eng->files.size()) || !eng->files[size_t(idx)].length) { co_await reply(404, "{}"); co_return; }
    const File f = eng->files[size_t(idx)];
    static const std::regex ranges(R"(bytes=(\d*)-(\d*))", ci);
    const string rg = header("Range");
    std::smatch r;
    const bool part = std::regex_match(rg, r, ranges) && (r[1].length() || r[2].length());
    i64 a = 0, z = f.length - 1;
    if (part) {
        const i64 x = count(r[1]), y = count(r[2]);
        if (x < 0) a = std::max<i64>(0, f.length - std::max<i64>(y, 0));   // "-N": the last N bytes
        else { a = x; if (y >= 0) z = std::min(z, y); }
    }
    string h;
    if (a > z) {
        h = "HTTP/1.1 416 X\r\nContent-Range: bytes */" + std::to_string(f.length) + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
        co_await asio::async_write(*s, asio::buffer(h), quiet);
        co_return;
    }
    h = string(part ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK") + "\r\nContent-Type: application/octet-stream\r\nAccept-Ranges: bytes\r\nContent-Length: " +
        std::to_string(z - a + 1) + "\r\nConnection: close\r\n";
    if (part) h += "Content-Range: bytes " + std::to_string(a) + "-" + std::to_string(z) + "/" + std::to_string(f.length) + "\r\n";
    h += "\r\n";
    co_await asio::async_write(*s, asio::buffer(h), quiet);
    if (method == "HEAD") co_return;
    auto gone = std::make_shared<bool>(false);
    eng->spawn(watchPlayer(s, gone, ev));
    co_await eng->read(idx, a, z, s, gone, ev, audiobook);
    boost::system::error_code ig;
    s->shutdown(tcp::socket::shutdown_send, ig);   // the watcher closes it once the player does
}

static awaitable<void> acceptLoop(tcp::acceptor &acc) {
    for (;;) {
        auto [e, s] = co_await acc.async_accept(quiet);
        if (e) continue;
        asio::co_spawn(acc.get_executor(), serve(std::move(s)), [](std::exception_ptr p) {
            if (!p) return;
            try { std::rethrow_exception(p); }
            catch (const std::exception &x) { std::cerr << "request failed: " << x.what() << std::endl; }
        });
    }
}

int main(int argc, char **argv) {
#ifdef __ANDROID__
    // A low-memory kill can bypass StreamServer's destructor.
    if (prctl(PR_SET_PDEATHSIG, SIGKILL) != 0 || getppid() == 1) return 1;
#endif
    int port = 0;
    for (int i = 1; i + 1 < argc; i += 2) {
        const string k = argv[i];
        if (k == "--port") port = std::atoi(argv[i + 1]);
        if (k == "--cache") g_cache.root = argv[i + 1];
        if (k == "--log") g_logs = argv[i + 1];
        if (k == "--cache-size") g_cache.wanted = std::atoll(argv[i + 1]);
        if (k == "--trackers") {
            g_trackers.clear();
            std::ifstream f(argv[i + 1]);
            for (string l; std::getline(f, l);) {
                while (!l.empty() && std::isspace(static_cast<unsigned char>(l.back()))) l.pop_back();
                if (!l.empty()) g_trackers.push_back(l);
            }
        }
    }
    try {
        asio::io_context io(1);
        tcp::acceptor acc(io, tcp::endpoint(asio::ip::address_v4::loopback(), static_cast<unsigned short>(port)), false);
        std::cout << "EngineFS server started at http://127.0.0.1:" << acc.local_endpoint().port() << std::endl;
        asio::co_spawn(io, acceptLoop(acc), asio::detached);
        io.run();
        return 0;
    } catch (const std::exception &x) { std::cerr << "fatal: " << x.what() << std::endl; return 1; }
}
