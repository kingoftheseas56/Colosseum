#pragma once

#include <QElapsedTimer>
#include <QHostAddress>
#include <QMutex>
#include <QNetworkProxy>
#include <QRegularExpression>
#include <QTcpSocket>
#include <cstring>
#include <functional>
#include <utility>

namespace alignment {

// Android's extractor asks for arbitrary byte offsets, including the index at
// the end of an M4B. Keep a small read-ahead window, never a second audiobook.
// Its callbacks can run on a thread with no Qt event loop, so use blocking
// loopback reads with short cancellation checkpoints. Only accept our own
// engine's audiobook URL and exact byte-range response.
class NarrationRanges {
public:
    using Expired = std::function<bool(qint64)>;

    NarrationRanges(const QString &address, Expired expired) : expired(std::move(expired)) {
        static const QRegularExpression route(
            QStringLiteral(R"(^http://127\.0\.0\.1:([1-9][0-9]{0,4})(/[0-9a-f]{40}/[0-9]{1,6}\?audiobook=1)\z)"));
        const auto match = route.match(address);
        port = match.captured(1).toUShort();
        path = match.captured(2).toLatin1();
        if (!port || !fill(0)) throw QStringLiteral("Couldn’t open this audiobook stream.");
    }

    qint64 size() const { return length; }

    qint64 readAt(qint64 offset, void *out, qint64 count) {
        QMutexLocker lock(&mutex);
        if (offset < 0 || count < 0 || expired(0)) return -1;
        if (offset >= length || !count) return 0;
        const qint64 wanted = qMin(count, length - offset);
        for (qint64 used = 0; used < wanted;) {
            if ((offset < first || offset >= first + bytes.size()) && !fill(offset)) return -1;
            const qint64 n = qMin(wanted - used, first + bytes.size() - offset);
            std::memcpy(static_cast<char *>(out) + used, bytes.constData() + (offset - first), size_t(n));
            used += n;
            offset += n;
        }
        return wanted;
    }

private:
    bool fill(qint64 start) {
        if (expired(0)) return false;
        constexpr qint64 block = 128 * 1024;
        const qint64 end = start + block - 1;
        QTcpSocket socket;
        socket.setProxy(QNetworkProxy::NoProxy);
        socket.setReadBufferSize(block + 4096);
        socket.connectToHost(QHostAddress::LocalHost, port);
        if (!socket.waitForConnected(1000)) return false;
        const QByteArray request = "GET " + path + " HTTP/1.1\r\nHost: 127.0.0.1:" + QByteArray::number(port)
            + "\r\nConnection: close\r\nRange: bytes=" + QByteArray::number(start) + '-' + QByteArray::number(end) + "\r\n\r\n";
        if (socket.write(request) != request.size()) return false;
        QElapsedTimer elapsed;
        elapsed.start();
        QByteArray reply;
        qint64 wanted = -1;
        while (!expired(elapsed.elapsed())) {
            if (!socket.bytesAvailable() && !socket.waitForReadyRead(100)) {
                if (socket.state() != QAbstractSocket::ConnectedState) return false;
                continue;
            }
            reply += socket.readAll();
            if (wanted < 0) {
                const auto split = reply.indexOf("\r\n\r\n");
                if (split < 0 && reply.size() <= 4096) continue;
                if (split < 0 || split > 4096 || !reply.startsWith("HTTP/1.1 206 ")) return false;
                static const QRegularExpression range(QStringLiteral(
                    R"(\r\nContent-Range: bytes ([0-9]{1,15})-([0-9]{1,15})/([0-9]{1,15})\r\n)"));
                const auto m = range.match(QString::fromLatin1(reply.constData(), split + 2));
                const auto total = m.captured(3).toLongLong();
                if (total <= start || (length && length != total) || m.captured(1).toLongLong() != start
                    || m.captured(2).toLongLong() != qMin(end, total - 1)) return false;
                if (!length) length = total;
                wanted = qMin(block, total - start);
                reply.remove(0, split + 4);
            }
            if (reply.size() > wanted) return false;
            if (reply.size() == wanted) {
                bytes = std::move(reply);
                first = start;
                return true;
            }
        }
        return false;
    }

    QMutex mutex;
    quint16 port = 0;
    QByteArray path, bytes;
    qint64 first = 0, length = 0;
    Expired expired;
};

} // namespace alignment
