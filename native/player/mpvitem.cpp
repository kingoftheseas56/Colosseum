// MpvItem implementation — lifted 1:1 from KDE mpvqt's video-player example.
#include "mpvitem.h"
#include "mpvoutput.h"
#include "mpvsourceprofiles.h"

#include <MpvController>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QRegularExpression>
#include <QQuickWindow>
#include <QSet>
#include <QThread>
#include <QThreadPool>
#include <QTemporaryDir>
#include <QUuid>
#include <QStandardPaths>
#include <QUrl>
#include <QtMath>
#include <chrono>
#include <functional>
#include <utility>

#include "mpvproperties.h"
#include "http_header_fields.h"
#include "mpvdisplay.h"
#include "mpvrefresh.h"

class RefreshWorker {
public:
    RefreshWorker() { pool.setMaxThreadCount(1); }
    MpvRefresh::Matcher matcher;
    QThreadPool pool; // drains before matcher destruction
};

#ifdef COLOSSEUM_MPV_X11
#include <QGuiApplication>
#if QT_CONFIG(xcb)
#define COLOSSEUM_MPV_XCB
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <xcb/xcb.h>
#include <cstdlib>
#endif
#endif

namespace {
// The loopback torrent server also feeds video. Limit buffering for just the
// audiobook entry, including a seek that has to reopen its HTTP resource.
QStringList loadCommand(MpvController *controller, const QString &path, QString options = {})
{
    QStringList args{QStringLiteral("loadfile"), path, QStringLiteral("replace")};
    if (path.startsWith(QStringLiteral("http://127.0.0.1:")) && path.endsWith(QStringLiteral("?audiobook=1"))) {
        if (!options.isEmpty()) options += QLatin1Char(',');
        options += QStringLiteral("stream-buffer-size=128KiB,demuxer-max-bytes=1MiB,cache-secs=20,"
                                  "demuxer-readahead-secs=20,network-timeout=65,demuxer-lavf-o=fflags=+fastseek");
        // Recent mpv builds have a separate HTTP cache, even when paused.
        if (controller->getProperty(QStringLiteral("options/curl-enabled")).toBool()) {
            options += QStringLiteral(",curl-buffer-size=128KiB");
            if (controller->getProperty(QStringLiteral("options/curl-max-request-size")).canConvert<qlonglong>())
                options += QStringLiteral(",curl-max-request-size=256KiB");
        }
    }
    if (!options.isEmpty()) {
        // mpv 0.38 inserted an index before the options. The Linux packages
        // still ship 0.37, which rejects an extra argument. Ask libmpv once.
        static const bool hasIndex = [controller] {
            const auto commands = controller->getProperty(QStringLiteral("command-list")).toList();
            for (const auto &command : commands) {
                const auto spec = command.toMap();
                if (spec.value(QStringLiteral("name")).toString() == QStringLiteral("loadfile"))
                    return spec.value(QStringLiteral("args")).toList().size() >= 4;
            }
            return true;
        }();
        if (hasIndex) args << QStringLiteral("-1");
        args << options;
    }
    return args;
}

#ifdef COLOSSEUM_MPV_XCB
xcb_connection_t *x11Connection()
{
    const auto *x11 = qGuiApp->nativeInterface<QNativeInterface::QX11Application>();
    return x11 ? x11->connection() : nullptr;
}

bool x11HasCompositor(xcb_connection_t *connection, xcb_window_t window)
{
    auto *geometry = xcb_get_geometry_reply(connection, xcb_get_geometry(connection, window), nullptr);
    if (!geometry)
        return false;
    const auto root = geometry->root;
    std::free(geometry);

    auto screen = xcb_setup_roots_iterator(xcb_get_setup(connection));
    int screenNumber = 0;
    while (screen.rem && screen.data->root != root) {
        ++screenNumber;
        xcb_screen_next(&screen);
    }
    if (!screen.rem)
        return false;

    const QByteArray name = QByteArrayLiteral("_NET_WM_CM_S") + QByteArray::number(screenNumber);
    auto *atom = xcb_intern_atom_reply(connection,
        xcb_intern_atom(connection, true, uint16_t(name.size()), name.constData()), nullptr);
    if (!atom)
        return false;
    const auto selection = atom->atom;
    std::free(atom);
    if (selection == XCB_ATOM_NONE)
        return false;

    auto *owner = xcb_get_selection_owner_reply(connection,
        xcb_get_selection_owner(connection, selection), nullptr);
    const bool composited = owner && owner->owner != XCB_WINDOW_NONE;
    std::free(owner);
    return composited;
}

bool x11HasAcceleratedOpenGL(QScreen *screen)
{
    QOpenGLContext context;
    context.setScreen(screen);
    if (!context.create())
        return false;

    QOffscreenSurface surface(screen);
    surface.setFormat(context.format());
    surface.create();
    auto *previous = QOpenGLContext::currentContext();
    auto *previousSurface = previous ? previous->surface() : nullptr;
    if (!context.makeCurrent(&surface))
        return false;
    const auto *rendererName = context.functions()->glGetString(GL_RENDERER);
    const QByteArray renderer = QByteArray(reinterpret_cast<const char *>(rendererName)).toLower();
    context.doneCurrent();
    if (previousSurface)
        previous->makeCurrent(previousSurface);

    // The native GPU output requires an accelerated renderer. Remote/headless
    // XCB can expose a compositor even when the only OpenGL driver is software.
    return !renderer.isEmpty() && !renderer.contains("llvmpipe")
        && !renderer.contains("softpipe") && !renderer.contains("swrast")
        && !renderer.contains("software rasterizer") && !renderer.contains("swiftshader");
}
#endif

qint64 monotonicMillisecondsSinceEpoch() noexcept
{
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

// screenshot-raw belongs to mpv only until the next event. Copy a small
// video-only image before returning, without touching the QML render surface.
constexpr quint64 sampleReply = 0x53414d50;
constexpr quint64 sceneReply = sampleReply + 1;
QImage videoSample(const mpv_event &event)
{
    if (event.error < 0 || !event.data)
        return {};
    const auto &result = static_cast<const mpv_event_command *>(event.data)->result;
    if (result.format != MPV_FORMAT_NODE_MAP || !result.u.list)
        return {};
    const auto &map = *result.u.list;
    qint64 width = 0, height = 0, stride = 0;
    const mpv_byte_array *pixels = nullptr;
    QImage::Format format = QImage::Format_Invalid;
    for (int i = 0; i < map.num; ++i) {
        const auto key = QByteArrayView(map.keys[i]);
        const auto &v = map.values[i];
        if (v.format == MPV_FORMAT_INT64) {
            if (key == "w") width = v.u.int64;
            if (key == "h") height = v.u.int64;
            if (key == "stride") stride = v.u.int64;
        } else if (key == "data" && v.format == MPV_FORMAT_BYTE_ARRAY) {
            pixels = v.u.ba;
        } else if (key == "format" && v.format == MPV_FORMAT_STRING) {
            const auto fmt = QByteArrayView(v.u.string);
            if (fmt == "bgr0" || fmt == "bgra") format = QImage::Format_RGB32;
            if (fmt == "rgb0" || fmt == "rgba") format = QImage::Format_RGBX8888;
        }
    }
    if (!pixels || !pixels->data || format == QImage::Format_Invalid
        || width <= 0 || height <= 0 || width > 16384 || height > 16384
        || stride < width * 4 || stride > 131072 || quint64(stride * height) > pixels->size)
        return {};
    const QImage borrowed(static_cast<const uchar *>(pixels->data), int(width), int(height),
                          stride, format);
    const QSize limit = event.reply_userdata == sceneReply ? QSize(960, 540) : QSize(320, 240);
    const QSize size = borrowed.size().scaled(limit.boundedTo(borrowed.size()), Qt::KeepAspectRatio);
    return size == borrowed.size() ? borrowed.copy() : borrowed.scaled(size);
}

// A second client on the SAME core preserves the native playback event payloads
// which MpvQt 1.2.0 discards. Do not consume MpvQt's own event queue.
class PlaybackEvents final : public QObject
{
public:
    PlaybackEvents(MpvController *controller, std::function<void(const mpv_event &)> handler)
        : QObject(controller), m_handler(std::move(handler))
    {
        m_client = mpv_create_client(controller->mpv(), "colosseum-playback");
        if (!m_client)
            qFatal("Could not create native playback event client");
        if (mpv_request_event(m_client, MPV_EVENT_SEEK, 1) < 0
            || mpv_request_event(m_client, MPV_EVENT_PLAYBACK_RESTART, 1) < 0) {
            qFatal("Could not subscribe to native playback seek events");
        }
        mpv_set_wakeup_callback(m_client, [](void *context) {
            auto *self = static_cast<PlaybackEvents *>(context);
            QMetaObject::invokeMethod(self, [self] { self->drain(); }, Qt::QueuedConnection);
        }, this);
    }

    ~PlaybackEvents() override
    {
        // libmpv serializes callback replacement with invocation on this client.
        // The QObject context remains alive until callbacks have been unregistered.
        mpv_set_wakeup_callback(m_client, nullptr, nullptr);
        mpv_destroy(m_client);
    }

    bool sample(bool forScene)
    {
        const char *args[]{"screenshot-raw", "video", nullptr};
        return mpv_command_async(m_client, forScene ? sceneReply : sampleReply, args) >= 0;
    }

    bool adaptiveVideo = false;

    void watchOutput()
    {
        for (const char *key : {"current-vo", "current-gpu-context", "video-params/gamma", "video-target-params/gamma",
                                "vid", "aid", "current-tracks/audio/codec", "audio-device", "current-ao",
                                "audio-params/format", "audio-out-params/format",
                                "volume", "volume-gain", "speed", "pitch", "mute", "af", "lavfi-complex",
                                "replaygain", "replaygain-fallback",
                                "audio-spdif", "hdr-compute-peak", "dither"}) {
            if (mpv_observe_property(m_client, 0, key, MPV_FORMAT_STRING) < 0)
                qWarning() << "[player] unavailable output observation" << key;
        }
    }

    void watchDevices()
    {
        if (!m_watchingDevices)
            m_watchingDevices = mpv_observe_property(m_client, 1, "audio-device-list", MPV_FORMAT_NODE) >= 0;
    }

    void drain()
    {
        for (;;) {
            const auto *event = mpv_wait_event(m_client, 0);
            if (event->event_id == MPV_EVENT_NONE)
                break;
            m_handler(*event);
        }
    }

private:
    bool m_watchingDevices{false};
    mpv_handle *m_client{nullptr};
    std::function<void(const mpv_event &)> m_handler;
};
}

MpvItem::MpvItem(QQuickItem *parent)
    : MpvAbstractItem(parent)
{
    observeProperty(MpvProperties::self()->MediaTitle, MPV_FORMAT_STRING);
    observeProperty(MpvProperties::self()->Position, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->Duration, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->Pause, MPV_FORMAT_FLAG);
    observeProperty(MpvProperties::self()->Volume, MPV_FORMAT_INT64);
    observeProperty(MpvProperties::self()->Mute, MPV_FORMAT_FLAG);
    observeProperty(MpvProperties::self()->Speed, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->TrackList, MPV_FORMAT_NODE);
    observeProperty(MpvProperties::self()->AudioId, MPV_FORMAT_STRING);
    observeProperty(MpvProperties::self()->SubtitleId, MPV_FORMAT_STRING);
    observeProperty(MpvProperties::self()->AudioDelay, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->SubDelay, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->Panscan, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->VideoZoom, MPV_FORMAT_DOUBLE);
    observeProperty(MpvProperties::self()->VideoAspectOverride, MPV_FORMAT_STRING);
    observeProperty(QStringLiteral("demuxer-cache-time"), MPV_FORMAT_DOUBLE);
    observeProperty(QStringLiteral("cache-buffering-state"), MPV_FORMAT_DOUBLE);
    observeProperty(QStringLiteral("seeking"), MPV_FORMAT_FLAG);
    observeProperty(QStringLiteral("chapter-list"), MPV_FORMAT_NODE);
    // Decoded-frame truth (J1-Video-Seam): the same two properties
    // MediaAdmissionProbe.cpp:59-60 observes on its own headless handle, mirrored here
    // on the live playing instance. Not part of the mpvproperties.h constant set —
    // ad-hoc string literals are the established pattern for this constructor's later
    // additions (see demuxer-cache-time/seeking/chapter-list just above).
    observeProperty(QStringLiteral("dwidth"), MPV_FORMAT_INT64);
    observeProperty(QStringLiteral("dheight"), MPV_FORMAT_INT64);

    setupConnections();

    // network-friendly defaults for streaming a torrent over local HTTP
    setProperty(QStringLiteral("cache"), QStringLiteral("yes"));
    setProperty(QStringLiteral("cache-pause"), QStringLiteral("yes"));
    setProperty(QStringLiteral("cache-secs"), QStringLiteral("60"));
    setProperty(QStringLiteral("demuxer-readahead-secs"), QStringLiteral("60"));
    setProperty(QStringLiteral("demuxer-max-bytes"), QStringLiteral("128MiB"));
    setProperty(QStringLiteral("demuxer-max-back-bytes"), QStringLiteral("32MiB"));
    setProperty(QStringLiteral("network-timeout"), QStringLiteral("600"));
    setProperty(QStringLiteral("stream-buffer-size"), QStringLiteral("32MiB"));
    setProperty(QStringLiteral("stream-lavf-o"),
                QStringLiteral("reconnect=1,reconnect_streamed=1,reconnect_delay_max=10,reconnect_on_network_error=1"));
    setProperty(QStringLiteral("user-agent"), QStringLiteral("VLC/3.0.20 LibVLC/3.0.20"));
    // Keep the ytdl hook OFF. Colosseum resolves its own sources and never wants yt-dlp; left on,
    // ytdl_hook would intercept http(s) URLs and install its OWN http-header-fields, clobbering the
    // Referer/Origin headers loadFileWithHeaders sets — silently, and only in the real app. (slice 1)
    setProperty(QStringLiteral("ytdl"), QStringLiteral("no"));
    setProperty(QStringLiteral("input-default-bindings"), QStringLiteral("no"));
    setProperty(QStringLiteral("input-cursor"), QStringLiteral("no"));
    setProperty(QStringLiteral("osc"), QStringLiteral("no"));
    setProperty(QStringLiteral("osd-level"), QStringLiteral("0"));
    setProperty(QStringLiteral("volume-max"), QStringLiteral("600"));
    // Loudness normalization is now a user choice applied via setAudioNormalization(), and
    // DEFAULTS OFF (smooth). The 2026-07-20 stutter audit proved always-on dynamic loudnorm
    // was the primary cause of dropped frames on weak hardware: it upsamples to 192kHz for
    // true-peak detection at ~65x the audio CPU. QML re-applies the persisted mode on load.
    // (docs/superpowers/specs/2026-07-20-colosseum-playback-stutter-audit.md)
    // Paused+minimized is our normal parked state (pause-on-minimize), and Windows reclaims
    // idle WASAPI streams (device switch / power-save / another player grabbing the device) —
    // the session then resumes into a dead AO with no sound until app restart (Hemanth,
    // long-standing). Feeding silence while paused keeps the stream alive and unreclaimed.
    setProperty(QStringLiteral("audio-stream-silence"), QStringLiteral("yes"));
    setProperty(QStringLiteral("embeddedfonts"), QStringLiteral("yes"));
    setProperty(QStringLiteral("sub-font-provider"), QStringLiteral("auto"));
    setProperty(QStringLiteral("hwdec"), QStringLiteral("auto-safe"));

    setPropertyAsync(QStringLiteral("volume"), 100, static_cast<int>(MpvItem::AsyncIds::SetVolume));
    getPropertyAsync(MpvProperties::self()->Volume, static_cast<int>(MpvItem::AsyncIds::GetVolume));
    m_gifTimer.setInterval(200);
    connect(this, &QQuickItem::windowChanged, this, &MpvItem::updateRefreshRate);
    connect(this, &QQuickItem::visibleChanged, this, &MpvItem::updateRefreshRate);
    connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this, [this] { setMatchRefreshRate(false); });
    connect(&m_gifTimer, &QTimer::timeout, this, &MpvItem::gifCaptureFrame);
}

