#include <QtTest>
#include <memory>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QFile>
#include <QUuid>
#include "player/downloadstore.h"
#include "engine/DownloadBandwidth.h"

using Policy = DownloadStore::RecoveryPolicy;
class AndroidDownloadRecovery : public QObject {
    Q_OBJECT
    QTemporaryDir payload;
    QString appName;
    QString base() const { return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)+"/videos"; }
    QString output() const { return payload.path()+"/video.mp4"; }
    const QString hash = QString(40, 'a');
    QByteArray read(const QString &path) { QFile f(path); if (!f.open(QIODevice::ReadOnly)) return {}; return f.readAll(); }
    void seed(bool metadata = true, QString state = "paused", QString pinnedHash = {}) {
        QDir().mkpath(base()); QFile part(output()+".part"); QVERIFY(part.open(QIODevice::WriteOnly)); part.write("abc"); part.close();
        QJsonObject request{{"id","test"},{"streamId","tt1"},{"infoHash",hash},{"fileIdx",2}};
        QJsonObject row{{"request",request},{"state",state},{"outputPath",output()}};
        if (metadata) { row.insert("partialInfoHash",pinnedHash.isEmpty()?hash:pinnedHash); row.insert("partialFileIdx",2); }
        QFile queue(base()+"/queue.json"); QVERIFY(queue.open(QIODevice::WriteOnly)); queue.write(QJsonDocument(QJsonArray{row}).toJson());
    }
    QVariantMap row(DownloadStore &s) { const auto js=s.jobs(); return js.isEmpty()?QVariantMap{}:js.first().toMap(); }
    void request(DownloadStore &store, const QString &resolvedHash, int file, QByteArray response, QByteArray &received) {
        QTcpServer server; QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server,&QTcpServer::newConnection,&server,[&]{
            auto *socket=server.nextPendingConnection();
            connect(socket,&QTcpSocket::readyRead,&server,[&,socket]{
                received+=socket->readAll();
                if (!received.contains("\r\n\r\n")) return;
                socket->write(response); socket->disconnectFromHost();
            });
        });
        store.resumeJob("test");
        QCOMPARE(row(store).value("state").toString(),QString("resolving"));
        store.feedTorrentUrl("test",QString("http://127.0.0.1:%1/video").arg(server.serverPort()),resolvedHash,file);
        QTRY_VERIFY_WITH_TIMEOUT(store.hasVideo("test") || row(store).value("state")=="failed",3000);
    }
