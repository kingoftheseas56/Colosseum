#include "alignment/NarrationRanges.h"
#include <QTcpServer>
#include <QtConcurrent>
#include <QtTest>

class NarrationRangeTests final : public QObject {
    Q_OBJECT
    QTcpServer server;
    QByteArray audio;
    QString url;
    QList<qint64> requested;
    enum Fault { None, WrongOffset, ShortBody, Redirect, Stall } fault = None;

private slots:
    void initTestCase() {
        for (int i=0; i<800000; ++i) audio += char(i % 251);
        QVERIFY(server.listen(QHostAddress::LocalHost, 0));
        url = QStringLiteral("http://127.0.0.1:%1/0123456789abcdef0123456789abcdef01234567/31?audiobook=1")
            .arg(server.serverPort());
        connect(&server, &QTcpServer::newConnection, this, [this] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            connect(socket, &QTcpSocket::readyRead, this, [this,socket] {
                if (!socket->peek(4096).contains("\r\n\r\n")) return;
                const auto request = socket->readAll();
                QVERIFY(request.startsWith("GET /0123456789abcdef0123456789abcdef01234567/31?audiobook=1 HTTP/1.1\r\n"));
                const auto match = QRegularExpression("Range: bytes=([0-9]+)-([0-9]+)").match(QString::fromLatin1(request));
                QVERIFY(match.hasMatch());
                const qint64 start = match.captured(1).toLongLong();
                const qint64 end = qMin<qint64>(match.captured(2).toLongLong(), audio.size()-1);
                requested += start;
                QVERIFY(end >= start && end-start < 128*1024);
                if (fault == Stall) return;
                const auto body = audio.mid(start, end-start+1);
                socket->write(fault == Redirect ? "HTTP/1.1 302 Found\r\n" : "HTTP/1.1 206 Partial Content\r\n");
                socket->write("Content-Length: " + QByteArray::number(body.size()) + "\r\nContent-Range: bytes "
                    + QByteArray::number(start + (fault == WrongOffset)) + "-" + QByteArray::number(end)
                    + "/" + QByteArray::number(audio.size()) + "\r\n\r\n");
                socket->write(fault == ShortBody ? body.chopped(1) : body);
                socket->disconnectFromHost();
            });
        });
    }
    void randomAccess() {
        auto work = QtConcurrent::run([this] {
            try {
                bool cancelled = false;
                alignment::NarrationRanges input(url,[&](qint64 ms){ return cancelled || ms > 2000; });
                if (input.size() != audio.size()) return false;
                for (const auto offset : {0, 2500, 131000, 400000, 400010, 799950, 512}) {
                    QByteArray bytes(1000, Qt::Uninitialized);
                    const auto n = input.readAt(offset,bytes.data(),bytes.size());
                    if (n <= 0 || bytes.left(n) != audio.mid(offset,bytes.size())) return false;
                }
                char c;
                if (input.readAt(audio.size(),&c,1) != 0 || input.readAt(-1,&c,1) != -1) return false;
                cancelled = true;
                return input.readAt(10000,&c,1) == -1;
            } catch (const QString &) { return false; }
        });
        QTRY_VERIFY(work.isFinished());
        QVERIFY(work.result());
        QCOMPARE(requested, QList<qint64>({0,131072,400000,799950,512}));
    }
    void failures() {
        for (auto f : {WrongOffset, ShortBody, Redirect, Stall}) {
            fault = f;
            auto work = QtConcurrent::run([this] {
                try {
                    alignment::NarrationRanges input(url,[](qint64 ms){ return ms > 250; });
                    return false;
                } catch (const QString &) { return true; }
            });
            QTRY_VERIFY_WITH_TIMEOUT(work.isFinished(), 1500);
            QVERIFY(work.result());
        }
    }
    void rejectsOtherEndpoints() {
        for (const auto &bad : {QString(url).replace("127.0.0.1","example.org"),
                                QString(url).replace("31?audiobook=1","remove"),
                                url + "\r\nContent-Length: 99"}) {
            QVERIFY_EXCEPTION_THROWN(alignment::NarrationRanges(bad,[](qint64){return false;}), QString);
        }
    }
};

QTEST_GUILESS_MAIN(NarrationRangeTests)
#include "tst_narration_ranges.moc"