QVariantMap MpvItem::capabilities() const
{
    QVariantMap caps;
    caps.insert(QStringLiteral("frameStepping"), true);
    caps.insert(QStringLiteral("frameCapture"), true);
    caps.insert(QStringLiteral("gifCapture"), true);
    caps.insert(QStringLiteral("audioDelay"), true);
    caps.insert(QStringLiteral("subtitleDelay"), true);
    caps.insert(QStringLiteral("videoTransform"), true);
    caps.insert(QStringLiteral("loudnessNormalization"), true);
    caps.insert(QStringLiteral("playbackStats"), true);
    caps.insert(QStringLiteral("subtitleStyling"), true);
    caps.insert(QStringLiteral("audioOutputRefresh"), true);
    caps.insert(QStringLiteral("pictureInPicture"), true);
    return caps;
}

bool MpvItem::nativeVideoAvailable()
{
#if defined(Q_OS_WIN)
    // Query the linked library at runtime. The stock MpvQt headers and DLL
    // remain usable and never select the separate controls window.
    return QQuickWindow::graphicsApi() == QSGRendererInterface::OpenGL
        && MpvAbstractItem::staticMetaObject.indexOfMethod("enableNativeD3D11(QWindow*)") >= 0;
#elif defined(COLOSSEUM_MPV_XCB)
    return QQuickWindow::graphicsApi() == QSGRendererInterface::OpenGL && x11Connection();
#else
    return false;
#endif
}

bool MpvItem::enableNativeVideo(QWindow *host)
{
    if (!host || !m_currentUrl.isEmpty() || !nativeVideoAvailable())
        return false;
#ifdef COLOSSEUM_MPV_XCB
    if (m_nativeVideoWindow)
        return m_nativeVideoWindow->parent() == host;
    auto *connection = x11Connection();
    if (!x11HasCompositor(connection, host->winId()) || !x11HasAcceleratedOpenGL(host->screen()))
        return false;

    auto surface = std::make_unique<QWindow>(host);
    surface->setFlag(Qt::WindowTransparentForInput);
    auto fitHost = [host, video = surface.get()] {
        video->setGeometry(QRect(QPoint(), host->size()));
    };
    fitHost();
    const qlonglong wid = surface->winId();
    if (!wid)
        return false;

    // Let mpv map and resize its child directly. Redirecting these requests to
    // Qt deadlocks if the GUI thread is waiting for mpv's first frame.
    const auto window = static_cast<xcb_window_t>(wid);
    auto *attrs = xcb_get_window_attributes_reply(connection, xcb_get_window_attributes(connection, window), nullptr);
    if (!attrs)
        return false;
    const uint32_t mask = attrs->your_event_mask & ~uint32_t(XCB_EVENT_MASK_SUBSTRUCTURE_REDIRECT);
    std::free(attrs);
    if (auto *error = xcb_request_check(connection, xcb_change_window_attributes_checked(
            connection, window, XCB_CW_EVENT_MASK, &mask))) {
        std::free(error);
        return false;
    }

    // The original controller still owns decoding, audio, subtitles and commands.
    // Choose its video output before the first file or Qt render context exists.
    struct Option {
        QString name;
        QVariant value;
        QVariant previous;
    };
    Option options[] = {
        {QStringLiteral("wid"), wid, {}},
        {QStringLiteral("gpu-api"), QStringLiteral("opengl"), {}},
        {QStringLiteral("gpu-context"), QStringLiteral("x11egl"), {}},
        {QStringLiteral("vo"), QStringLiteral("gpu"), {}}
    };
    for (auto &option : options) {
        option.previous = getProperty(option.name);
        if (setPropertyBlocking(option.name, option.value) < 0) {
            for (auto *prior = &option; prior != options;) {
                --prior;
                setPropertyBlocking(prior->name, prior->previous);
            }
            qWarning() << "[player] X11 native video unavailable, using Qt:" << option.name;
            return false;
        }
    }

    m_nativeVideoWindow = surface.release();
    connect(host, &QWindow::widthChanged, m_nativeVideoWindow, fitHost);
    connect(host, &QWindow::heightChanged, m_nativeVideoWindow, fitHost);
    // Keep the XID until MpvAbstractItem has joined the controller thread and
    // libmpv has torn down its child window. The host owns the surface as a fallback.
    connect(this, &QObject::destroyed, m_nativeVideoWindow, &QObject::deleteLater);
    qInfo() << "[player] native X11/EGL video enabled";
    return true;
#elif defined(Q_OS_WIN)
    bool enabled = false;
    QMetaObject::invokeMethod(this, "enableNativeD3D11", Qt::DirectConnection,
                              Q_RETURN_ARG(bool, enabled), Q_ARG(QWindow *, host));
    if (enabled) {
        m_displayHost = host;
        updateRefreshRate();
        connect(host, &QWindow::screenChanged, this, &MpvItem::refreshDisplay, Qt::UniqueConnection);
        refreshDisplay();
    }
    return enabled;
#else
    return false;
#endif
}

void MpvItem::setNativeVideoPageVisible(bool visible)
{
    if (m_nativeVideoWindow)
        m_nativeVideoWindow->setVisible(visible);
    updateRefreshRate();
}

MpvItem::~MpvItem()
{
    setMatchRefreshRate(false);
    // Retire the target under the same lock held by direct native adapters.
    // No in-flight adapter can touch derived state after this scope exits.
    {
        QMutexLocker lock(&m_decodeEvents->lifetime);
        m_decodeEvents->target = nullptr;
    }
    // MpvQt 1.2.0 MpvAbstractItem::~MpvAbstractItem quits and joins the
    // worker AFTER this derived destructor. Its QThread is a child of this item
    // and therefore still alive here, even if finished already deleted the
    // controller. Never dereference/post to that cross-thread controller here.
    // The shared state survives in PlaybackEvents; callbacks after retirement
    // see null, and the lock above has joined any callback already using us.
    Q_ASSERT(QThread::currentThread() == thread());
    Q_ASSERT(m_decodeWorker && m_decodeWorker != QThread::currentThread());
    // App quitting mid-encode: our parented QProcess would otherwise be killed mid-write,
    // leaving a truncated .gif posing as a saved clip and an orphaned %TEMP% frames dir.
    if (m_gifEncoding && m_gifEncodeProc) {
        m_gifEncodeProc->disconnect(this);           // our lambdas must not fire during teardown
        m_gifEncodeProc->kill();
        m_gifEncodeProc->waitForFinished(2000);      // teardown-only wait; Windows: cleanGifTemp fails while
                                                     // ffmpeg holds frames open, so kill-and-wait MUST precede cleanup
        if (!m_gifEncodeOutPath.isEmpty())
            QFile::remove(m_gifEncodeOutPath);        // never leave a truncated gif posing as a saved clip
        cleanGifTemp();
    }
}