private slots:
    void init() {
        QVERIFY(payload.isValid()); QStandardPaths::setTestModeEnabled(true);
        appName="ColosseumTask2Recovery-"+QUuid::createUuid().toString(QUuid::WithoutBraces);
        QCoreApplication::setApplicationName(appName);
        QFile::remove(output()); QFile::remove(output()+".part");
    }
    void cleanup() {
        auto &budget = DownloadBandwidth::instance();
        budget.setLimitKiB(0);
        budget.setTorrentJobs(0);
        DownloadQueue::instance().setLimit(3);
        DownloadQueue::instance().setSuspended(false);
        const auto path=QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        QVERIFY(path.contains(appName)); QVERIFY(QDir(path).removeRecursively());
    }
    void bandwidthShares() {
        auto &budget = DownloadBandwidth::instance();
        QObject engine;
        int torrentRate = -1;
        budget.bindTorrentEngine(&engine, [&](int rate) { torrentRate = rate; });
        budget.setLimitKiB(3072);
        budget.setTorrentJobs(1);
        budget.join("book");
        for (int i = 0; i < 3; ++i) budget.join("video");
        const double book = budget.rate("book"), video = 3 * budget.rate("video");
        const auto mixed = torrentRate;
        for (int i = 0; i < 3; ++i) budget.leave("video");
        const auto twoJobs = torrentRate;
        budget.leave("book");
        QCOMPARE(book, 1048576.);
        QCOMPARE(video, book);
        QCOMPARE(mixed, 1048576);
        QCOMPARE(twoJobs, 1572864);
        QCOMPARE(torrentRate, 3145728);
        budget.setLimitKiB(0);
        QCOMPARE(torrentRate, 0);
    }
    void liveBandwidthLimit() {
        auto &budget = DownloadBandwidth::instance();
        budget.setLimitKiB(256);
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const QByteArray data(1024 * 1024, 'x');
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
                socket->readAll();
                socket->write("HTTP/1.1 200 OK\r\nContent-Length: 1048576\r\nConnection: close\r\n\r\n");
                socket->write(data);
                socket->disconnectFromHost();
            });
        });
        QNetworkAccessManager manager;
        QNetworkRequest request(QUrl(QString("http://127.0.0.1:%1/data").arg(server.serverPort())));
        QElapsedTimer elapsed;
        elapsed.start();
        auto *a = DownloadReply::get(&manager, request, "a");
        auto *b = DownloadReply::get(&manager, request, "b");
        QTRY_VERIFY_WITH_TIMEOUT(a->bytesAvailable() > 32768 && b->bytesAvailable() > 32768, 3000);
        QVERIFY(a->bytesAvailable() + b->bytesAvailable() <= 262144 * (elapsed.elapsed() + 30) / 1000);
        b->abort();
        QVERIFY(b->isFinished());
        QCOMPARE(budget.rate("a"), 262144.);
        budget.setLimitKiB(0);
        QTRY_VERIFY_WITH_TIMEOUT(a->isFinished(), 2500);
        QVERIFY(a->readAll() == data);
    }
    void pausedReplySurvivesDeadline() {
        auto &queue = DownloadQueue::instance();
        DownloadQueue::Ticket ticket;
        QVERIFY(queue.enter(ticket, this, "comic:paused", [] {}));
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QNetworkAccessManager manager;
        QNetworkRequest request(QUrl(QString("http://127.0.0.1:%1/test").arg(server.serverPort())));
        request.setTransferTimeout(200);
        auto *reply = DownloadReply::get(&manager, request, "comic:paused");
        QVERIFY(queue.pauseActive("comic:paused", true, {}));
        QTRY_VERIFY(server.hasPendingConnections());
        auto *socket = server.nextPendingConnection();
        QTest::qWait(450);
        QVERIFY(!reply->isFinished());
        socket->write("HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\ndata");
        socket->disconnectFromHost();
        QTest::qWait(250);
        QVERIFY(!reply->isFinished());
        QCOMPARE(reply->bytesAvailable(), 0);
        QVERIFY(queue.pauseActive("comic:paused", false, {}));
        QTRY_VERIFY(reply->isFinished());
        QCOMPARE(reply->error(), QNetworkReply::NoError);
        QCOMPARE(reply->readAll(), QByteArray("data"));
    }
    void journalRestore() {
        QTemporaryDir folder;
        TransferJournal first;
        const auto path = folder.filePath("queue.json");
        first.open(path);
        first.remember("chapter:a", {{"title", "A"}});
        first.remember("book:b", {{"title", "B"}});
        first.track("comic:c");
        first.prioritize("book:b");
        first.hold("chapter:a", true);
        first.suspend(true);
        first.settle("comic:c", "cancelled");
        TransferJournal restored;
        restored.open(path);
        QCOMPARE(restored.order(), QStringList({"book:b", "chapter:a"}));
        QVERIFY(restored.held("chapter:a"));
        QVERIFY(restored.suspended());
        QCOMPARE(restored.request("book:b").value("title").toString(), "B");
        restored.settle("book:b", "failed");
        restored.settle("chapter:a", "completed");
        first.open(path);
        QVERIFY(first.order().isEmpty());
        QVERIFY(first.request("book:b").value("failed").toBool());
        QVERIFY(!first.held("chapter:a"));
        QCOMPARE(first.keys(), QStringList({"book:b"}));
    }
    void pauseAndReservations() {
        auto &q = DownloadQueue::instance();
        q.setLimit(1);
        DownloadQueue::Ticket first, next;
        QVERIFY(q.enter(first, this, "chapter:a", [] {}));
        QVERIFY(q.pauseActive("chapter:a", true, {}));
        QVERIFY(q.stopped("chapter:a"));
        QVERIFY(q.enter(next, this, "comic:b", [] {}));
        const auto free = QStorageInfo(payload.path()).bytesAvailable();
        QVERIFY(free > 0);
        QVERIFY(q.reserve(first, payload.path(), free * 3 / 4));
        QVERIFY(!q.reserve(next, payload.path(), free / 2));
        first->written(free / 2);
        QVERIFY(q.reserve(next, payload.path(), free / 2));
        bool woke = false;
        QVERIFY(q.pauseActive("chapter:a", false, [&] { woke = true; }));
        QCoreApplication::processEvents();
        QVERIFY(!woke);
        next.reset();
        QTRY_VERIFY(woke);
        QVERIFY(!q.stopped("chapter:a"));
        auto &budget = DownloadBandwidth::instance();
        budget.setGroupLimit("chapter:a", 1024);
        budget.join("chapter:a");
        budget.join("chapter:a");
        QCOMPARE(budget.rate("chapter:a"), 512.);
        budget.leave("chapter:a");
        budget.leave("chapter:a");
        budget.setGroupLimit("chapter:a", 0);
    }
    void sharedQueue() {
        auto &q = DownloadQueue::instance();
        q.setLimit(1);
        DownloadQueue::Ticket first, second, third, cancelled;
        QVERIFY(q.enter(first, this, "torrent:a", [] {}));
        auto start = [&](DownloadQueue::Ticket &ticket, const QString &key) {
            return q.enter(ticket, this, key, [&, key] {
                QVERIFY(q.enter(ticket, this, key, [] {}));
            });
        };
        QVERIFY(!start(second, "comic:b"));
        QVERIFY(!start(third, "book:c"));
        QVERIFY(!start(cancelled, "chapter:d"));
        QVERIFY(q.prioritize("book:c"));
        QVERIFY(!q.prioritize("torrent:a"));
        cancelled.reset();
        q.setSuspended(true);
        first.reset();
        QCoreApplication::processEvents();
        QVERIFY(!second->running && !third->running);
        q.setSuspended(false);
        QTRY_VERIFY(third->running);
        QVERIFY(!second->running);
        QVERIFY(q.hold("comic:b", true));
        third.reset();
        QCoreApplication::processEvents();
        QVERIFY(!second->running);
        QVERIFY(q.hold("comic:b", false));
        QTRY_VERIFY(second->running);
        QCOMPARE(q.snapshot().size(), 1);
    }
    void limitChangesAndCancellation() {
        auto &q = DownloadQueue::instance();
        q.setLimit(2);
        DownloadQueue::Ticket a, b, c, d;
        QVERIFY(q.enter(a, this, "chapter:a", [] {}));
        QVERIFY(q.enter(b, this, "comic:b", [] {}));
        int stale = 0;
        QVERIFY(!q.enter(c, this, "album:c", [&] { ++stale; }));
        QVERIFY(!q.enter(d, this, "book:d", [&] {
            QVERIFY(q.enter(d, this, "book:d", [] {}));
        }));
        q.setLimit(1);
        a.reset();
        QCoreApplication::processEvents();
        QVERIFY(b->running && !c->running && !d->running);
        c.reset();
        q.setLimit(2);
        QTRY_VERIFY(d->running);
        QCOMPARE(stale, 0);
        QVERIFY(!DownloadQueue::fits(payload.path(), std::numeric_limits<qint64>::max()));
    }
    void crossBackendRecovery() {
        auto &q = DownloadQueue::instance();
        q.setLimit(1);
        DownloadQueue::Ticket book;
        QVERIFY(q.enter(book, this, "book:a", [] {}));
        {
            DownloadStore store(nullptr, Policy::AndroidPinnedTorrent);
            store.enqueue({{"id", "one"}});
            store.enqueue({{"id", "two"}});
            QVERIFY(store.downloadNext("two"));
            QCOMPARE(row(store).value("state").toString(), QString("queued"));
        }
        QCOMPARE(q.snapshot().size(), 1);
        DownloadStore restored(nullptr, Policy::AndroidPinnedTorrent);
        QCoreApplication::processEvents();
        QCOMPARE(row(restored).value("id").toString(), QString("two"));
        QCOMPARE(row(restored).value("state").toString(), QString("queued"));
        book.reset();
        QTRY_COMPARE(row(restored).value("state").toString(), QString("resolving"));
        restored.pauseJob("two");
        QCOMPARE(q.snapshot().first().toMap().value("key").toString(), QString("video:one"));
        restored.cancelJob("one");
        QVERIFY(q.snapshot().isEmpty());
    }
    void pinnedResume_data() {
        QTest::addColumn<bool>("metadata"); QTest::addColumn<bool>("sameHash"); QTest::addColumn<int>("file");
        QTest::addColumn<bool>("rangeValid"); QTest::addColumn<bool>("expectRange");
        QTest::newRow("matching")<<true<<true<<2<<true<<true;
        QTest::newRow("old-queue-infers-exact-pin")<<false<<true<<2<<true<<true;
        QTest::newRow("changed-hash-truncates")<<true<<false<<2<<true<<false;
        QTest::newRow("changed-file-truncates")<<true<<true<<3<<true<<false;
        QTest::newRow("mismatched-range-rejected")<<true<<true<<2<<false<<true;
    }
    void pinnedResume() {
        QFETCH(bool,metadata);QFETCH(bool,sameHash);QFETCH(int,file);QFETCH(bool,rangeValid);QFETCH(bool,expectRange);
        seed(metadata); DownloadStore store(nullptr,Policy::AndroidPinnedTorrent); QByteArray received;
        const QByteArray response=expectRange
            ? QByteArray("HTTP/1.1 206 Partial Content\r\nContent-Length: 3\r\nContent-Range: bytes ")+(rangeValid?"3-5/6":"0-2/6")+"\r\nConnection: close\r\n\r\ndef"
            : QByteArray("HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nxyz");
        request(store,sameHash?hash:QString(40,'b'),file,response,received);
        QCOMPARE(received.contains("Range: bytes=3-"),expectRange);
        if (!rangeValid) { QCOMPARE(row(store).value("state").toString(),QString("failed")); QVERIFY(!store.hasVideo("test")); QCOMPARE(read(output()+".part"), QByteArray("abc")); }
        else { QCOMPARE(read(output()),expectRange?QByteArray("abcdef"):QByteArray("xyz")); QVERIFY(store.hasVideo("test")); }
    }
    void resumedResponseIntegrity_data() {
        QTest::addColumn<bool>("legacy");
        QTest::addColumn<QByteArray>("response");
        QTest::addColumn<QByteArray>("expected");
        for (bool legacy : {false, true}) {
            const QByteArray policy = legacy ? "legacy-" : "pinned-";
            QTest::newRow((policy + "exact").constData()) << legacy
                << QByteArray("HTTP/1.1 206 Partial Content\r\nContent-Length: 3\r\nContent-Range: bytes 3-5/6\r\n\r\ndef")
                << QByteArray("abcdef");
            QTest::newRow((policy + "short-valid-slice").constData()) << legacy
                << QByteArray("HTTP/1.1 206 Partial Content\r\nContent-Length: 2\r\nContent-Range: bytes 3-4/6\r\n\r\nde")
                << QByteArray();
            QTest::newRow((policy + "wrong-start").constData()) << legacy
                << QByteArray("HTTP/1.1 206 Partial Content\r\nContent-Length: 4\r\nContent-Range: bytes 2-5/6\r\n\r\ncdef")
                << QByteArray();
            QTest::newRow((policy + "unknown-range-total").constData()) << legacy
                << QByteArray("HTTP/1.1 206 Partial Content\r\nContent-Length: 3\r\nContent-Range: bytes 3-5/*\r\n\r\ndef")
                << QByteArray();
            QTest::newRow((policy + "range-length-conflict").constData()) << legacy
                << QByteArray("HTTP/1.1 206 Partial Content\r\nContent-Length: 2\r\nContent-Range: bytes 3-5/6\r\n\r\nde")
                << QByteArray();
            QTest::newRow((policy + "ignored-range-restarts").constData()) << legacy
                << QByteArray("HTTP/1.1 200 OK\r\nContent-Length: 6\r\n\r\nuvwxyz") << QByteArray("uvwxyz");
            QTest::newRow((policy + "empty-full-response").constData()) << legacy
                << QByteArray("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n") << QByteArray();
        }
    }
    void resumedResponseIntegrity() {
        QFETCH(bool, legacy);
        QFETCH(QByteArray, response);
        QFETCH(QByteArray, expected);
        seed(false);
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QList<QByteArray> requests;
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, &server, [&, socket, buf = QByteArray()]() mutable {
                buf += socket->readAll();
                if (!buf.contains("\r\n\r\n"))
                    return;
                requests.append(buf);
                if (requests.size() == 1) {
                    socket->write("HTTP/1.1 200 OK\r\nETag: \"v1\"\r\nContent-Length: 6\r\n\r\nabc");
                } else {
                    socket->write(response);
                    socket->disconnectFromHost();
                }
            });
        });
        DownloadStore store(nullptr, legacy ? Policy::Legacy : Policy::AndroidPinnedTorrent);
        store.resumeJob("test");
        store.feedUrl("test", QString("http://127.0.0.1:%1/video").arg(server.serverPort()));
        QTRY_COMPARE_WITH_TIMEOUT(row(store).value("received").toLongLong(), 3, 3000);
        store.pauseJob("test");
        QCOMPARE(read(output()+".part"), QByteArray("abc"));
        store.resumeJob("test");
        QTRY_VERIFY_WITH_TIMEOUT(store.hasVideo("test") || row(store).value("state") == "failed", 3000);
        QCOMPARE(requests.size(), 2);
        QVERIFY(requests.last().contains("Range: bytes=3-"));
        QVERIFY(requests.last().contains("If-Range: \"v1\""));
        if (expected.isEmpty()) {
            QVERIFY(!store.hasVideo("test"));
            QVERIFY(!QFile::exists(output()));
            QCOMPARE(read(output()+".part"), QByteArray("abc"));
        } else {
            QVERIFY(store.hasVideo("test"));
            QCOMPARE(read(output()), expected);
        }
    }
    void parallelRanges_data() {
        QTest::addColumn<QString>("mode");
        for (const char *mode : {"parallel", "ignored", "wrong-offset", "changed", "short", "pause", "cancel", "busy"})
            QTest::newRow(mode) << QString::fromLatin1(mode);
    }
    void parallelRanges() {
        QFETCH(QString, mode);
        constexpr int chunk = 4 * 1024 * 1024;
        const QByteArray data = QByteArray(chunk, 'a') + QByteArray(chunk, 'b')
            + QByteArray(chunk, 'c') + QByteArray(8192, 'd');
        const QByteArray size = QByteArray::number(data.size());
        const QByteArray full = "HTTP/1.1 200 OK\r\nContent-Length: " + size
            + "\r\nAccept-Ranges: bytes\r\nETag: \"v1\"\r\nConnection: close\r\n\r\n";
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        int requests = 0;
        int bounded = 0;
        bool recovered = false;
        QMap<int, QTcpSocket *> pending;
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, &server, [&, socket, buf = QByteArray()]() mutable {
                buf += socket->readAll().toLower();
                if (!buf.contains("\r\n\r\n")) return;
                QVERIFY(buf.contains("authorization: test-key"));
                if (++requests == 1) {
                    socket->write(full + data.left(1024));
                    return;
                }
                const auto match = QRegularExpression("range: bytes=([0-9]+)-([0-9]*)")
                    .match(QString::fromLatin1(buf));
                if (!match.hasMatch() || match.captured(2).isEmpty()) {
                    recovered = true;
                    socket->write(full);
                    socket->write(data);
                    socket->disconnectFromHost();
                    return;
                }
                QVERIFY(buf.contains("if-range: \"v1\""));
                const int start = match.captured(1).toInt();
                const int end = match.captured(2).toInt();
                QCOMPARE(end, qMin(start + chunk, int(data.size())) - 1);
                pending.insert(start, socket);
                ++bounded;
                if (bounded < 3) return; // prove concurrency before replying
                if (bounded == 3 && mode != "parallel" && !recovered) {
                    if (mode == "cancel" || mode == "pause") return;
                    if (mode == "ignored") socket->write(full + "x");
                    else if (mode == "busy") socket->write("HTTP/1.1 429 Slow\r\nRetry-After: 120\r\nContent-Length: 0\r\n\r\n");
                    else socket->write("HTTP/1.1 206 Partial Content\r\nContent-Length: "
                        + QByteArray::number(chunk) + "\r\nETag: " + (mode == "changed" ? "\"v2\"" : "\"v1\"")
                        + "\r\nContent-Range: bytes " + QByteArray::number(start + (mode == "wrong-offset"))
                        + "-" + QByteArray::number(end) + "/" + size + "\r\n\r\n" + QByteArray(mode == "short" ? 500 : chunk, 'x'));
                    socket->disconnectFromHost();
                    return;
                }
                while (!pending.isEmpty()) {
                    const int from = pending.lastKey();
                    auto *s = pending.take(from);
                    const auto body = data.mid(from, chunk);
                    s->write("HTTP/1.1 206 Partial Content\r\nContent-Length: " + QByteArray::number(body.size())
                        + "\r\nETag: \"v1\"\r\nContent-Range: bytes " + QByteArray::number(from) + "-"
                        + QByteArray::number(from + body.size() - 1) + "/" + size + "\r\nConnection: close\r\n\r\n");
                    s->write(body);
                    s->disconnectFromHost();
                }
            });
        });
        DownloadStore store;
        const QString url = QString("http://127.0.0.1:%1/file").arg(server.serverPort());
        store.enqueue({{"id","test"},{"kind","movie"},{"url",url},{"outputPath",output()},
                       {"headers", QVariantMap{{"Authorization","test-key"}}}});
        QTRY_VERIFY_WITH_TIMEOUT(bounded >= 3, 5000);
        if (mode == "pause" || mode == "cancel") {
            QCOMPARE(DownloadQueue::instance().snapshot().size(), 1);
            if (mode == "cancel") {
                store.cancelJob("test");
                QVERIFY(!QFile::exists(output()+".part"));
                QVERIFY(DownloadQueue::instance().snapshot().isEmpty());
                return;
            }
            store.pauseJob("test");
            QCOMPARE(read(output()+".part"), data.left(1024));
            QVERIFY(DownloadQueue::instance().snapshot().isEmpty());
            store.resumeJob("test");
        }
        if (mode == "busy") {
            QTRY_COMPARE(row(store).value("state").toString(), QString("failed"));
            QCOMPARE(requests, 4);
            QVERIFY(!QFile::exists(output()));
            return;
        }
        QTRY_VERIFY_WITH_TIMEOUT(store.hasVideo("test"), 8000);
        QCOMPARE(recovered, mode != "parallel");
        QCOMPARE(bounded, mode == "parallel" ? 4 : 3);
        QVERIFY(read(output()) == data);
    }
    void directRecovery_data() {
        QTest::addColumn<QByteArray>("tag");
        QTest::addColumn<QByteArray>("second");
        QTest::addColumn<QByteArray>("expected");
        QTest::addColumn<bool>("restart");
        const QByteArray strong = "\"v1\"";
        const QByteArray suffix = "206 Partial Content\r\nETag: \"v1\"\r\nContent-Range: bytes 3-5/6\r\nContent-Length: 3\r\n\r\ndef";
        const QByteArray replacement = "200 OK\r\nETag: \"v2\"\r\nContent-Length: 6\r\n\r\nuvwxyz";
        QTest::newRow("lost-connection") << strong << suffix << QByteArray("abcdef") << false;
        QTest::newRow("reopen-store") << strong << suffix << QByteArray("abcdef") << true;
        QTest::newRow("etag-changed-full-body") << strong << replacement << QByteArray("uvwxyz") << false;
        QTest::newRow("etag-changed-partial") << strong << QByteArray(suffix).replace("v1","v2") << QByteArray() << false;
        QTest::newRow("changed-total") << strong
            << QByteArray("206 Partial Content\r\nETag: \"v1\"\r\nContent-Range: bytes 3-6/7\r\nContent-Length: 4\r\n\r\ndefg")
            << QByteArray() << false;
        QTest::newRow("range-unsatisfiable") << strong
            << QByteArray("416 Range Not Satisfiable\r\nContent-Length: 0\r\n\r\n") << QByteArray("uvwxyz") << false;
        QTest::newRow("weak-tag") << QByteArray("W/\"v1\"") << replacement << QByteArray("uvwxyz") << false;
        QTest::newRow("no-tag") << QByteArray() << replacement << QByteArray("uvwxyz") << false;
    }
    void directRecovery() {
        QFETCH(QByteArray, tag);
        QFETCH(QByteArray, second);
        QFETCH(QByteArray, expected);
        QFETCH(bool, restart);
        QList<QByteArray> requests;
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, &server, [&, socket, buf = QByteArray()]() mutable {
                buf += socket->readAll();
                if (!buf.contains("\r\n\r\n")) return;
                requests.append(buf.toLower());
                if (requests.size() == 1) {
                    socket->write("HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n"
                        + (tag.isEmpty() ? QByteArray() : "ETag: " + tag + "\r\n") + "\r\nabc");
                    if (restart) return;
                } else if (requests.size() == 3 && second.startsWith("416")) {
                    socket->write("HTTP/1.1 200 OK\r\nContent-Length: 6\r\n\r\nuvwxyz");
                } else {
                    socket->write("HTTP/1.1 " + second);
                }
                socket->disconnectFromHost();
            });
        });
        auto store = std::make_unique<DownloadStore>();
        const auto url = QString("http://127.0.0.1:%1/video?signature=private").arg(server.serverPort());
        const QVariantMap headers{{"Authorization","secret-header"}, {"Range","bytes=10-"}, {"If-Range","bad"}};
        store->enqueue({{"id","test"},{"kind","movie"},{"url",url},{"headers",headers},{"outputPath",output()}});
        if (restart) {
            QTRY_COMPARE(row(*store).value("received").toLongLong(), 3);
            store.reset();
            const auto queue = read(base()+"/queue.json");
            QVERIFY(!queue.contains("signature=private") && !queue.contains("secret-header"));
            store = std::make_unique<DownloadStore>();
            QTRY_COMPARE(row(*store).value("state").toString(), QString("resolving"));
            store->feedSource("test", url, headers);
        }
        QTRY_VERIFY_WITH_TIMEOUT(store->hasVideo("test") || row(*store).value("state") == "failed", 4500);
        QCOMPARE(requests.size(), second.startsWith("416") ? 3 : 2);
        if (requests.size() == 3) QVERIFY(!requests.last().contains("range:"));
        QVERIFY(!requests.first().contains("range:"));
        QVERIFY(requests.last().contains("authorization: secret-header"));
        QCOMPARE(requests.at(1).contains("range: bytes=3-"), tag == "\"v1\"");
        QCOMPARE(requests.at(1).contains("if-range: \"v1\""), tag == "\"v1\"");
        QCOMPARE(store->hasVideo("test"), !expected.isEmpty());
        if (expected.isEmpty()) {
            QVERIFY(!QFile::exists(output()));
            QCOMPARE(read(output()+".part"), QByteArray("abc"));
        } else {
            QCOMPARE(read(output()), expected);
        }
    }
    void retryQueueAndCancel() {
        int attempts = 0;
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, &server, [&, socket] {
                const auto request = socket->readAll();
                if (request.startsWith("GET /busy")) {
                    ++attempts;
                    socket->write("HTTP/1.1 503 Busy\r\nRetry-After: 1\r\nContent-Length: 0\r\n\r\n");
                } else {
                    socket->write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
                }
                socket->disconnectFromHost();
            });
        });
        DownloadStore store;
        const auto url = QString("http://127.0.0.1:%1/").arg(server.serverPort());
        store.enqueue({{"id","busy"},{"url",url+"busy"},{"outputPath",output()}});
        store.enqueue({{"id","next"},{"url",url+"next"},{"outputPath",payload.filePath("next.mp4")}});
        QTRY_VERIFY_WITH_TIMEOUT(store.hasVideo("next"), 900);
        QCOMPARE(attempts, 1);
        store.cancelJob("busy");
        QTest::qWait(1200);
        QCOMPARE(attempts, 1);
        QVERIFY(!QFile::exists(output()+".part"));
    }
    void retryLimit() {
        int attempts = 0;
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, &server, [&, socket] {
                socket->readAll();
                ++attempts;
                socket->write("HTTP/1.1 502 Busy\r\nContent-Length: 0\r\n\r\n");
                socket->disconnectFromHost();
            });
        });
        DownloadStore store;
        const auto url = QString("http://127.0.0.1:%1/busy").arg(server.serverPort());
        store.enqueue({{"id","test"},{"url",url},{"outputPath",output()}});
        QTRY_COMPARE_WITH_TIMEOUT(row(store).value("state").toString(), QString("failed"), 5000);
        QCOMPARE(attempts, 3);
        QVERIFY(!store.hasVideo("test"));
    }
    void legacyDefaultDoesNotRecoverPinnedPartial() {
        seed(); DownloadStore store; store.setForeground(false); // must remain legacy, not lifecycle-paused
        QByteArray received; request(store,hash,2,"HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nxyz",received);
        QVERIFY(!received.contains("Range:")); QCOMPARE(read(output()),QByteArray("xyz"));
        QFile q(base()+"/queue.json"); QVERIFY(q.open(QIODevice::ReadOnly)); QVERIFY(!q.readAll().contains("partialInfoHash"));
    }
    void invalidOldPinNeverAppends() {
        seed(false); QFile q(base()+"/queue.json"); QVERIFY(q.open(QIODevice::ReadOnly)); auto rows=QJsonDocument::fromJson(q.readAll()).array();q.close();
        auto entry=rows.first().toObject(); auto req=entry.value("request").toObject();req.insert("fileIdx",-1);entry.insert("request",req);rows[0]=entry;
        QVERIFY(q.open(QIODevice::WriteOnly));q.write(QJsonDocument(rows).toJson());q.close();
        DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);QByteArray received;
        request(store,hash,2,"HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nxyz",received);
        QVERIFY(!received.contains("Range:"));QCOMPARE(read(output()),QByteArray("xyz"));
    }
    void transientPrefixSurvivesRetryAndRestart() {
        seed();
        { DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);QByteArray received;
          request(store,hash,2,"HTTP/1.1 206 Partial Content\r\nContent-Length: 10\r\nContent-Range: bytes 3-12/13\r\nConnection: close\r\n\r\ndef",received);
          QCOMPARE(row(store).value("state").toString(),QString("failed")); QCOMPARE(read(output()+".part"),QByteArray("abcdef"));
        }
        { DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);store.retryJob("test");
          QCOMPARE(row(store).value("state").toString(),QString("resolving"));
          store.pauseJob("test");QByteArray received;
          request(store,hash,2,"HTTP/1.1 206 Partial Content\r\nContent-Length: 3\r\nContent-Range: bytes 6-8/9\r\nConnection: close\r\n\r\nghi",received);
          QVERIFY(received.contains("Range: bytes=6-"));QCOMPARE(read(output()),QByteArray("abcdefghi"));
        }
    }
    void lifecycleLeaseAndManualPause() {
        seed(); DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);QSignalSpy resets(&store,&DownloadStore::resolutionReset);
        store.setForeground(false);QCOMPARE(row(store).value("state").toString(),QString("paused"));
        store.setBackgroundExecutionAllowed(true); // manual paused row must stay paused
        QCOMPARE(row(store).value("state").toString(),QString("paused"));
        store.resumeJob("test");QCOMPARE(row(store).value("state").toString(),QString("resolving"));
        store.setBackgroundExecutionAllowed(false);QCOMPARE(row(store).value("state").toString(),QString("paused"));
        store.feedTorrentUrl("test","http://127.0.0.1:1/stale",hash,2);QCOMPARE(row(store).value("state").toString(),QString("paused"));
        store.setBackgroundExecutionAllowed(true);QCOMPARE(row(store).value("state").toString(),QString("resolving"));
        store.pauseJob("test");store.setForeground(true);store.setBackgroundExecutionAllowed(false);
        QCOMPARE(row(store).value("state").toString(),QString("paused"));QCOMPARE(resets.count(),2);
    }
    void cancelAlwaysLeavesTheList_data() {
        QTest::addColumn<bool>("android");QTest::newRow("legacy")<<false;QTest::newRow("android")<<true;
    }
    void cancelAlwaysLeavesTheList() {
        QFETCH(bool,android);seed();QFile::remove(output()+".part");QVERIFY(QDir().mkpath(output()+".part/occupied"));
        const auto policy = android?Policy::AndroidPinnedTorrent:Policy::Legacy;
        { DownloadStore store(nullptr,policy);store.cancelJob("test");QVERIFY(store.jobs().isEmpty()); }
        // Still locked on the next start: stays off the list and is tried again.
        { DownloadStore store(nullptr,policy);QVERIFY(store.jobs().isEmpty());QVERIFY(QFileInfo::exists(output()+".part")); }
        QVERIFY(QDir(output()+".part").removeRecursively());
        { QFile part(output()+".part");QVERIFY(part.open(QIODevice::WriteOnly));part.write("abc"); }
        { DownloadStore store(nullptr,policy);QVERIFY(store.jobs().isEmpty());QVERIFY(!QFileInfo::exists(output()+".part")); }
    }
    void missingPartialStartsCleanly() {
        seed();QVERIFY(QFile::remove(output()+".part"));
        DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);QByteArray received;
        request(store,hash,2,"HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nxyz",received);
        QVERIFY(!received.contains("Range:"));QCOMPARE(read(output()),QByteArray("xyz"));
    }
    void lifecyclePauseRestartRequiresExplicitResume() {
        seed(true,"resolving");
        { DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);store.setForeground(false);
          QCOMPARE(row(store).value("state").toString(),QString("paused")); }
        { DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);QCoreApplication::processEvents();
          QCOMPARE(row(store).value("state").toString(),QString("paused"));
          store.resumeJob("test");QCOMPARE(row(store).value("state").toString(),QString("resolving")); }
    }
    void legacyTransportFailureStillDiscardsPartial() {
        seed();DownloadStore store;QByteArray received;
        request(store,hash,2,"HTTP/1.1 200 OK\r\nContent-Length: 10\r\nConnection: close\r\n\r\nxyz",received);
        QCOMPARE(row(store).value("state").toString(),QString("failed"));QVERIFY(!QFile::exists(output()+".part"));
    }
    void localFileAvailabilityIsHonest() {
        DownloadStore store(nullptr,Policy::AndroidPinnedTorrent);
        QVERIFY(!store.localFileAvailable(output()));QFile f(output());QVERIFY(f.open(QIODevice::WriteOnly));f.write("video");f.close();
        QVERIFY(store.localFileAvailable(output()));QVERIFY(store.localFileAvailable(QUrl::fromLocalFile(output()).toString()));
        QVERIFY(!store.localFileAvailable("https://example.invalid/video"));QVERIFY(!store.localFileAvailable(payload.path()));
    }
};
QTEST_GUILESS_MAIN(AndroidDownloadRecovery)
#include "tst_android_download_recovery.moc"
