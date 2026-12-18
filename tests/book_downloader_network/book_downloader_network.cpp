#include "BookDownloader.h"
#define MINIZ_NO_ZLIB_COMPATIBLE_NAMES
#include "../../native/third_party/miniz/miniz.h"
#include <QtTest>
#include <QTcpServer>
#include <QTcpSocket>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkProxy>
#include <QUrlQuery>
#include <QStandardPaths>
#include <QDir>
#include <functional>

static const QByteArray packageXml = R"(<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">urn:test:book</dc:identifier><dc:title>Test</dc:title><dc:language>en</dc:language></metadata><manifest><item id="chapter" href="chapters/Chapter%201.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="chapter"/></spine></package>)";
static QByteArray epub(char edition, const QByteArray& package = packageXml, bool withChapter = true,
                       int padding = 0)
{
    mz_zip_archive zip{};
    if (!mz_zip_writer_init_heap(&zip, 0, 0))
        qFatal("Could not create test EPUB");
    auto add = [&](const char* name, const QByteArray& content) {
        if (!mz_zip_writer_add_mem(&zip, name, content.constData(), size_t(content.size()), 0))
            qFatal("Could not add test EPUB entry");
    };
    add("mimetype", "application/epub+zip");
    add("META-INF/container.xml", R"(<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>)");
    add("OEBPS/book.opf", package);
    if (padding) add("OEBPS/illustration.bin", QByteArray(padding, edition));
    if (withChapter)
        add("OEBPS/chapters/Chapter 1.xhtml", QByteArray("<html xmlns='http://www.w3.org/1999/xhtml'><head><title>Test</title></head><body>") + edition + "</body></html>");
    void *data = nullptr;
    size_t size = 0;
    if (!mz_zip_writer_finalize_heap_archive(&zip, &data, &size))
        qFatal("Could not finalize test EPUB");
    const QByteArray bytes(static_cast<const char*>(data), qsizetype(size));
    mz_free(data);
    mz_zip_writer_end(&zip);
    return bytes;
}
static QString digest(const QByteArray& bytes)
{
    return QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Md5).toHex());
}
static const QByteArray bookA = epub('a'), bookB = epub('b'), bookC = epub('c');
static const QString A = digest(bookA), B = digest(bookB), C = digest(bookC);
class Fixture : public QTcpServer {
public:
    std::function<void(QTcpSocket*, const QUrl&)> handle;
    QList<QUrl> requests;
    Fixture() {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this] {
            while (hasPendingConnections()) {
                auto s = nextPendingConnection();
                connect(s, &QTcpSocket::disconnected, s, &QObject::deleteLater);
                connect(s, &QTcpSocket::readyRead, this, [this,s] {
                    QByteArray data = s->property("request").toByteArray() + s->readAll();
                    s->setProperty("request", data);
                    if (!data.contains("\r\n\r\n") || s->property("handled").toBool()) return;
                    s->setProperty("handled", true);
                    QUrl url = QUrl::fromEncoded(data.split(' ').value(1));
                    requests.append(url);
                    handle(s, url);
                });
            }
        });
    }
    static void send(QTcpSocket* s, const QByteArray& body, int status=200,
                     const QByteArray& type="application/epub+zip", const QByteArray& filename={}) {
        QByteArray headers = "HTTP/1.1 " + QByteArray::number(status) + " Fixture\r\nContent-Type: " + type;
        if (!filename.isEmpty())
            headers += "\r\nContent-Disposition: attachment; filename=\"" + filename + '"';
        s->write(headers + "\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
        s->disconnectFromHost();
    }
    static QByteArray links(const QString& md5, bool two=false) {
        QByteArray out = "<a href=\"get.php?md5=" + md5.toUtf8() + "&key=secret-one\">first</a>";
        if (two) out += "<a href=\"get.php?md5=" + md5.toUtf8() + "&key=secret-two\">second</a>";
        return out;
    }
};
class LocalNam : public QNetworkAccessManager {
public:
    quint16 port;
    QList<qint64> timeouts;
    explicit LocalNam(quint16 p) : port(p) { setProxy(QNetworkProxy::NoProxy); setTransferTimeout(250); }
protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& original, QIODevice* data) override {
        timeouts.append(original.transferTimeoutAsDuration().count());
        QNetworkRequest req(original);
        QUrl url(original.url()); url.setScheme("http"); url.setHost("127.0.0.1"); url.setPort(port);
        req.setUrl(url);
        return QNetworkAccessManager::createRequest(op, req, data);
    }
};
// Stands in for LibGen's Tankorent site file: two addresses, the waiting page
// by file id, and its get.php links. LocalNam sends every host to the fixture,
// so the address is told apart by the `mirror` query value.
static void useTestSiteFile()
{
    BookDownloader::setSource({
        [](const QString& md5) {
            return QList<QUrl>{QUrl("https://libgen.test/ads.php?md5=" + md5 + "&mirror=1"),
                               QUrl("https://libgen2.test/ads.php?md5=" + md5 + "&mirror=2")};
        },
        [](const QByteArray& html, const QUrl& page) {
            QStringList urls;
            static const QRegularExpression link(QStringLiteral("href=\"(get\\.php\\?[^\"]+)\""));
            auto it = link.globalMatch(QString::fromUtf8(html));
            while (it.hasNext())
                urls.append(page.resolved(QUrl(it.next().captured(1).replace("&amp;", "&"))).toString());
            return urls;
        }});
}
class NetworkTest : public QObject {
    Q_OBJECT
private:
    void clearOwnData() {
        const QString path = QDir::cleanPath(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation));
        const QString expectedSuffix = "/qttest/ColosseumNetworkTests/" + QCoreApplication::applicationName();
        QVERIFY(!path.isEmpty());
        QVERIFY(path.endsWith(expectedSuffix));
        QVERIFY(QCoreApplication::applicationName().startsWith("book-transport-"));
        if (QDir(path).exists()) QVERIFY(QDir(path).removeRecursively());
    }