void MpvItem::setupConnections()
{
    auto *controller = mpvController();
    m_decodeWorker = controller->thread();
    const auto state = m_decodeEvents;
    state->target = this;
    connect(controller, &MpvController::propertyChanged,
            this, &MpvItem::onPropertyChanged, Qt::QueuedConnection);
    connect(controller, &MpvController::asyncReply,
            this, &MpvItem::onAsyncReply, Qt::QueuedConnection);
    QMetaObject::invokeMethod(controller, [controller, state] {
        state->eventSource = new PlaybackEvents(controller, [state](const mpv_event &event) {
            QMutexLocker lock(&state->lifetime);
            if (state->target)
                state->target->handlePlaybackEvent(event);
        });
    }, Qt::QueuedConnection);
}

// File-local options expire with this entry, including on a switch to audio.
// Only refine luma when mpv is already scaling a small hardware-backed SDR
// frame. Leave chroma, output geometry and the HDR policy alone.
static void adaptVideo(MpvOutput::Core core, const QVariantMap &video)
{
    const int w = video.value("w").toInt(), h = video.value("h").toInt();
    const double fps = core.read("container-fps").toDouble();
    const auto vo = core.read("current-vo");
    const auto decoder = core.read("hwdec-current");
    const bool light = w > 0 && w <= 1280 && h > 0 && h <= 720 && fps > 0 && fps <= 30
        && video.value("gamma").toString() == "bt.1886"
        && !video.value("hw-pixelformat").toString().isEmpty()
        && (vo == "gpu" || vo == "gpu-next" || vo == "libmpv")
        && (decoder == "d3d11va" || decoder == "vaapi" || decoder == "nvdec"
            || decoder == "videotoolbox");
    const QString scale = light ? QStringLiteral("bicubic_fast") : QStringLiteral("bilinear");
    if (core.read("scale") != scale && !core.write("file-local-options/scale", scale))
        qWarning() << "[player] could not set file-local scale" << scale;

    // Budget one minute at the file average. Keep headroom for variable
    // bitrate and never increase the existing 128 MiB forward limit.
    if (core.read("demuxer-via-network") != "yes")
        return;
    const auto bytes = core.read("file-size").toLongLong();
    const double seconds = core.read("duration").toDouble();
    if (bytes <= 0 || !qIsFinite(seconds) || seconds <= 0)
        return;
    constexpr qint64 mib = 1024 * 1024;
    const auto budget = qint64(qBound(32.0, bytes * 60.0 / seconds / mib, 128.0)) * mib;
    if (budget < core.read("demuxer-max-bytes").toLongLong()
        && !core.write("file-local-options/demuxer-max-bytes", QString::number(budget)))
        qWarning() << "[player] could not limit file-local video cache";
}

void MpvItem::refreshDecodedDimensions()
{
    const auto &state = *m_decodeEvents;
    if (!state.started || !state.loaded || state.streamEntry != state.expectedEntry)
        return;
    auto *controller = mpvController();
    // The VO can retain its last frame for an audio-only replacement. Track
    // selection is a guard, not a source of either coordinate. Both coordinates
    // come from ONE native map: dw/dh are the documented dwidth/dheight aliases.
    const auto track = controller->getProperty(QStringLiteral("current-tracks/video")).toMap();
    const auto params = !track.isEmpty()
        ? controller->getProperty(QStringLiteral("video-out-params")).toMap() : QVariantMap();
    const int width = params.value(QStringLiteral("dw")).toInt();
    const int height = params.value(QStringLiteral("dh")).toInt();
    // Snapshot the source on reconfiguration. Display mode and renderer
    // output can differ from the film, especially when mapping HDR to SDR.
    QVariantMap source;
    if (width > 0 && height > 0) {
        const auto video = controller->getProperty(QStringLiteral("video-params")).toMap();
        const auto *events = static_cast<PlaybackEvents *>(state.eventSource);
        if (events && events->adaptiveVideo && !track.value("image").toBool()
            && !track.value("albumart").toBool())
            adaptVideo({controller->mpv()}, video);
        const auto hardware = video.value("hw-pixelformat").toString();
        source = {{"width", video.value("w")}, {"height", video.value("h")},
                  {"codec", track.value("codec")}, {"transfer", video.value("gamma")},
                  {"pixelFormat", hardware.isEmpty() ? video.value("pixelformat").toString() : hardware}};
        if (!track.value("image").toBool() && !track.value("albumart").toBool())
            source.insert("containerFps", controller->getProperty(QStringLiteral("container-fps")));
        const int profile = track.value("dolby-vision-profile").toInt();
        if (profile > 0)
            source.insert("dolbyVisionProfile", profile);
    }
    const auto generation = state.generation;
    QMetaObject::invokeMethod(this, [this, generation, width, height, source] {
        if (generation == m_decodeGeneration)
            setDecodedDimensions(width > 0 && height > 0 ? width : 0,
                                 width > 0 && height > 0 ? height : 0, source);
    }, Qt::QueuedConnection);
}

bool MpvItem::requestVideoSample(bool forScene)
{
    if (m_samplingVideo || m_currentUrl.isEmpty())
        return false;
    const auto state = m_decodeEvents;
    m_samplingVideo = QMetaObject::invokeMethod(mpvController(), [state, generation = m_decodeGeneration, forScene] {
        QMutexLocker lock(&state->lifetime);
        if (!state->target)
            return;
        auto *events = static_cast<PlaybackEvents *>(state->eventSource);
        if (events && state->loaded && state->started && state->generation == generation
            && events->sample(forScene))
            return;
        QMetaObject::invokeMethod(state->target, [item = state->target] {
            item->m_samplingVideo = false;
            Q_EMIT item->videoSampleReady({});
        }, Qt::QueuedConnection);
    }, Qt::QueuedConnection);
    return m_samplingVideo;
}

void MpvItem::handlePlaybackEvent(const mpv_event &event)
{
    Q_ASSERT(QThread::currentThread() == m_decodeWorker);
    auto &state = *m_decodeEvents;
    const auto generation = state.generation;
    if (event.event_id == MPV_EVENT_COMMAND_REPLY
        && (event.reply_userdata == sampleReply || event.reply_userdata == sceneReply)) {
        QMetaObject::invokeMethod(this, [this, generation, image = videoSample(event)] {
            m_samplingVideo = false;
            Q_EMIT videoSampleReady(generation == m_decodeGeneration ? image : QImage());
        }, Qt::QueuedConnection);
        return;
    }
    if (state.output && event.event_id == MPV_EVENT_PROPERTY_CHANGE && event.reply_userdata == 1)
        state.output->refreshDevices();
    if (state.output && (event.event_id == MPV_EVENT_PROPERTY_CHANGE
                         || event.event_id == MPV_EVENT_AUDIO_RECONFIG
                         || event.event_id == MPV_EVENT_PLAYBACK_RESTART))
        syncOutput();
    if (event.event_id == MPV_EVENT_START_FILE) {
        state.streamEntry = static_cast<mpv_event_start_file *>(event.data)->playlist_entry_id;
        // Preserve mpv's playlist expansion/automatic advancement within this
        // request. Only a matching END can authorize a successor; a replacement
        // boundary revokes that authorization before issuing the new command.
        if (state.acceptNextEntry)
            state.expectedEntry = state.streamEntry;
        state.acceptNextEntry = false;
        state.started = state.expectedEntry >= 0 && state.streamEntry == state.expectedEntry;
        state.loaded = false;
        state.reconfigured = false;
        if (state.started) {
            QMetaObject::invokeMethod(this, [this, generation] {
                if (generation == m_decodeGeneration)
                    Q_EMIT fileStarted();
            }, Qt::QueuedConnection);
        }
        return;
    }
    if (event.event_id == MPV_EVENT_END_FILE) {
        const auto &end = *static_cast<mpv_event_end_file *>(event.data);
        // END_FILE carries its OWN identity, including a late replacement stop,
        // EOF or error. It must never reset a newer stream's state.
        if (end.playlist_entry_id != state.expectedEntry || !state.started)
            return;
        qInfo().nospace() << "[player-end-file] generation=" << generation
                          << " entry=" << end.playlist_entry_id
                          << " reason=" << int(end.reason)
                          << " error=" << end.error
                          << " errorText=" << mpv_error_string(end.error);
        state.acceptNextEntry = end.reason == MPV_END_FILE_REASON_REDIRECT
            || end.reason == MPV_END_FILE_REASON_EOF || end.reason == MPV_END_FILE_REASON_ERROR;
        state.started = false;
        state.loaded = false;
        state.reconfigured = false;
        syncOutput();
        const QString reason = end.reason == MPV_END_FILE_REASON_EOF ? QStringLiteral("eof")
            : end.reason == MPV_END_FILE_REASON_STOP ? QStringLiteral("stop")
            : end.reason == MPV_END_FILE_REASON_ERROR ? QStringLiteral("error") : QString();
        if (reason.isEmpty())
            return;
        emitNativePlaybackEvent(QStringLiteral("ended-") + reason,
                                end.playlist_entry_id, generation);
        QMetaObject::invokeMethod(this, [this, generation, reason] {
            if (generation != m_decodeGeneration)
                return;
            clearServerSubtitles();
            setDecodedDimensions(0, 0);
            Q_EMIT endFile(reason);
            if (reason == QLatin1String("error"))
                Q_EMIT playbackError(QStringLiteral("unknown"), reason);
        }, Qt::QueuedConnection);
        return;
    }
    if (event.event_id == MPV_EVENT_SEEK
        || event.event_id == MPV_EVENT_PLAYBACK_RESTART) {
        if (!state.started || state.streamEntry < 0
            || state.streamEntry != state.expectedEntry) {
            return;
        }
        emitNativePlaybackEvent(
            event.event_id == MPV_EVENT_SEEK ? QStringLiteral("seek-start")
                                             : QStringLiteral("restart"),
            state.streamEntry, generation);
        return;
    }
    // Untagged-event invariant, verified against linked mpv 7b8915bc1:
    // loadfile.c:1766/1999/2073/2136/2239-2259 serializes START, LOADED,
    // video-chain teardown and END before playing the next entry. video.c:
    // 86/135/171/1047/1184 and command.c:8321 notify on that serialized core;
    // command.c:8151-8159 broadcasts synchronously. client.c:716-748 appends
    // under the client lock; :921-942 pops FIFO. No old producer posts a delayed
    // LOADED/RECONFIG after the next START. Teardown/idle RECONFIG can occur
    // outside START/END and is rejected here. This is per-client, not across
    // MpvQt's property client. See native_queue_entry_order's backlog assertions.
    // URL equality is deliberately irrelevant, including A -> B -> A.
    if (!state.started || state.streamEntry != state.expectedEntry)
        return;
    if (event.event_id == MPV_EVENT_FILE_LOADED) {
        state.loaded = true;
        syncOutput();
        emitNativePlaybackEvent(QStringLiteral("loaded"), state.streamEntry, generation);
        QMetaObject::invokeMethod(this, [this, generation] {
            if (generation == m_decodeGeneration) {
                loadServerSubtitles();
                Q_EMIT fileLoaded();
            }
        }, Qt::QueuedConnection);
        if (state.reconfigured)
            refreshDecodedDimensions();
        if (const auto serial = state.reopenSeekSerial) {
            state.reopenSeekSerial = 0;
            const auto fence = state.observationSerial.load();
            // loadfile's start option already positions the new demuxer. A
            // redundant seek here can block behind its first network read again.
            // Record the real FILE_LOADED boundary, then require a decoded
            // restart at the requested target in the session's seek ledger.
            emitNativePlaybackEvent(QStringLiteral("seek-loaded"), state.streamEntry, generation);
            QMetaObject::invokeMethod(this, [this, generation, serial, fence] {
                if (generation == m_decodeGeneration)
                    Q_EMIT trackedSeekReply(serial, true, generation, fence);
            }, Qt::QueuedConnection);
        }
    } else if (event.event_id == MPV_EVENT_VIDEO_RECONFIG) {
        state.reconfigured = true;
        syncOutput();
        refreshDecodedDimensions();
        QMetaObject::invokeMethod(this, [this, generation] {
            if (generation == m_decodeGeneration)
                Q_EMIT videoReconfig();
        }, Qt::QueuedConnection);
    }
}

