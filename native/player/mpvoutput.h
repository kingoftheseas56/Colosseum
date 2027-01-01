#pragma once

#include <QElapsedTimer>
#include <QMap>
#include <QStringList>
#include <QVariantMap>
#include <mpv/client.h>

// Controller-thread only. Null strings mean unavailable, empty strings are
// valid option values (notably af and audio-spdif).
namespace MpvOutput {
struct Core {
    mpv_handle *handle;

    QString read(const char *key) const
    {
        char *raw = mpv_get_property_string(handle, key);
        const auto value = raw ? QString::fromUtf8(raw) : QString();
        mpv_free(raw);
        return value;
    }

    bool write(const char *key, const QString &value) const
    {
        return mpv_set_property_string(handle, key, value.toUtf8().constData()) >= 0;
    }

    QVariantMap devices() const
    {
        QVariantMap names;
        mpv_node list{};
        if (mpv_get_property(handle, "audio-device-list", MPV_FORMAT_NODE, &list) < 0)
            return names;
        if (list.format == MPV_FORMAT_NODE_ARRAY) {
            for (int i = 0; i < list.u.list->num; ++i) {
                const auto &entry = list.u.list->values[i];
                if (entry.format != MPV_FORMAT_NODE_MAP)
                    continue;
                QString id, label;
                const auto *fields = entry.u.list;
                for (int j = 0; j < fields->num; ++j) {
                    if (fields->values[j].format != MPV_FORMAT_STRING)
                        continue;
                    if (qstrcmp(fields->keys[j], "name") == 0)
                        id = QString::fromUtf8(fields->values[j].u.string);
                    if (qstrcmp(fields->keys[j], "description") == 0)
                        label = QString::fromUtf8(fields->values[j].u.string);
                }
                if (id.indexOf('/') > 0 && !id.endsWith('/') && !id.endsWith("/default") && !id.endsWith("/auto"))
                    names.insert(id, label.isEmpty() ? id : label);
            }
        }
        mpv_free_node_contents(&list);
        return names;
    }
};

struct Request {
    QString video;
    QString device;
    QStringList codecs;
};

using Options = QMap<QByteArray, QString>;

// Snapshot only options we take over. Never claim success on write alone.
// Keep failed restores pending for the next boundary.
class Overrides {
    Options original;
    Options applied;
    Options rejected;
    QString error;

public:
    void checkSavedDevice(const QVariantMap &devices)
    {
        auto saved = original.find("audio-device");
        if (saved != original.end() && !devices.contains(saved.value()))
            saved.value() = "auto";
    }

    template<class IO>
    QString update(IO &io, const Options &wanted)
    {
        if (!wanted.isEmpty() && wanted == rejected && original.isEmpty())
            return error;
        if (wanted == applied && !applied.isEmpty()) {
            bool intact = true;
            for (auto it = applied.cbegin(); it != applied.cend(); ++it)
                intact &= io.read(it.key().constData()) == it.value();
            if (intact)
                return {};
        }
        applied.clear();
        rejected.clear();
        error.clear();
        restore(io);
        if (!original.isEmpty())
            return error;
        for (auto it = wanted.cbegin(); it != wanted.cend(); ++it) {
            const char *key = it.key().constData();
            const auto old = io.read(key);
            if (!old.isNull() && old == it.value())
                continue;
            if (!old.isNull() && io.write(key, it.value())) {
                original.insert(it.key(), old);
                if (io.read(key) == it.value())
                    continue;
            }
            error = QStringLiteral("rejected:") + QString::fromLatin1(key);
            rejected = wanted;
            restore(io);
            return error;
        }
        applied = wanted;
        return {};
    }

private:
    template<class IO>
    void restore(IO &io)
    {
        for (auto it = original.begin(); it != original.end();) {
            const char *key = it.key().constData();
            if (io.write(key, it.value()) && io.read(key) == it.value()) {
                it = original.erase(it);
            } else {
                error = QStringLiteral("restore-failed:") + QString::fromLatin1(key);
                ++it;
            }
        }
    }
};

inline bool hdr(const QString &gamma)
{
    return gamma == "pq" || gamma == "hlg";
}

class Policy {
    Request request;
    Overrides video;
    Overrides dither;
    Overrides route;
    QVariantMap devices;
    bool refresh = true;
    bool routePending = true;
    QString routeFailure;
    bool ownsAudio = false;
    bool confirmed = false;
    QString audioFailure;
    QString lastTrack;
    QString restoreTrack;
    QElapsedTimer missingOutput;

public:
    bool deviceChanged = false;
    void refreshDevices() { refresh = true; }
    bool managesAudio() const { return ownsAudio; }

