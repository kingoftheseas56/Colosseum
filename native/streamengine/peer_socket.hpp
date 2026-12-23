#pragma once

// uTP needs libtorrent's internals, which the shared libraries on Linux and macOS do not
// export. There the engine connects over TCP only.
#ifdef COLOSSEUM_UTP
constexpr bool HAS_UTP = true;
#include <libtorrent/aux_/utp_socket_manager.hpp>
#include <libtorrent/aux_/utp_stream.hpp>
#include <libtorrent/performance_counters.hpp>
#else
constexpr bool HAS_UTP = false;
#endif

#ifdef COLOSSEUM_UTP
// One UDP port for outgoing uTP. Only the transport is delegated to libtorrent.
// The engine owns discovery, handshakes, piece selection, verification and caching.
class UtpPort final : public libtorrent::aux::utp_socket_interface,
                      public std::enable_shared_from_this<UtpPort> {
    using Error = boost::system::error_code;
    asio::io_context &io;
    udp::socket socket;
    asio::steady_timer timer;
    libtorrent::aux::session_settings settings;
    libtorrent::counters counters;
    libtorrent::aux::utp_socket_manager manager;
    udp::endpoint sender;
    std::array<char, 65536> packet;
    bool waitingWrite = false;

    udp::endpoint get_local_endpoint() override { return socket.local_endpoint(); }

    void send(const udp::endpoint &dest, libtorrent::span<char const> bytes, Error &ec) {
        socket.send_to(asio::buffer(bytes.data(), bytes.size()), dest, 0, ec);
        if (ec != asio::error::would_block || waitingWrite) return;
        waitingWrite = true;
        socket.async_wait(udp::socket::wait_write, [self = shared_from_this()](Error error) {
            self->waitingWrite = false;
            if (!error) self->manager.writable(self);
        });
    }

    void receive() {
        socket.async_receive_from(asio::buffer(packet), sender,
            [self = shared_from_this()](Error ec, size_t size) {
                if (ec == asio::error::operation_aborted) return;
                if (!ec) {
                    self->manager.incoming_packet(self, self->sender, {self->packet.data(), int(size)});
                    self->manager.socket_drained();
                }
                self->receive();
            });
    }

    void tick() {
        timer.expires_after(100ms);
        timer.async_wait([self = shared_from_this()](Error ec) {
            if (ec) return;
            self->manager.tick(libtorrent::clock_type::now());
            self->tick();
        });
    }

public:
    explicit UtpPort(asio::io_context &context)
        : io(context), socket(io, udp::endpoint(udp::v4(), 0)), timer(io),
          manager([this](auto, const auto &dest, auto bytes, Error &ec, auto) {
                      send(dest, bytes, ec);
                  }, [](auto) {}, io, settings, counters, nullptr) {
        settings.set_bool(libtorrent::settings_pack::enable_incoming_utp, false);
        socket.non_blocking(true);
        Error ignored;
        socket.set_option(asio::socket_base::receive_buffer_size(4 << 20), ignored);
    }

    static std::shared_ptr<libtorrent::aux::utp_stream> open(asio::io_context &context) {
        // colosseum-stream runs one io_context for the lifetime of the process.
        static std::weak_ptr<UtpPort> active;
        auto port = active.lock();
        if (!port) {
            port = std::make_shared<UtpPort>(context);
            active = port;
            port->receive();
            port->tick();
        }
        auto stream = std::make_shared<libtorrent::aux::utp_stream>(context);
        auto *impl = port->manager.new_utp_socket(stream.get());
        impl->m_sock = port;
        stream->set_impl(impl);
        return stream;
    }
};
#endif

// libtorrent's stream stores copyable callbacks and has no Asio cancellation slot.
// Keep its deadline active through the complete peer handshake.
class PeerSocket : public std::enable_shared_from_this<PeerSocket> {
    using Error = boost::system::error_code;
    tcp::socket socket;
#ifdef COLOSSEUM_UTP
    std::shared_ptr<libtorrent::aux::utp_stream> utp;
#endif
    asio::steady_timer deadline;
    bool stopped = false;

    template<class Handler>
    static auto copyable(Handler handler) {
        return [op = std::make_shared<Handler>(std::move(handler))](Error ec, size_t n) {
            (*op)(ec, n);
        };
    }

public:
    using executor_type = tcp::socket::executor_type;
    executor_type get_executor() { return socket.get_executor(); }
    explicit PeerSocket(asio::any_io_executor ex) : socket(ex), deadline(ex) {}

    void timeout([[maybe_unused]] Clock::duration duration) {
#ifdef COLOSSEUM_UTP
        if (!utp) return;
        deadline.expires_after(duration);
        deadline.async_wait([weak = weak_from_this()](Error ec) {
            if (ec) return;
            if (auto self = weak.lock()) self->close();
        });
#endif
    }

    awaitable<void> connect(tcp::endpoint endpoint, bool useUtp) {
        if (!useUtp) {
            co_await socket.async_connect(endpoint, asio::cancel_after(CONNECT_TIMEOUT, asio::use_awaitable));
            Error ignored;
            socket.set_option(tcp::no_delay(true), ignored);
            co_return;
        }
#ifdef COLOSSEUM_UTP
        utp = UtpPort::open(static_cast<asio::io_context &>(get_executor().context()));
        timeout(CONNECT_TIMEOUT);
        co_await asio::async_initiate<decltype(asio::use_awaitable), void(Error)>(
            [this, endpoint](auto handler) {
                auto op = std::make_shared<decltype(handler)>(std::move(handler));
                utp->async_connect(endpoint, [op](Error ec) { (*op)(ec); });
            }, asio::use_awaitable);
        if (stopped) throw boost::system::system_error(asio::error::operation_aborted);
        timeout(HANDSHAKE_TIMEOUT);
#endif
    }

    bool connected() {
        deadline.cancel();
        return !stopped;
    }
    void close() {
        stopped = true;
        deadline.cancel();
        // uTP close only sends FIN. Destruction cancels outstanding handlers
        // and clears the library's references to the caller's buffers.
#ifdef COLOSSEUM_UTP
        utp.reset();
#endif
        Error ignored;
        socket.close(ignored);
    }
    template<class Buffers, class Handler>
    void async_read_some(const Buffers &buffers, Handler handler) {
#ifdef COLOSSEUM_UTP
        if (utp) { utp->async_read_some(buffers, copyable(std::move(handler))); return; }
#endif
        socket.async_read_some(buffers, std::move(handler));
    }
    template<class Buffers, class Handler>
    void async_write_some(const Buffers &buffers, Handler handler) {
#ifdef COLOSSEUM_UTP
        if (utp) { utp->async_write_some(buffers, copyable(std::move(handler))); return; }
#endif
        socket.async_write_some(buffers, std::move(handler));
    }
};
