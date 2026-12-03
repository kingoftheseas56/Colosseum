#include "DockVideoRecorder.h"
#include "ProcessLoopbackAudio.h"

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

void DockVideoRecorder::toggle(QQuickWindow *window)
{
    if (m_state == Recording)
        stop();
    else if (m_state == Idle && m_showOnDock)
        start(window);
}

void DockVideoRecorder::start(QQuickWindow *window)
{
    if (!window || !window->isExposed()) {
        emit finished(false, tr("Could not capture the Colosseum window"));
        return;
    }
    m_encoder = findEncoder();
    if (m_encoder.isEmpty()) {
        emit finished(false, tr("Video recording requires FFmpeg with Windows Graphics Capture and Intel Quick Sync"));
        return;
    }

    const QString videos = QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
    const QDir folder(QDir(videos).filePath(QStringLiteral("Colosseum")));
    if (videos.isEmpty() || !folder.mkpath(QStringLiteral("."))) {
        emit finished(false, tr("Could not open Videos/Colosseum for recording"));
        return;
    }
    m_staging = std::make_unique<QTemporaryDir>(folder.filePath(QStringLiteral(".recording-XXXXXX")));
    if (!m_staging->isValid()) {
        m_staging.reset();
        emit finished(false, tr("Could not open Videos/Colosseum for recording"));
        return;
    }

    m_output = folder.filePath(QStringLiteral("Colosseum_%1_%2.mp4")
        .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd_HH-mm-ss-zzz")),
             QUuid::createUuid().toString(QUuid::WithoutBraces)));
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
}

void DockVideoRecorder::startEncoder(const QString &pipe)
{
    if (m_state != Starting)
        return;

    const QString video = QStringLiteral(
        "gfxcapture=hwnd=%1:max_framerate=15:width=1280:height=720:"
        "resize_mode=scale_aspect:capture_cursor=0,hwdownload,format=bgra,format=nv12")
        .arg(m_window);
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
        QStringLiteral("-r"), QStringLiteral("15"),
        QStringLiteral("-c:v"), QStringLiteral("h264_qsv"),
        QStringLiteral("-preset"), QStringLiteral("veryfast"),
        QStringLiteral("-global_quality"), QStringLiteral("25"),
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
    setState(Stopping);
    if (m_process.write("q\n") != 2) {
        fail(tr("Could not stop video recording"));
        return;
    }
    m_timeout.start(15000);
}

void DockVideoRecorder::encoderFinished(int exitCode, QProcess::ExitStatus status)
{
    readProgress();
    const QString temporary = m_staging->filePath(QStringLiteral("capture.mp4"));
    const bool saved = m_error.isEmpty() && m_hasFrames
        && status == QProcess::NormalExit && exitCode == 0 && QFileInfo(temporary).size() > 0
        && QFile::rename(temporary, m_output);
    if (!saved && m_error.isEmpty())
        m_error = tr("Could not save video recording with Intel Quick Sync and Colosseum audio");
    cleanup(saved);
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
    const bool saved = m_saved;
    const QString error = m_error;
    setState(Idle);
    emit finished(saved, error);
}