    // A parked PCM device may need a fresh connection. If the first
    // reselection fails, retry only while our own deselection is still active.
    template<class IO>
    static bool refreshPcm(IO &io)
    {
        const auto track = io.read("aid");
        const auto encoded = io.read("audio-spdif");
        if (track.toInt() <= 0 || encoded.isNull() || !encoded.isEmpty())
            return true;
        if (reopen(io, track))
            return true;
        return io.read("aid") == "no" && io.write("aid", track) && io.read("aid") == track;
    }

    void configure(const Request &next)
    {
        // A picture-only change does not rearm the same receiver. Reapplying
        // the same request still allows an explicit retry of the audio route.
        if (request.video != next.video && request.device == next.device && request.codecs == next.codecs) {
            request.video = next.video;
            return;
        }
        routePending = true;
        if (request.device != next.device)
            confirmed = false;
        request = next;
        deviceChanged = false;
        audioFailure.clear();
    }

    template<class IO>
    QVariantMap sync(IO &io, bool loaded)
    {
        QVariantMap result{{"videoRequested", request.video}, {"deviceRequested", request.device},
                           {"codecsRequested", request.codecs}};
        const auto vo = loaded ? io.read("current-vo") : QString();
        const auto source = loaded && io.read("vid").toInt() > 0
            ? io.read("video-params/gamma") : QString();
        const auto context = vo == "gpu-next" ? io.read("current-gpu-context") : QString();
        const bool autoTarget = context == "d3d11" || context == "winvk"
            || context == "wayland" || context == "waylandvk";
        Options wanted;
        QString decision = loaded ? "default" : "idle";
        if (loaded && request.video != "default") {
            if (source.isEmpty()) {
                decision = "source-unknown";
            } else if (!hdr(source)) {
                decision = "sdr-source";
            } else if (request.video == "hdr" && autoTarget) {
                // mpv 0.42 auto only signals a colorspace for known display
                // parameters. Never force PQ on an unverified swapchain.
                wanted = {{"target-colorspace-hint", "auto"}, {"target-colorspace-hint-mode", "target"},
                          {"target-trc", "auto"}, {"target-prim", "auto"}, {"target-peak", "auto"},
                          {"hdr-compute-peak", "auto"}, {"tone-mapping", "auto"}};
                decision = "auto-target";
            } else if (vo == "gpu-next" || vo == "gpu" || vo == "libmpv") {
                wanted = {{"target-prim", "bt.709"}, {"target-trc", "bt.1886"},
                          {"tone-mapping", "auto"}, {"target-peak", "auto"}};
                if (vo == "gpu-next")
                    wanted.insert("target-colorspace-hint", "no");
                wanted.insert("hdr-compute-peak", "auto");
                decision = "tone-map";
            } else {
                decision = "renderer-unsupported";
            }
        }
        const auto failure = video.update(io, wanted);
        // The low-cost playback profile disables dithering. Restore mpv's
        // normal dither for an explicit HDR conversion, then give it back on
        // SDR or default playback. An unsupported dither must not undo mapping.
        const bool converting = failure.isEmpty() && !wanted.isEmpty();
        dither.update(io, converting ? Options{{"dither", "fruit"}} : Options{});
        result["videoDecision"] = failure.isEmpty() ? decision : failure;
        result["videoAccepted"] = converting;
        result["vo"] = vo;
        result["gpuContext"] = context;
        result["sourceGamma"] = source;
        // VO readback is distinct from source metadata and physical panel state.
        result["targetGamma"] = source.isEmpty() ? QString() : io.read("video-target-params/gamma");
        // Enumeration may query hardware. Only repeat it on a device-list event.
        if (refresh) {
            const auto next = io.devices();
            // A duplicate notification, a window restore or a change to an
            // unrelated endpoint says nothing about this receiver.
            if (confirmed && next.value(request.device) != devices.value(request.device))
                deviceChanged = true;
            devices = next;
            refresh = false;
            routePending = true;
        }
        result["devices"] = devices;
        const bool named = devices.contains(request.device);
        const bool lost = !named && !request.device.isEmpty() && request.device != "auto"
            && io.read("audio-device") == request.device;
        if (confirmed && (!named || io.read("audio-device") != request.device))
            deviceChanged = true;
        if (routePending) {
            // Never transfer an encoded stream to another endpoint.
            QString parked;
            if (ownsAudio && lost && loaded && io.read("aid").toInt() > 0) {
                // Stop the encoded decoder before moving the route. Opening
                // PCM on the vanished endpoint can leave mpv without an AO.
                const auto track = io.read("aid");
                if (io.write("aid", "no") && io.read("aid") == "no") {
                    parked = track;
                    clearAudio(io);
                }
            } else if (ownsAudio && (!named || io.read("audio-device") != request.device))
                audio(io, loaded, false);
            const auto spdif = io.read("audio-spdif");
            if (!ownsAudio && !spdif.isNull() && spdif.isEmpty()) {
                Options desired;
                if (named)
                    desired.insert("audio-device", request.device);
                if (lost)
                    route.checkSavedDevice(devices);
                const bool retrying = routeFailure == "restore-failed:audio-device";
                routeFailure = route.update(io, desired);
                // The endpoint may have been selected before we took over.
                // In that case there is no previous route to restore.
                if (!named && !request.device.isEmpty() && request.device != "auto"
                    && io.read("audio-device") == request.device && routeFailure.isEmpty()
                    && (!io.write("audio-device", "auto") || io.read("audio-device") != "auto"))
                    routeFailure = "restore-failed:audio-device";
                routePending = !retrying && routeFailure == "restore-failed:audio-device";
                if (lost && loaded && parked.isEmpty() && routeFailure.isEmpty())
                    refreshPcm(io);
            }
            if (!parked.isEmpty() && io.read("aid") == "no"
                && (!io.write("aid", parked) || io.read("aid") != parked))
                restoreTrack = parked;
        }
        const auto device = io.read("audio-device");
        const bool selected = named && routeFailure.isEmpty() && device == request.device;
        result["deviceSelected"] = selected;
        const auto reason = audio(io, loaded, selected);
        result["receiverAvailable"] = selected && reason != "unmanaged-spdif"
            && supported(io.read("current-ao"), device);
        if (result["receiverAvailable"].toBool() && !deviceChanged && !request.codecs.isEmpty())
            confirmed = true;
        result["deviceChanged"] = deviceChanged;
        result["audioDecision"] = reason;
        result["audioAccepted"] = reason == "allow-listed";
        result["awaitingAudio"] = missingOutput.isValid();
        result["audioWaitTrack"] = missingOutput.isValid() ? lastTrack : QString();
        result["ao"] = loaded ? io.read("current-ao") : QString();
        result["deviceOption"] = io.read("audio-device");
        result["spdifOption"] = io.read("audio-spdif");
        const auto format = loaded && io.read("aid").toInt() > 0 && !result["ao"].toString().isEmpty()
            ? io.read("audio-out-params/format") : QString();
        result["audioFormat"] = format;
        // A successful option can still yield PCM after mpv's AO fallback.
        // Report only the format delivered to the AO, never receiver lock.
        result["audioOutput"] = format.startsWith("spdif-") ? "encoded"
            : pcm(format) ? "pcm" : "unknown";
        return result;
    }

private:
    static bool pcm(const QString &format)
    {
        static const QStringList formats{"u8", "s16", "s32", "s64", "float", "double",
                                         "u8p", "s16p", "s32p", "s64p", "floatp", "doublep"};
        return formats.contains(format);
    }

