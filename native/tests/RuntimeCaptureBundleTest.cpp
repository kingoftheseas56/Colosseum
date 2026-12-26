#include "../devtools/RuntimeCaptureBundle.h"
#include "../devtools/LanistaEventLog.h"
#include <QClipboard>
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
        const auto paths=RuntimeCaptureBundle::saveScreenshot(image,fixture(QStringLiteral("bug")),folder.path());
        const QString manifest=paths.manifest;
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
        const QDir output(QFileInfo(manifest).absolutePath());
        paths.copyToClipboard();
        const QStringList expected{
            QDir::toNativeSeparators(output.filePath(QStringLiteral("screenshot.png"))),
            QDir::toNativeSeparators(output.filePath(QStringLiteral("capture.json"))),
            QDir::toNativeSeparators(output.filePath(QStringLiteral("diary.txt")))};
        QCOMPARE(QGuiApplication::clipboard()->text().split(u'\n'), expected);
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

    void bugManifestIsCompactAndEvidenceIsComplete() {
        QTemporaryDir folder; QVERIFY(folder.isValid());
        QImage image(200,120,QImage::Format_RGB32); image.fill(Qt::black);
        auto full=fixture(QStringLiteral("bug"));
        const QJsonObject card{{QStringLiteral("sourceFile"),QStringLiteral("qml/Card.qml")},
            {QStringLiteral("component"),QStringLiteral("Card")},{QStringLiteral("objectName"),QStringLiteral("card")},
            {QStringLiteral("source"),QJsonObject{{QStringLiteral("declarationLine"),12}}},
            {QStringLiteral("rect"),QJsonObject{{QStringLiteral("x"),20},{QStringLiteral("y"),20},
                {QStringLiteral("width"),60},{QStringLiteral("height"),40}}}};
        QJsonObject unnamed=card; unnamed.remove(QStringLiteral("objectName"));
        auto scene=full.value(QStringLiteral("scene")).toObject();
        scene.insert(QStringLiteral("elements"),QJsonArray{card,unnamed});
        scene.insert(QStringLiteral("count"),2);
        full.insert(QStringLiteral("scene"),scene);
        full.insert(QStringLiteral("context"),QJsonObject{{QStringLiteral("shellEscape"),
            QJsonObject{{QStringLiteral("bookActive"),true},{QStringLiteral("playerOpen"),false}}}});
        const auto paths=RuntimeCaptureBundle::saveScreenshot(image,full,folder.path());
        const auto index=readJson(paths.manifest);
        QCOMPARE(index.value(QStringLiteral("schema")).toString(),QStringLiteral("colosseum.capture.v2"));
        QVERIFY(!index.value(QStringLiteral("build")).toObject().contains(QStringLiteral("sourceFiles")));
        QCOMPARE(index.value(QStringLiteral("scene")).toObject().value(QStringLiteral("namedElements")).toArray(),
                 QJsonArray{QStringLiteral("Card#card | qml/Card.qml:12 | 20,20 60x40")});
        const QJsonObject active{{QStringLiteral("bookActive"),true}};
        QCOMPARE(index.value(QStringLiteral("context")).toObject().value(QStringLiteral("active")).toObject(),active);
        const auto entry=index.value(QStringLiteral("evidence")).toObject();
        QFile file(QFileInfo(paths.manifest).dir().filePath(entry.value(QStringLiteral("path")).toString()));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto bytes=file.readAll();
        QCOMPARE(QString::fromLatin1(QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex()),
                 entry.value(QStringLiteral("sha256")).toString());
        const auto evidence=QJsonDocument::fromJson(bytes).object();
        for (const auto *key : {"build","scene","context","diary"})
            QCOMPARE(evidence.value(QLatin1String(key)),full.value(QLatin1String(key)));
    }

    void marketingDoesNotExportDebugData() {
        QTemporaryDir folder; QVERIFY(folder.isValid());
        QImage image(200,120,QImage::Format_RGB32); image.fill(Qt::black);
        const auto paths=RuntimeCaptureBundle::saveScreenshot(image,fixture(QStringLiteral("marketing")),folder.path());
        const QString manifest=paths.manifest;
        QVERIFY(!manifest.isEmpty());
        QVERIFY(paths.diary.isEmpty());
        const auto data=readJson(manifest);
        QVERIFY(!data.contains(QStringLiteral("diary")));
        QVERIFY(!data.contains(QStringLiteral("context")));
        QVERIFY(!data.contains(QStringLiteral("scene")));
        QVERIFY(!data.value(QStringLiteral("build")).toObject().contains(QStringLiteral("sourceFiles")));
        QCOMPARE(data.value(QStringLiteral("artifacts")).toArray().size(),1);
        const QDir output(QFileInfo(manifest).absolutePath());
        QVERIFY(!output.exists(QStringLiteral("labeled.png")));
        QVERIFY(!output.exists(QStringLiteral("diary.txt")));
        QVERIFY(!output.exists(QStringLiteral("evidence.json")));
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
        QVERIFY(RuntimeCaptureBundle::saveVideo(from,to,fixture(QStringLiteral("bug")),&error).manifest.isEmpty());
        QFile file(to); QVERIFY(file.open(QIODevice::ReadOnly)); QCOMPARE(file.readAll(),QByteArray("keep-me"));
        QVERIFY(QFile::exists(from));
    }
    void videoClipboardContainsPublishedPaths() {
        QTemporaryDir folder;
        QVERIFY(folder.isValid());
        const QString source = folder.filePath(QStringLiteral("temporary.mp4"));
        const QString destination = folder.filePath(QStringLiteral("saved clip.mp4"));
        {
            QFile file(source);
            QVERIFY(file.open(QIODevice::WriteOnly));
            QCOMPARE(file.write("encoded video"), qint64(13));
        }
        const auto paths = RuntimeCaptureBundle::saveVideo(source, destination, fixture(QStringLiteral("bug")));
        QVERIFY(!paths.manifest.isEmpty());
        const QStringList expected{
            QDir::toNativeSeparators(destination),
            QDir::toNativeSeparators(destination + QStringLiteral(".capture.json")),
            QDir::toNativeSeparators(destination + QStringLiteral(".diary.txt"))};
        for (const QString &path : expected)
            QVERIFY(QFileInfo(path).isFile());
        QVERIFY(readJson(destination + QStringLiteral(".evidence.json")).value(QStringLiteral("build"))
                    .toObject().contains(QStringLiteral("sourceFiles")));
        QVERIFY(!readJson(paths.manifest).value(QStringLiteral("build")).toObject().contains(QStringLiteral("sourceFiles")));
        paths.copyToClipboard();
        QCOMPARE(QGuiApplication::clipboard()->text().split(u'\n'), expected);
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
