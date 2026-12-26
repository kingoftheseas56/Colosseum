#include "DockVideoRecorder.h"
#include "ProcessLoopbackAudio.h"
#include "RuntimeIntrospection.h"
#include "LanistaEventLog.h"
#include <QtConcurrentRun>

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QQuickWindow>
#include <QSettings>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QUuid>
#include <qt_windows.h>

namespace {
constexpr QLatin1StringView ShowRecorderSetting("DeveloperTools/showRecorderOnDock");

QString findEncoder()
{
    const auto locations = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    for (const auto &location : locations) {
        const QFileInfo link(QDir(location).filePath(QStringLiteral("Microsoft/WinGet/Links/ffmpeg.exe")));
        if (link.isFile() && link.isExecutable())
            return link.absoluteFilePath();
    }

    const QString fromPath = QStandardPaths::findExecutable(QStringLiteral("ffmpeg.exe"));
    if (!fromPath.isEmpty())
        return fromPath;

    return QStandardPaths::findExecutable(QStringLiteral("ffmpeg.exe"),
        {QCoreApplication::applicationDirPath() + QStringLiteral("/tools")});
}
}

DockVideoRecorder::DockVideoRecorder(QObject *parent)
    : QObject(parent),
      m_showOnDock(QSettings().value(ShowRecorderSetting, false).toBool())
{
    setObjectName(QStringLiteral("runtimeDockVideoRecorder"));
    m_diaryTimer.setInterval(1000);
    connect(&m_diaryTimer,&QTimer::timeout,this,&DockVideoRecorder::sampleDiary);
    m_timeout.setSingleShot(true);
    connect(&m_timeout, &QTimer::timeout, this, [this] {
        fail(m_state == Stopping ? tr("Video recording took too long to save")
                                : tr("Video recording took too long to start"));
    });
    m_process.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) {
        args->flags |= CREATE_NO_WINDOW;
    });
    connect(&m_process, &QProcess::readyReadStandardOutput, this, &DockVideoRecorder::readProgress);
    connect(&m_process, &QProcess::readyReadStandardError, this, [this] {
        const QByteArray message = m_process.readAllStandardError().trimmed();
        if (!message.isEmpty())
            qWarning().noquote() << "Dock video FFmpeg:" << message;
    });
    connect(&m_process, &QProcess::finished, this, &DockVideoRecorder::encoderFinished);
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            fail(tr("Could not start FFmpeg for video recording"));
    });
    connect(&m_audioThread, &QThread::finished, this, [this] {
        if (m_state == Cleaning)
            complete();
    });
}

DockVideoRecorder::~DockVideoRecorder()
{
    m_diaryTimer.stop();
    if (m_finalizeWatcher) m_finalizeWatcher->waitForFinished();
    disconnect(&m_audioThread, nullptr, this, nullptr);
    disconnect(&m_process, nullptr, this, nullptr);
    if (m_process.state() != QProcess::NotRunning) {
        m_process.kill();
        m_process.waitForFinished();
    }
    m_audioThread.quit();
    m_audioThread.wait();
    keepComposition(false);
}

void DockVideoRecorder::setShowOnDock(bool show)
{
    if (m_showOnDock == show)
        return;
    QSettings settings;
    settings.setValue(ShowRecorderSetting, show);
    settings.sync();
    m_showOnDock = show;
    emit showOnDockChanged();
}

void DockVideoRecorder::setState(State state)
{
    m_state = state;
    keepComposition(state == Starting || state == Recording || state == Stopping);
    emit stateChanged();
}

