#include "devtools/LanistaEventLog.h"
#include <QJsonDocument>
#include <QtTest>
#include <thread>
#include <vector>

class RuntimeEvidenceTests : public QObject
{
    Q_OBJECT
private slots:
    void boundedRing() {
        LanistaEventLog diary;
        for (int i = 0; i < 3000; ++i)
            diary.record(QStringLiteral("route"), {{QStringLiteral("count"), i}});
        const QJsonArray events = diary.snapshot();
        QCOMPARE(events.size(), 2048);
        QCOMPARE(events.first().toObject().value(QStringLiteral("seq")).toInteger(), qint64(953));
        QCOMPARE(events.last().toObject().value(QStringLiteral("seq")).toInteger(), qint64(3000));
        QCOMPARE(diary.statistics().value(QStringLiteral("dropped")).toInteger(), qint64(952));
        QVERIFY(diary.path().isEmpty());
    }
    void privateValuesAreNotRecorded() {
        LanistaEventLog diary;
        diary.record(QStringLiteral("warning"), {
            {QStringLiteral("message"), QStringLiteral("token=secret")},
            {QStringLiteral("text"), QStringLiteral("private typed search")},
            {QStringLiteral("target"), QStringLiteral("C:/private/file")},
            {QStringLiteral("category"), QStringLiteral("playback")},
            {QStringLiteral("fingerprint"), QStringLiteral("a1b2")}});
        const QJsonObject fields = diary.snapshot().first().toObject().value(QStringLiteral("fields")).toObject();
        QVERIFY(!fields.contains(QStringLiteral("message")));
        QVERIFY(!fields.contains(QStringLiteral("text")));
        QVERIFY(!fields.contains(QStringLiteral("target")));
        QCOMPARE(fields.value(QStringLiteral("category")).toString(), QStringLiteral("playback"));
    }
    void concurrentWarningsKeepSequence() {
        LanistaEventLog diary;
        std::vector<std::thread> producers;
        for (int t = 0; t < 4; ++t)
            producers.emplace_back([&diary] {
                for (int i = 0; i < 750; ++i)
                    diary.record(QStringLiteral("warning"), {{QStringLiteral("category"), QStringLiteral("test")}});
            });
        for (auto& thread : producers) thread.join();
        const QJsonArray events = diary.snapshot();
        QCOMPARE(events.size(), 2048);
        qint64 previous = 0;
        for (const auto& event : events) {
            const qint64 seq = event.toObject().value(QStringLiteral("seq")).toInteger();
            QVERIFY(seq > previous);
            previous = seq;
        }
        QCOMPARE(previous, qint64(3000));
    }
    void clipTimesAndTailAreBounded() {
        LanistaEventLog diary;
        const qint64 start = diary.nowMs();
        diary.record(QStringLiteral("playback"), {{QStringLiteral("state"), QStringLiteral("playing")}});
        QCOMPARE(diary.snapshot(start, 1).size(), 1);
        QCOMPARE(diary.snapshot(start, 0).size(), 0);
        QVERIFY(diary.text(start, start).contains(QStringLiteral("playback")));
    }
};
QTEST_APPLESS_MAIN(RuntimeEvidenceTests)
#include "runtime_evidence_tests.moc"
