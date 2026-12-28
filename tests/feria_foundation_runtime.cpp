#include "SessionStore.h"
#include "feria/FeriaAccountStore.h"
#include "feria/FeriaBrowserPolicy.h"
#include "tools/FeriaFixturePdf.h"
#include "tools/FeriaFixtureVideo.h"
#include <QCoreApplication>
#include <QAccessible>
#include <QGuiApplication>
#include <QClipboard>
#include <QQmlApplicationEngine>
#include <QDataStream>
#include <QBuffer>
#include <QImage>
#include <QDir>
#include <QQuickItem>
#include <QQuickWindow>
#include <QDragEnterEvent>
#include <QMimeData>
#include <QScreen>
#include <QSettings>
#include <QStringListModel>
#include <QHostAddress>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTimer>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QDebug>
#include <QScopeGuard>
#include <memory>
#include <QtWebEngineCore/qtwebenginecoreglobal.h>
#include <QJsonArray>
#include <QJsonDocument>
#include <QtQuickTest/quicktest.h>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
#include <cmath>
#ifdef Q_OS_LINUX
#include <sys/types.h>
#include <signal.h>
#elif defined(Q_OS_WIN)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <tlhelp32.h>
#endif

#ifdef Q_OS_WIN
// Input-driven cases need this process to own the foreground. Windows denies
// activation to a window whose process was started by a background launcher,
// which fails focus waits for reasons unrelated to the code under test.
// Opt-in (FERIA_FIXTURE_FOREGROUND=1): each top-level window claims the
// foreground once, on its first exposure. Activation between this process's
// own windows is then decided by the code under test, as on a user's desktop.
class ForegroundClaim : public QObject {
public:
    using QObject::QObject;
    static void claim(QWindow *window) {
        const HWND target = reinterpret_cast<HWND>(window->winId());
        const HWND current = GetForegroundWindow();
        if (current == target) return;
        const DWORD self = GetCurrentThreadId();
        const DWORD owner = current ? GetWindowThreadProcessId(current, nullptr) : 0;
        if (owner && owner != self) AttachThreadInput(owner, self, TRUE);
        SetForegroundWindow(target);
        BringWindowToTop(target);
        if (owner && owner != self) AttachThreadInput(owner, self, FALSE);
    }
protected:
    bool eventFilter(QObject *object, QEvent *event) override {
        auto *window = qobject_cast<QWindow *>(object);
        if (event->type() == QEvent::Expose && window && window->isTopLevel()
            && window->isExposed() && !window->property("_feriaForegroundClaimed").toBool()) {
            window->setProperty("_feriaForegroundClaimed", true);
            claim(window);
        }
        return false;
    }
};
#endif

#ifdef Q_OS_WIN
// No debugger or Qt symbols are assumed on a test machine. An unhandled
// native exception is reported as module+offset frames so a crash during
// teardown is attributable to a binary instead of being an opaque exit code.
static void describeAddress(const char *label, void *address) {
    HMODULE module = nullptr;
    wchar_t path[MAX_PATH] = L"?";
    if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           static_cast<LPCWSTR>(address), &module) && module)
        GetModuleFileNameW(module, path, MAX_PATH);
    const wchar_t *name = wcsrchr(path, L'\\');
    fprintf(stderr, "FERIA_CRASH %s %ls+0x%llx\n", label, name ? name + 1 : path,
            static_cast<unsigned long long>(static_cast<char *>(address) - reinterpret_cast<char *>(module)));
}
static LONG WINAPI reportCrash(EXCEPTION_POINTERS *info) {
    fprintf(stderr, "FERIA_CRASH code 0x%08lx\n", info->ExceptionRecord->ExceptionCode);
    describeAddress("at", info->ExceptionRecord->ExceptionAddress);
    void *frames[48];
    const USHORT count = CaptureStackBackTrace(0, 48, frames, nullptr);
    for (USHORT i = 0; i < count; ++i) describeAddress("frame", frames[i]);
    fflush(stderr);
    return EXCEPTION_CONTINUE_SEARCH;
}
#endif