// A window that exactly covers its monitor (Colosseum full screen on a 1280x720 laptop) is
// presented by Windows directly, bypassing desktop composition. Windows Graphics Capture then
// receives no frames, so recording never starts, and the system pointer stops being drawn
// (diagnosed 2026-12-03: 1 of 8 full-screen starts vs 3 of 3 with any window on top).
// While recording, a 2x2 nearly transparent, click-through, non-activating top-most window
// sits in the monitor's corner; its presence keeps composition on. It is not part of the
// captured Colosseum window and never takes focus or input.
void DockVideoRecorder::keepComposition(bool keep)
{
    if (!keep) {
        if (m_compositionKeeper) {
            DestroyWindow(reinterpret_cast<HWND>(m_compositionKeeper));
            m_compositionKeeper = 0;
        }
        return;
    }
    if (m_compositionKeeper || !m_window)
        return;
    static const wchar_t *className = L"ColosseumRecorderCompositionKeeper";
    static const bool registered = [] {
        WNDCLASSW cls = {};
        cls.lpfnWndProc = DefWindowProcW;
        cls.hInstance = GetModuleHandleW(nullptr);
        cls.lpszClassName = className;
        return RegisterClassW(&cls) != 0 || GetLastError() == ERROR_CLASS_ALREADY_EXISTS;
    }();
    if (!registered)
        return;
    MONITORINFO monitor = {};
    monitor.cbSize = sizeof(monitor);
    const HMONITOR handle = MonitorFromWindow(reinterpret_cast<HWND>(m_window), MONITOR_DEFAULTTONEAREST);
    if (!GetMonitorInfoW(handle, &monitor))
        return;
    const HWND keeper = CreateWindowExW(
        WS_EX_TOPMOST | WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
        className, L"", WS_POPUP, monitor.rcMonitor.left, monitor.rcMonitor.top, 2, 2,
        nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
    if (!keeper)
        return;
    SetLayeredWindowAttributes(keeper, 0, 3, LWA_ALPHA);
    ShowWindow(keeper, SW_SHOWNOACTIVATE);
    m_compositionKeeper = reinterpret_cast<quintptr>(keeper);
}

void DockVideoRecorder::toggle(QQuickWindow *window, const QVariantMap &context)
{
    if (m_state == Recording)
        stop();
    else if (m_state == Idle && m_showOnDock)
        begin(window, context, QStringLiteral("bug"), true);
}

bool DockVideoRecorder::begin(QQuickWindow *window, const QVariantMap &context, const QString &mode)
{
    return begin(window, context, mode, false);
}

bool DockVideoRecorder::begin(QQuickWindow *window, const QVariantMap &context, const QString &mode,
                              bool copyPaths)
{
    if (m_state != Idle) return false;
    m_error.clear();
    if (!RuntimeCaptureBundle::allowMode(mode,&m_error,window)) {
        emit finished(false,m_error);
        return false;
    }
    if (!window || !window->isExposed()) {
        m_error = tr("Could not capture the Colosseum window");
        emit finished(false,m_error);
        return false;
    }
    m_encoder = findEncoder();
    if (m_encoder.isEmpty()) {
        m_error = tr("Video recording requires FFmpeg with Windows Graphics Capture and Intel Quick Sync");
        emit finished(false,m_error);
        return false;
    }

    const QString videos = QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
    const QDir folder(QDir(videos).filePath(QStringLiteral("Colosseum")));
    if (videos.isEmpty() || !folder.mkpath(QStringLiteral("."))) {
        m_error = tr("Could not open Videos/Colosseum for recording");
        emit finished(false,m_error);
        return false;
    }
    m_staging = std::make_unique<QTemporaryDir>(folder.filePath(QStringLiteral(".recording-XXXXXX")));
    if (!m_staging->isValid()) {
        m_staging.reset();
        m_error = tr("Could not open Videos/Colosseum for recording");
        emit finished(false,m_error);
        return false;
    }

    m_output = folder.filePath(QStringLiteral("Colosseum_%1_%2.mp4")
        .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd_HH-mm-ss-zzz")),
             QUuid::createUuid().toString(QUuid::WithoutBraces)));
    m_manifest = RuntimeCaptureBundle::manifest(window,context,QStringLiteral("video"),mode);
    m_recordingId = m_manifest.value(QStringLiteral("captureId")).toString();
    m_manifest.insert(QStringLiteral("recordingId"),m_recordingId);
    m_manifest.insert(QStringLiteral("captureRequestedAt"),m_manifest.value(QStringLiteral("capturedAt")));
    m_mode = mode;
    const bool marketing = mode == QLatin1String("marketing");
    m_outputWidth = marketing ? 1920 : 1280;
    m_outputHeight = marketing ? 1080 : 720;
    // Choose the frame once, in logical pixels, before asynchronous audio startup.
    const int width = window->width(), height = window->height();
    m_windowAspect = !marketing && width > 0 && height > 0
        && qint64(width) * 9 != qint64(height) * 16;
    if (m_windowAspect) {
        const int longSide = 1280;
        const int shortSide = qMax(2, 2 * qRound((longSide / 2.0) * qMin(width, height) / qMax(width, height)));
        m_outputWidth = width >= height ? longSide : shortSide;
        m_outputHeight = width >= height ? shortSide : longSide;
    }
    m_copyPaths = copyPaths;
    m_captureWindow = window;
    m_startedMs = -1;
    m_endedMs = -1;
    m_endSeq = -1;
    m_diaryEvents = {};
    m_diaryTruncated = false;
    m_lastCapturePath.clear();
    m_window = window->winId();
    m_progress.clear();
    m_hasFrames = false;
    m_error.clear();
    auto *capture = new ProcessLoopbackAudio(static_cast<quint32>(QCoreApplication::applicationPid()));
    capture->moveToThread(&m_audioThread);
    connect(&m_audioThread, &QThread::started, capture, &ProcessLoopbackAudio::initialize);
    connect(&m_audioThread, &QThread::finished, capture, &QObject::deleteLater);
    connect(capture, &ProcessLoopbackAudio::ready, this, &DockVideoRecorder::startEncoder);
    connect(capture, &ProcessLoopbackAudio::failed, this, [this] {
        fail(tr("Could not capture Colosseum audio"));
    });
    setState(Starting);
    m_timeout.start(15000);
    m_audioThread.start();
    return true;
}

