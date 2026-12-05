#include "../devtools/RuntimeCaptureBundle.h"
#include "../devtools/LanistaEventLog.h"
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QTemporaryDir>
#include <QtTest>

class RuntimeCaptureBundleTest : public QObject {
    Q_OBJECT
    static QJsonObject fixture(const QString &mode) {
        return {{QStringLiteral("schema"),QStringLiteral("colosseum.capture.v1")},
            {QStringLiteral("captureId"),QStringLiteral("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")},
            {QStringLiteral("kind"),QStringLiteral("screenshot")},{QStringLiteral("mode"),mode},
            {QStringLiteral("context"),QJsonObject{{QStringLiteral("surface"),QStringLiteral("private-surface")}}},
            {QStringLiteral("build"),QJsonObject{{QStringLiteral("sourceFiles"),QJsonObject{{QStringLiteral("private.cpp"),QStringLiteral("hash")}}}}},
            {QStringLiteral("scene"),QJsonObject{{QStringLiteral("window"),QJsonObject{{QStringLiteral("width"),200},{QStringLiteral("height"),120}}}}},
            {QStringLiteral("diary"),QJsonObject{{QStringLiteral("events"),QJsonArray{}},{QStringLiteral("relativeToMs"),1000}}}};
    }
    static QJsonObject readJson(const QString &path) {
        QFile file(path); if (!file.open(QIODevice::ReadOnly)) return {};
        return QJsonDocument::fromJson(file.readAll()).object();
    }
private slots:
    void bugBundlePublishesCompleteHashes() {
        QTemporaryDir folder; QVERIFY(folder.isValid());
        QImage image(200,120,QImage::Format_RGB32); image.fill(Qt::black);
        const QString manifest=RuntimeCaptureBundle::saveScreenshot(image,fixture(QStringLiteral("bug")),folder.path());
        QVERIFY(!manifest.isEmpty());
        const auto data=readJson(manifest);
        QCOMPARE(data.value(QStringLiteral("artifacts")).toArray().size(),3);
        for (const auto &value:data.value(QStringLiteral("artifacts")).toArray()) {
            const auto entry=value.toObject();
            QFile file(QDir(QFileInfo(manifest).absolutePath()).filePath(entry.value(QStringLiteral("path")).toString()));
            QVERIFY(file.open(QIODevice::ReadOnly));
            const auto bytes=file.readAll();
            QCOMPARE(double(bytes.size()),entry.value(QStringLiteral("bytes")).toDouble());
            QCOMPARE(QString::fromLatin1(QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex()),
                     entry.value(QStringLiteral("sha256")).toString());
        }
        const QStringList temporary=QDir(QDir(folder.path()).filePath(QStringLiteral("Colosseum")))
            .entryList({QStringLiteral(".capture-*")},QDir::Dirs|QDir::Hidden|QDir::NoDotAndDotDot);
        QVERIFY(temporary.isEmpty());
    }
    void bugDiaryExportsSiteOpenTiming() {
        auto &diary = LanistaEventLog::diary();
        diary.record(QStringLiteral("feriaSiteOpen"), {
            {QStringLiteral("provider"), QStringLiteral("youtube")},
            {QStringLiteral("action"), QStringLiteral("browser-ready")},
            {QStringLiteral("attemptId"), 17},
            {QStringLiteral("startMs"), 1000},
            {QStringLiteral("durationMs"), 325},
            {QStringLiteral("url"), QStringLiteral("https://example.invalid/private")}});
        const auto metadata = RuntimeCaptureBundle::manifest(nullptr, {}, QStringLiteral("video"), QStringLiteral("bug"));
        const auto events = metadata.value(QStringLiteral("diary")).toObject().value(QStringLiteral("events")).toArray();
        QVERIFY(!events.isEmpty());
        const auto event = events.last().toObject();
        QCOMPARE(event.value(QStringLiteral("kind")).toString(), QStringLiteral("feriaSiteOpen"));
        const auto fields = event.value(QStringLiteral("fields")).toObject();
        QCOMPARE(fields.value(QStringLiteral("attemptId")).toInt(), 17);
        QCOMPARE(fields.value(QStringLiteral("startMs")).toInt(), 1000);
        QCOMPARE(fields.value(QStringLiteral("durationMs")).toInt(), 325);
        QVERIFY(!fields.contains(QStringLiteral("url")));
    }

