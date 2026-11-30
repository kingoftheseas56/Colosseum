#pragma once

#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QTimer>
#include <functional>

#if defined(Q_OS_WIN) || defined(Q_OS_MACOS) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))
#define COLOSSEUM_GOOGLE_DESKTOP_FLOW
#endif

#ifdef COLOSSEUM_GOOGLE_DESKTOP_FLOW
#include <QCryptographicHash>
#include <QDesktopServices>
#include <QHostAddress>
#include <QNetworkProxy>
#include <QRandomGenerator>
#include <QTcpServer>
#include <QTcpSocket>
#include <QUrl>
#include <QUrlQuery>
#elif defined(Q_OS_ANDROID)
#include <QCoreApplication>
#include <QJniObject>
#endif

class GoogleSignIn final : public QObject {
public:
    using Complete = std::function<void(QJsonObject proof, QString error)>;

    explicit GoogleSignIn(QObject *parent) : QObject(parent) {
        m_timeout.setSingleShot(true);
        connect(&m_timeout, &QTimer::timeout, this, [this] {
            finish({}, tr("Google sign-in timed out. Please try again."));
        });
#ifdef COLOSSEUM_GOOGLE_DESKTOP_FLOW
        m_listener.setProxy(QNetworkProxy::NoProxy);
        m_listener.setMaxPendingConnections(8);
        connect(&m_listener, &QTcpServer::newConnection, this, [this] {
            while (auto *socket = m_listener.nextPendingConnection())
                acceptCallback(socket);
        });
#elif defined(Q_OS_ANDROID)
        m_poll.setInterval(150);
        connect(&m_poll, &QTimer::timeout, this, [this] { pollAndroid(); });
#endif
    }

    ~GoogleSignIn() override { cancel(); }

    static bool supported() {
#if defined(COLOSSEUM_GOOGLE_DESKTOP_FLOW) || defined(Q_OS_ANDROID)
        return true;
#else
        return false;
#endif
    }

    void start(const QString &clientId, const QString &nonce, Complete complete) {
        cancel();
        m_complete = std::move(complete);
        m_nonce = nonce;
        m_timeout.start(180000);
#ifdef COLOSSEUM_GOOGLE_DESKTOP_FLOW
        startDesktop(clientId);
#elif defined(Q_OS_ANDROID)
        const auto context = QNativeInterface::QAndroidApplication::context();
        if (!context.isValid()) {
            finish({}, tr("Google sign-in is unavailable on this device."));
            return;
        }
        const auto id = QJniObject::fromString(clientId);
        const auto request = QJniObject::fromString(nonce);
        QJniObject::callStaticMethod<void>(androidBridge(), "begin",
            "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;)V",
            context.object<jobject>(), id.object<jstring>(), request.object<jstring>());
        m_poll.start();
#else
        Q_UNUSED(clientId)
        finish({}, tr("Google sign-in is unavailable on this device."));
#endif
    }

    void cancel() {
        m_complete = {};
        m_timeout.stop();
#ifdef COLOSSEUM_GOOGLE_DESKTOP_FLOW
        m_listener.close();
        const auto sockets = m_listener.findChildren<QTcpSocket *>();
        for (auto *socket : sockets) {
            socket->disconnect(this);
            socket->disconnectFromHost();
            socket->deleteLater();
        }
        m_state.clear();
        m_verifier.clear();
        m_redirect.clear();
#elif defined(Q_OS_ANDROID)
        m_poll.stop();
        if (!m_nonce.isEmpty()) {
            const auto request = QJniObject::fromString(m_nonce);
            QJniObject::callStaticMethod<void>(androidBridge(), "cancel",
                "(Ljava/lang/String;)V", request.object<jstring>());
        }
#endif
        m_nonce.clear();
    }

private:
    void finish(QJsonObject proof, const QString &error) {
        if (!m_complete)
            return;
        if (error.isEmpty())
            proof.insert(QStringLiteral("nonce"), m_nonce);
        auto complete = std::move(m_complete);
        cancel();
        complete(std::move(proof), error);
    }

#ifdef COLOSSEUM_GOOGLE_DESKTOP_FLOW
    static QByteArray randomProof() {
        quint32 random[8];
        QRandomGenerator::system()->fillRange(random);
        return QByteArray(reinterpret_cast<const char *>(random), sizeof(random))
            .toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    }