void DockVideoRecorder::startEncoder(const QString &pipe)
{
    if (m_state != Starting)
        return;

    const bool marketing = m_mode == QLatin1String("marketing");
    const int fps = marketing ? 60 : 15;
    const QString video = QStringLiteral(
        "gfxcapture=hwnd=%1:max_framerate=%2:width=%3:height=%4:"
        "resize_mode=scale_aspect:capture_cursor=0,hwdownload,format=bgra,"
        "scale=%3:%4:force_original_aspect_ratio=decrease,pad=%3:%4:(ow-iw)/2:(oh-ih)/2,format=nv12")
        .arg(m_window).arg(fps).arg(m_outputWidth).arg(m_outputHeight);
    m_startedMs = LanistaEventLog::diary().nowMs();
    m_lastSeq = qint64(LanistaEventLog::diary().statistics().value(QStringLiteral("newestSeq")).toDouble());
    m_manifest.insert(QStringLiteral("startedAt"),QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
    m_manifest.insert(QStringLiteral("startedMonotonicMs"),double(m_startedMs));
    m_manifest.insert(QStringLiteral("diaryTimeOrigin"),QStringLiteral("encoder-start-request"));
    m_manifest.insert(QStringLiteral("timeAlignment"),QStringLiteral("host-clock-estimate"));
    m_manifest.insert(QStringLiteral("output"),status().value(QStringLiteral("output")));
    if (!marketing) m_diaryTimer.start();
    m_process.start(m_encoder, {
        QStringLiteral("-hide_banner"), QStringLiteral("-loglevel"), QStringLiteral("error"),
        QStringLiteral("-nostats"), QStringLiteral("-stats_period"), QStringLiteral("0.25"),
        QStringLiteral("-progress"), QStringLiteral("pipe:1"),
        QStringLiteral("-probesize"), QStringLiteral("32"),
        QStringLiteral("-analyzeduration"), QStringLiteral("1"),
        QStringLiteral("-f"), QStringLiteral("lavfi"), QStringLiteral("-i"), video,
        QStringLiteral("-f"), QStringLiteral("s16le"),
        QStringLiteral("-ar"), QString::number(ProcessLoopbackAudio::SampleRate),
        QStringLiteral("-ac"), QString::number(ProcessLoopbackAudio::Channels),
        QStringLiteral("-probesize"), QStringLiteral("32"),
        QStringLiteral("-analyzeduration"), QStringLiteral("1"),
        QStringLiteral("-i"), pipe,
        QStringLiteral("-map"), QStringLiteral("0:v:0"),
        QStringLiteral("-map"), QStringLiteral("1:a:0"),
        QStringLiteral("-r"), QString::number(fps),
        QStringLiteral("-c:v"), QStringLiteral("h264_qsv"),
        QStringLiteral("-preset"), marketing ? QStringLiteral("medium") : QStringLiteral("veryfast"),
        QStringLiteral("-global_quality"), marketing ? QStringLiteral("18") : QStringLiteral("25"),
        QStringLiteral("-c:a"), QStringLiteral("aac"),
        QStringLiteral("-b:a"), QStringLiteral("160k"),
        QStringLiteral("-movflags"), QStringLiteral("+faststart"),
        QStringLiteral("-n"), m_staging->filePath(QStringLiteral("capture.mp4"))
    });
}

void DockVideoRecorder::readProgress()
{
    m_progress += m_process.readAllStandardOutput();
    for (auto end = m_progress.indexOf('\n'); end >= 0; end = m_progress.indexOf('\n')) {
        const auto line = m_progress.first(end).trimmed();
        m_progress.remove(0, end + 1);
        if (line.startsWith("frame=") && line.sliced(6).toLongLong() > 0) {
            m_hasFrames = true;
            if (m_state == Starting) {
                m_timeout.stop();
                m_manifest.insert(QStringLiteral("recordingReadyMonotonicMs"),double(LanistaEventLog::diary().nowMs()));
                setState(Recording);
            }
        }
    }
}

void DockVideoRecorder::stop()
{
    if (m_state == Starting) {
        fail(tr("Video recording stopped before it was ready"));
        return;
    }
    if (m_state != Recording)
        return;
    // The diary ends at the user's stop request, not at encoder drain/faststart.
    // FFmpeg may still flush frames; the manifest explicitly names this clock bound.
    m_endedMs = LanistaEventLog::diary().nowMs();
    m_endSeq = qint64(LanistaEventLog::diary().statistics().value(QStringLiteral("newestSeq")).toDouble());
    m_manifest.insert(QStringLiteral("endedAt"),QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
    m_manifest.insert(QStringLiteral("diaryEndOrigin"),QStringLiteral("stop-request"));
    m_diaryTimer.stop();
    sampleDiary();
    setState(Stopping);
    if (m_process.write("q\n") != 2) {
        fail(tr("Could not stop video recording"));
        return;
    }
    m_timeout.start(15000);
}

void DockVideoRecorder::encoderFinished(int exitCode, QProcess::ExitStatus status)
{
    if (!m_staging || m_state == Cleaning || m_state == Idle) return;
    readProgress();
    m_diaryTimer.stop();
    if (m_endedMs < 0) {
        m_endedMs = LanistaEventLog::diary().nowMs();
        m_endSeq = qint64(LanistaEventLog::diary().statistics().value(QStringLiteral("newestSeq")).toDouble());
        m_manifest.insert(QStringLiteral("endedAt"),QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
        m_manifest.insert(QStringLiteral("diaryEndOrigin"),QStringLiteral("encoder-finished-observation"));
    }
    sampleDiary();
    const QString temporary = m_staging->filePath(QStringLiteral("capture.mp4"));
    const bool encoded = m_error.isEmpty() && m_hasFrames
        && status == QProcess::NormalExit && exitCode == 0 && QFileInfo(temporary).size() > 0;
    if (!encoded) {
        if (m_error.isEmpty()) m_error = tr("Could not save video recording with Intel Quick Sync and Colosseum audio");
        cleanup(false);
        return;
    }
    m_timeout.stop();
    m_manifest.insert(QStringLiteral("finalizedAt"),QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
    m_manifest.insert(QStringLiteral("endedMonotonicMs"),double(m_endedMs));
    if (m_mode == QLatin1String("bug")) {
        m_manifest.insert(QStringLiteral("diary"),QJsonObject{
            {QStringLiteral("sinceMs"),double(m_startedMs)},
            {QStringLiteral("relativeToMs"),double(m_startedMs)},
            {QStringLiteral("truncated"),m_diaryTruncated},
            {QStringLiteral("events"),m_diaryEvents}});
        m_manifest.insert(QStringLiteral("endScene"),RuntimeIntrospection::snapshot(
            m_captureWindow, 2048, {}, RuntimeIntrospection::kCaptureByteLimit));
    }
    m_finalizing = true;
    setState(Cleaning);
    m_audioThread.quit();
    const auto metadata = m_manifest;
    const auto destination = m_output;
    m_finalizeWatcher = new QFutureWatcher<RuntimeCaptureBundle::SavedPaths>(this);
    connect(m_finalizeWatcher,&QFutureWatcherBase::finished,this,[this] {
        const auto paths = m_finalizeWatcher->result();
        m_finalizeWatcher->deleteLater();
        m_finalizeWatcher = nullptr;
        const bool saved = !paths.manifest.isEmpty();
        if (saved) {
            m_lastCapturePath = paths.manifest;
            if (m_copyPaths) paths.copyToClipboard();
        } else {
            m_error = tr("Could not publish the video capture bundle");
        }
        m_finalizing = false;
        cleanup(saved);
    });
    m_finalizeWatcher->setFuture(QtConcurrent::run([temporary,destination,metadata] {
        return RuntimeCaptureBundle::saveVideo(temporary,destination,metadata);
    }));
}

void DockVideoRecorder::sampleDiary()
{
    if (m_mode != QLatin1String("bug") || m_startedMs < 0) return;
    if (m_diaryEvents.size() >= 16384) {
        m_diaryTruncated = true;
        m_diaryTimer.stop();
        return;
    }
    // Snapshot after a sequence high-water read. An empty expired ring still
    // counts as lost evidence if it cannot reach that sequence boundary.
    const qint64 expectedSeq = m_endSeq >= 0 ? m_endSeq
        : qint64(LanistaEventLog::diary().statistics().value(QStringLiteral("newestSeq")).toDouble());
    const auto events = LanistaEventLog::diary().snapshot(m_startedMs);
    for (const auto &value : events) {
        const auto event=value.toObject();
        const qint64 atMs=qint64(event.value(QStringLiteral("atMs")).toDouble());
        if (atMs < m_startedMs || (m_endedMs >= 0 && atMs > m_endedMs)) continue;
        const qint64 seq=qint64(event.value(QStringLiteral("seq")).toDouble());
        if (seq <= m_lastSeq || (m_endSeq >= 0 && seq > m_endSeq)) continue;
        if (seq != m_lastSeq+1) m_diaryTruncated=true;
        m_lastSeq=seq;
        if (m_diaryEvents.size() >= 16384) { m_diaryTruncated=true; break; }
        m_diaryEvents.append(event);
    }
    if (m_lastSeq < expectedSeq) m_diaryTruncated = true;
}

QJsonObject DockVideoRecorder::status() const
{
    static const char *states[]={"idle","starting","recording","stopping","cleaning"};
    const bool marketing=m_mode == QLatin1String("marketing");
    return {{QStringLiteral("state"),QString::fromLatin1(states[int(m_state)])},
        {QStringLiteral("recordingId"),m_recordingId},{QStringLiteral("recordingReady"),recording()},
        {QStringLiteral("mode"),m_mode},{QStringLiteral("capturePath"),m_lastCapturePath},
        {QStringLiteral("error"),m_error},{QStringLiteral("output"),QJsonObject{
            {QStringLiteral("width"),m_outputWidth},{QStringLiteral("height"),m_outputHeight},
            {QStringLiteral("fps"),marketing ? 60 : 15},
            {QStringLiteral("geometryPolicy"),m_windowAspect ? QStringLiteral("window-aspect") : QStringLiteral("fit-and-letterbox")},
            {QStringLiteral("audio"),QStringLiteral("process-loopback")},{QStringLiteral("pointer"),false},
            {QStringLiteral("sizeIsEncodedOutput"),true}}}};
}

void DockVideoRecorder::fail(const QString &error)
{
    if (m_state == Idle || m_state == Cleaning)
        return;
    m_error = error;
    if (m_process.state() == QProcess::NotRunning)
        cleanup(false);
    else
        m_process.kill();
}

void DockVideoRecorder::cleanup(bool saved)
{
    m_timeout.stop();
    m_diaryTimer.stop();
    m_saved = saved;
    setState(Cleaning);
    m_staging.reset();
    if (m_audioThread.isRunning())
        m_audioThread.quit();
    else
        complete();
}

void DockVideoRecorder::complete()
{
    if (m_finalizing || m_audioThread.isRunning()) return;
    const bool saved = m_saved;
    const QString error = m_error;
    setState(Idle);
    emit finished(saved, error);
}
