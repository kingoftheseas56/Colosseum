#include <QtTest>

#include "GuiStallProbe.h"

class GuiResponsivenessProbeTest : public QObject {
    Q_OBJECT

private slots:
    void captureReportsOneStallWithNestedAttribution()
    {
        class SlowReceiver : public QObject {
        protected:
            bool event(QEvent *event) override
            {
                if (event->type() != QEvent::User) return QObject::event(event);
                QTest::qSleep(65);
                return true;
            }
        };
        class DispatchReceiver : public QObject {
        protected:
            bool event(QEvent *event) override
            {
                if (event->type() != QEvent::User) return QObject::event(event);
                SlowReceiver slow;
                slow.setObjectName(QStringLiteral("private object name"));
                QEvent nested(QEvent::User);
                return QCoreApplication::sendEvent(&slow, &nested);
            }
        } receiver;
        auto *app = static_cast<ProbedGuiApplication *>(QCoreApplication::instance());
        auto &diary = LanistaEventLog::diary();
        const qint64 since = diary.nowMs();
        QEvent ordinary(QEvent::User);
        QVERIFY(QCoreApplication::sendEvent(&receiver, &ordinary));
        QVERIFY(diary.snapshot(since).isEmpty());

        app->setStallContext(QStringLiteral("browser"), QStringLiteral("Feria"));
        app->setCaptureStalls(true);
        QEvent captured(QEvent::User);
        const bool delivered = QCoreApplication::sendEvent(&receiver, &captured);
        app->setCaptureStalls(false);
        QVERIFY(delivered);
        const QJsonArray events = diary.snapshot(since);
        QCOMPARE(events.size(), 1);
        const auto event = events.first().toObject();
        QCOMPARE(event.value(QStringLiteral("kind")).toString(), QStringLiteral("uiStall"));
        const auto fields = event.value(QStringLiteral("fields")).toObject();
        QCOMPARE(fields.value(QStringLiteral("surface")).toString(), QStringLiteral("Feria"));
        QCOMPARE(fields.value(QStringLiteral("eventType")).toString(), QStringLiteral("User"));
        QCOMPARE(fields.value(QStringLiteral("innerTarget")).toString(), QStringLiteral("QObject"));
        QVERIFY(fields.value(QStringLiteral("innerDurationMs")).toInteger() >= 40);
        QVERIFY(fields.value(QStringLiteral("startMs")).toInteger() <= event.value(QStringLiteral("atMs")).toInteger());
    }

    void startupMilestoneFormatIsStable()
    {
        QCOMPARE(Colosseum::Diagnostics::startupMilestoneLine(QStringLiteral("first-frame"), 37),
                 QStringLiteral("COLOSSEUM_STARTUP_MILESTONE milestone=first-frame atMs=37"));
    }

    void stallSeverityBucketsAreStable()
    {
        QCOMPARE(Colosseum::Diagnostics::stallSeverity(40, 40), QStringLiteral("warning"));
        QCOMPARE(Colosseum::Diagnostics::stallSeverity(149, 40), QStringLiteral("warning"));
        QCOMPARE(Colosseum::Diagnostics::stallSeverity(150, 40), QStringLiteral("severe"));
        QCOMPARE(Colosseum::Diagnostics::stallSeverity(250, 40), QStringLiteral("critical"));
    }

    void stallContextIsExplicitAndEscaped()
    {
        QCOMPARE(Colosseum::Diagnostics::stallContextFields(QStringLiteral("open details"),
                                                              QStringLiteral("home=surface")),
                 QStringLiteral(" operation=open%20details surface=home%3Dsurface"));
        QCOMPARE(Colosseum::Diagnostics::stallContextFields({}, {}), QString());
    }
};

int main(int argc, char **argv)
{
    qunsetenv("COLOSSEUM_GUI_STALL_PROBE");
    ProbedGuiApplication app(argc, argv);
    GuiResponsivenessProbeTest test;
    return QTest::qExec(&test, argc, argv);
}
#include "tst_gui_responsiveness_probe.moc"