class FeriaRuntimeFixture : public QObject {
    Q_OBJECT
public:
    Q_PROPERTY(QString evidenceRoot READ evidenceRoot CONSTANT)
    Q_PROPERTY(QString downloadRoot READ downloadRoot CONSTANT)
    Q_PROPERTY(QString journey READ journey CONSTANT)
    QString evidenceRoot() const { return qEnvironmentVariable("FERIA_SESSION_EVIDENCE_DIR"); }
    QString downloadRoot() const { return m_temp.filePath("downloads"); }
    Q_INVOKABLE bool accessibleChild(QQuickItem *parent, QQuickItem *child) const {
        if (!parent || !child) return false;
        auto *container = QAccessible::queryAccessibleInterface(parent);
        auto *node = QAccessible::queryAccessibleInterface(child);
        if (!container || !node || !container->isValid() || !node->isValid()) return false;
        const int index = container->indexOfChild(node);
        return index >= 0 && container->child(index) == node && node->parent() == container;
    }
    Q_INVOKABLE QUrl hostListFile() const {
        QFile file(m_temp.filePath("domains.txt"));
        if (!file.open(QIODevice::WriteOnly)) return {};
        file.write("# Local test list\n0.0.0.0 stats.localhost\nstats.localhost\n"
                   "||ignore.example^\ntelemetry.example\n");
        file.close();
        return QUrl::fromLocalFile(file.fileName());
    }
    Q_INVOKABLE int streamingDownloads() const { return m_streamingDownloads; }
    // Journey runs (--journey) are whole-process scenarios that end through
    // the application's own exit path instead of the QuickTest teardown.
    QString journey() const { return qEnvironmentVariable("FERIA_JOURNEY"); }
    // A caller-owned root lets two processes share one disposable profile, to
    // prove what survives a clean restart. Default: a per-process temp dir.
    QString profileRoot(const QString &name) const {
        const QString root = qEnvironmentVariable("FERIA_FIXTURE_ROOT");
        return root.isEmpty() ? m_temp.filePath(name) : QDir(root).filePath(name);
    }
    FeriaBrowserPolicy *policy() const { return m_policy; }
    bool journeyPassed() const { return m_journeyPassed; }
    Q_INVOKABLE void finish(bool passed, const QString &detail) {
        if (m_journeyFinished) return;
        m_journeyFinished = true;
        m_journeyPassed = passed;
        qInfo().noquote() << "FERIA_JOURNEY_RESULT" << (passed ? "PASS" : "FAIL") << detail;
        QCoreApplication::exit(passed ? 0 : 1);
    }
    Q_INVOKABLE int plainRequestsFor(const QString &path) const {
        return m_routeHits.value(path.toUtf8());
    }
    // The Windows temp directory can be inside protected AppData.
    // Give the loopback editor its own disposable working directory.
    Q_INVOKABLE QUrl siteEditFile() {
        m_editFolder = std::make_unique<QTemporaryDir>(
            QDir::current().absoluteFilePath(QStringLiteral("feria-test-edit-XXXXXX")));
        if (!m_editFolder->isValid()) return {};
        QFile file(m_editFolder->filePath(QStringLiteral("notes.txt")));
        const QByteArray text("A note in a quiet room.");
        if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly) || file.write(text) != text.size())
            return {};
        return QUrl::fromLocalFile(file.fileName());
    }
    Q_INVOKABLE QString siteEditText() const {
        if (!m_editFolder || !m_editFolder->isValid()) return {};
        QFile file(m_editFolder->filePath(QStringLiteral("notes.txt")));
        return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.read(256)) : QString();
    }
    Q_INVOKABLE bool isolatedClipboard() const {
        return QGuiApplication::platformName() == "offscreen";
    }
    Q_INVOKABLE bool copiedTextIs(const QString &expected) const {
        return isolatedClipboard() && QGuiApplication::clipboard()->text() == expected;
    }
    Q_INVOKABLE QUrl offlineExample(const QString &kind) const {
        const auto write = [this](const QString &name, const QByteArray &body) -> QUrl {
            QFile file(downloadRoot() + '/' + name);
            if (!file.open(QIODevice::WriteOnly) || file.write(body) != body.size()) return {};
            return QUrl::fromLocalFile(file.fileName());
        };
        if (kind == "protected") return write("lake.pdf", FeriaFixtures::protectedDocument());
        if (kind == "pdf") return write("newspaper.pdf", FeriaFixtures::dailyDocument());
        if (kind == "chapters") return write("chapters.pdf", FeriaFixtures::dailyDocument(m_server.serverPort()));
        if (kind == "unreadable") return write("broken.pdf", "Not a PDF");
        if (kind == "text") return write("notes.txt", "A note in a quiet room.");
        if (kind == "image") {
            QImage image(184, 110, QImage::Format_RGB32);
            image.fill(QColor(8, 135, 180));
            const QString name = downloadRoot() + "/sample.png";
            if (image.save(name)) return QUrl::fromLocalFile(name);
            return {};
        }
        if (kind != "html") return {};
        if (write("sibling.txt", "Another local file").isEmpty()) return {};
        const auto origin = QByteArray("http://127.0.0.1:") + QByteArray::number(m_server.serverPort());
        return write("Notes #100%.html",
            "<!doctype html><title>Offline edition</title>"
            "<style>body{margin:55px auto;max-width:620px;font:20px Georgia;color:#233548}</style>"
            "<h1>The evening edition</h1><p>A locally saved article about a comet.</p>"
            "<script>document.title='Should not run'</script>"
            "<img alt='Offline image' src='" + origin + "/plain-counter/offline-image'>"
            "<iframe src='sibling.txt'></iframe>"
            "<iframe src='" + origin + "/plain-counter/offline-frame'></iframe>"
            "<a style='position:fixed;left:20px;top:30px' href='" + origin + "/plain-counter/offline-link'>Remote link</a>");
    }
    Q_INVOKABLE QByteArray downloadedContent(const QString &path) const {
        if (!QDir::cleanPath(path).startsWith(downloadRoot() + '/')) return {};
        QFile file(path);
        return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray{};
    }
    // Isolated renderer lifecycle probe only: never a process-name/broad kill.
    // The one registered test view supplies its public renderer PID, and its
    // ancestry must resolve to this exact fixture process before termination.
    Q_INVOKABLE bool terminateOnlyRenderer(QObject *view) const {
#if defined(Q_OS_LINUX) || defined(Q_OS_WIN)
        if (!view || !m_policy || m_policy->runtimeViewCount() != 1) return false;
        bool webEngineView = false;
        for (auto *meta = view->metaObject(); meta; meta = meta->superClass())
            if (QByteArray(meta->className()) == "QQuickWebEngineView") webEngineView = true;
        if (!webEngineView) return false;
        const qint64 pid = view->property("renderProcessPid").toLongLong();
        const qint64 self = QCoreApplication::applicationPid();
        if (pid <= 1 || pid == self) return false;
        qint64 cursor = pid;
        bool owned = false;
#ifdef Q_OS_WIN
        // Pin the object before taking ancestry evidence, preventing PID reuse
        // between the snapshot and termination from targeting another process.
        const HANDLE renderer = OpenProcess(PROCESS_TERMINATE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, DWORD(pid));
        if (!renderer) return false;
        const auto rendererGuard = qScopeGuard([renderer] { CloseHandle(renderer); });
        const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if (snapshot == INVALID_HANDLE_VALUE) return false;
        QHash<qint64, qint64> parents;
        PROCESSENTRY32W process{};
        process.dwSize = sizeof(process);
        if (Process32FirstW(snapshot, &process)) {
            do { parents.insert(process.th32ProcessID, process.th32ParentProcessID); }
            while (Process32NextW(snapshot, &process));
        }
        CloseHandle(snapshot);
        for (int depth = 0; depth < 32 && cursor > 1; ++depth) {
            if (cursor == self) { owned = true; break; }
            const qint64 parent = parents.value(cursor);
            if (parent <= 0 || parent == cursor) return false;
            cursor = parent;
        }
        if (!owned || view->property("renderProcessPid").toLongLong() != pid) return false;
        // Also verify creation time against the fixture. No process name or
        // broad kill is used; the retained handle identifies the exact object.
        FILETIME rendererCreated{}, selfCreated{}, exitTime{}, kernelTime{}, userTime{};
        const bool valid = GetProcessId(renderer) == DWORD(pid)
            && GetProcessTimes(renderer, &rendererCreated, &exitTime, &kernelTime, &userTime)
            && GetProcessTimes(GetCurrentProcess(), &selfCreated, &exitTime, &kernelTime, &userTime)
            && CompareFileTime(&rendererCreated, &selfCreated) >= 0
            && view->property("renderProcessPid").toLongLong() == pid;
        const bool terminated = valid && TerminateProcess(renderer, 9);
        if (terminated) qInfo() << "Fixture terminated verified owned renderer" << pid;
        return terminated;
#else
        for (int depth = 0; depth < 32 && cursor > 1; ++depth) {
            if (cursor == self) { owned = true; break; }
            QFile status(QStringLiteral("/proc/%1/status").arg(cursor));
            if (!status.open(QIODevice::ReadOnly)) return false;
            qint64 parent = 0;
            for (const auto &line : status.readAll().split('\n'))
                if (line.startsWith("PPid:")) parent = line.mid(5).trimmed().toLongLong();
            if (parent <= 0 || parent == cursor) return false;
            cursor = parent;
        }
        if (!owned || view->property("renderProcessPid").toLongLong() != pid) return false;
        qInfo() << "Fixture SIGTERM verified owned renderer" << pid;
        return ::kill(static_cast<pid_t>(pid), SIGTERM) == 0;
#endif
#else
        Q_UNUSED(view);
        return false;
#endif
    }
    Q_INVOKABLE bool sameScreen(QObject *first, QObject *second) const {
        auto *origin = qobject_cast<QWindow *>(first);
        auto *host = qobject_cast<QWindow *>(second);
        return origin && host && origin->screen() == host->screen();
    }
    Q_INVOKABLE bool hostFrameWithinAvailableScreen(QObject *object) const {
        auto *window = qobject_cast<QWindow *>(object);
        return window && window->isVisible() && window->screen()
            && window->screen()->availableGeometry().contains(window->frameGeometry());
    }
    Q_INVOKABLE bool focusWindowMatches(QObject *object) const {
        return qobject_cast<QWindow *>(object) == QGuiApplication::focusWindow();
    }
    Q_INVOKABLE bool dropData(QQuickItem *item, const QString &text, const QStringList &urls,
                              bool moveOnly = false) {
        if (!item || !item->window() || !item->isVisible() || !item->isEnabled()) return false;
        auto *window = item->window();
        const QPoint point = item->mapToScene(item->boundingRect().center()).toPoint();
        QMimeData mime;
        if (!text.isEmpty()) mime.setText(text);
        if (!urls.isEmpty()) {
            QList<QUrl> links;
            for (const auto &url : urls) links.append(QUrl(url));
            mime.setUrls(links);
        }
        const auto action = moveOnly ? Qt::MoveAction : Qt::CopyAction;
        QDragEnterEvent enter(point, action, &mime, Qt::LeftButton, Qt::NoModifier);
        QCoreApplication::sendEvent(window, &enter);
        QDragLeaveEvent leave;
        if (!enter.isAccepted()) {
            QCoreApplication::sendEvent(window, &leave);
            return false;
        }
        QDragMoveEvent move(point, action, &mime, Qt::LeftButton, Qt::NoModifier);
        QCoreApplication::sendEvent(window, &move);
        if (!move.isAccepted()) {
            QCoreApplication::sendEvent(window, &leave);
            return false;
        }
        QDropEvent drop(point, action, &mime, Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(window, &drop);
        return drop.isAccepted() && drop.dropAction() == Qt::CopyAction;
    }
    Q_INVOKABLE bool captureWindow(QQuickItem *item, const QString &name) {
        if (evidenceRoot().isEmpty() || !item || !item->window()
            || name.contains('/') || name.contains('\\')) return false;
        return item->window()->grabWindow().save(QDir(evidenceRoot()).filePath(name));
    }
    Q_INVOKABLE void switchProfile(const QString &name) {
        const QString root = profileRoot(name);
        m_sessions->setBrowserProfile(root);
        m_account->setStoragePath(root + QStringLiteral("/account.json"));
        m_policy->setStorageRoot(root + QStringLiteral("/browser"));
    }
public slots:
    void applicationAvailable() {
        QCoreApplication::setOrganizationName(QStringLiteral("ColosseumTest"));
        QCoreApplication::setApplicationName(QStringLiteral("feria-component-fixture"));
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, m_temp.filePath("settings"));
        if (!evidenceRoot().isEmpty()) QDir().mkpath(evidenceRoot());
#ifdef Q_OS_WIN
        if (qEnvironmentVariable("FERIA_FIXTURE_FOREGROUND") == QStringLiteral("1"))
            QCoreApplication::instance()->installEventFilter(new ForegroundClaim(QCoreApplication::instance()));
#endif
        QDir().mkpath(downloadRoot());
        connect(&m_server, &QTcpServer::newConnection, this, [this] {
            while (m_server.hasPendingConnections()) {
                QTcpSocket *socket = m_server.nextPendingConnection();
                connect(socket, &QTcpSocket::readyRead, socket,
                        [this, socket, buffer = QByteArray{}, replied = false]() mutable {
                    buffer += socket->readAll();
                    // This fixture speaks only HTTP. Close other protocols
                    // promptly so an HTTPS-only visit cannot stall the test.
                    if (!buffer.isEmpty() && (buffer[0] < 'A' || buffer[0] > 'Z')) {
                        socket->disconnectFromHost();
                        return;
                    }
                    if (replied || !buffer.contains("\r\n\r\n")) return;
                    const auto headerEnd = buffer.indexOf("\r\n\r\n");
                    int contentLength = 0;
                    for (const auto &line : buffer.left(headerEnd).split('\n'))
                        if (line.toLower().startsWith("content-length:"))
                            contentLength = line.mid(15).trimmed().toInt();
                    if (buffer.size() < headerEnd + 4 + contentLength) return;
                    replied = true;
                    const QByteArray requestBody = buffer.mid(headerEnd + 4, contentLength);
                    const QByteArray path = buffer.split(' ').value(1);
                    QByteArray body;
                    QByteArray mime("text/html");
                    if (path == "/service-unavailable" || path == "/empty-unavailable") {
                        if (path == "/service-unavailable")
                            body = "<title>Maintenance</title><p>We are updating the site.</p><a href='/news'>Visit the news page</a>";
                        socket->write("HTTP/1.1 503 Service Unavailable\r\nCache-Control: no-store\r\n"
                            "Content-Type: text/html\r\nContent-Length: " + QByteArray::number(body.size())
                            + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path.startsWith("/plain-counter")) ++m_routeHits[path];
                    if (path.startsWith("/plain-counter-rule-")) {
                        const bool name = buffer.left(headerEnd).toLower().contains("\r\nhost: localhost:");
                        ++m_routeHits[path + (name ? "/name" : "/ip")];
                    }
                    if (path == "/site-languages") {
                        QByteArray accepted;
                        for (const auto &line : buffer.left(headerEnd).split('\n'))
                            if (line.toLower().startsWith("accept-language:"))
                                accepted = line.mid(16).trimmed().toLower();
                        const bool first = accepted.startsWith("te-in");
                        socket->write(QByteArray("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n"
                                                 "Connection: close\r\n\r\n<title>")
                                      + (first ? "preferred" : "default") + "</title>");
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/cookie-frame") {
                        // Post only the outcome of this fixture's own writes.
                        body = R"HTML(<!doctype html><title>Embedded storage</title>
<script>
let cookie = false, storage = false;
try {
    document.cookie = 'embedded_test=ok; Path=/; Secure; SameSite=None';
    cookie = document.cookie.includes('embedded_test=ok');
} catch {}
try {
    localStorage.setItem('embedded_test', 'ok');
    storage = localStorage.getItem('embedded_test') === 'ok';
} catch {}
parent.postMessage([cookie, storage].join(','), '*');
</script>)HTML";
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\n"
                            "Connection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/cookie-source") {
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n"
                                      "Set-Cookie: session_test=on; Path=/; HttpOnly; SameSite=Lax\r\n"
                                      "Connection: close\r\n\r\n<title>Cookie source</title>");
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/cookie-check") {
                        const bool retained = buffer.left(headerEnd).contains("session_test=on");
                        socket->write(QByteArray("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n"
                                                 "Connection: close\r\n\r\n<title>")
                                      + (retained ? "present" : "absent") + "</title>");
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path.startsWith("/reopen-redirect") && ++m_routeHits[path] > 1) {
                        socket->write("HTTP/1.1 302 Found\r\nLocation: /hosting\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/rules-to-localhost" || path == "/rules-to-ip") {
                        const QByteArray host = path.endsWith("-ip") ? "127.0.0.1" : "localhost";
                        socket->write("HTTP/1.1 302 Found\r\nLocation: http://" + host + ":"
                            + QByteArray::number(m_server.serverPort())
                            + "/site-rules\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/redirect") {
                        socket->write("HTTP/1.1 302 Found\r\nLocation: /b\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                        socket->disconnectFromHost();
                        return;
                    }
                    // Set 5 service discovery: private loopback-only origins and dummy credentials.
                    if (path == "/services-login-post") {
                        const bool valid = requestBody.contains("username=reader")
                            && requestBody.contains("password=fixture-pass");
                        socket->write((valid ? QByteArray("HTTP/1.1 303 See Other\r\nLocation: /services-login\r\n"
                            "Set-Cookie: feria_fixture_auth=ok; Path=/; Max-Age=3600; HttpOnly; SameSite=Lax\r\n")
                            : QByteArray("HTTP/1.1 403 Forbidden\r\n"))
                            + "Content-Length: 0\r\nConnection: close\r\n\r\n");
                        qInfo().noquote() << "SERVICES_LOGIN_POST accepted=" << valid;
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/services-login") {
                        const bool signedIn = buffer.left(headerEnd).contains("feria_fixture_auth=ok");
                        body = signedIn ? QByteArray("<!doctype html><title>services:signed-in</title>"
                            "<p id='signed-in'>Session retained</p>")
                            : QByteArray("<!doctype html><title>services:sign-in</title>"
                            "<form id='login' method='post' action='/services-login-post' autocomplete='on'>"
                            "<input id='username' name='username' autocomplete='username'>"
                            "<input id='password' name='password' type='password' autocomplete='current-password'>"
                            "<button type='submit'>Fixture login</button></form>");
                        qInfo().noquote() << "SERVICES_LOGIN_PAGE signedIn=" << signedIn;
                    } else if (path.startsWith("/services-autofill")) {
                        body = "<!doctype html><title>services:form</title>"
                            "<form method='get' action='/services-autofill' autocomplete='on'>"
                            "<input id='topic' name='topic' type='text' autocomplete='on'>"
                            "<button type='submit'>Submit</button></form>";
                    } else if (path == "/plain-counter-rule-parent") {
                        const auto remote = "http://localhost:" + QByteArray::number(m_server.serverPort());
                        body = "<!doctype html><title>Embedded article</title>"
                            "<iframe src='" + remote + "/plain-counter-rule-frame'></iframe>";
                    } else if (path == "/site-rules" || path == "/plain-counter-rule-frame") {
                        const QByteArray other = buffer.left(headerEnd).toLower().contains("\r\nhost: localhost:")
                            ? "127.0.0.1" : "localhost";
                        const auto remote = "http://" + other + ":" + QByteArray::number(m_server.serverPort());
                        body = "<!doctype html><title>No script</title><script>document.title='Script ran'</script>"
                            "<script src='/plain-counter-rule-script'></script>"
                            "<body>Origin settings<img src='/plain-counter-rule-image'>"
                            "<img src='" + remote + "/plain-counter-rule-remote'>"
                            "<a style='position:fixed;left:60px;top:60px;width:140px;height:68px' "
                            "href='" + remote + "/site-rules'>Other site</a></body>";
                    } else if (path == "/plain-counter-rule-script") {
                        mime = "application/javascript";
                        body = "document.title+=' external'";
                    } else if (path == "/services-resource-page") {
                        body = "<!doctype html><title>services:pending</title>"
                            "<img id='resource' src='http://localhost:"
                            + QByteArray::number(m_server.serverPort())
                            + "/services-tracker-pixel' onload=\"document.title='services:loaded'\" "
                            "onerror=\"document.title='services:failed'\">";
                    } else if (path == "/services-tracker-pixel" || path == "/plain-counter-rule-image"
                               || path == "/plain-counter-rule-remote") {
                        if (path == "/services-tracker-pixel")
                            qInfo().noquote() << "SERVICES_RESOURCE_HIT host=localhost";
                        body = QByteArray::fromBase64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScL/nwAAAABJRU5ErkJggg==");
                        mime = "image/png";
                    } else if (path == "/services-media") {
                        body = R"HTML(<!doctype html><title>services:media</title>
<audio id="serviceAudio" loop src="/tone.wav" preload="auto"></audio>
<script>
window.serviceActions = {play:0,pause:0,seekto:0,nexttrack:0,previoustrack:0};
if (navigator.mediaSession && window.MediaMetadata) {
  navigator.mediaSession.metadata = new MediaMetadata({title:"Fixture song",artist:"Fixture artist",album:"Feria"});
  ["play","pause","seekto","nexttrack","previoustrack"].forEach(function(action) {
    try { navigator.mediaSession.setActionHandler(action,function(details) {
      window.serviceActions[action]++;
      var audio=document.getElementById("serviceAudio");
      if (action==="pause") audio.pause();
      if (action==="play") audio.play().catch(function(){});
      if (action==="seekto" && details.seekTime != null) audio.currentTime=details.seekTime;
    }); } catch (_) {}
  });
}
</script>)HTML";
                    }
                    // Service and site rule fixtures are terminal. Never let the
                    // later generic /a fallback replace their HTML or PNG.
                    if (path.startsWith("/services-") || path == "/site-rules"
                        || path.startsWith("/plain-counter-rule-")) {
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: " + mime
                            + (path.startsWith("/services-") ? "" : "\r\nCache-Control: no-store")
                            + "\r\nContent-Length: " + QByteArray::number(body.size())
                            + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/auth") {
                        // HTTP Basic challenge: the page exists only for reader:fixture-pass.
                        const bool authorized = buffer.left(headerEnd).contains(
                            "Authorization: Basic " + QByteArray("reader:fixture-pass").toBase64());
                        body = authorized ? "<!doctype html><title>Fixture /auth granted</title><p>Signed in.</p>"
                                          : "<!doctype html><title>Fixture /auth refused</title><p>Sign-in required.</p>";
                        socket->write((authorized ? QByteArray("HTTP/1.1 200 OK\r\n")
                                                  : QByteArray("HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"Fixture\"\r\n"))
                            + "Content-Type: text/html\r\nContent-Length: " + QByteArray::number(body.size())
                            + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/broken") {
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/reopen-slow" && ++m_routeHits[path] > 1) {
                        QTimer::singleShot(5000, socket, [socket] {
                            const QByteArray page("<title>Fixture /reopen-slow</title>");
                            socket->write("HTTP/1.1 200 OK\r\nContent-Length: " + QByteArray::number(page.size())
                                + "\r\nConnection: close\r\n\r\n" + page);
                            socket->disconnectFromHost();
                        });
                        return;
                    }
                    if (path == "/slow") {
                        QTimer::singleShot(5000, socket, [socket] {
                            socket->write("HTTP/1.1 200 OK\r\nContent-Length: 17\r\nConnection: close\r\n\r\n<title>ok</title>");
                            socket->disconnectFromHost();
                        });
                        return;
                    }
                    if (path == "/hosting") {
                        body = R"HTML(<!doctype html><title>Fixture /hosting</title>
<body style="background:#173044;color:white"><input id="edit" style="position:fixed;left:20px;top:20px;width:230px;height:40px">
<button id="guard" style="position:fixed;left:20px;top:80px;width:230px;height:40px" onclick="window.onbeforeunload=function(e){document.title='guard-fired';e.preventDefault();e.returnValue='guard';return 'guard'}">Protect unsaved changes</button>
<form method="post" action="/post" target="hosting-dialog" rel="opener"><input type="hidden" name="marker" value="original-post-body"><button id="dialog" style="position:fixed;left:20px;top:140px;width:230px;height:40px" onclick="window.open('', 'hosting-dialog', 'width=420,height=300,left=-9000,top=-9000')">POST dialog</button></form>
<audio id="audio" loop src="/tone.wav"></audio><div style="height:2400px"></div><script>window.sessionMarker=0</script></body>)HTML";
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: "
                            + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/post") {
                        body = "<title>POST result</title><script>window.postBody="
                            + QJsonDocument(QJsonArray{QString::fromUtf8(requestBody)}).toJson(QJsonDocument::Compact)
                            + "[0];window.openerMarker=opener?opener.sessionMarker:null;</script>";
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: "
                            + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/daily-document.pdf" || path == "/daily-attachment.pdf") {
                        body = FeriaFixtures::dailyDocument();
                        const QByteArray disposition = path == "/daily-attachment.pdf"
                            ? QByteArray("Content-Disposition: attachment; filename=daily-attachment.pdf\r\n")
                            : QByteArray{};
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/pdf\r\n"
                            + disposition + "Content-Length: " + QByteArray::number(body.size())
                            + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/matching-regular" || path == "/matching-private") {
                        // Keep both requests alive until the browser has accepted both
                        // targets. Different payloads detect clobbered or mixed files.
                        const QByteArray block(2048, path == "/matching-regular" ? 'R' : 'P');
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
                            "Content-Disposition: attachment; filename=matching.txt\r\n"
                            "Content-Length: 4096\r\nConnection: close\r\n\r\n" + block);
                        connect(this, &FeriaRuntimeFixture::releaseMatchingDownloads, socket, [socket, block] {
                            socket->write(block);
                            socket->disconnectFromHost();
                        }, Qt::SingleShotConnection);
                        return;
                    }
                    if (path == "/stream-download") {
                        // A measured, finite transfer. Stopping a private
                        // profile must disconnect long before all bytes arrive.
                        ++m_streamingDownloads;
                        connect(socket, &QTcpSocket::disconnected, this, [this] { --m_streamingDownloads; });
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
                            "Content-Disposition: attachment; filename=stream.txt\r\n"
                            "Content-Length: 2097152\r\nConnection: close\r\n\r\n");
                        auto *timer = new QTimer(socket);
                        connect(timer, &QTimer::timeout, socket, [socket, timer, sent = 0]() mutable {
                            socket->write(QByteArray(8192, 's'));
                            if (++sent == 256) {
                                timer->stop();
                                socket->disconnectFromHost();
                            }
                        });
                        timer->start(125);
                        return;
                    }
                    if (path == "/review-file" || path == "/review-file?other") {
                        body = "Plain text download review fixture\n";
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
                            "Content-Disposition: attachment; filename=review-notice.docm\r\nContent-Length: "
                            + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/download") {
                        body = "Colosseum browser download fixture\n";
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
                            "Content-Disposition: attachment; filename=browser-fixture.txt\r\nContent-Length: "
                            + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n");
                        QTimer::singleShot(1500, socket, [socket, body] {
                            socket->write(body);
                            socket->disconnectFromHost();
                        });
                        return;
                    }
                    if (path == "/daily-image.png") {
                        body = QByteArray::fromBase64(
                            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScL/nwAAAABJRU5ErkJggg==");
                        socket->write("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\n"
                            "Content-Length: " + QByteArray::number(body.size())
                            + "\r\nConnection: close\r\n\r\n" + body);
                        socket->disconnectFromHost();
                        return;
                    }
                    if (path == "/daily") {
                        body = R"HTML(<!doctype html><html><head><title>Fixture daily</title></head>
<body style="background:#173044;color:white;font:16px sans-serif">
<div id="blank" style="position:absolute;left:25px;top:18px;width:170px;height:30px">Blank space</div>
<a id="dailyLink" href="/b" style="position:absolute;left:25px;top:80px;width:180px;height:35px;color:white">Daily fixture link</a>
<img id="dailyImage" alt="Fixture image" width="90" height="70"
 style="position:absolute;left:25px;top:140px"
 src="/daily-image.png">
<textarea id="dailyEdit" spellcheck="true" style="position:absolute;left:25px;top:235px;width:300px;height:80px">spelingg wurd</textarea>
<p id="dailyText" style="position:absolute;left:25px;top:340px;width:450px;height:50px">Selected daily context menu sentence.</p>
<input id="dailyInput" style="position:absolute;left:25px;top:420px;width:300px;height:40px" value="plain input">
</body></html>)HTML";
                    } else if (path == "/window-daily") {
                        body = "<!doctype html><title>The daily</title><link rel='manifest' href='/mail/site.webmanifest'>"
                            "<main><h1>The daily</h1><p>Local site window</p></main>";
                    } else if (path == "/mail/site.webmanifest") {
                        // The lookup must remain public even after the reader sets a cookie.
                        mime = "application/manifest+json; charset=utf-8";
                        const auto headers = buffer.left(headerEnd).toLower();
                        body = headers.contains("\ncookie:") || headers.contains("\nreferer:") ? "{}" :
                            "{"
                            "\"name\":\"The daily\",\"start_url\":\"inbox\",\"scope\":\"./\",\"shortcuts\":["
                            "{\"name\":\"Compose\",\"url\":\"./compose?mode=plain\"},{\"name\":\"Outside\",\"url\":\"../elsewhere\"},"
                            "{\"name\":\"Other host\",\"url\":\"https://example.com/mail/\"},"
                            "{\"name\":\"Login\",\"url\":\"login\"},{\"name\":\"Secret\",\"url\":\"page#token=redacted\"},"
                            "{\"name\":\"No scheme\",\"url\":\"javascript:alert(1)\"},{\"name\":\"Duplicate\",\"url\":\"inbox\"},"
                            "{\"name\":\"\\u202eArchive\\u2066\",\"url\":\"archive%20box\"},{\"name\":\"No URL\"},false,null]"
                            "}";
                    } else if (path == "/mail/oversized") {
                        mime = "application/json";
                        body = QByteArray(66000, ' ') + R"({"start_url":"/huge"})";
                    } else if (path == "/mail/wrong-media") {
                        body = R"({"start_url":"/unsafe"})";
                    } else if (path == "/mail/broken") {
                        mime = "application/json";
                        body = "{\"shortcuts\":[";
                    } else if (path == "/storage-worker.js") {
                        mime = "application/javascript";
                        body = "self.addEventListener('install', e => e.waitUntil(self.skipWaiting()))";
                    } else if (path == "/focus-video" || path == "/focus-video-shadow"
                               || path == "/private-clip" || path == "/floating-navigation") {
                        body = FeriaFixtures::silentVideo();
                    } else if (path == "/browser-icon.png") {
                        mime = "image/png";
                        QBuffer output(&body);
                        output.open(QIODevice::WriteOnly);
                        QImage icon(32, 32, QImage::Format_RGB32);
                        icon.fill(QColor(36, 171, 113));
                        icon.save(&output, "PNG");
                    } else if (path == "/icon-doc") {
                        body = "<!doctype html><title>Page icon</title>"
                            "<link rel='icon' sizes='32x32' type='image/png' href='/browser-icon.png'><p>With a favicon</p>";
                    } else if (path == "/tone.wav" || path == "/evening-audio") {
                        const bool silent = path == "/evening-audio";
                        mime = "audio/wav";
                        QDataStream out(&body, QIODevice::WriteOnly);
                        out.setByteOrder(QDataStream::LittleEndian);
                        const int frames = 8000 * (silent ? 30 : 4);
                        out.writeRawData("RIFF", 4); out << quint32(36 + frames * 2);
                        out.writeRawData("WAVEfmt ", 8); out << quint32(16) << quint16(1) << quint16(1);
                        out << quint32(8000) << quint32(16000) << quint16(2) << quint16(16);
                        out.writeRawData("data", 4); out << quint32(frames * 2);
                        if (silent) {
                            // Muted autoplay can be suspended by Chromium when
                            // hidden. A silent, seekable WAV exercises background
                            // playback and seeking without producing any sound.
                            out.writeRawData(QByteArray(frames * 2, '\0').constData(), frames * 2);
                            mime = "text/html";
                            body = "<!doctype html><title>Fixture /evening-audio</title>"
                                "<audio id='audio' controls preload=auto loop src='data:audio/wav;base64,"
                                + body.toBase64() + "'></audio>";
                        } else {
                            for (int i = 0; i < frames; ++i)
                                out << qint16(1200 * std::sin(6.283185307179586 * 440 * i / 8000));
                        }
                    } else {
                        body = "<!doctype html><title>Fixture " + QString::fromUtf8(path).toHtmlEscaped().toUtf8() + "</title>"
                            "<body style='background:#173044;color:white'><h1>Retained page " + QString::fromUtf8(path).toHtmlEscaped().toUtf8()
                            + "</h1><a href='/b' style='position:fixed;left:20px;top:70px;width:180px;height:30px'>Next page</a><audio id='audio' style='position:fixed;left:220px;top:110px;width:300px;height:54px' loop controls src='/tone.wav'></audio>"
                              "<p>Comet in the reading room. Comet in the listening room. Comet in Feria.</p>"
                              "<p>Search this local fixture with the native browser Find controls.</p>"
                              "<button style='position:fixed;left:20px;top:200px;width:180px;height:40px' "
                              "onclick=\"window.open('/popup','_blank')\">Open popup tab</button>"
                              "<a href='/download' style='position:fixed;left:220px;top:200px;width:180px;height:40px'>Download fixture</a>"
                              "<div style='height:1400px'></div><p>Page bottom fixture.</p>"
                              "<form method='post' action='/post' target='_blank' rel='opener' "
                              "style='position:fixed;left:20px;top:260px'>"
                              "<input type='hidden' name='marker' value='original-post-body'><button style='width:180px;height:40px'>Post target</button></form>"
                              "<script>window.sessionMarker=0</script></body>";
                    }
                    socket->write("HTTP/1.1 200 OK\r\nContent-Type: " + mime + "\r\nContent-Length: "
                        + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
                    socket->disconnectFromHost();
                });
                connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            }
        });
        if (!m_server.listen(QHostAddress::LocalHost,
                quint16(qEnvironmentVariableIntValue("FERIA_FIXTURE_PORT"))))
            qFatal("Fixture listener failed");
    }
    void qmlEngineAvailable(QQmlEngine *engine) {
        m_sessions = new SessionStore(engine);
        m_account = new FeriaAccountStore(engine);
        m_policy = new FeriaBrowserPolicy(engine);
        engine->rootContext()->setContextProperty("Sessions", m_sessions);
        engine->rootContext()->setContextProperty("FeriaAccount", m_account);
        engine->rootContext()->setContextProperty("FeriaBrowserPolicy", m_policy);
        engine->rootContext()->setContextProperty("Fixture", this);
        engine->rootContext()->setContextProperty("TrackerFixtureEnabled", qEnvironmentVariableIntValue("FERIA_TRACKER_FIXTURE") == 1);
        engine->rootContext()->setContextProperty("TrackerFixtureHost", qEnvironmentVariable("FERIA_TRACKER_FIXTURE_HOST"));
        // Use Qt::DisplayRole and native model indexes, like the desktop
        // media dialog, without ever enumerating a person's open windows.
        auto *windows = new QStringListModel({QStringLiteral("Team whiteboard"),
                                              QStringLiteral("Slides <b>draft</b>")}, engine);
        auto *displays = new QStringListModel({QStringLiteral("Example display")}, engine);
        engine->rootContext()->setContextProperty("FixtureWindows", windows);
        engine->rootContext()->setContextProperty("FixtureDisplays", displays);
        engine->rootContext()->setContextProperty("FixtureUrl",
            QStringLiteral("http://127.0.0.1:%1").arg(m_server.serverPort()));
        switchProfile(QStringLiteral("initial"));
    }