void MpvItem::emitNativePlaybackEvent(const QString &kind, qint64 entryId,
                                     quint64 generation)
{
    Q_ASSERT(QThread::currentThread() == m_decodeWorker);
    auto *controller = mpvController();
    const qint64 monotonicMs = monotonicMillisecondsSinceEpoch();
    const quint64 observationSerial = ++m_decodeEvents->observationSerial;
    double position = controller->getProperty(MpvProperties::self()->Position).toDouble();
    double duration = controller->getProperty(MpvProperties::self()->Duration).toDouble();
    if (!qIsFinite(position) || position < 0.0)
        position = 0.0;
    if (!qIsFinite(duration) || duration < 0.0)
        duration = 0.0;

    QMetaObject::invokeMethod(this, [this, kind, entryId, position, duration,
                                     generation, monotonicMs, observationSerial] {
        if (generation == m_decodeGeneration) {
            Q_EMIT nativePlaybackEvent(kind, entryId, position, duration,
                                       generation, monotonicMs, observationSerial);
        }
    }, Qt::QueuedConnection);
}

void MpvItem::setDecodedDimensions(int width, int height, const QVariantMap &source)
{
    const bool resized = m_decodedWidth != width || m_decodedHeight != height;
    m_decodedWidth = width;
    m_decodedHeight = height;
    if (m_sourceVideo != source) {
        m_sourceVideo = source;
        updateRefreshRate();
        Q_EMIT sourceVideoChanged();
    }
    if (!height && !m_playbackDiagnostics.isEmpty()) {
        m_playbackDiagnostics.clear();
        Q_EMIT playbackDiagnosticsChanged();
    }
    if (resized)
        Q_EMIT decodedDimensionsChanged();
}

void MpvItem::onPropertyChanged(const QString &property, const QVariant &value)
{
    if (property == MpvProperties::self()->MediaTitle) {
        Q_EMIT mediaTitleChanged();

    } else if (property == MpvProperties::self()->Position) {
        const double next = value.toDouble();
        // A jump means a seek, not a playback tick: emit at once so a scrub never looks laggy.
        const bool jumped = qAbs(next - m_cachedPosition) > 0.5;
        m_cachedPosition = next;
        m_formattedPosition = formatTime(next);
        // The CACHE is always current above; only the signal is rate-limited. Re-notifying QML more
        // than ~10x/sec re-evaluates every binding that reads mpv.position (27 of them in
        // PlayerPage.qml) for motion no eye can see — the same needless-reactive-work shape as the
        // Continue-row cascade that was the 2026-07-29 video stutter.
        if (jumped || !m_positionEmitClock.isValid() || m_positionEmitClock.elapsed() >= 100) {
            m_positionEmitClock.restart();
            Q_EMIT positionChanged();
        }

    } else if (property == MpvProperties::self()->Duration) {
        m_cachedDuration = value.toDouble();
        m_formattedDuration = formatTime(m_cachedDuration);
        Q_EMIT durationChanged();

    } else if (property == MpvProperties::self()->Pause) {
        m_cachedPause = value.toBool();
        Q_EMIT pauseChanged();

    } else if (property == MpvProperties::self()->Volume) {
        m_cachedVolume = value.toInt();
        Q_EMIT volumeChanged();

    } else if (property == MpvProperties::self()->Mute) {
        Q_EMIT muteChanged();

    } else if (property == MpvProperties::self()->Speed) {
        m_cachedSpeed = value.toDouble();
        Q_EMIT speedChanged();

    } else if (property == MpvProperties::self()->TrackList) {
        m_trackList = value.toList();
        Q_EMIT trackListChanged();

    } else if (property == MpvProperties::self()->AudioId) {
        Q_EMIT audioTrackChanged();
        Q_EMIT trackListChanged();

    } else if (property == MpvProperties::self()->SubtitleId) {
        Q_EMIT subtitleTrackChanged();
        Q_EMIT trackListChanged();

    } else if (property == MpvProperties::self()->AudioDelay) {
        Q_EMIT audioDelayChanged();

    } else if (property == MpvProperties::self()->SubDelay) {
        Q_EMIT subDelayChanged();

    } else if (property == MpvProperties::self()->Panscan
               || property == MpvProperties::self()->VideoZoom
               || property == MpvProperties::self()->VideoAspectOverride) {
        Q_EMIT videoFillChanged();

    } else if (property == QLatin1String("demuxer-cache-time")) {
        m_cacheTime = value.toDouble();
        Q_EMIT cacheTimeChanged();

    } else if (property == QLatin1String("cache-buffering-state")) {
        m_cacheBufferingState = qBound(0.0, value.toDouble(), 100.0);
        Q_EMIT cacheBufferingStateChanged();

    } else if (property == QLatin1String("seeking")) {
        m_coreSeeking = value.toBool();
        Q_EMIT coreSeekingChanged();

    } else if (property == QLatin1String("chapter-list")) {
        QVariantList out;
        const QVariantList raw = value.toList();
        for (const QVariant &entry : raw) {
            const QVariantMap m = entry.toMap();
            const double start = m.value(QStringLiteral("time")).toDouble();
            QString title = m.value(QStringLiteral("title")).toString().trimmed();
            if (title.isEmpty())
                title = QStringLiteral("Chapter");
            QVariantMap normalized;
            normalized.insert(QStringLiteral("title"), title);
            normalized.insert(QStringLiteral("startSec"), start);
            out.append(normalized);
        }
        m_chapters = out;
        Q_EMIT chaptersChanged();
    }
}

void MpvItem::onAsyncReply(const QVariant &data, mpv_event event)
{
    // Stats batch replies encode their property index above the small enum ids.
    const int replyId = static_cast<int>(event.reply_userdata);
    const int batchBase = static_cast<int>(AsyncIds::StatsBatch);
    if (replyId >= batchBase && replyId < batchBase + m_statsBatchProperties.size()) {
        m_statsBatchValues.insert(m_statsBatchProperties.at(replyId - batchBase), data);
        if (--m_statsBatchPending <= 0) {
            m_statsBatchPending = 0;
            const auto stats = m_statsBatchValues;
            m_statsBatchValues.clear();
            m_statsBatchProperties.clear();
            if (m_statsGeneration != m_decodeGeneration || !m_decodedHeight)
                return;
            QVariantMap snapshot;
            auto copy = [&](const char *field, const char *name) {
                const auto value = stats.value(field);
                if (value.isValid() && !value.isNull())
                    snapshot.insert(name, value);
            };
            copy("frame-drop-count", "droppedFrames");
            copy("demuxer-cache-duration", "cacheSeconds");
            copy("hwdec-current", "hwdec");
            const auto audio = stats.value("current-tracks/audio").toMap();
            auto profile = [this](const QVariantMap &track) {
                bool ok = false;
                const int index = track.value("ff-index").toInt(&ok);
                return ok ? m_streamProfiles.value(index) : QString();
            };
            const auto immersive = profile(audio);
            const auto codec = audio.value("codec").toString().toUpper();
            if (!codec.isEmpty())
                snapshot["sourceAudio"] = immersive.isEmpty() ? codec : immersive + " (" + codec + ")";
            const int dv = m_sourceVideo.value("dolbyVisionProfile").toInt();
            const auto gamma = m_sourceVideo.value("transfer").toString();
            if (dv > 0)
                snapshot["sourceHdr"] = QStringLiteral("Dolby Vision P%1").arg(dv);
            else if (profile(stats.value("current-tracks/video").toMap()) == "HDR10+")
                snapshot["sourceHdr"] = QStringLiteral("HDR10+");
            else if (MpvOutput::hdr(gamma))
                snapshot["sourceHdr"] = QStringLiteral("HDR (%1)").arg(gamma.toUpper());
            if (snapshot != m_playbackDiagnostics) {
                m_playbackDiagnostics = snapshot;
                Q_EMIT playbackDiagnosticsChanged();
            }
            Q_EMIT playbackStatsReady(stats);
        }
        return;
    }
    switch (static_cast<AsyncIds>(event.reply_userdata)) {
    case AsyncIds::None:
    case AsyncIds::SetVolume:
        break;
    case AsyncIds::GetVolume:
    case AsyncIds::ExpandText:
        Q_UNUSED(data)
        break;
    }
}

QString MpvItem::formatTime(const double time) const
{
    int totalNumberOfSeconds = static_cast<int>(time);
    int seconds = totalNumberOfSeconds % 60;
    int minutes = (totalNumberOfSeconds / 60) % 60;
    int hours = (totalNumberOfSeconds / 60 / 60);

    QString timeString =
        QStringLiteral("%1:%2:%3").arg(hours, 2, 10, QLatin1Char('0')).arg(minutes, 2, 10, QLatin1Char('0')).arg(seconds, 2, 10, QLatin1Char('0'));

    return timeString;
}

void MpvItem::loadFile(const QString &file)
{
    // Clear any headers a prior loadFileWithHeaders installed BEFORE this load, so a header-carrying
    // source cannot leak its Referer/Origin into the next stream. This is why the clear lives here
    // and not in the caller. First line, before the same-URL short-circuit, so it runs on every
    // call including a same-URL reload. Empty node array = reset, not a no-op (verified in MpvQt
    // setNode + mpv option semantics). (Theatre House HTTP Source, slice 1.)
    setProperty(QStringLiteral("http-header-fields"), QStringList());
    issueLoadFile(file);
}

void MpvItem::loadFileWithHeaders(const QString &url, const QVariantMap &headers)
{
    // Install the addon-supplied Referer/Origin as mpv's http-header-fields, then load. A string
    // list marshals to an MPV_FORMAT_NODE_ARRAY (one entry per header) — comma-safe. The formatting
    // (and third-party-JSON injection guards) live in httpHeaderFieldsList so they are unit-tested
    // without an mpv instance. loadFile clears the field again on the next plain load.
    setProperty(QStringLiteral("http-header-fields"), httpHeaderFieldsList(headers));
    issueLoadFile(url);
}

void MpvItem::loadSource(const QString &url)
{
    loadFile(url);
}

void MpvItem::loadSource(const QString &url, const QVariantMap &headers)
{
    if (headers.isEmpty())
        loadFile(url);
    else
        loadFileWithHeaders(url, headers);
}

void MpvItem::loadSourceWithSubtitles(const QString &url, const QVariantMap &headers,
                                      const QList<PlayerExternalSubtitle> &subtitles)
{
    loadSource(url, headers);
    m_pendingServerSubtitles = subtitles;
    m_serverSubtitleHeaders = subtitles.isEmpty() ? QVariantMap{} : headers;
}