private slots:
    void initTestCase() { useTestSiteFile(); }
    void init() { clearOwnData(); }
    void downAddressFallsThrough() {
        Fixture server;
        LocalNam nam(server.serverPort());
        BookDownloader books(&nam);
        QSignalSpy done(&books, &BookDownloader::finished);
        const auto book = epub('m');
        const auto md5 = digest(book);
        QStringList asked;
        server.handle = [&](QTcpSocket* socket, const QUrl& url) {
            if (url.path() == "/ads.php") {
                const auto mirror = QUrlQuery(url).queryItemValue("mirror");
                asked.append(mirror);
                if (mirror == "1") { Fixture::send(socket, "down", 503, "text/html"); return; }
                Fixture::send(socket, Fixture::links(md5));
                return;
            }
            Fixture::send(socket, book);
        };
        books.downloadBook(md5, "m.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(), 1, 8000);
        QCOMPARE(asked, QStringList({"1", "2"}));
    }
    void noSiteFileFailsClearly() {
        BookDownloader::setSource({});
        Fixture server;
        LocalNam nam(server.serverPort());
        BookDownloader books(&nam);
        QSignalSpy failed(&books, &BookDownloader::failed);
        books.downloadBook(QString(32, 'a'), "none.epub");
        QTRY_COMPARE_WITH_TIMEOUT(failed.size(), 1, 3000);
        QVERIFY(failed.first().at(1).toString().contains("Tankorent"));
        QVERIFY(server.requests.isEmpty());
        useTestSiteFile();
    }
    void cleanup() { clearOwnData(); }
    void parallelBook() {
        Fixture server;
        LocalNam nam(server.serverPort());
        nam.setTransferTimeout(8000);
        BookDownloader books(&nam);
        QSignalSpy done(&books, &BookDownloader::finished);
        const auto bytes = epub('x', packageXml, true, 13 * 1024 * 1024);
        const auto md5 = digest(bytes);
        const auto n = QByteArray::number(bytes.size());
        int attempts = 0;
        server.handle = [&](QTcpSocket *socket, const QUrl &url) {
            if (url.path() == "/ads.php") { Fixture::send(socket, Fixture::links(md5)); return; }
            if (++attempts == 1) {
                socket->write("HTTP/1.1 200 OK\r\nETag: \"edition\"\r\nAccept-Ranges: bytes\r\nContent-Length: "
                              + n + "\r\n\r\n" + bytes.left(8192));
                return;
            }
            const auto request = socket->property("request").toByteArray().toLower();
            QVERIFY(request.contains("if-range: \"edition\""));
            auto match = QRegularExpression("range: bytes=([0-9]+)-([0-9]+)").match(QString::fromLatin1(request));
            QVERIFY(match.hasMatch());
            const auto start = match.captured(1).toInt();
            const auto end = match.captured(2).toInt();
            socket->write("HTTP/1.1 206 Partial Content\r\nETag: \"edition\"\r\nContent-Range: bytes "
                + QByteArray::number(start) + "-" + QByteArray::number(end) + "/" + n
                + "\r\nContent-Length: " + QByteArray::number(end-start+1) + "\r\n\r\n" + bytes.mid(start,end-start+1));
            socket->disconnectFromHost();
        };
        books.downloadBook(md5, "parallel.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(), 1, 12000);
        QCOMPARE(attempts, 5);
        QFile file(books.localBook(md5));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QVERIFY(file.readAll() == bytes);
    }
    void interruptedBook_data() {
        QTest::addColumn<bool>("honorRange");
        QTest::newRow("continue-digest") << true;
        QTest::newRow("restart-digest") << false;
    }
    void interruptedBook() {
        QFETCH(bool, honorRange);
        Fixture server;
        LocalNam nam(server.serverPort());
        BookDownloader books(&nam);
        QSignalSpy done(&books,&BookDownloader::finished);
        int attempts = 0;
        const auto n = QByteArray::number(bookA.size());
        server.handle = [&](QTcpSocket* socket, const QUrl& url) {
            if (url.path() == "/ads.php") { Fixture::send(socket,Fixture::links(A)); return; }
            if (++attempts == 1) {
                socket->write("HTTP/1.1 200 OK\r\nETag: \"edition\"\r\nConnection: close\r\nContent-Length: "
                              + n + "\r\n\r\n" + bookA.left(100));
            } else {
                const auto req = socket->property("request").toByteArray().toLower();
                QVERIFY(req.contains("range: bytes=100-"));
                QVERIFY(req.contains("if-range: \"edition\""));
                if (!honorRange) { Fixture::send(socket, bookA); return; }
                socket->write("HTTP/1.1 206 Partial Content\r\nETag: \"edition\"\r\nContent-Range: bytes 100-"
                              + QByteArray::number(bookA.size()-1) + "/" + n + "\r\nContent-Length: "
                              + QByteArray::number(bookA.size()-100) + "\r\n\r\n" + bookA.mid(100));
            }
            socket->disconnectFromHost();
        };
        books.downloadBook(A, "a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(), 1, 8000);
        QCOMPARE(attempts, 2);
        QFile file(books.localBook(A));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), bookA);
    }
    void queuedLinksAreResolvedOnlyWhenTransferSlotIsFree() {
        Fixture server; LocalNam nam(server.serverPort()); nam.setTransferTimeout(3000); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished);
        QPointer<QTcpSocket> heldA;
        int bResolves=0; qint64 bKeyIssuedAt=-1; QElapsedTimer clock; clock.start();
        QStringList bStates;
        connect(&books,&BookDownloader::resolving,&books,[&](const QString& md5) {
            if(md5!=B) return;
            const QString state=books.statusOf(B).value("state").toString();
            bStates.append(state);
            bool found=false;
            for(const QVariant& value:books.activeBookJobs()) {
                const auto job=value.toMap();
                if(job.value("id").toString()==B) { found=true; QCOMPARE(job.value("state").toString(),state); }
            }
            QVERIFY(found);
        });
        server.handle=[&](QTcpSocket* socket,const QUrl& url) {
            const QString md5=QUrlQuery(url).queryItemValue("md5");
            if(url.path()=="/ads.php") {
                if(md5==B) { ++bResolves; bKeyIssuedAt=clock.elapsed(); }
                Fixture::send(socket,Fixture::links(md5));
            } else if(md5==A) heldA=socket;
            else if(clock.elapsed()-bKeyIssuedAt>300) Fixture::send(socket,"<html>expired</html>",200,"text/html");
            else Fixture::send(socket,bookB);
        };
        books.downloadBook(A,"a.epub");
        QTRY_VERIFY_WITH_TIMEOUT(heldA,1000);
        books.downloadBook(B,"b.epub"); QTest::qWait(600);
        const QString waitingState=books.statusOf(B).value("state").toString();
        const int earlyResolves=bResolves;
        QVERIFY(heldA); Fixture::send(heldA,bookA);
        QTRY_VERIFY_WITH_TIMEOUT(done.size()+failed.size()>=2,2000);
        QCOMPARE(earlyResolves,0); QCOMPARE(waitingState,"queued");
        QCOMPARE(bResolves,1); QCOMPARE(failed.size(),0); QCOMPARE(done.size(),2);
        QCOMPARE(done[0][0].toString(),A); QCOMPARE(done[1][0].toString(),B);
        QCOMPARE(bStates,QStringList({"queued","resolving","downloading"}));
    }
    void cancellingQueuedBookNeverResolvesIt() {
        Fixture server; LocalNam nam(server.serverPort()); nam.setTransferTimeout(3000); BookDownloader books(&nam);
        QSignalSpy done(&books,&BookDownloader::finished), removed(&books,&BookDownloader::removed), failed(&books,&BookDownloader::failed);
        QPointer<QTcpSocket> heldA; int bRequests=0;
        server.handle=[&](QTcpSocket* socket,const QUrl& url) {
            const QString md5=QUrlQuery(url).queryItemValue("md5");
            if(md5==B) ++bRequests;
            if(url.path()=="/ads.php") Fixture::send(socket,Fixture::links(md5));
            else if(md5==A) heldA=socket;
            else Fixture::send(socket,bookB);
        };
        books.downloadBook(A,"a.epub"); QTRY_VERIFY_WITH_TIMEOUT(heldA,1000);
        books.downloadBook(B,"b.epub"); QTest::qWait(150); books.cancelDownload(B);
        QCOMPARE(books.statusOf(B).value("state").toString(),"none");
        QVERIFY(heldA); Fixture::send(heldA,bookA);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000); QTest::qWait(150);
        QCOMPARE(bRequests,0); QCOMPARE(removed.size(),1); QCOMPARE(failed.size(),0);
    }
    void resolverFailureAdvancesQueue_data() {
        QTest::addColumn<int>("failureMode");
        QTest::newRow("http-error") << 0;
        QTest::newRow("no-links") << 1;
        QTest::newRow("cancelled") << 2;
    }
    void resolverFailureAdvancesQueue() {
        QFETCH(int,failureMode);
        Fixture server; LocalNam nam(server.serverPort()); nam.setTransferTimeout(3000); BookDownloader books(&nam);
        QSignalSpy done(&books,&BookDownloader::finished), failed(&books,&BookDownloader::failed), removed(&books,&BookDownloader::removed);
        QPointer<QTcpSocket> heldResolver; QStringList resolves;
        server.handle=[&](QTcpSocket* socket,const QUrl& url) {
            const QString md5=QUrlQuery(url).queryItemValue("md5");
            const bool secondAddress=QUrlQuery(url).queryItemValue("mirror")=="2";
            if(url.path()=="/ads.php") {
                resolves.append(md5);
                // A's other LibGen address fails the same way as the first.
                if(md5==A && secondAddress) {
                    if(failureMode==0) Fixture::send(socket,"error",503);
                    else Fixture::send(socket,"no links",200,"text/html");
                } else if(md5==A) heldResolver=socket;
                else Fixture::send(socket,Fixture::links(md5));
            }
            else Fixture::send(socket,(md5 == B ? bookB : bookC));
        };
        // A terminal handler adds C while B is already queued. B must retain priority.
        auto addC=[&](const QString& md5) { if(md5==A) books.downloadBook(C,"c.epub"); };
        connect(&books,&BookDownloader::failed,&books,[&](const QString& md5,const QString&) { addC(md5); });
        connect(&books,&BookDownloader::removed,&books,addC);
        books.downloadBook(A,"a.epub"); QTRY_VERIFY_WITH_TIMEOUT(heldResolver,1000);
        books.downloadBook(B,"b.epub"); QTest::qWait(100);
        const QStringList requestsBeforeRelease=resolves;
        if(failureMode==0) Fixture::send(heldResolver,"error",503);
        else if(failureMode==1) Fixture::send(heldResolver,"no links",200,"text/html");
        else books.cancelDownload(A);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,2000);
        QCOMPARE(requestsBeforeRelease,QStringList({A}));
        // A failing LibGen address is followed by the next one before A fails.
        QCOMPARE(resolves,failureMode==2 ? QStringList({A,B,C}) : QStringList({A,A,B,C}));
        QCOMPARE(done[0][0].toString(),B); QCOMPARE(done[1][0].toString(),C);
        QCOMPARE(failed.size(),failureMode==2 ? 0 : 1); QCOMPARE(removed.size(),failureMode==2 ? 1 : 0);
        QCOMPARE(books.statusOf(A).value("state").toString(),"none");
    }
    void successHandlerCannotJumpAheadOfQueuedBook() {
        Fixture server; LocalNam nam(server.serverPort()); nam.setTransferTimeout(3000); BookDownloader books(&nam);
        QSignalSpy done(&books,&BookDownloader::finished); QPointer<QTcpSocket> heldA; QStringList resolves;
        server.handle=[&](QTcpSocket* socket,const QUrl& url) {
            const QString md5=QUrlQuery(url).queryItemValue("md5");
            if(url.path()=="/ads.php") { resolves.append(md5); Fixture::send(socket,Fixture::links(md5)); }
            else if(md5==A) heldA=socket;
            else Fixture::send(socket,(md5 == B ? bookB : bookC));
        };
        connect(&books,&BookDownloader::finished,&books,[&](const QString& md5,const QString&) { if(md5==A) books.downloadBook(C,"c.epub"); });
        books.downloadBook(A,"a.epub"); QTRY_VERIFY_WITH_TIMEOUT(heldA,1000);
        books.downloadBook(B,"b.epub"); QTest::qWait(100); Fixture::send(heldA,bookA);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,2000);
        QCOMPARE(resolves,QStringList({A,B,C}));
        QCOMPARE(done[0][0].toString(),A); QCOMPARE(done[1][0].toString(),B); QCOMPARE(done[2][0].toString(),C);
    }
    void networkManagerMayBeDestroyedFirst() {
        Fixture server;
        auto* nam = new LocalNam(server.serverPort());
        auto* books = new BookDownloader(nam);
        server.handle=[](QTcpSocket*,const QUrl&) {};
        books->downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(server.requests.size(),1,1000);
        delete nam;
        // Assert before invoking Books' destructor: a stale raw reply would crash there.
        // On the red baseline QFAIL intentionally leaves this isolated Books object alive.
        QVERIFY2(books->statusOf(A).value("state").toString()=="none", "Destroyed NAM left a dangling resolver entry");
        delete books;
    }
    void downloaderMayBeDestroyedFirst() {
        Fixture server; LocalNam nam(server.serverPort());
        auto* books = new BookDownloader(&nam);
        server.handle=[](QTcpSocket*,const QUrl&) {};
        books->downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(server.requests.size(),1,1000);
        QSignalSpy failed(books,&BookDownloader::failed), done(books,&BookDownloader::finished);
        delete books;
        QTest::qWait(600);
        QCOMPARE(failed.size(),0); QCOMPARE(done.size(),0);
    }
    void normalSuccessUsesDefaultDeadline() {
        Fixture server; LocalNam nam(server.serverPort()); nam.setTransferTimeout(0); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished);
        server.handle=[](QTcpSocket* s,const QUrl& u) {
            if(u.path()=="/ads.php") Fixture::send(s,Fixture::links(A));
            else Fixture::send(s,bookA);
        };
        books.downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
        // Payload deadlines are enforced by DownloadReply so a deliberate
        // pause cannot be mistaken for an idle network connection.
        QCOMPARE(nam.timeouts,QList<qint64>({30000,0}));
        QCOMPARE(books.statusOf(A).value("state").toString(),"done");
        QFile file(books.localBook(A)); QVERIFY(file.open(QIODevice::ReadOnly)); QCOMPARE(file.readAll(),bookA);
        QCOMPARE(failed.size(),0);
    }
    void distinctEditionsDoNotSharePaths_data() {
        QTest::addColumn<QString>("suggestedName");
        QTest::addColumn<QByteArray>("headerName");
        QTest::addColumn<bool>("originalMissing");
        QTest::newRow("same suggested name") << QStringLiteral("shared.epub") << QByteArray() << false;
        QTest::newRow("case variant from header") << QStringLiteral("different.epub") << QByteArray("SHARED.epub") << false;
        QTest::newRow("indexed original missing") << QStringLiteral("shared.epub") << QByteArray() << true;
    }
    void distinctEditionsDoNotSharePaths() {
        QFETCH(QString, suggestedName);
        QFETCH(QByteArray, headerName);
        QFETCH(bool, originalMissing);
        Fixture server;
        LocalNam nam(server.serverPort());
        BookDownloader books(&nam);
        QSignalSpy done(&books, &BookDownloader::finished);
        QSignalSpy failed(&books, &BookDownloader::failed);
        server.handle = [&](QTcpSocket* socket, const QUrl& url) {
            const QString id = QUrlQuery(url).queryItemValue(QStringLiteral("md5"));
            if (url.path() == QStringLiteral("/ads.php"))
                Fixture::send(socket, Fixture::links(id));
            else if (id == A)
                Fixture::send(socket, bookA);
            else
                Fixture::send(socket, bookB, 200, "application/epub+zip", headerName);
        };

        books.downloadBook(A, QStringLiteral("shared.epub"));
        QTRY_COMPARE_WITH_TIMEOUT(done.size(), 1, 2000);
        const QString oldPath = books.localBook(A);
        QVERIFY(!oldPath.isEmpty());
        if (originalMissing)
            QVERIFY(QFile::remove(oldPath));

        books.downloadBook(B, suggestedName);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(), 2, 2000);
        QCOMPARE(failed.size(), 0);

        BookDownloader reopened(&nam);
        const QString secondPath = reopened.localBook(B);
        QVERIFY(!secondPath.isEmpty());
        QVERIFY(secondPath.compare(oldPath, Qt::CaseInsensitive) != 0);
        QFile second(secondPath);
        QVERIFY(second.open(QIODevice::ReadOnly));
        QCOMPARE(second.readAll(), bookB);
        if (originalMissing) {
            QVERIFY(reopened.localBook(A).isEmpty());
        } else {
            QCOMPARE(reopened.localBook(A), oldPath);
            QFile original(oldPath);
            QVERIFY(original.open(QIODevice::ReadOnly));
            QCOMPARE(original.readAll(), bookA);
        }
    }
    void rejectsInvalidPayload_data() {
        QTest::addColumn<QByteArray>("body");
        QTest::addColumn<QString>("requestedId");
        QTest::addColumn<QByteArray>("mime");
        const QByteArray truncated = bookA.chopped(22);
        const QByteArray padded = QByteArray(8192, ' ') + "<html>provider error</html>";
        QTest::newRow("truncated EPUB with matching digest") << truncated << digest(truncated) << QByteArray("application/octet-stream");
        QTest::newRow("HTML hidden beyond prefix") << padded << digest(padded) << QByteArray("application/octet-stream");
        QTest::newRow("HTML MIME") << bookA << A << QByteArray("text/html");
        QTest::newRow("valid EPUB wrong digest") << bookB << A << QByteArray("application/epub+zip");
        const QByteArray emptyPackage = epub('a', "<package/>");
        const QByteArray missingChapter = epub('a', packageXml, false);
        QByteArray twoChapters = packageXml;
        twoChapters.replace("</manifest>", R"(<item id="missing" href="missing.xhtml" media-type="application/xhtml+xml"/></manifest>)");
        twoChapters.replace("</spine>", R"(<itemref idref="missing"/></spine>)");
        const QByteArray missingSecondChapter = epub('a', twoChapters);
        QByteArray corruptChapter = bookA;
        const qsizetype section = corruptChapter.indexOf("<body>a</body>");
        QVERIFY(section >= 0);
        corruptChapter[section + 6] = 'z';
        QTest::newRow("empty package") << emptyPackage << digest(emptyPackage) << QByteArray("application/epub+zip");
        QTest::newRow("missing spine member") << missingChapter << digest(missingChapter) << QByteArray("application/epub+zip");
        QTest::newRow("missing second spine member") << missingSecondChapter << digest(missingSecondChapter) << QByteArray("application/epub+zip");
        QTest::newRow("spine member CRC mismatch") << corruptChapter << digest(corruptChapter) << QByteArray("application/epub+zip");
    }
    void rejectsInvalidPayload() {
        QFETCH(QByteArray, body);
        QFETCH(QString, requestedId);
        QFETCH(QByteArray, mime);
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books, &BookDownloader::failed), done(&books, &BookDownloader::finished);
        server.handle = [&](QTcpSocket *socket, const QUrl& url) {
            if (url.path() == "/ads.php") Fixture::send(socket, Fixture::links(requestedId));
            else Fixture::send(socket, body, 200, mime);
        };
        books.downloadBook(requestedId, "invalid.epub");
        QTRY_COMPARE_WITH_TIMEOUT(failed.size(), 1, 2000);
        QCOMPARE(done.size(), 0);
        QVERIFY(books.downloadedBooks().isEmpty());
        QVERIFY(books.localBook(requestedId).isEmpty());
        const QDir dir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/books");
        QVERIFY(dir.entryList(QDir::Files | QDir::Hidden).isEmpty());
    }
    void splitHtmlFallsThroughToNextMirror() {
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books, &BookDownloader::failed), done(&books, &BookDownloader::finished);
        server.handle = [&](QTcpSocket* socket, const QUrl& url) {
            if (url.path() == "/ads.php") {
                Fixture::send(socket, Fixture::links(A, true));
            } else if (QUrlQuery(url).queryItemValue("key") == "secret-one") {
                socket->write("HTTP/1.1 200 OK\r\nContent-Length: 14\r\nContent-Type: application/octet-stream\r\nConnection: close\r\n\r\n<ht");
                QTimer::singleShot(30, socket, [socket] {
                    socket->write("ml>x</html>");
                    socket->disconnectFromHost();
                });
            } else {
                Fixture::send(socket, bookA);
            }
        };
        books.downloadBook(A, "valid.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(), 1, 2000);
        QCOMPARE(failed.size(), 0);
        QCOMPARE(server.requests.size(), 3);
        QFile file(books.localBook(A));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), bookA);
    }
    void resolverAbsoluteDeadline() {
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books, &BookDownloader::failed), done(&books, &BookDownloader::finished);
        server.handle = [&](QTcpSocket* s, const QUrl& url) {
            QString md5=QUrlQuery(url).queryItemValue("md5");
            if (md5 == A) {
                s->write("HTTP/1.1 200 OK\r\nContent-Length: 99999\r\n\r\n");
                auto timer = new QTimer(s); timer->setInterval(40);
                connect(timer,&QTimer::timeout,s,[s] { s->write(" "); }); timer->start();
            } else if(url.path()=="/ads.php") Fixture::send(s, Fixture::links(md5));
            else Fixture::send(s,bookB);
        };
        books.downloadBook(A,"a.epub"); books.downloadBook(B,"b.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,2000);
        QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,2000);
        QCOMPARE(failed[0][0].toString(),A);
        QVERIFY(failed[0][1].toString().contains("timed out",Qt::CaseInsensitive));
        QCOMPARE(books.statusOf(A).value("state").toString(),"none");
    }
    void retryExhaustionAndFailover() {
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished);
        int first=0,second=0;
        QElapsedTimer elapsed; elapsed.start(); QList<qint64> firstTimes;
        server.handle=[&](QTcpSocket* s,const QUrl& u) {
            if(u.path()=="/ads.php") Fixture::send(s,Fixture::links(A,true));
            else if(QUrlQuery(u).queryItemValue("key")=="secret-one") { ++first; firstTimes.append(elapsed.elapsed()); Fixture::send(s,"error",503); }
            else { ++second; Fixture::send(s,bookA); }
        };
        books.downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,11000);
        QCOMPARE(first,3); QCOMPARE(second,1); QCOMPARE(failed.size(),0);
        QVERIFY(firstTimes[1]-firstTimes[0] >= 1800);
        QVERIFY(firstTimes[2]-firstTimes[1] >= 3600);
        QFile file(books.localBook(A)); QVERIFY(file.open(QIODevice::ReadOnly)); QCOMPARE(file.readAll(),bookA);
    }
    void downloadTimeoutAdvancesQueue() {
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished);
        int attempts=0;
        server.handle=[&](QTcpSocket* s,const QUrl& u) {
            QString md5=QUrlQuery(u).queryItemValue("md5");
            if(u.path()=="/ads.php") Fixture::send(s,Fixture::links(md5));
            else if(md5==A) { ++attempts; } // accepted request, never sends a response
            else Fixture::send(s,bookB);
        };
        books.downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(attempts,1,1000);
        books.downloadBook(B,"b.epub");
        QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,12000);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,2000);
        QCOMPARE(attempts,3); QCOMPARE(done[0][0].toString(),B);
        QVERIFY(failed[0][1].toString().contains("timed out",Qt::CaseInsensitive));
    }
    void cancelResolverHasNoLateTerminalEvent() {
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished), removed(&books,&BookDownloader::removed);
        server.handle=[](QTcpSocket*,const QUrl&) {};
        books.downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(server.requests.size(),1,1000);
        books.cancelDownload(A);
        QTest::qWait(600);
        QCOMPARE(removed.size(),1); QCOMPARE(failed.size(),0); QCOMPARE(done.size(),0);
        QCOMPARE(books.statusOf(A).value("state").toString(),"none");
    }
    void failureHandlerCanRestartSameBook() {
        Fixture server; LocalNam nam(server.serverPort()); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished);
        int resolves=0;
        server.handle=[&](QTcpSocket* s,const QUrl& u) {
            if(u.path()=="/ads.php") { ++resolves; Fixture::send(s,Fixture::links(A)); }
            else if(resolves==1) Fixture::send(s,"<html>expired</html>",200,"text/html");
            else Fixture::send(s,bookA);
        };
        connect(&books,&BookDownloader::failed,&books,[&](const QString& md5,const QString&) { books.downloadBook(md5,"restart.epub"); });
        books.downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,2000);
        QCOMPARE(failed.size(),1); QCOMPARE(resolves,2);
        QVERIFY(failed[0][1].toString().contains("HTML"));
    }
    void cancelRestartDuringRetry() {
        Fixture server; LocalNam nam(server.serverPort()); nam.setTransferTimeout(8000); BookDownloader books(&nam);
        QSignalSpy failed(&books,&BookDownloader::failed), done(&books,&BookDownloader::finished), removed(&books,&BookDownloader::removed);
        int resolves=0,gets=0; QPointer<QTcpSocket> restarted;
        server.handle=[&](QTcpSocket* s,const QUrl& u) {
            if(u.path()=="/ads.php") { ++resolves; Fixture::send(s,Fixture::links(A)); }
            else { ++gets; if(resolves==1) Fixture::send(s,"error",503); else restarted=s; }
        };
        books.downloadBook(A,"a.epub");
        QTRY_COMPARE_WITH_TIMEOUT(gets,1,1000); QTest::qWait(200);
        books.cancelDownload(A); books.downloadBook(A,"restart.epub");
        QTRY_COMPARE_WITH_TIMEOUT(gets,2,1000); QTest::qWait(2300);
        QCOMPARE(gets,2); QCOMPARE(removed.size(),1); QCOMPARE(failed.size(),0);
        QVERIFY(restarted); Fixture::send(restarted,bookA);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
        QTest::qWait(300); QCOMPARE(failed.size(),0); QCOMPARE(done.size(),1);
    }
};
int main(int argc,char** argv) {
    QCoreApplication app(argc,argv);
    app.setOrganizationName("ColosseumNetworkTests"); app.setApplicationName("book-transport-" + QString::number(QCoreApplication::applicationPid()));
    QStandardPaths::setTestModeEnabled(true);
    NetworkTest test; return QTest::qExec(&test,argc,argv);
}
#include "book_downloader_network.moc"
