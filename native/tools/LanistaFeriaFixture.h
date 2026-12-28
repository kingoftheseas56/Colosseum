#pragma once
#include "FeriaFixturePdf.h"
#include "FeriaFixtureVideo.h"

#include <QDir>
#include <QDataStream>
#include <QFile>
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
        const QByteArray origin = "http://127.0.0.1:" + QByteArray::number(m_port);
        if (data.contains("{{FERIA_PROTECTED_PDF}}")) {
            QFile file(m_folder.filePath(QStringLiteral("lake.pdf")));
            const auto pdf = FeriaFixtures::protectedDocument();
            if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly) || file.write(pdf) != pdf.size()
                || !file.flush()) return false;
            data.replace("{{FERIA_PROTECTED_PDF}}", QUrl::fromLocalFile(file.fileName()).toEncoded());
        }
        if (data.contains("{{FERIA_DOCUMENT}}")) {
            QFile file(m_folder.filePath(QStringLiteral("newspaper.pdf")));
            const auto pdf = FeriaFixtures::dailyDocument(m_port);
            if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly) || file.write(pdf) != pdf.size()
                || !file.flush()) return false;
            data.replace("{{FERIA_DOCUMENT}}", QUrl::fromLocalFile(file.fileName()).toEncoded());
        }
        if (data.contains("{{FERIA_BOOKMARKS}}")) {
            QFile file(m_folder.filePath(QStringLiteral("bookmarks.html")));
            const QByteArray html = "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<DL><p><DT><H3>Lakes</H3>"
                "<DL><p><DT><A HREF=\"" + origin + "/edition\">Newspaper</A>"
                "<DT><A HREF=\"" + origin + "/reading\">Lake shore</A></DL></DL>\n";
            if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly) || file.write(html) != html.size()
                    || !file.flush()) return false;
            data.replace("{{FERIA_BOOKMARKS}}", QUrl::fromLocalFile(file.fileName()).toEncoded());
        }
        data.replace("{{FERIA_ORIGIN}}", origin);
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
    static QByteArray response(const QByteArray &request, quint16 port)
    {
        const auto line = request.first(request.indexOf('\n')).trimmed();
        // Keep the original no-store and cookie fixtures intact. Ordinary
        // articles are eligible for the engine's in-memory navigation cache.
        const bool firstArticle = line == "GET /history/first HTTP/1.1";
        const bool nextArticle = line == "GET /history/next HTTP/1.1";
        const bool history = firstArticle || nextArticle;
        const bool book = firstArticle || line == "GET /reading HTTP/1.1";
        const bool edition = nextArticle || line == "GET /edition HTTP/1.1";
        const bool download = line == "GET /download HTTP/1.1";
        QByteArray body;
        QByteArray header = "HTTP/1.1 200 OK\r\n";
        if (book || edition) {
            const QByteArray title = book ? "A walk by the lake" : "Evening edition";
            header += "Content-Type: text/html; charset=utf-8\r\n";
            if (edition && !history) header += "Set-Cookie: edition=evening; HttpOnly; Path=/; SameSite=Lax\r\n";
            body = "<!doctype html><html lang=en><meta charset=utf-8><title>" + title
                + "</title><link rel='manifest' href='/site.webmanifest'>"
                  "<style>@media print{a:first-of-type{display:block;break-before:page}}</style>"
                  "<main><article><h1>" + title + "</h1>"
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
            if (history)
                body += "<script>addEventListener('pageshow', event => {"
                        "if (event.persisted) document.title += ' restored';})</script>";
            else if (edition)
                body += "<script>localStorage.setItem('savedEdition','evening');"
                        "sessionStorage.setItem('sessionEdition','active')</script>";
        } else if (line == "GET /site.webmanifest HTTP/1.1") {
            header += "Content-Type: application/manifest+json\r\n";
            body = R"({"start_url":"/edition","shortcuts":[{"name":"Today","url":"/reading"}]})";
        } else if (line == "GET /permission HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            // Exercise Chromium's actual prompt without requesting clipboard
            // contents, location or devices. Only the permission state leaves JS.
            body = R"(<!doctype html><title>Check a permission</title>
                <button style="position:fixed;inset:0">Request one fictitious font</button>
                <script>
                let count = 0;
                document.querySelector('button').onclick = async function () {
                    try {
                        await window.queryLocalFonts({postscriptNames:['Feria-Permission-Fixture-Nonexistent']});
                        const permission = await navigator.permissions.query({name:'local-fonts'});
                        document.title = 'Request ' + (++count) + ' ' + permission.state;
                    } catch (error) { document.title = 'Request error ' + error.name; }
                };
                </script>)";
        } else if (line == "GET /maintenance HTTP/1.1") {
            header = "HTTP/1.1 503 Service Unavailable\r\nContent-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><title>Site maintenance</title>"
                "<a href='/history/first' style='position:fixed;inset:0;display:grid;place-items:center'>"
                "We are updating this site. Read the first article here.</a>";
        } else if (line == "GET /focus-video HTTP/1.1" || line == "GET /focus-video-shadow HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = FeriaFixtures::silentVideo();
        } else if (line == "GET /panorama HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><html><style>body{height:258vh;margin:0;"
                   "background:linear-gradient(#fcb,#57a)}</style><h1>Harbour map</h1>"
                   "<script>let atTop=false;"
                   "addEventListener('load',()=>{scrollTo(0,200);document.title='Harbour map'});"
                   "addEventListener('scroll',()=>{"
                   "if(scrollY<1)atTop=true;"
                   "if(atTop&&Math.abs(scrollY-200)<1)document.title='Map position restored'});"
                   "</script></html>";
        } else if (line == "GET /media HTTP/1.1") {
            // Local silence with a real media clock. Publish observed events
            // as the document title so the journey checks the underlying tab.
            QByteArray wav;
            QDataStream out(&wav, QIODevice::WriteOnly);
            out.setByteOrder(QDataStream::LittleEndian);
            constexpr int size = 4 * 8000 * 2;
            out.writeRawData("RIFF", 4);
            out << quint32(36 + size);
            out.writeRawData("WAVEfmt ", 8);
            out << quint32(16) << quint16(1) << quint16(1) << quint32(8000)
                << quint32(16000) << quint16(2) << quint16(16);
            out.writeRawData("data", 4);
            out << quint32(size);
            wav.append(QByteArray(size, '\0'));
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><title>Silent player</title><audio controls loop preload=auto "
                "onplaying=\"document.title='Playing'\" onpause=\"document.title='Paused'\" "
                "onratechange=\"document.title='Speed '+this.playbackRate\" "
                "src=\"data:audio/wav;base64," + wav.toBase64() + "\"></audio>";
        } else if (line == "GET /preview HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><title>Newspaper archive</title>"
                "<a href=/edition style='position:fixed;inset:0;display:grid;place-items:center'>Evening edition</a>";
        } else if (line == "GET /lookup HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><title>Selected passage</title>"
                "<body style=\"display:grid;place-items:center;margin:0;min-height:100vh;font-size:24px\">"
                "<p>Lake and shore</p></body>";
        } else if (line == "GET /find-form HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><title>Book catalogue</title>"
                "<form action=\"https://127.0.0.1/catalogue?old=data#detail\" method=get>"
                "<input type=hidden name=token value=other>"
                "<input style=\"position:fixed;inset:40% 20%;width:60%;height:20%\" "
                "type=search name=topic value=\"draft words\" aria-label=\"Find a book\"></form>";
        } else if (line == "GET /preferences HTTP/1.1") {
            header += "Content-Type: text/html; charset=utf-8\r\n";
            const bool language = request.toLower().contains("\r\naccept-language: te-in");
            const bool cookie = request.contains("edition=evening");
            body = language && !cookie ? "<title>Preferred language without site cookie</title>"
                                        : "<title>Check site preferences</title>";
        } else if (line == "GET /resources HTTP/1.1") {
            // A second loopback host makes a third-party script request. The
            // journey must prove the script works before enabling the filter.
            header += "Content-Type: text/html; charset=utf-8\r\n";
            body = "<!doctype html><title>Loading script</title><p>Resource controls</p>"
                "<script src=\"http://localhost:" + QByteArray::number(port) + "/check.js\" "
                "onerror=\"document.title='Script unavailable'\"></script>";
        } else if (line == "GET /check.js HTTP/1.1") {
            header += "Content-Type: application/javascript\r\n";
            body = "document.title='Script loaded'";
        } else if (download) {
            header += "Content-Type: text/plain\r\nContent-Disposition: attachment; filename=chapter.txt\r\n";
            body = "Chapter one.\n";
        } else {
            header = "HTTP/1.1 404 Not Found\r\n";
        }
        header += history ? "Cache-Control: private, max-age=60\r\n" : "Cache-Control: no-store\r\n";
        return header + "Connection: close\r\nContent-Length: "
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
                    socket->write(response(socket->readAll(), socket->localPort()));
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