void MpvItem::loadTorrentSource(const QString &url, const QVariantList &subtitles)
{
    static const QRegularExpression videoPath(QStringLiteral(R"(^/[0-9a-f]{40}/(?:0|[1-9]\d{0,4})$)"));
    const QUrl video(url, QUrl::StrictMode);
    QList<PlayerExternalSubtitle> tracks;
    if (video.isValid() && video.scheme() == QStringLiteral("http")
        && video.authority() == QStringLiteral("127.0.0.1:%1").arg(video.port())
        && video.port() > 0 && !video.hasQuery() && !video.hasFragment()
        && videoPath.match(video.path()).hasMatch()) {
        const auto prefix = video.path().left(video.path().lastIndexOf('/') + 1);
        QSet<int> admittedIndices;
        for (const auto &entry : subtitles) {
            const auto fields = entry.toMap();
            const auto field = fields.value(QStringLiteral("fileIdx"));
            bool validIndex = false;
            const int index = field.toInt(&validIndex);
            if (!validIndex || field.toDouble() != index || index < 0 || index >= 20000
                || (field.typeId() != QMetaType::Int && field.typeId() != QMetaType::Double)
                || admittedIndices.contains(index))
                continue;

            auto expected = video;
            expected.setPath(prefix + QString::number(index));
            const auto candidate = fields.value(QStringLiteral("url")).toString();
            if (expected == video || candidate != expected.toString())
                continue;
            const auto title = fields.value(QStringLiteral("title")).toString();
            const auto language = fields.value(QStringLiteral("language")).toString();
            if (title.isEmpty() || title.size() > 2048 || language.size() > 3)
                continue;
            admittedIndices.insert(index);
            tracks.append({expected, title, language, QStringLiteral("srt")});
            if (tracks.size() == 16)
                break;
        }
    }
    loadSourceWithSubtitles(url, {}, tracks);
    m_loadingBundledSubtitles = !tracks.isEmpty();
}

void MpvItem::cancelPendingTorrentSubtitles()
{
    if (m_loadingBundledSubtitles)
        cancelServerSubtitleRequests();
}

void MpvItem::cancelServerSubtitleRequests()
{
    for (auto *reply : std::exchange(m_serverSubtitleReplies, {})) {
        reply->disconnect(this);
        reply->abort();
        reply->deleteLater();
    }
    m_pendingServerSubtitles.clear();
    for (const auto &unused : std::exchange(m_downloadedBundledSubtitles, {}))
        QFile::remove(unused.path);
}

void MpvItem::clearServerSubtitles()
{
    cancelServerSubtitleRequests();
    m_downloadedServerSubtitles.clear();
    m_loadingBundledSubtitles = false;
    m_serverSubtitleHeaders.clear();
    m_serverSubtitleDirectory.reset();
    m_serverSubtitleReady = false;
}

void MpvItem::loadServerSubtitles()
{
    m_serverSubtitleReady = true;
    // A tracked network seek can reopen the same movie in a new mpv entry.
    for (auto it = m_downloadedServerSubtitles.cbegin(); it != m_downloadedServerSubtitles.cend(); ++it)
        addSubtitle(QUrl::fromLocalFile(it.key()).toString(), it->title, it->language, false);
    if (m_pendingServerSubtitles.isEmpty())
        return;
    m_serverSubtitleDirectory = std::make_unique<QTemporaryDir>();
    const auto tracks = std::exchange(m_pendingServerSubtitles, {});
    const auto headers = std::exchange(m_serverSubtitleHeaders, {});
    if (!m_serverSubtitleDirectory->isValid())
        return;
    if (!m_serverSubtitleNetwork)
        m_serverSubtitleNetwork = new QNetworkAccessManager(this);
    constexpr qint64 maxBytes = 2 * 1024 * 1024;
    const auto generation = m_decodeGeneration;
    const bool bundled = m_loadingBundledSubtitles;
    for (qsizetype i = 0; i < tracks.size(); ++i) {
        const auto &track = tracks.at(i);
        if ((track.url.scheme() != "http" && track.url.scheme() != "https")
            || !track.url.userInfo().isEmpty()
            || track.url.scheme() != m_currentUrl.scheme() || track.url.host() != m_currentUrl.host()
            || track.url.port(track.url.scheme() == "https" ? 443 : 80)
                != m_currentUrl.port(m_currentUrl.scheme() == "https" ? 443 : 80)
            || !QRegularExpression("^[a-z0-9]{1,8}$").match(track.format).hasMatch())
            continue;
        QNetworkRequest request(track.url);
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, bundled
            ? QNetworkRequest::ManualRedirectPolicy : QNetworkRequest::SameOriginRedirectPolicy);
        request.setMaximumRedirectsAllowed(3);
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
        request.setTransferTimeout(10000);
        for (auto it = headers.cbegin(); it != headers.cend(); ++it)
            request.setRawHeader(it.key().toLatin1(), it.value().toString().toUtf8());
        auto *reply = m_serverSubtitleNetwork->get(request);
        reply->setReadBufferSize(maxBytes + 1);
        QTimer::singleShot(15000, reply, [reply] {
            if (reply->isRunning())
                reply->abort();
        });
        m_serverSubtitleReplies.append(reply);
        connect(reply, &QNetworkReply::readyRead, this, [reply] {
            if (reply->bytesAvailable() > maxBytes)
                reply->abort();
        });
        const auto path = m_serverSubtitleDirectory->filePath(QString::number(i) + '.' + track.format);
        connect(reply, &QNetworkReply::finished, this, [this, reply, generation, track, path, bundled, i] {
            m_serverSubtitleReplies.removeOne(reply);
            reply->deleteLater();
            if (generation != m_decodeGeneration)
                return;
            if (reply->error() == QNetworkReply::NoError
                && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200
                && reply->bytesAvailable() > 0 && reply->bytesAvailable() <= maxBytes) {
                const auto bytes = reply->readAll();
                QFile file(path);
                if (file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.flush()) {
                    file.close();
                    if (bundled) {
                        m_downloadedBundledSubtitles.insert(i,
                            {path, QCryptographicHash::hash(bytes, QCryptographicHash::Sha256), track});
                    } else {
                        m_downloadedServerSubtitles.insert(path, track);
                        if (m_serverSubtitleReady)
                            addSubtitle(QUrl::fromLocalFile(path).toString(), track.title, track.language, false);
                    }
                }
            }
            if (bundled && m_serverSubtitleReplies.isEmpty())
                publishBundledSubtitles();
        });
    }
}

void MpvItem::publishBundledSubtitles()
{
    // Request completion order is arbitrary. Candidate order prefers labeled
    // files, so an unnamed copy cannot replace the same bytes labeled English.
    QSet<QByteArray> seen;
    for (const auto &subtitle : std::exchange(m_downloadedBundledSubtitles, {})) {
        if (seen.contains(subtitle.digest)) {
            QFile::remove(subtitle.path);
            continue;
        }
        seen.insert(subtitle.digest);
        m_downloadedServerSubtitles.insert(subtitle.path, subtitle.track);
        if (m_serverSubtitleReady)
            addSubtitle(QUrl::fromLocalFile(subtitle.path).toString(),
                        subtitle.track.title, subtitle.track.language, false);
    }
}

void MpvItem::issueLoadFile(const QString &file)
{
    clearServerSubtitles();
    const auto generation = ++m_decodeGeneration;
    Q_EMIT playbackGenerationChanged();
    auto url = QUrl::fromUserInput(file);
    if (m_currentUrl != url) {
        m_currentUrl = url;
        Q_EMIT currentUrlChanged();
    }

    // A fresh `loadfile ... replace` starts a brand-new decode every time this runs, even when
    // the URL is unchanged (a replay). mpv only fires dwidth/dheight property-change events on a
    // VALUE CHANGE. The videoReconfig handler refreshes equal-size replacements; reset
    // before the command goes out so stale prior dimensions cannot read "decoded" and
    // decodedWidth/decodedHeight always start at zero for
    // this load (J1-Video-Seam's "ready_resets_on_unload"-style guarantee, at the native layer).
    setDecodedDimensions(0, 0);

    auto *controller = mpvController();
    const auto state = m_decodeEvents;
    QString path = m_currentUrl.toString(QUrl::PreferLocalFile);
#ifdef Q_OS_WIN
    // mpv opens local files outside Qt's long-path handling. Keep the public URL
    // unchanged and pass an extended-length path for files beyond Win32 MAX_PATH.
    constexpr qsizetype legacyWindowsMaxPath = 260;
    if (m_currentUrl.isLocalFile() && path.size() >= legacyWindowsMaxPath) {
        const QString local = QDir::toNativeSeparators(QDir::cleanPath(m_currentUrl.toLocalFile()));
        if (local.startsWith(QStringLiteral("\\\\?\\")) || local.startsWith(QStringLiteral("\\\\.\\")))
            path = local;
        else if (local.startsWith(QStringLiteral("\\\\")))
            path = QStringLiteral("\\\\?\\UNC\\") + local.mid(2);
        else if (local.size() > 2 && local.at(1) == QLatin1Char(':') && local.at(2) == QLatin1Char('\\'))
            path = QStringLiteral("\\\\?\\") + local;
    }
#endif
    QMetaObject::invokeMethod(controller, [controller, state, generation, path] {
        state->generation = generation;
        state->expectedEntry = -1;
        state->acceptNextEntry = false;
        state->started = false;
        state->loaded = false;
        state->reconfigured = false;
        state->reopenSeekSerial = 0;
        if (state->output) {
            QMutexLocker lock(&state->lifetime);
            if (state->target)
                state->target->syncOutput();
        }
        const auto result = controller->command(loadCommand(controller, path)).toMap();
        state->expectedEntry = result.value(QStringLiteral("playlist_entry_id"), -1).toLongLong();
        // Older libmpv versions do not return the inserted id. loadfile is
        // synchronous: fall back to one replacement-playlist snapshot, never
        // URL equality or an index read separately from the entry id.
        if (state->expectedEntry < 0) {
            const auto playlist = controller->getProperty(QStringLiteral("playlist")).toList();
            if (playlist.size() == 1)
                state->expectedEntry = playlist.first().toMap().value(QStringLiteral("id"), -1).toLongLong();
        }
    }, Qt::QueuedConnection);
}

void MpvItem::stopPlayback()
{
    setDecodedDimensions(0, 0);
    clearServerSubtitles();
    command(QStringList() << QStringLiteral("stop"));
}

void MpvItem::setHostLifecycleState(const QString &state)
{
    Q_UNUSED(state)
}

void MpvItem::setAudioFocusState(const QString &state)
{
    Q_UNUSED(state)
}

void MpvItem::releaseVideoSurface()
{
    // MpvQt owns the desktop QQuickItem surface lifecycle.
}

void MpvItem::restoreVideoSurface()
{
    // MpvQt owns the desktop QQuickItem surface lifecycle.
}

void MpvItem::setMatchRefreshRate(bool enabled)
{
    m_matchRefreshRate = enabled;
    updateRefreshRate();
}

void MpvItem::updateRefreshRate()
{
#ifdef Q_OS_WIN
    if (!m_matchRefreshRate && !m_refreshWorker) return;
    auto *host = m_displayHost ? m_displayHost.data() : static_cast<QWindow *>(window());
    if (host != m_refreshHost) {
        if (m_refreshHost) {
            disconnect(m_refreshHost, &QWindow::visibilityChanged, this, &MpvItem::updateRefreshRate);
            disconnect(m_refreshHost, &QWindow::screenChanged, this, &MpvItem::updateRefreshRate);
        }
        m_refreshHost = host;
        if (host) {
            connect(host, &QWindow::visibilityChanged, this, &MpvItem::updateRefreshRate);
            connect(host, &QWindow::screenChanged, this, &MpvItem::updateRefreshRate);
            connect(host, &QObject::destroyed, this, [this] {
                if (!m_refreshHost) setMatchRefreshRate(false);
            });
        }
    }
    const bool fullscreen = host && host->handle() && host->visibility() == QWindow::FullScreen
        && (m_nativeVideoWindow ? m_nativeVideoWindow->isVisible() : isVisible());
    const auto hwnd = fullscreen ? quintptr(host->winId()) : 0;
    const double fps = m_sourceVideo.value("containerFps").toDouble();
    if (!m_refreshWorker) m_refreshWorker = std::make_unique<RefreshWorker>();
    auto *worker = m_refreshWorker.get();
    worker->pool.start([this, worker, enabled = m_matchRefreshRate, fullscreen, hwnd, fps] {
        worker->matcher.update(enabled, fullscreen, hwnd, fps);
        const bool pending = worker->matcher.restorePending();
        QMetaObject::invokeMethod(this, [this, pending] {
            if (pending == m_refreshRestorePending) return;
            m_refreshRestorePending = pending;
            Q_EMIT outputStatusChanged();
        }, Qt::QueuedConnection);
    });
#endif
}