    template<class IO>
    QString audio(IO &io, bool loaded, bool selected)
    {
        if (!restoreTrack.isEmpty()) {
            // Retry a failed restore once, only if our own deselection is
            // still in effect. Never carry a track ID across files.
            const auto pending = restoreTrack;
            restoreTrack.clear();
            if (loaded && io.read("aid") == "no"
                && (!io.write("aid", pending) || io.read("aid") != pending))
                return "track-restore-failed";
        }
        if (!ownsAudio && request.codecs.isEmpty())
            return "default";
        const auto track = loaded ? io.read("aid") : QString();
        if (track != lastTrack) {
            lastTrack = track;
            audioFailure.clear();
            missingOutput.invalidate();
        }
        const auto device = io.read("audio-device");
        if (!selected || device != request.device)
            deviceChanged = true;
        const auto current = io.read("audio-spdif");
        if (current.isNull() || (!ownsAudio && !current.isEmpty())) {
            missingOutput.invalidate();
            return "unmanaged-spdif";
        }
        const auto ao = io.read("current-ao");
        if ((ownsAudio || confirmed) && !ao.isEmpty() && !supported(ao, device))
            deviceChanged = true;
        const auto codec = loaded ? io.read("current-tracks/audio/codec") : QString();

        QString reason;
        if (!loaded || request.codecs.isEmpty())
            reason = loaded ? "default" : "idle";
        else if (deviceChanged || device.isEmpty() || device == "auto")
            reason = "device-unconfirmed";
        else if (track.toInt() <= 0)
            reason = "no-track";
        else if (!audioFailure.isEmpty())
            reason = audioFailure;
        else if (!compatible(io))
            reason = "processing";
        else if (!request.codecs.contains(codec) && !(codec == "dts" && request.codecs.contains("dts-hd")))
            reason = "codec-unconfirmed";
        else if (!ownsAudio && !supported(ao, device))
            reason = "output-unavailable";

        if (reason.isEmpty() && ownsAudio && ao.isEmpty()) {
            // A refused stream can leave no AO, no decoder format and
            // no more events. Allow normal reconfiguration to finish,
            // then reopen once as PCM on the controller's delayed sync.
            if (!missingOutput.isValid())
                missingOutput.start();
            if (missingOutput.elapsed() < 1500)
                return "allow-listed";
            audioFailure = "pcm-fallback";
            reason = audioFailure;
        }
        missingOutput.invalidate();
        if (reason.isEmpty() && ownsAudio && !ao.isEmpty() && pcm(io.read("audio-out-params/format"))
            && pcm(io.read("audio-params/format"))) {
            // mpv retries a refused bitstream as decoded audio. The AO alone
            // can still show the previous format during decoder startup.
            // Keep successful PCM playing and suppress retries on this track.
            audioFailure = "pcm-fallback";
            return clearAudio(io) ? audioFailure : QStringLiteral("restore-failed:audio-spdif");
        }

        const auto desired = reason.isEmpty() ? request.codecs.join(',') : QStringLiteral("");
        if (current != desired || (ownsAudio && current.isEmpty())) {
            const bool changed = io.write("audio-spdif", desired);
            const auto readback = io.read("audio-spdif");
            if (!changed || readback.isNull() || readback != desired) {
                audioFailure = "rejected:audio-spdif";
                if (!ownsAudio && !readback.isNull() && readback.isEmpty())
                    return audioFailure;
                if (!clearAudio(io))
                    return "restore-failed:audio-spdif";
                reason = audioFailure;
            } else {
                ownsAudio = !desired.isEmpty();
            }
            // audio-spdif selects a decoder. A live option write alone does
            // not recreate it. Keep the selected ID, including external tracks.
            if (track.toInt() > 0 && !reopen(io, track)) {
                audioFailure = "reopen-failed";
                const bool cleared = clearAudio(io);
                if (!io.write("aid", track) || io.read("aid") != track) {
                    if (cleared && io.read("aid") == "no")
                        restoreTrack = track;
                    return "track-restore-failed";
                }
                if (!cleared)
                    return "restore-failed:audio-spdif";
                return audioFailure;
            }
        }
        return reason.isEmpty() ? QStringLiteral("allow-listed") : reason;
    }

