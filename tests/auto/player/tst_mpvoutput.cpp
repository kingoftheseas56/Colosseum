#include "player/mpvitem.h"
#include "player/mpvoutput.h"
#include "player/mpvsourceprofiles.h"

#include <QQuickWindow>
#include <QtTest>

#include "mpvdisplay_cases.h"

namespace {
struct Fake {
    QVariantMap endpoints{{"wasapi/receiver", "Receiver"}, {"wasapi/headset", "Headset"}};
    QVariantMap devices() const { return endpoints; }
    MpvOutput::Options values{
        {"current-gpu-context", "d3d11"}, {"vid", "1"}, {"video-params/gamma", "pq"}, {"current-vo", "gpu-next"},
        {"target-colorspace-hint", "no"}, {"target-colorspace-hint-mode", "source"},
        {"target-prim", "auto"}, {"target-trc", "auto"}, {"tone-mapping", "auto"},
        {"target-peak", "auto"}, {"hdr-compute-peak", "no"}, {"dither", "no"},
        {"current-tracks/audio/codec", "ac3"}, {"audio-device", "wasapi/receiver"}, {"aid", "2"}, {"current-ao", "wasapi"},
        {"audio-out-params/format", "float"}, {"audio-spdif", ""}, {"af", ""},
        {"volume", "100"}, {"mute", "no"}, {"speed", "1"}, {"volume-gain", "0"},
        {"replaygain", "no"}, {"replaygain-fallback", "0"}, {"pitch", "1"}, {"lavfi-complex", ""}
    };
    QByteArray reject;
    int rejectRestores = 0;
    int writes = 0;
    QString read(const char *key) const { return values.value(key); }
    bool write(const char *key, const QString &value)
    {
        ++writes;
        if (reject == key)
            return false;
        if (qstrcmp(key, "aid") == 0 && value != "no" && rejectRestores > 0) {
            --rejectRestores;
            return false;
        }
        values.insert(key, value);
        return true;
    }
};

const MpvOutput::Request receiver{"default", "wasapi/receiver", {"ac3", "truehd"}};
}

class tst_mpvoutput final : public QObject
{
    Q_OBJECT
private:
#include "audio_recovery_cases.h"
private Q_SLOTS:
    void recoverPcm() { automaticPcmRecovery(); }
    void guardPcm() { pcmRecoveryGuards(); }
    void displayEvidence() { MpvDisplayCases::run(); }