void MpvItem::refreshDisplay()
{
#ifdef Q_OS_WIN
    if (!m_outputConfigured)
        return;
    // Native video can have a different host from the Qt controls. Never
    // create a window to inspect it or query the display driver on the GUI thread.
    auto *host = m_displayHost ? m_displayHost.data() : static_cast<QWindow *>(window());
    if (host && !m_displayHost)
        connect(host, &QWindow::screenChanged, this, &MpvItem::refreshDisplay, Qt::UniqueConnection);
    const auto hwnd = host && host->handle() ? quintptr(host->winId()) : 0;
    const auto serial = ++m_displaySerial;
    QThreadPool::globalInstance()->start([state = m_decodeEvents, hwnd, serial] {
        const auto display = MpvDisplay::query(hwnd);
        QMutexLocker lock(&state->lifetime);
        if (auto *item = state->target) {
            QMetaObject::invokeMethod(item, [item, serial, display] {
                if (serial == item->m_displaySerial && display != item->m_displayStatus) {
                    item->m_displayStatus = display;
                    Q_EMIT item->outputStatusChanged();
                }
            }, Qt::QueuedConnection);
        }
    });
#endif
}

bool MpvItem::configureOutput(const QString &video, const QString &device, const QStringList &codecs)
{
    if (video != "default" && video != "hdr" && video != "sdr")
        return false;
    static const QStringList supported{"ac3", "eac3", "dts", "dts-hd", "truehd"};
    for (const auto &codec : codecs) {
        if (!supported.contains(codec) || codecs.count(codec) != 1)
            return false;
    }
    m_outputConfigured = true;
    refreshDisplay();
    const auto state = m_decodeEvents;
    QMetaObject::invokeMethod(mpvController(), [state, video, device, codecs] {
        QMutexLocker lock(&state->lifetime);
        if (!state->target)
            return;
        if (!state->output) {
            auto *events = static_cast<PlaybackEvents *>(state->eventSource);
            if (!events)
                return;
            state->output = std::make_shared<MpvOutput::Policy>();
            events->watchOutput();
            events->watchDevices();
        }
        state->output->configure({video, device, codecs});
        state->target->syncOutput();
    }, Qt::QueuedConnection);
    return true;
}

// Called under the same lifetime fence and on the same thread as loadfile.
// Read the core here, never combine cached GUI observations across generations.
void MpvItem::syncOutput()
{
    auto &state = *m_decodeEvents;
    if (!state.output)
        return;
    MpvOutput::Core core{mpvController()->mpv()};
    auto status = state.output->sync(core, state.loaded && state.started);
    const auto generation = state.generation;
    status.insert(QStringLiteral("generation"), generation);
    if (status == state.lastOutput)
        return;
    // A rejected bitstream can stall without producing another mpv event.
    // Schedule one recheck per uninterrupted wait, fenced against a new file,
    // successful startup and track changes.
    if (status.value("awaitingAudio") != state.lastOutput.value("awaitingAudio")
        || status.value("audioWaitTrack") != state.lastOutput.value("audioWaitTrack")
        || status.value("generation") != state.lastOutput.value("generation")) {
        const auto wait = ++state.audioWaitSerial;
        if (status.value("awaitingAudio").toBool()) {
            QTimer::singleShot(1600, Qt::PreciseTimer, mpvController(), [events = m_decodeEvents, generation, wait] {
                QMutexLocker lock(&events->lifetime);
                if (events->target && events->generation == generation && events->audioWaitSerial == wait)
                    events->target->syncOutput();
            });
        }
    }
    state.lastOutput = status;
    QMetaObject::invokeMethod(this, [this, generation, status] {
        if (generation == m_decodeGeneration && status != m_outputStatus) {
            m_outputStatus = status;
            Q_EMIT outputStatusChanged();
        }
    }, Qt::QueuedConnection);
}

void MpvItem::applyPlaybackProfile()
{
    // Called before load. Keep the cheap baseline until VIDEO_RECONFIG.
    const auto state = m_decodeEvents;
    QMetaObject::invokeMethod(mpvController(), [state] {
        if (auto *events = static_cast<PlaybackEvents *>(state->eventSource))
            events->adaptiveVideo = true;
    }, Qt::QueuedConnection);
    setProperty(QStringLiteral("scale"), QStringLiteral("bilinear"));
    setProperty(QStringLiteral("cscale"), QStringLiteral("bilinear"));
    setProperty(QStringLiteral("dscale"), QStringLiteral("bilinear"));
    setProperty(QStringLiteral("dither"), QStringLiteral("no"));
    setProperty(QStringLiteral("correct-downscaling"), QStringLiteral("no"));
    setProperty(QStringLiteral("linear-downscaling"), QStringLiteral("no"));
    setProperty(QStringLiteral("sigmoid-upscaling"), QStringLiteral("no"));
    setProperty(QStringLiteral("hdr-compute-peak"), QStringLiteral("no"));
}

void MpvItem::refreshAudioOutput()
{
    refreshDisplay();
    const auto state = m_decodeEvents;
    auto *controller = mpvController();
    QMetaObject::invokeMethod(controller, [state, controller] {
        QMutexLocker lock(&state->lifetime);
        if (!state->target || !state->loaded)
            return;
        if (state->output) {
            // Recheck the actual endpoint. Reopening a healthy receiver here
            // would interrupt it, and a revoked bitstream already reopens.
            const bool managed = state->output->managesAudio();
            state->output->refreshDevices();
            state->target->syncOutput();
            if (managed || state->output->managesAudio())
                return;
        }
        MpvOutput::Core core{controller->mpv()};
        if (!MpvOutput::Policy::refreshPcm(core))
            qWarning() << "[player] could not refresh audio track";
    }, Qt::QueuedConnection);
}

void MpvItem::seekExact(double value)
{
    command(QStringList() << QStringLiteral("seek")
                          << QString::number(qMax(0.0, value), 'f', 3)
                          << QStringLiteral("absolute")
                          << QStringLiteral("exact"));
}

void MpvItem::seekExactTracked(double seconds, quint64 requestSerial)
{
    const quint64 generation = m_decodeGeneration;
    const auto state = m_decodeEvents;
    auto *controller = mpvController();
    const double target = qMax(0.0, seconds);
    const bool remote = m_currentUrl.scheme() == QLatin1String("http")
        || m_currentUrl.scheme() == QLatin1String("https");
    if (remote)
        m_serverSubtitleReady = false;
    const auto resource = m_currentUrl.toString(QUrl::FullyEncoded);
    QMetaObject::invokeMethod(controller,
        [controller, state, generation, requestSerial, target, remote, resource] {
            // Drain older native events on their own thread BEFORE taking the
            // command boundary. Their GUI deliveries may still be queued.
            if (state->eventSource)
                static_cast<PlaybackEvents *>(state->eventSource)->drain();
            // Keep the same lifetime fence used by PlaybackEvents while touching
            // the item or queuing a reply. The command runs on the controller
            // thread and is rejected if this load has gone stale.
            QMutexLocker lock(&state->lifetime);
            auto *targetItem = state->target;
            if (!targetItem)
                return;

            bool success = state->generation == generation
                && state->expectedEntry >= 0;
            const quint64 observationFence = state->observationSerial.load();
            if (success) {
                if (remote) {
                    // A demuxer blocked reading the old range cannot service a
                    // normal seek, even for a reported cached target. Reopen
                    // this same resource at the target before read-ahead starts.
                    // Keep core headers/pause and the logical load generation;
                    // the new native entry remains bound to the same work token.
                    state->expectedEntry = -1;
                    state->acceptNextEntry = state->started = state->loaded = state->reconfigured = false;
                    state->reopenSeekSerial = requestSerial;
                    targetItem->syncOutput();
                    const auto result = controller->command(loadCommand(
                        controller, resource, QStringLiteral("start=%1").arg(target, 0, 'f', 3)));
                    state->expectedEntry = result.toMap().value(QStringLiteral("playlist_entry_id"), -1).toLongLong();
                    if (state->expectedEntry < 0) {
                        const auto playlist = controller->getProperty(QStringLiteral("playlist")).toList();
                        if (playlist.size() == 1)
                            state->expectedEntry = playlist.first().toMap().value(QStringLiteral("id"), -1).toLongLong();
                    }
                    success = (result.metaType() != QMetaType::fromType<ErrorReturn>()
                        || result.value<ErrorReturn>().error >= 0) && state->expectedEntry >= 0;
                    if (success) return; // FILE_LOADED acknowledges the positioned replacement.
                    state->reopenSeekSerial = 0;
                }
                if (success) {
                    const QVariant result = controller->command(
                        QStringList{QStringLiteral("seek"),
                                    QString::number(target, 'f', 3),
                                    QStringLiteral("absolute"),
                                    QStringLiteral("exact")});
                    if (result.metaType() == QMetaType::fromType<ErrorReturn>())
                        success = result.value<ErrorReturn>().error >= 0;
                }
            }

            QMetaObject::invokeMethod(targetItem,
                [targetItem, requestSerial, success, generation, observationFence] {
                    // A reply can outlive a replacement load. Never let it
                    // complete work for the newer stream.
                    if (generation == targetItem->m_decodeGeneration) {
                        Q_EMIT targetItem->trackedSeekReply(requestSerial, success,
                                                            generation, observationFence);
                    }
                }, Qt::QueuedConnection);
        }, Qt::QueuedConnection);
}

void MpvItem::seekStep(double delta)
{
    seekExact(position() + delta);
}

void MpvItem::frameStep()
{
    command(QStringList() << QStringLiteral("frame-step"));
}

void MpvItem::frameBackStep()
{
    command(QStringList() << QStringLiteral("frame-back-step"));
}

void MpvItem::addSubtitle(const QString &url, const QString &title, const QString &lang, bool select)
{
    if (url.isEmpty())
        return;
    // mpv: sub-add <url> [<flags> [<title> [<lang>]]]. mpv loads http(s) URLs itself.
    const QString flag = select ? QStringLiteral("select") : QStringLiteral("auto");
    const QString t = !title.isEmpty() ? title
                      : (!lang.isEmpty() ? lang : QStringLiteral("Subtitle"));
    QStringList cmd;
    cmd << QStringLiteral("sub-add") << url << flag << t;
    if (!lang.isEmpty())
        cmd << lang;
    command(cmd);
}

void MpvItem::setSubOption(const QString &key, const QVariant &value)
{
    const QString name = key.trimmed();
    if (name.isEmpty() || !name.startsWith(QStringLiteral("sub-"))) {
        return;
    }
    setProperty(name, value);
}

