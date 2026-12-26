#pragma once

#include <QDir>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkProxy>
#include <QRegularExpression>
#include <QSemaphore>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <QUrl>

namespace lanista {

// A client-side HTTP origin for real browser journeys. It lives exactly as long as
// one scenario. No filesystem mapping, external websites or product-side hooks.
class FeriaFixture final : private QThread {
public:
    ~FeriaFixture() override
    {
        quit();
        wait();
    }

    bool prepare(QJsonArray &steps, const QJsonObject &identity)
    {
        const auto pipe = identity.value(QStringLiteral("pipe")).toString();
        const auto pid = identity.value(QStringLiteral("pid")).toInteger();
        const auto session = identity.value(QStringLiteral("sessionId")).toString();
        if (!QRegularExpression(QStringLiteral("^ColosseumLanista-playback-[0-9a-f]{32}$")).match(pipe).hasMatch()
                || pid <= 0 || session.isEmpty() || !m_folder.isValid()) return false;
        start();
        m_ready.acquire();
        if (!m_port) return false;
        auto data = QJsonDocument(steps).toJson(QJsonDocument::Compact);
        data.replace("{{FERIA_ORIGIN}}", "http://127.0.0.1:" + QByteArray::number(m_port));
        data.replace("{{FERIA_FOLDER}}", QUrl::fromLocalFile(m_folder.path()).toEncoded());
        const auto expanded = QJsonDocument::fromJson(data).array();
        if (expanded.size() != steps.size()) return false;
        // Keep every step tied to the same launch as the local-profile setup.
        // Server-side app.call separately verifies its isolated tag and media root.
        for (qsizetype i = 0; i < expanded.size(); ++i) {
            auto step = expanded.at(i).toObject();
            auto payload = step.value(QStringLiteral("payload")).toObject();
            if (payload.contains(QStringLiteral("expectedPid"))
                    || payload.contains(QStringLiteral("expectedSessionId"))) return false;
            payload.insert(QStringLiteral("expectedPid"), pid);
            payload.insert(QStringLiteral("expectedSessionId"), session);
            step.insert(QStringLiteral("payload"), payload);
            steps[i] = step;
        }
        return true;
    }

private:
    static QByteArray response(const QByteArray &request)
    {
        const auto line = request.first(request.indexOf('\n')).trimmed();
        const bool book = line == "GET /reading HTTP/1.1";
        const bool edition = line == "GET /edition HTTP/1.1";
        const bool download = line == "GET /download HTTP/1.1";
        QByteArray body;
        QByteArray header = "HTTP/1.1 200 OK\r\n";
        if (book || edition) {
            const QByteArray title = book ? "A walk by the lake" : "Evening edition";
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><html lang=en><meta charset=utf-8><title>" + title
                + "</title><main><article><h1>" + title + "</h1>"
                "<p>At the edge of the lake, a pair of herons settled among the reeds. "
                "Clouds slipped away from the hill behind them and the wind dropped. "
                "On the far bank, a narrow trail followed the trees into a small fishing village.</p>"
                "<p>We took the path past the old wooden boats. The afternoon ferry had left "
                "a few minutes earlier, so we sat on the bank to read and wait for sunset. "
                "The last boat back would reach the village as the street lamps came on.</p>"
                "<p>The bookseller from the square was there too. He had brought a bundle "
                "of newspapers all the way from the city. We traded our last apples for a copy "
                "and read it on the slow journey across the water.</p>"
                "</article></main><a href=/edition>Next</a> <a href=/download>Download</a></html>";
        } else if (download) {
            header += "Content-Type: text/plain\r\nContent-Disposition: attachment; filename=chapter.txt\r\n";
            body = "Chapter one.\n";
        } else {
            header = "HTTP/1.1 404 Not Found\r\n";
        }
        return header + "Cache-Control: no-store\r\nConnection: close\r\nContent-Length: "
            + QByteArray::number(body.size()) + "\r\n\r\n" + body;
    }

    void run() override
    {
        QTcpServer server;
        server.setProxy(QNetworkProxy::NoProxy);
        if (!server.listen(QHostAddress::LocalHost, 0)) {
            m_ready.release();
            return;
        }
        m_port = server.serverPort();
        connect(&server, &QTcpServer::newConnection, &server, [&server] {
            while (auto *socket = server.nextPendingConnection()) {
                socket->setReadBufferSize(16384);
                connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
                QTimer::singleShot(5000, socket, &QTcpSocket::abort);
                connect(socket, &QTcpSocket::readyRead, socket, [socket] {
                    if (socket->state() != QAbstractSocket::ConnectedState
                        || !socket->peek(16384).contains("\r\n\r\n")) return;
                    socket->write(response(socket->readAll()));
                    socket->disconnectFromHost();
                });
            }
        });
        QTimer::singleShot(0, &server, [this] { m_ready.release(); });
        exec();
    }

    QTemporaryDir m_folder{QDir::temp().filePath(QStringLiteral("lanista-feria-XXXXXX"))};
    QSemaphore m_ready;
    quint16 m_port = 0;
};

} // namespace lanista