    void sourceProfiles()
    {
        const auto labels = MpvSourceProfiles::parse(R"json({
            "streams":[{"index":1,"codec_name":"truehd","profile":"TrueHD"},
                       {"index":2,"codec_name":"eac3","profile":"Dolby Digital Plus + Dolby Atmos"},
                       {"index":3,"codec_name":"dts","profile":"DTS-HD MA + DTS:X"},
                       {"index":4,"codec_name":"dts","profile":"DTS-HD MA"}],
            "frames":[{"stream_index":0,"side_data_list":[{"side_data_type":"HDR Dynamic Metadata SMPTE2094-40"}]}]
        })json");
        QCOMPARE(labels.size(), 3);
        QCOMPARE(labels.value(0), "HDR10+");
        QCOMPARE(labels.value(2), "Dolby Atmos");
        QCOMPARE(labels.value(3), "DTS:X");
        QVERIFY(MpvSourceProfiles::parse("broken").isEmpty());
    }

    void namedRoutes()
    {
        Fake io;
        io.values["audio-device"] = "auto";
        MpvOutput::Policy policy;
        policy.configure({"default", "wasapi/missing", {"ac3"}});
        QVERIFY(!policy.sync(io, true)["deviceSelected"].toBool());
        QCOMPARE(io.writes, 0);
        io.values["audio-spdif"] = "dts";
        policy.configure(receiver);
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "unmanaged-spdif");
        QCOMPARE(io.read("audio-device"), "auto");
        QCOMPARE(io.writes, 0);
        io.values["audio-spdif"] = "";
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        QCOMPARE(io.read("audio-device"), receiver.device);
        policy.configure({"default", "wasapi/headset", {}});
        QVERIFY(policy.sync(io, true)["deviceSelected"].toBool());
        QCOMPARE(io.read("audio-spdif"), "");
        QCOMPARE(io.read("audio-device"), "wasapi/headset");
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        io.endpoints.remove(receiver.device);
        policy.refreshDevices();
        QVERIFY(!policy.sync(io, true)["deviceSelected"].toBool());
        QCOMPARE(io.read("audio-spdif"), "");
        QCOMPARE(io.read("audio-device"), "auto");
        io.endpoints.insert(receiver.device, "Receiver");
        policy.refreshDevices();
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        policy.configure({"default", {}, {}});
        policy.sync(io, true);
        QCOMPARE(io.read("audio-device"), "auto");
        QCOMPARE(io.read("audio-spdif"), "");
        io.reject = "audio-device";
        policy.configure(receiver);
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
        QCOMPARE(io.read("audio-device"), "auto");
    }

    void receiverNotifications()
    {
        Fake io;
        MpvOutput::Policy policy;
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        io.values["audio-out-params/format"] = "spdif-ac3";
        io.values["audio-params/format"] = "spdif-ac3";
        io.values["pause"] = "yes";
        const int writes = io.writes;
        io.endpoints.remove("wasapi/headset");
        for (int i = 0; i < 3; ++i) {
            policy.refreshDevices();
            const auto status = policy.sync(io, true);
            QVERIFY(!status["deviceChanged"].toBool());
            QCOMPARE(status["audioOutput"].toString(), "encoded");
            QCOMPARE(io.writes, writes);
        }
        io.endpoints[receiver.device] = "Replacement";
        policy.refreshDevices();
        QVERIFY(policy.sync(io, true)["deviceChanged"].toBool());
        QCOMPARE(io.read("audio-spdif"), "");
        policy.refreshDevices();
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        io.endpoints.clear();
        policy.refreshDevices();
        QVERIFY(policy.sync(io, true)["deviceChanged"].toBool());
        QCOMPARE(io.read("audio-spdif"), "");
        QCOMPARE(io.read("audio-device"), "auto");
        QCOMPARE(io.read("aid"), "2");
        const int lostWrites = io.writes;
        policy.refreshDevices();
        policy.sync(io, true);
        QCOMPARE(io.writes, lostWrites);
    }

    void disappearingPreselectedDevice()
    {
        Fake io;
        MpvOutput::Policy policy;
        policy.configure({"default", receiver.device, {}});
        QVERIFY(policy.sync(io, true)["deviceSelected"].toBool());
        io.endpoints.remove(receiver.device);
        policy.refreshDevices();
        io.reject = "audio-device";
        QVERIFY(!policy.sync(io, true)["deviceSelected"].toBool());
        QCOMPARE(io.read("audio-device"), receiver.device);
        io.reject.clear();
        policy.sync(io, true);
        QCOMPARE(io.read("audio-device"), "auto");
    }

    void decodedFallback()
    {
        Fake io;
        MpvOutput::Policy policy;
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        const int writes = io.writes;
        // An old PCM AO, an absent AO and a decoder starting up are inconclusive.
        QCOMPARE(policy.sync(io, true)["audioOutput"].toString(), "pcm");
        io.values["current-ao"] = "";
        QVERIFY(policy.sync(io, true)["awaitingAudio"].toBool());
        io.values["audio-params/format"] = "spdif-ac3";
        const auto pending = policy.sync(io, true);
        QCOMPARE(pending["audioOutput"].toString(), "unknown");
        QVERIFY(pending["awaitingAudio"].toBool());
        QCOMPARE(pending["audioWaitTrack"].toString(), "2");
        io.values["current-ao"] = "wasapi";
        io.values["audio-out-params/format"] = "??";
        QCOMPARE(policy.sync(io, true)["audioOutput"].toString(), "unknown");
        QVERIFY(!policy.sync(io, true)["awaitingAudio"].toBool());
        io.values["audio-out-params/format"] = "s16";
        io.values["audio-params/format"] = "spdif-ac3";
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        QCOMPARE(io.writes, writes);
        io.values["audio-params/format"] = "floatp";
        auto status = policy.sync(io, true);
        QCOMPARE(status["audioDecision"].toString(), "pcm-fallback");
        QCOMPARE(status["audioOutput"].toString(), "pcm");
        QVERIFY(!status["audioAccepted"].toBool());
        QCOMPARE(io.read("audio-spdif"), "");
        QCOMPARE(io.read("aid"), "2");
        policy.refreshDevices();
        policy.sync(io, true);
        QCOMPARE(io.writes, writes + 1); // No track restart or retry.
        for (const QString &video : {QStringLiteral("hdr"), QStringLiteral("sdr")}) {
            policy.configure({video, receiver.device, receiver.codecs});
            status = policy.sync(io, true);
            QVERIFY(status["videoAccepted"].toBool());
            QCOMPARE(status["audioDecision"].toString(), "pcm-fallback");
            QCOMPARE(status["audioOutput"].toString(), "pcm");
            QCOMPARE(io.read("audio-spdif"), "");
            QCOMPARE(io.read("aid"), "2");
        }
        policy.configure({"sdr", receiver.device, receiver.codecs});
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        QCOMPARE(io.read("audio-spdif"), "ac3,truehd");
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "pcm-fallback");
        io.values["aid"] = "7";
        io.values["current-tracks/audio/codec"] = "truehd";
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        QCOMPARE(io.read("aid"), "7");
        io.values["audio-params/format"] = "spdif-truehd";
        io.values["audio-out-params/format"] = "spdif-truehd";
        QCOMPARE(policy.sync(io, true)["audioOutput"].toString(), "encoded");
        io.values["aid"] = "no";
        QCOMPARE(policy.sync(io, true)["audioOutput"].toString(), "unknown");
        QCOMPARE(io.read("aid"), "no");
        QCOMPARE(io.read("audio-spdif"), "");
    }

    void trackRecovery()
    {
        Fake io;
        io.rejectRestores = 1;
        QVERIFY(MpvOutput::Policy::refreshPcm(io));
        QCOMPARE(io.read("aid"), "2");
        MpvOutput::Policy policy;
        policy.configure(receiver);
        io.rejectRestores = 2;
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "track-restore-failed");
        QCOMPARE(io.read("audio-spdif"), "");
        QCOMPARE(io.read("aid"), "no");
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "reopen-failed");
        QCOMPARE(io.read("aid"), "2");
        const int writes = io.writes;
        policy.sync(io, true);
        QCOMPARE(io.writes, writes);
        policy.configure(receiver);
        io.rejectRestores = 2;
        policy.sync(io, true);
        io.values["aid"] = "4";
        io.values["current-tracks/audio/codec"] = "aac";
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "codec-unconfirmed");
        QCOMPARE(io.read("aid"), "4");
    }

    void reversibleTargets()
    {
        Fake io;
        const auto baseline = io.values;
        MpvOutput::Policy policy;
        policy.configure({"default", {}, {}});
        policy.sync(io, true);
        QCOMPARE(io.writes, 0);
        policy.configure({"hdr", {}, {}});
        auto status = policy.sync(io, true);
        QVERIFY(status["videoAccepted"].toBool());
        QCOMPARE(io.read("target-colorspace-hint"), "auto");
        QCOMPARE(io.read("target-colorspace-hint-mode"), "target");
        QCOMPARE(io.read("dither"), "fruit");
        QVERIFY(status["targetGamma"].toString().isEmpty());
        io.values["video-target-params/gamma"] = "pq";
        QCOMPARE(policy.sync(io, true)["targetGamma"].toString(), "pq");
        io.values["video-target-params/gamma"] = "bt.1886";
        QCOMPARE(policy.sync(io, true)["targetGamma"].toString(), "bt.1886");
        io.values.remove("video-target-params/gamma");
        io.values.remove("current-gpu-context");
        QCOMPARE(policy.sync(io, true)["videoDecision"].toString(), "tone-map");
        io.values["current-gpu-context"] = "d3d11";
        policy.configure({"sdr", {}, {}});
        QCOMPARE(policy.sync(io, true)["videoDecision"].toString(), "tone-map");
        QCOMPARE(io.read("target-trc"), "bt.1886");
        QCOMPARE(io.read("target-prim"), "bt.709");
        policy.sync(io, false);
        QCOMPARE(io.values, baseline);
        io.values["video-params/gamma"] = "bt.1886";
        policy.sync(io, true);
        QCOMPARE(io.read("target-trc"), "auto");
        io.values["video-params/gamma"] = "hlg";
        io.values["current-vo"] = "libmpv";
        policy.configure({"hdr", {}, {}});
        QCOMPARE(policy.sync(io, true)["videoDecision"].toString(), "tone-map");
        io.values.remove("current-vo");
        QVERIFY(!policy.sync(io, true)["videoAccepted"].toBool());
        QCOMPARE(io.read("target-trc"), "auto");
    }

    void optionalDitherRejection()
    {
        Fake io;
        io.reject = "dither";
        MpvOutput::Policy policy;
        policy.configure({"sdr", {}, {}});
        const auto status = policy.sync(io, true);
        QVERIFY(status["videoAccepted"].toBool());
        QCOMPARE(status["videoDecision"].toString(), "tone-map");
        QCOMPARE(io.read("target-prim"), "bt.709");
        QCOMPARE(io.read("target-trc"), "bt.1886");
        QCOMPARE(io.read("dither"), "no");
    }

    void rollback()
    {
        Fake io;
        const auto baseline = io.values;
        MpvOutput::Policy policy;
        policy.configure({"sdr", {}, {}});
        io.reject = "target-trc";
        QCOMPARE(policy.sync(io, true)["videoDecision"].toString(), "rejected:target-trc");
        QCOMPARE(io.values, baseline);
        const auto writes = io.writes;
        policy.sync(io, true);
        QCOMPARE(io.writes, writes);
        policy.sync(io, false);
        io.reject.clear();
        io.values.remove("target-peak");
        QVERIFY(!policy.sync(io, true)["videoAccepted"].toBool());
        QCOMPARE(io.read("hdr-compute-peak"), "no");
    }

    void receiverAndProcessing()
    {
        Fake io;
        MpvOutput::Policy policy;
        policy.configure(receiver);
        auto status = policy.sync(io, true);
        QVERIFY(status["audioAccepted"].toBool());
        QCOMPARE(status["audioFormat"].toString(), "float");
        QCOMPARE(status["audioOutput"].toString(), "pcm");
        QCOMPARE(io.read("audio-spdif"), "ac3,truehd");
        QCOMPARE(io.read("aid"), "2");
        const auto writes = io.writes;
        io.values["audio-out-params/format"] = "spdif-ac3";
        QCOMPARE(policy.sync(io, true)["audioFormat"].toString(), "spdif-ac3");
        QCOMPARE(policy.sync(io, true)["audioOutput"].toString(), "encoded");
        QCOMPARE(io.writes, writes);
        const MpvOutput::Options conflicts{{"af", "loudnorm"}, {"speed", "1.25"},
            {"mute", "yes"}, {"volume", "99"}, {"volume-gain", "1"}, {"replaygain", "track"},
            {"replaygain-fallback", "3"}, {"pitch", "0.9"}, {"lavfi-complex", "graph"}};
        for (auto it = conflicts.begin(); it != conflicts.end(); ++it) {
            auto old = io.values[it.key()];
            io.values[it.key()] = it.value();
            QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "processing");
            QCOMPARE(io.read("audio-spdif"), "");
            io.values[it.key()] = old;
            QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        }
        io.values["audio-device"] = "auto";
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "device-unconfirmed");
        QCOMPARE(io.read("audio-spdif"), "");
        io.values["audio-device"] = receiver.device;
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
        policy.configure(receiver);
        io.reject = "audio-spdif";
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
        QCOMPARE(io.read("audio-spdif"), "");
        io.reject.clear();
        policy.configure(receiver);
        policy.sync(io, true);
        policy.sync(io, false);
        QCOMPARE(io.read("audio-spdif"), "");
    }

    void failedRestoration()
    {
        Fake io;
        MpvOutput::Policy policy;
        policy.configure({"sdr", {}, {}});
        policy.sync(io, true);
        io.reject = "target-prim";
        QCOMPARE(policy.sync(io, false)["videoDecision"].toString(), "restore-failed:target-prim");
        io.reject.clear();
        policy.sync(io, false);
        QCOMPARE(io.read("target-prim"), "auto");
        policy.configure(receiver);
        io.values["current-tracks/audio/codec"] = "aac";
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "codec-unconfirmed");
        io.values["current-tracks/audio/codec"] = "ac3";
        io.values["current-ao"] = "null";
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
        io.values["current-ao"] = "wasapi";
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "device-unconfirmed");
        policy.configure(receiver);
        io.reject = "aid";
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "track-restore-failed");
        QCOMPARE(io.read("audio-spdif"), "");
        io.reject.clear();
        policy.configure(receiver);
        QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
        io.values["current-ao"] = "other";
        QCOMPARE(policy.sync(io, true)["audioDecision"].toString(), "device-unconfirmed");
        QCOMPARE(io.read("audio-spdif"), "");
        io.values["current-ao"] = "wasapi";
        QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
    }

    void realCore()
    {
        auto *handle = mpv_create();
        QVERIFY(handle);
        auto cleanup = qScopeGuard([&] { mpv_terminate_destroy(handle); });
        QVERIFY(mpv_initialize(handle) >= 0);
        MpvOutput::Core core{handle};
        MpvOutput::Overrides options;
        const MpvOutput::Options wanted{{"audio-spdif", "ac3,eac3,truehd"}, {"target-trc", "bt.1886"},
            {"target-prim", "bt.709"}, {"tone-mapping", "auto"}};
        MpvOutput::Options initial;
        for (auto key : wanted.keys())
            initial[key] = core.read(key);
        qInfo() << core.read("mpv-version") << "initial" << initial;
        QVERIFY(options.update(core, wanted).isEmpty());
        for (auto key : wanted.keys())
            QCOMPARE(core.read(key), wanted[key]);
        qInfo() << "matched" << wanted;
        QVERIFY(options.update(core, {}).isEmpty());
        for (auto key : wanted.keys())
            QCOMPARE(core.read(key), initial[key]);
        QVERIFY(!options.update(core, {{"target-trc", "invalid-transfer"}}).isEmpty());
    }

    void realDecoderOnNullSink()
    {
        const auto ac3 = qgetenv("COLOSSEUM_TEST_AC3");
        if (ac3.isEmpty())
            QSKIP("Set COLOSSEUM_TEST_AC3 to a local AC-3 clip");
        // Substitute only the eligibility inputs. All writes, track changes,
        // decoded/encoded format observations and playback use libmpv.
        struct TestSink : MpvOutput::Core {
            QVariantMap devices() const { return {{receiver.device, "Test sink"}}; }
            QString read(const char *key) const
            {
                if (qstrcmp(key, "audio-device") == 0)
                    return receiver.device;
                if (qstrcmp(key, "current-ao") == 0 && Core::read(key) == "null")
                    return "wasapi";
                return Core::read(key);
            }
        };
        TestSink io{mpv_create()};
        QVERIFY(io.handle);
        auto cleanup = qScopeGuard([&] { mpv_terminate_destroy(io.handle); });
        QVERIFY(mpv_set_option_string(io.handle, "ao", "null") >= 0);
        QVERIFY(mpv_initialize(io.handle) >= 0);
        const char *args[] = {"loadfile", ac3.constData(), nullptr};
        QVERIFY(mpv_command(io.handle, args) >= 0);
        QTRY_COMPARE(io.Core::read("current-ao"), "null");
        const auto track = io.read("aid");
        const auto channels = io.read("audio-out-params/channel-count");
        QVERIFY(channels.toInt() > 0);
        MpvOutput::Policy policy;
        policy.configure(receiver);
        auto format = [&] { return policy.sync(io, true)["audioFormat"].toString(); };
        QTRY_COMPARE(format(), "spdif-ac3");
        qInfo() << "Simulated eligibility, null sink:" << format();
        QVERIFY(io.write("volume", "70"));
        QTRY_VERIFY(!format().isEmpty() && !format().startsWith("spdif-"));
        qInfo() << "Volume 70:" << format();
        QCOMPARE(io.read("audio-spdif"), "");
        QVERIFY(io.write("volume", "100"));
        QTRY_COMPARE(format(), "spdif-ac3");
        qInfo() << "Volume 100:" << format();
        // Make the null sink refuse AC-3 by forcing its actual format to
        // float. mpv can either retry PCM itself or leave the AO unopened.
        QVERIFY(io.write("ao-null-format", "float"));
        QVERIFY(io.write("aid", "no"));
        QVERIFY(io.write("aid", track));
        QTRY_COMPARE(policy.sync(io, true)["audioDecision"].toString(), "pcm-fallback");
        QTRY_COMPARE(format(), "float");
        QCOMPARE(io.read("aid"), track);
        QCOMPARE(io.read("audio-spdif"), "");
        QCOMPARE(io.read("audio-out-params/channel-count"), channels);
        policy.refreshDevices();
        QCOMPARE(policy.sync(io, true)["audioOutput"].toString(), "pcm");
        const double position = io.read("time-pos").toDouble();
        QTRY_VERIFY(io.read("time-pos").toDouble() > position);
        policy.configure({"default", {}, {}});
        QTRY_VERIFY(!format().isEmpty() && !format().startsWith("spdif-"));
        QCOMPARE(io.read("aid"), track);
        QCOMPARE(io.Core::read("current-ao"), "null");
        QCOMPARE(io.read("audio-spdif"), "");
        qInfo() << "Default:" << format();
    }

    void realPlayer()
    {
        QQuickWindow window;
        auto *item = new MpvItem(window.contentItem());
        item->setSize({320, 240});
        item->setProperty("ao", "null");
        window.resize(320, 240);
        window.show();
        QVERIFY(QTest::qWaitForWindowExposed(&window));
        QVERIFY(!item->configureOutput("invalid", {}, {}));
        QVERIFY(!item->configureOutput("hdr", "auto", {"atmos"}));
        QVERIFY(item->configureOutput("hdr", "auto", {"ac3"}));
        item->applyPlaybackProfile();
        item->loadFile(QStringLiteral(VAULT_FIXTURES_DIR "/media/tiny-audio.m4a"));
        auto value = [&](const char *key) { return item->outputStatus().value(key).toString(); };
        QTRY_COMPARE(value("ao"), "null");
        QTRY_VERIFY(!value("audioFormat").isEmpty());
        qInfo() << item->outputStatus();
        QVERIFY(!item->outputStatus()["audioAccepted"].toBool());
        QCOMPARE(value("audioDecision"), "device-unconfirmed");
        item->refreshAudioOutput();
        item->setAudioNormalization("light");
        auto filterName = [&] {
            return item->getProperty("af").toList().value(0).toMap().value("name").toString();
        };
        item->setAudioNormalization("dialogue");
        QTRY_COMPARE(filterName(), "equalizer");
        item->setAudioNormalization("night");
        QTRY_COMPARE(filterName(), "acompressor");
        item->setAudioNormalization("off");
        QTRY_VERIFY(item->getProperty("af").toList().isEmpty());
        QVERIFY(item->configureOutput("default", {}, {}));
        QTRY_COMPARE(value("videoRequested"), "default");
    }

    void nativeVideoSample()
    {
        const auto clip = qEnvironmentVariable("COLOSSEUM_TEST_SDR");
        if (clip.isEmpty() || !MpvItem::nativeVideoAvailable())
            QSKIP("Requires native video and COLOSSEUM_TEST_SDR");
        QQuickWindow window;
        auto *item = new MpvItem(window.contentItem());
        item->setSize({320, 180});
        window.resize(320, 180);
        window.create();
        QVERIFY(item->enableNativeVideo(&window));
        window.show();
        QVERIFY(QTest::qWaitForWindowExposed(&window));
        item->loadFile(clip);
        QTRY_VERIFY(item->decodedWidth() > 0 && item->position() > 0.2);
        QSignalSpy samples(item, &MpvItem::videoSampleReady);
        QVERIFY(item->requestVideoSample());
        QVERIFY(!item->requestVideoSample());
        QTRY_COMPARE(samples.size(), 1);
        const auto image = samples.first().first().value<QImage>();
        QVERIFY(!image.isNull());
        QVERIFY(image.width() <= 320 && image.height() <= 240);
        QVERIFY(image.pixelColor(25, 70) != image.pixelColor(210, 70));
        item->stopPlayback();
    }

    void realVideo()
    {
        const auto pq = qEnvironmentVariable("COLOSSEUM_TEST_PQ");
        const auto sdr = qEnvironmentVariable("COLOSSEUM_TEST_SDR");
        if (pq.isEmpty() || sdr.isEmpty())
            QSKIP("Set COLOSSEUM_TEST_PQ and COLOSSEUM_TEST_SDR to local test clips");
        QQuickWindow window;
        auto *item = new MpvItem(window.contentItem());
        item->setSize({320, 240});
        item->setProperty("ao", "null");
        window.resize(320, 240);
        window.show();
        QVERIFY(QTest::qWaitForWindowExposed(&window));
        item->applyPlaybackProfile();
        QVERIFY(item->configureOutput("sdr", {}, {}));
        connect(item, &MpvItem::outputStatusChanged, item, [item] { qInfo() << item->outputStatus(); });
        QSignalSpy errors(item, &MpvItem::playbackError);
        item->loadFile(pq);
        auto value = [&](const char *key) { return item->outputStatus().value(key).toString(); };
        QTRY_COMPARE(value("videoDecision"), "tone-map");
        QTRY_VERIFY(item->decodedWidth() > 0 && item->position() > 0.2);
        QCOMPARE(item->playbackStat("videoTransfer").toString(), "pq");
        QCOMPARE(item->sourceVideo().value("transfer").toString(), "pq");
        QSignalSpy batches(item, &MpvItem::playbackStatsReady);
        item->requestPlaybackStatsAsync();
        QTRY_COMPARE(batches.size(), 1);
        QCOMPARE(item->playbackDiagnostics().value("sourceHdr").toString(), "HDR (PQ)");
        QVERIFY(item->playbackDiagnostics().contains("droppedFrames"));
        QVERIFY(!item->sourceVideo().contains("dolbyVisionProfile"));
        QVERIFY(!item->sourceVideo().value("codec").toString().isEmpty());
        QVERIFY(item->sourceVideo().value("height").toInt() > 0);
        QCOMPARE(item->getProperty("dither").toString(), "fruit");
        QCOMPARE(item->getProperty("target-trc").toString(), "bt.1886");
        item->applyPlaybackProfile();
        QTRY_COMPARE(item->getProperty("hdr-compute-peak").toString(), "auto");
        QTRY_COMPARE(item->getProperty("dither").toString(), "fruit");
        QTRY_COMPARE(item->getProperty("target-prim").toString(), "bt.709");
        item->loadFile(sdr);
        QVERIFY(item->sourceVideo().isEmpty());
        QTRY_COMPARE(value("videoDecision"), "sdr-source");
        QCOMPARE(item->getProperty("target-trc").toString(), "auto");
        QCOMPARE(item->getProperty("hdr-compute-peak"), QVariant(false));
        QCOMPARE(item->getProperty("dither"), QVariant(false));
        QTRY_VERIFY(item->decodedWidth() > 0 && item->position() > 0.2);
        item->stopPlayback();
        QTRY_COMPARE(value("videoDecision"), "idle");
        QTRY_VERIFY(item->sourceVideo().isEmpty());
        QVERIFY(item->playbackDiagnostics().isEmpty());
        QVERIFY(errors.isEmpty());
    }
};

int main(int argc, char **argv)
{
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    QGuiApplication app(argc, argv);
    tst_mpvoutput test;
    return QTest::qExec(&test, argc, argv);
}

#include "tst_mpvoutput.moc"