// Loudness normalization mode (2026-07-20 audit). "off" = smooth default (no filter);
// "light" = dynaudnorm, a cheap adaptive normalizer with no 192kHz upsample; "full" =
// EBU R128 loudnorm, best consistency but the CPU cost that stutters weak hardware.
// `af` is a live global mpv option, so this applies to the currently-playing file too.
void MpvItem::setAudioNormalization(const QString &mode)
{
    QString af;
    if (mode == QStringLiteral("full")) {
        af = QStringLiteral("loudnorm=I=-14:TP=-1.5:LRA=11");
    } else if (mode == QStringLiteral("light")) {
        // Louder-than-default so quiet dialogue lifts: max gain 15x + light compression.
        af = QStringLiteral("dynaudnorm=m=15:s=9");
    } else if (mode == QStringLiteral("dialogue")) {
        // A modest presence boost preserves the original channel layout.
        af = QStringLiteral("equalizer=f=2200:t=q:w=0.8:g=3");
    } else if (mode == QStringLiteral("night")) {
        af = QStringLiteral("acompressor=threshold=0.125:ratio=4:attack=10:release=250:makeup=1.5");
    }
    // "off" / anything else -> empty -> no audio filter.
    setProperty(QStringLiteral("af"), af);
}

QVariant MpvItem::playbackStat(const QString &name)
{
    QString key;
    if (name == QStringLiteral("videoBitrate")) key = QStringLiteral("video-bitrate");
    else if (name == QStringLiteral("audioBitrate")) key = QStringLiteral("audio-bitrate");
    else if (name == QStringLiteral("decoderDroppedFrames")) key = QStringLiteral("decoder-frame-drop-count");
    else if (name == QStringLiteral("outputDroppedFrames")) key = QStringLiteral("frame-drop-count");
    else if (name == QStringLiteral("estimatedFps")) key = QStringLiteral("estimated-vf-fps");
    else if (name == QStringLiteral("containerFps")) key = QStringLiteral("container-fps");
    else if (name == QStringLiteral("videoCodec")) key = QStringLiteral("video-codec");
    else if (name == QStringLiteral("audioCodec")) key = QStringLiteral("audio-codec");
    else if (name == QStringLiteral("hardwareDecoder")) key = QStringLiteral("hwdec-current");
    else if (name == QStringLiteral("bufferingPercent")) key = QStringLiteral("cache-buffering-state");
    else if (name == QStringLiteral("width")) key = QStringLiteral("width");
    else if (name == QStringLiteral("height")) key = QStringLiteral("height");
    else if (name == QStringLiteral("audioChannelCount")) key = QStringLiteral("current-tracks/audio/demux-channel-count");
    else if (name == QStringLiteral("videoTransfer")) key = QStringLiteral("video-params/gamma");
    else return {};
    return mpvProperty(key);
}

QVariant MpvItem::mpvProperty(const QString &name)
{
    static const QSet<QString> allowedStatsProperties = {
        QStringLiteral("video-bitrate"),
        QStringLiteral("audio-bitrate"),
        // The two drop counters the stats card prints as "decoder / output". mpv's naming is a
        // trap: `frame-drop-count` is the OUTPUT (VO) drop count, and the decoder's own drops are
        // `decoder-frame-drop-count` — exactly the mapping statsPayload() above uses. There is no
        // `vo-drop-frame-count` property in mpv; asking for it returns an ErrorReturn QVariant,
        // which reaches QML as a non-null object and renders as "NaN" (2026-07-29). It is kept in
        // the allowlist only because PlayerEngineP2 uses that string as its own internal key for
        // the Player-2 scheduler's late-drop count; the mpv path must never request it.
        QStringLiteral("frame-drop-count"),
        QStringLiteral("decoder-frame-drop-count"),
        QStringLiteral("vo-drop-frame-count"),
        QStringLiteral("estimated-vf-fps"),
        QStringLiteral("container-fps"),
        QStringLiteral("video-codec"),
        QStringLiteral("audio-codec"),
        QStringLiteral("hwdec-current"),
        QStringLiteral("cache-buffering-state"),
        QStringLiteral("width"),
        QStringLiteral("height"),
        // Keep decoder channels available for audio diagnostics. Source
        // metadata must not describe the output transport as the soundtrack.
        QStringLiteral("audio-params/channel-count"),
        QStringLiteral("current-tracks/audio/demux-channel-count"),
        QStringLiteral("video-params/gamma"),
    };
    const QString key = name.trimmed();
    if (!allowedStatsProperties.contains(key))
        return QVariant();
    return getProperty(key);
}

void MpvItem::probeLocalProfiles()
{
    if (!m_decodedHeight || m_profileGeneration == m_decodeGeneration)
        return;
    m_profileGeneration = m_decodeGeneration;
    m_streamProfiles.clear();
    // Optional, bounded sample for local files only. Feeding stdin avoids
    // opening a second URL or following external playlist references.
    if (!m_currentUrl.isLocalFile() || m_currentUrl.toLocalFile().startsWith("//"))
        return;
    const auto path = m_currentUrl.toLocalFile();
    const auto suffix = QFileInfo(path).suffix().toLower();
    if (suffix != "mkv" && suffix != "mp4" && suffix != "m4v" && suffix != "ts")
        return;
    const auto tool = findMediaTool(QStringLiteral("ffprobe"));
    if (tool.isEmpty() || !QFileInfo(path).isFile()) return;
    auto *probe = new QProcess(this);
    probe->setStandardInputFile(path);
    probe->setStandardErrorFile(QProcess::nullDevice());
    connect(probe, &QProcess::finished, this,
            [this, probe, generation = m_decodeGeneration](int code, QProcess::ExitStatus status) {
        probe->deleteLater();
        if (generation == m_decodeGeneration && !code && status == QProcess::NormalExit)
            m_streamProfiles = MpvSourceProfiles::parse(probe->readAllStandardOutput());
    });
    connect(probe, &QProcess::errorOccurred, probe, [probe](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) probe->deleteLater();
    });
    QTimer::singleShot(4000, probe, [probe] { if (probe->state() != QProcess::NotRunning) probe->kill(); });
    probe->start(tool, {"-v", "error", "-protocol_whitelist", "pipe", "-format_whitelist",
                        "matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,mpegts", "-threads", "1",
                        "-probesize", "4194304", "-analyzeduration", "2000000",
                        "-read_intervals", "%+#48", "-show_entries",
                        "stream=index,codec_name,profile:frame=stream_index:frame_side_data=side_data_type",
                        "-of", "json", "pipe:0"});
}

void MpvItem::requestPlaybackStatsAsync()
{
    // Share one asynchronous batch between the stats overlay and output panel.
    static const QStringList statsBatchProperties = {
        QStringLiteral("demuxer-cache-duration"),
        QStringLiteral("current-tracks/audio"),
        QStringLiteral("current-tracks/video"),
        QStringLiteral("video-bitrate"),
        QStringLiteral("audio-bitrate"),
        QStringLiteral("frame-drop-count"),
        QStringLiteral("decoder-frame-drop-count"),
        QStringLiteral("estimated-vf-fps"),
        QStringLiteral("container-fps"),
        QStringLiteral("video-codec"),
        QStringLiteral("audio-codec"),
        QStringLiteral("hwdec-current"),
        QStringLiteral("cache-buffering-state"),
        QStringLiteral("width"),
        QStringLiteral("height"),
    };
    if (m_statsBatchPending > 0)
        return;   // a batch is still landing; the next tick owns the fresher read
    m_statsBatchProperties = statsBatchProperties;
    probeLocalProfiles();
    m_statsGeneration = m_decodeGeneration;
    m_statsBatchValues.clear();
    m_statsBatchPending = statsBatchProperties.size();
    for (int i = 0; i < statsBatchProperties.size(); ++i) {
        getPropertyAsync(statsBatchProperties.at(i),
                         static_cast<int>(AsyncIds::StatsBatch) + i);
    }
}