    void startDesktop(const QString &clientId) {
        if (!m_listener.listen(QHostAddress::LocalHost, 0)) {
            finish({}, tr("Colosseum could not open Google sign-in on this device."));
            return;
        }
        m_state = randomProof();
        m_verifier = randomProof();
        const auto challenge = QCryptographicHash::hash(m_verifier, QCryptographicHash::Sha256)
            .toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
        m_redirect = QStringLiteral("http://127.0.0.1:%1/colosseum/google/callback")
            .arg(m_listener.serverPort());
        QUrl url(QStringLiteral("https://accounts.google.com/o/oauth2/v2/auth"));
        QUrlQuery query;
        query.addQueryItem(QStringLiteral("client_id"), clientId);
        query.addQueryItem(QStringLiteral("redirect_uri"), m_redirect);
        query.addQueryItem(QStringLiteral("response_type"), QStringLiteral("code"));
        query.addQueryItem(QStringLiteral("scope"), QStringLiteral("openid"));
        query.addQueryItem(QStringLiteral("prompt"), QStringLiteral("select_account"));
        query.addQueryItem(QStringLiteral("state"), QString::fromLatin1(m_state));
        query.addQueryItem(QStringLiteral("nonce"), m_nonce);
        query.addQueryItem(QStringLiteral("code_challenge"), QString::fromLatin1(challenge));
        query.addQueryItem(QStringLiteral("code_challenge_method"), QStringLiteral("S256"));
        url.setQuery(query);
        if (!QDesktopServices::openUrl(url))
            finish({}, tr("Colosseum could not open your browser."));
    }

    void acceptCallback(QTcpSocket *socket) {
        socket->setReadBufferSize(8193);
        connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        QTimer::singleShot(8000, socket, [socket] { socket->disconnectFromHost(); });
        connect(socket, &QTcpSocket::readyRead, this, [this, socket] {
            if (socket->bytesAvailable() > 8192) {
                socket->disconnectFromHost();
                return;
            }
            if (!socket->canReadLine())
                return;
            const auto request = socket->readLine(8193).trimmed().split(' ');
            if (request.size() != 3 || request.at(0) != QByteArrayLiteral("GET")) {
                respond(socket, false);
                return;
            }
            const auto uri = QUrl::fromEncoded(request.at(1), QUrl::StrictMode);
            const auto query = QUrlQuery(uri);
            const auto states = query.allQueryItemValues(QStringLiteral("state"), QUrl::FullyDecoded);
            if (!m_complete || !uri.isValid() || !uri.isRelative() ||
                !uri.authority().isEmpty() || uri.hasFragment() ||
                uri.path() != QStringLiteral("/colosseum/google/callback") ||
                states.size() != 1 || states.first().toLatin1() != m_state) {
                respond(socket, false);
                return;
            }
            const auto codes = query.allQueryItemValues(QStringLiteral("code"), QUrl::FullyDecoded);
            const auto code = codes.size() == 1 ? codes.first() : QString();
            respond(socket, true);
            if (code.isEmpty() || code.size() > 2048 || query.hasQueryItem(QStringLiteral("error"))) {
                finish({}, tr("Google sign-in was cancelled or did not complete."));
                return;
            }
            finish({
                {QStringLiteral("code"), code},
                {QStringLiteral("code_verifier"), QString::fromLatin1(m_verifier)},
                {QStringLiteral("redirect_uri"), m_redirect},
            }, {});
        });
    }

    static void respond(QTcpSocket *socket, bool valid) {
        const QByteArray body = valid
            ? QByteArrayLiteral("Return to Colosseum to finish signing in.")
            : QByteArrayLiteral("This sign-in request is invalid or expired.");
        QByteArray response = valid ? QByteArrayLiteral("HTTP/1.1 200 OK\r\n")
                                    : QByteArrayLiteral("HTTP/1.1 400 Bad Request\r\n");
        response += "Content-Type: text/plain; charset=utf-8\r\n"
                    "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n"
                    "Connection: close\r\nContent-Length: ";
        response += QByteArray::number(body.size()) + "\r\n\r\n" + body;
        socket->write(response);
        socket->disconnectFromHost();
    }

    QTcpServer m_listener;
    QByteArray m_state;
    QByteArray m_verifier;
    QString m_redirect;
#elif defined(Q_OS_ANDROID)
    static constexpr const char *androidBridge() {
        return "org/colosseum/platform/GoogleCredentialBridge";
    }

    void pollAndroid() {
        const auto request = QJniObject::fromString(m_nonce);
        const auto result = QJniObject::callStaticObjectMethod(androidBridge(), "takeResult",
            "(Ljava/lang/String;)Ljava/lang/String;", request.object<jstring>());
        if (!result.isValid())
            return;
        const auto value = result.toString();
        if (value.isEmpty()) {
            finish({}, tr("Google sign-in was cancelled or did not complete."));
            return;
        }
        finish({{QStringLiteral("id_token"), value}}, {});
    }
    QTimer m_poll;
#endif
    QTimer m_timeout;
    QString m_nonce;
    Complete m_complete;
};

#undef COLOSSEUM_GOOGLE_DESKTOP_FLOW