    template<class IO>
    bool clearAudio(IO &io)
    {
        const bool cleared = io.write("audio-spdif", "");
        const auto actual = io.read("audio-spdif");
        ownsAudio = !cleared || actual.isNull() || !actual.isEmpty();
        return !ownsAudio;
    }

    static bool supported(const QString &ao, const QString &device)
    {
        return (ao == "wasapi" || ao == "alsa" || ao == "coreaudio")
            && device.startsWith(ao + '/') && device.size() > ao.size() + 1;
    }

    template<class IO>
    static bool compatible(IO &io)
    {
        const auto af = io.read("af");
        const auto graph = io.read("lavfi-complex");
        auto zero = [&](const char *key) {
            bool ok = false;
            return io.read(key).toDouble(&ok) == 0 && ok;
        };
        return !af.isNull() && af.isEmpty() && !graph.isNull() && graph.isEmpty()
            && io.read("mute") == "no" && io.read("volume").toDouble() == 100
            && io.read("speed").toDouble() == 1 && io.read("pitch").toDouble() == 1
            && io.read("replaygain") == "no" && zero("volume-gain") && zero("replaygain-fallback");
    }

    template<class IO>
    static bool reopen(IO &io, const QString &track)
    {
        return io.write("aid", "no") && io.write("aid", track) && io.read("aid") == track;
    }
};
} // namespace MpvOutput