QString MpvItem::captureFrame(const QString &title, const QString &subtitle)
{
    const QString dir = captureDirectory();
    QDir().mkpath(dir);
    const QString fileName = QStringLiteral("%1 - %2.png")
                                 .arg(captureBaseName(title, subtitle),
                                      QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_hhmmss")));
    const QString path = QDir(dir).filePath(fileName);
    setProperty(QStringLiteral("screenshot-format"), QStringLiteral("png"));
    setProperty(QStringLiteral("screenshot-png-compression"), 3);
    setProperty(QStringLiteral("screenshot-sw"), QStringLiteral("yes"));
    command(QStringList() << QStringLiteral("screenshot-to-file")
                          << QDir::toNativeSeparators(path)
                          << QStringLiteral("video"));
    return QDir::toNativeSeparators(path);
}

void MpvItem::revealCaptureFolder(const QString &path)
{
    QString folder;
    if (!path.trimmed().isEmpty())
        folder = QFileInfo(path).absoluteDir().absolutePath();
    if (folder.isEmpty())
        folder = captureDirectory();
    if (!folder.isEmpty())
        QDesktopServices::openUrl(QUrl::fromLocalFile(folder));
}

bool MpvItem::startGifRecording()
{
    if (m_gifEncoding)      // one encode at a time; the temp dir is FFmpeg's until it finishes
        return false;
    if (m_gifRecording)
        return true;
    cleanGifTemp();
    m_gifTempDir = QDir::temp().filePath(QStringLiteral("colosseum-gif-%1")
                                             .arg(QUuid::createUuid().toString(QUuid::WithoutBraces)));
    if (!QDir().mkpath(m_gifTempDir))
        return false;
    m_gifFrame = 0;
    m_gifStartedAt = QDateTime::currentMSecsSinceEpoch();
    m_gifRecording = true;
    setProperty(QStringLiteral("screenshot-format"), QStringLiteral("png"));
    setProperty(QStringLiteral("screenshot-png-compression"), 3);
    setProperty(QStringLiteral("screenshot-sw"), QStringLiteral("yes"));
    gifCaptureFrame();
    m_gifTimer.start();
    return true;
}

void MpvItem::stopGifRecording(const QString &title, const QString &subtitle)
{
    if (!m_gifRecording)    // not-recording is a no-op, not a failure — no toast on stray calls
        return;
    m_gifTimer.stop();
    m_gifRecording = false;
    if (m_gifFrame < 2) {
        cleanGifTemp();
        Q_EMIT gifFailed();
        return;
    }

    const QString ffmpeg = findFfmpeg();
    if (ffmpeg.isEmpty()) {
        cleanGifTemp();
        Q_EMIT gifFailed();
        return;
    }

    const QString outDir = gifOutputDirectory();
    QDir().mkpath(outDir);
    const QString outPath = QDir(outDir).filePath(QStringLiteral("%1 - %2.gif")
                                                     .arg(captureBaseName(title, subtitle),
                                                          QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_hhmmss"))));
    const QString inputPattern = QDir(m_gifTempDir).filePath(QStringLiteral("frame_%05d.png"));

    QStringList args;
    args << QStringLiteral("-y")
         << QStringLiteral("-framerate") << QStringLiteral("5")
         << QStringLiteral("-i") << QDir::toNativeSeparators(inputPattern)
         << QStringLiteral("-vf") << QStringLiteral("fps=10,scale=640:-2:flags=lanczos")
         << QDir::toNativeSeparators(outPath);

    if (m_gifEncoding) {          // one encode at a time; no queue in v1
        // do NOT clean temp here — a live encode owns the frame dir
        Q_EMIT gifFailed();
        return;
    }

    m_gifEncoding = true;
    Q_EMIT gifEncodingChanged();

    // Async encode: the app stays responsive; QML holds its "encoding" state until
    // gifSaved/gifFailed lands. FailedToStart never reaches finished(), so exactly one
    // of the two handlers below cleans up and emits. The dtor also watches this handle
    // so a quit mid-encode leaves no truncated gif and no orphaned temp frames.
    auto *ff = new QProcess(this);
    m_gifEncodeProc = ff;
    m_gifEncodeOutPath = outPath;
    connect(ff, &QProcess::finished, this,
            [this, ff, outPath](int code, QProcess::ExitStatus st) {
        m_gifEncodeProc = nullptr;
        m_gifEncodeOutPath.clear();
        ff->deleteLater();
        cleanGifTemp();
        m_gifEncoding = false;
        Q_EMIT gifEncodingChanged();
        if (st == QProcess::NormalExit && code == 0)
            Q_EMIT gifSaved(QDir::toNativeSeparators(outPath));
        else
            Q_EMIT gifFailed();
    });
    connect(ff, &QProcess::errorOccurred, this,
            [this, ff](QProcess::ProcessError err) {
        if (err != QProcess::FailedToStart)   // finished() covers the rest
            return;
        m_gifEncodeProc = nullptr;
        m_gifEncodeOutPath.clear();
        ff->deleteLater();
        cleanGifTemp();
        m_gifEncoding = false;
        Q_EMIT gifEncodingChanged();
        Q_EMIT gifFailed();
    });
    ff->start(ffmpeg, args);
}

void MpvItem::abortGifRecording()
{
    if (m_gifEncoding)      // encode owns the temp frames; nothing left to abort anyway
        return;
    m_gifTimer.stop();
    m_gifRecording = false;
    cleanGifTemp();
}

QString MpvItem::mediaTitle()
{
    return getProperty(MpvProperties::self()->MediaTitle).toString();
}

double MpvItem::position()
{
    return m_cachedPosition;   // cached from the observer; no blocking call into the mpv core
}

void MpvItem::setPosition(double value)
{
    if (qFuzzyCompare(value, position())) {
        return;
    }
    setPropertyAsync(MpvProperties::self()->Position, value);
}

double MpvItem::duration()
{
    return m_cachedDuration;   // cached from the observer; no blocking call into the mpv core
}

double MpvItem::cacheTime() const
{
    return m_cacheTime;
}

double MpvItem::cacheBufferingState() const
{
    return m_cacheBufferingState;
}

bool MpvItem::coreSeeking() const
{
    return m_coreSeeking;
}

bool MpvItem::gifEncoding() const
{
    return m_gifEncoding;
}

bool MpvItem::pause()
{
    return m_cachedPause;   // cached from the observer; no blocking call into the mpv core
}

void MpvItem::setPause(bool value)
{
    if (value == pause()) {
        return;
    }
    setPropertyAsync(MpvProperties::self()->Pause, value);
}

int MpvItem::volume()
{
    return m_cachedVolume;   // cached from the observer; no blocking call into the mpv core
}

void MpvItem::setVolume(int value)
{
    const int next = qBound(0, value, 600);
    if (next == volume()) {
        return;
    }
    setPropertyAsync(MpvProperties::self()->Volume, next);
}

bool MpvItem::mute()
{
    return getProperty(MpvProperties::self()->Mute).toBool();
}

void MpvItem::setMute(bool value)
{
    if (value == mute()) {
        return;
    }
    setPropertyAsync(MpvProperties::self()->Mute, value);
}

double MpvItem::speed()
{
    const double value = m_cachedSpeed;   // cached from the observer
    return value > 0.0 ? value : 1.0;
}

void MpvItem::setSpeed(double value)
{
    const double next = qBound(0.25, std::round(value * 100.0) / 100.0, 3.0);
    if (qFuzzyCompare(next, speed())) {
        return;
    }
    setPropertyAsync(MpvProperties::self()->Speed, next);
}

QString MpvItem::audioTrack()
{
    return stringifyId(getProperty(MpvProperties::self()->AudioId));
}

void MpvItem::setAudioTrack(const QString &value)
{
    const QString id = value.trimmed();
    setPropertyAsync(MpvProperties::self()->AudioId, id.isEmpty() ? QStringLiteral("no") : id);
}

QString MpvItem::subtitleTrack()
{
    const auto id = stringifyId(getProperty(MpvProperties::self()->SubtitleId));
    // mpv exposes no selected subtitle as "no", false, or the numeric choice -2.
    return id == QStringLiteral("false") || id == QStringLiteral("-2") ? QString() : id;
}

void MpvItem::setSubtitleTrack(const QString &value)
{
    const QString id = value.trimmed();
    setPropertyAsync(MpvProperties::self()->SubtitleId, id.isEmpty() ? QStringLiteral("no") : id);
}

QVariantList MpvItem::audioTracks() const
{
    return tracksForType(QStringLiteral("audio"));
}

QVariantList MpvItem::subtitleTracks() const
{
    return tracksForType(QStringLiteral("sub"));
}

QVariantList MpvItem::chapters() const
{
    return m_chapters;
}

double MpvItem::audioDelay()
{
    return getProperty(MpvProperties::self()->AudioDelay).toDouble();
}

void MpvItem::setAudioDelay(double value)
{
    setPropertyAsync(MpvProperties::self()->AudioDelay, std::round(value * 100.0) / 100.0);
}

double MpvItem::subDelay()
{
    return getProperty(MpvProperties::self()->SubDelay).toDouble();
}

void MpvItem::setSubDelay(double value)
{
    setPropertyAsync(MpvProperties::self()->SubDelay, std::round(value * 100.0) / 100.0);
}

double MpvItem::panscan()
{
    return getProperty(MpvProperties::self()->Panscan).toDouble();
}

void MpvItem::setPanscan(double value)
{
    setPropertyAsync(MpvProperties::self()->Panscan, qBound(0.0, value, 1.0));
}

double MpvItem::videoZoom()
{
    return getProperty(MpvProperties::self()->VideoZoom).toDouble();
}

void MpvItem::setVideoZoom(double value)
{
    setPropertyAsync(MpvProperties::self()->VideoZoom, qBound(-2.0, value, 2.0));
}

QString MpvItem::videoAspect()
{
    return getProperty(MpvProperties::self()->VideoAspectOverride).toString();
}

void MpvItem::setVideoAspect(const QString &value)
{
    setPropertyAsync(MpvProperties::self()->VideoAspectOverride, value.isEmpty() ? QStringLiteral("-1") : value);
}

QString MpvItem::formattedDuration() const
{
    return m_formattedDuration;
}

QString MpvItem::formattedPosition() const
{
    return m_formattedPosition;
}

QUrl MpvItem::currentUrl() const
{
    return m_currentUrl;
}

quint64 MpvItem::playbackGeneration() const
{
    return m_decodeGeneration;
}

int MpvItem::decodedWidth() const
{
    return m_decodedWidth;   // cached from the observer; mirrors MediaAdmissionProbe's dwidth read
}

int MpvItem::decodedHeight() const
{
    return m_decodedHeight;   // cached from the observer; mirrors MediaAdmissionProbe's dheight read
}

QVariantList MpvItem::tracksForType(const QString &type) const
{
    QVariantList out;
    for (const QVariant &entry : m_trackList) {
        QVariantMap track = entry.toMap();
        if (track.value(QStringLiteral("type")).toString() != type) {
            continue;
        }

        const QString id = stringifyId(track.value(QStringLiteral("id")));
        const bool selected = track.value(QStringLiteral("selected")).toBool()
            || (type == QStringLiteral("audio") && id == const_cast<MpvItem *>(this)->audioTrack())
            || (type == QStringLiteral("sub") && id == const_cast<MpvItem *>(this)->subtitleTrack());

        QString title = track.value(QStringLiteral("title")).toString().trimmed();
        if (title.isEmpty()) {
            title = track.value(QStringLiteral("lang")).toString().trimmed();
        }
        if (title.isEmpty()) {
            title = type == QStringLiteral("audio") ? QStringLiteral("Audio track") : QStringLiteral("Subtitle");
        }

        QVariantMap normalized = track;
        normalized.insert(QStringLiteral("id"), id);
        normalized.insert(QStringLiteral("title"), title);
        normalized.insert(QStringLiteral("selected"), selected);
        normalized.insert(QStringLiteral("external"), track.value(QStringLiteral("external")).toBool());
        normalized.insert(QStringLiteral("forced"),
                          track.value(QStringLiteral("forced")).toBool()
                          || title.contains(QStringLiteral("forced"), Qt::CaseInsensitive));
        out.push_back(normalized);
    }
    return out;
}

QString MpvItem::stringifyId(const QVariant &value) const
{
    const QString id = value.toString().trimmed();
    return id == QStringLiteral("no") ? QString() : id;
}

QString MpvItem::captureBaseName(const QString &title, const QString &subtitle) const
{
    QString base = sanitizeCapturePart(title);
    if (base.isEmpty())
        base = sanitizeCapturePart(const_cast<MpvItem *>(this)->mediaTitle());
    if (base.isEmpty())
        base = QStringLiteral("Frame grab");
    const QString sub = sanitizeCapturePart(subtitle);
    if (!sub.isEmpty())
        base += QStringLiteral(" - ") + sub;
    const QString pos = formatTime(m_position).replace(QLatin1Char(':'), QLatin1Char('-'));
    if (!pos.isEmpty())
        base += QStringLiteral(" - ") + pos;
    return base;
}

QString MpvItem::captureDirectory() const
{
    QString base = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (base.isEmpty())
        base = QDir::homePath();
    return QDir(base).filePath(QStringLiteral("Colosseum"));
}

void MpvItem::gifCaptureFrame()
{
    if (!m_gifRecording || m_gifTempDir.isEmpty())
        return;
    ++m_gifFrame;
    const QString framePath = QDir(m_gifTempDir).filePath(QStringLiteral("frame_%1.png")
                                                             .arg(m_gifFrame, 5, 10, QLatin1Char('0')));
    command(QStringList() << QStringLiteral("screenshot-to-file")
                          << QDir::toNativeSeparators(framePath)
                          << QStringLiteral("video"));
}

QString MpvItem::gifOutputDirectory() const
{
    QString base = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (base.isEmpty())
        base = QDir::homePath();
    return QDir(base).filePath(QStringLiteral("Colosseum"));
}

QString MpvItem::findFfmpeg()
{
    return findMediaTool(QStringLiteral("ffmpeg"));
}

QString MpvItem::findMediaTool(const QString &name)
{
#ifdef Q_OS_WIN
    const QString exe = name + QStringLiteral(".exe");
#else
    const QString exe = name;
#endif
    const QString appPath = QCoreApplication::applicationDirPath();
    const QString local = QDir(appPath).filePath(exe);
    if (QFileInfo(local).isFile() && QFileInfo(local).isExecutable())
        return local;
    const QString tools = QDir(appPath).filePath(QStringLiteral("tools/") + exe);
    if (QFileInfo(tools).isFile() && QFileInfo(tools).isExecutable())
        return tools;
    return QStandardPaths::findExecutable(exe);
}

void MpvItem::cleanGifTemp()
{
    if (m_gifTempDir.isEmpty())
        return;
    QDir dir(m_gifTempDir);
    if (dir.exists())
        dir.removeRecursively();
    m_gifTempDir.clear();
    m_gifFrame = 0;
    m_gifStartedAt = 0;
}

QString MpvItem::sanitizeCapturePart(const QString &value) const
{
    QString out = value.simplified();
    out.replace(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|]+")), QStringLiteral("_"));
    out = out.trimmed();
    if (out.size() > 90)
        out = out.left(90).trimmed();
    return out;
}