    void marketingDoesNotExportDebugData() {
        QTemporaryDir folder; QVERIFY(folder.isValid());
        QImage image(200,120,QImage::Format_RGB32); image.fill(Qt::black);
        const QString manifest=RuntimeCaptureBundle::saveScreenshot(image,fixture(QStringLiteral("marketing")),folder.path());
        QVERIFY(!manifest.isEmpty());
        const auto data=readJson(manifest);
        QVERIFY(!data.contains(QStringLiteral("diary")));
        QVERIFY(!data.contains(QStringLiteral("context")));
        QVERIFY(!data.contains(QStringLiteral("scene")));
        QVERIFY(!data.value(QStringLiteral("build")).toObject().contains(QStringLiteral("sourceFiles")));
        QCOMPARE(data.value(QStringLiteral("artifacts")).toArray().size(),1);
        const QDir output(QFileInfo(manifest).absolutePath());
        QVERIFY(!output.exists(QStringLiteral("labeled.png")));
        QVERIFY(!output.exists(QStringLiteral("diary.txt")));
    }
    void labelsConvertLogicalPixelsExactlyOnce() {
        QImage image(400,240,QImage::Format_RGB32); image.fill(Qt::black); image.setDevicePixelRatio(2);
        const QJsonObject scene{{QStringLiteral("window"),QJsonObject{{QStringLiteral("width"),200},{QStringLiteral("height"),120}}},
            {QStringLiteral("elements"),QJsonArray{QJsonObject{
                {QStringLiteral("sourceFile"),QStringLiteral("qml/Card.qml")},
                {QStringLiteral("component"),QStringLiteral("Card")},
                {QStringLiteral("rect"),QJsonObject{{QStringLiteral("x"),20},{QStringLiteral("y"),20},
                    {QStringLiteral("width"),60},{QStringLiteral("height"),40}}}}}}};
        const QImage labeled=RuntimeCaptureBundle::labeledImage(image,scene);
        QVERIFY(labeled.pixelColor(40,60)!=QColor(Qt::black));
        QCOMPARE(labeled.pixelColor(20,90),QColor(Qt::black));
    }
    void videoCollisionPreservesExistingFile() {
        QTemporaryDir folder; QVERIFY(folder.isValid());
        const QString from=folder.filePath(QStringLiteral("temporary.mp4"));
        const QString to=folder.filePath(QStringLiteral("existing.mp4"));
        { QFile file(from); QVERIFY(file.open(QIODevice::WriteOnly)); file.write("source"); }
        { QFile file(to); QVERIFY(file.open(QIODevice::WriteOnly)); file.write("keep-me"); }
        QString error;
        QVERIFY(!RuntimeCaptureBundle::saveVideo(from,to,fixture(QStringLiteral("bug")),&error));
        QFile file(to); QVERIFY(file.open(QIODevice::ReadOnly)); QCOMPARE(file.readAll(),QByteArray("keep-me"));
        QVERIFY(QFile::exists(from));
    }
    void contextOmitsNonRouteValues() {
        const auto context=RuntimeCaptureBundle::safeContext({
            {QStringLiteral("world"),QStringLiteral("Vinyl")},
            {QStringLiteral("surface"),QStringLiteral("https://secret.invalid/token")},
            {QStringLiteral("shellEscape"),QVariantMap{
                {QStringLiteral("playerOpen"),true},{QStringLiteral("activeSessionKind"),QStringLiteral("music")},
                {QStringLiteral("raw"),QVariantList{QStringLiteral("secret")}}}}});
        QCOMPARE(context.value(QStringLiteral("world")).toString(),QStringLiteral("Vinyl"));
        QCOMPARE(context.value(QStringLiteral("surface")).toString(),QStringLiteral("redacted"));
        QVERIFY(context.value(QStringLiteral("shellEscape")).toObject().value(QStringLiteral("playerOpen")).toBool());
        QVERIFY(!context.value(QStringLiteral("shellEscape")).toObject().contains(QStringLiteral("raw")));
    }
};
QTEST_MAIN(RuntimeCaptureBundleTest)
#include "RuntimeCaptureBundleTest.moc"