signals:
    void releaseMatchingDownloads();
private:
    QTemporaryDir m_temp;
    std::unique_ptr<QTemporaryDir> m_editFolder;
    QTcpServer m_server;
    int m_streamingDownloads = 0;
    QHash<QByteArray, int> m_routeHits;
    SessionStore *m_sessions = nullptr;
    FeriaAccountStore *m_account = nullptr;
    FeriaBrowserPolicy *m_policy = nullptr;
    bool m_journeyFinished = false;
    bool m_journeyPassed = false;
};
int main(int argc, char **argv) {
#ifdef Q_OS_WIN
    SetUnhandledExceptionFilter(reportCrash);
#endif
    // Match native/main.cpp: select Basic before QGuiApplication is created.
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_STYLE")) qputenv("QT_QUICK_CONTROLS_STYLE", QByteArrayLiteral("Basic"));
    QtWebEngineQuick::initialize();
    qInfo().noquote() << "Runtime versions: Qt" << qVersion()
        << "WebEngine" << qWebEngineVersion()
        << "Chromium" << qWebEngineChromiumVersion()
        << "security-patch" << qWebEngineChromiumSecurityPatchVersion();
#ifdef Q_OS_WIN
    // Which engine binaries this run actually loaded: a result on the stock
    // kit says nothing about a codec-enabled deployment, and the reverse.
    for (const wchar_t *name : {L"Qt6Core.dll", L"Qt6Quick.dll", L"Qt6WebEngineQuick.dll", L"Qt6WebEngineCore.dll"}) {
        wchar_t path[MAX_PATH] = {};
        if (const HMODULE module = GetModuleHandleW(name); module && GetModuleFileNameW(module, path, MAX_PATH))
            qInfo().noquote() << "Runtime module:" << QString::fromWCharArray(path);
    }
    qInfo().noquote() << "Runtime helper:" << qEnvironmentVariable("QTWEBENGINEPROCESS_PATH", QStringLiteral("(default beside Qt6WebEngineCore)"));
#endif
    FeriaRuntimeFixture setup;
    if (argc == 3 && QString::fromLocal8Bit(argv[1]) == "--preview") {
        QGuiApplication app(argc, argv);
        setup.applicationAvailable();
        QQmlApplicationEngine engine;
        setup.qmlEngineAvailable(&engine);
        engine.load(QUrl::fromLocalFile(QFileInfo(QString::fromLocal8Bit(argv[2])).absoluteFilePath()));
        if (engine.rootObjects().isEmpty()) return 2;
        // Optional bounded visual evidence, using this window's actual render.
        const QString capture = qEnvironmentVariable("FERIA_PREVIEW_CAPTURE");
        if (!capture.isEmpty()) {
            auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
            if (!window) return 3;
            auto *poll = new QTimer(window);
            poll->setInterval(100);
            QObject::connect(poll, &QTimer::timeout, window, [window, poll, capture] {
                if (!window->property("previewReady").toBool()) return;
                poll->stop();
                QTimer::singleShot(200, window, [window, capture] {
                    QCoreApplication::exit(window->grabWindow().save(capture) ? 0 : 4);
                });
            });
            poll->start();
            QTimer::singleShot(20000, &app, [] { QCoreApplication::exit(5); });
        }
        return app.exec();
    }
    if (argc == 3 && QString::fromLocal8Bit(argv[1]) == "--journey") {
        QGuiApplication app(argc, argv);
        setup.applicationAvailable();
        // Observe the actual destruction order instead of trusting the code
        // that requests it: a profile must never go while a view remains.
        int profileBeforeView = 0;
        int profiles = 0;
        int verdict = 2;
        bool drained = false;
        {
            QQmlApplicationEngine engine;
            setup.qmlEngineAvailable(&engine);
            FeriaBrowserRuntime *runtime = setup.policy()->runtime();
            // Same hook as native/main.cpp: engines leave in order at exit.
            QObject::connect(&app, &QCoreApplication::aboutToQuit, runtime, &FeriaBrowserRuntime::shutdown);
            QObject::connect(runtime, &FeriaBrowserRuntime::profileCountChanged, &app, [&, runtime] {
                if (runtime->profileCount() < profiles && runtime->viewCount() > 0) ++profileBeforeView;
                profiles = runtime->profileCount();
            });
            engine.load(QUrl::fromLocalFile(QFileInfo(QString::fromLocal8Bit(argv[2])).absoluteFilePath()));
            if (engine.rootObjects().isEmpty()) return 2;
            QTimer::singleShot(120000, &app, [] {
                qCritical("FERIA_JOURNEY_RESULT FAIL deadline");
                QCoreApplication::exit(5);
            });
            verdict = app.exec();
            // exec() has flushed deferred deletions: every engine object the
            // adapter retired is gone now, before the QML engine is torn down.
            drained = runtime->viewCount() == 0 && runtime->profileCount() == 0;
            qInfo().noquote() << "FERIA_JOURNEY_EXIT views" << runtime->viewCount()
                << "profiles" << runtime->profileCount() << "profileBeforeView" << profileBeforeView;
        }
        // The QML engine is gone. Anything it still had to destroy went in
        // object-tree order, which this counter also saw.
        qInfo().noquote() << "FERIA_JOURNEY_TEARDOWN profileBeforeView" << profileBeforeView;
        if (verdict != 0) return verdict;
        if (!setup.journeyPassed()) return 6;
        return drained && profileBeforeView == 0 ? 0 : 3;
    }
    return quick_test_main_with_setup(argc, argv, "feria_foundation", nullptr, &setup);
}
#include "feria_foundation_runtime.moc"
