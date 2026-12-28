#pragma once

#include <QElapsedTimer>
#include <QProcess>
#include <QSemaphore>
#include <QThread>
#include <atomic>
#include <chrono>
#include <functional>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace alignment {

// A slow peer can still be filling a piece even while the decoder has
// nothing to read. Never wait indefinitely for an unverified piece.
struct StreamProgress {
    using Clock = std::chrono::steady_clock;
    std::atomic<Clock::time_point> lastBlock{};
    void received() { lastBlock.store(Clock::now()); }
    bool stalled(qint64 silentMs) const {
        return silentMs >= 60000 || (silentMs >= 15000 &&
            Clock::now() - lastBlock.load() >= std::chrono::seconds(15));
    }
};

// One sequential decoder for a run of adjacent passages. A VBR MP3 seek is
// approximate, so start at the player's seek target once, then count samples.
// The alignment pool may give successive windows to different threads. Keep
// QProcess on one thread and read its pipe only while a window is requested.
class NarrationStream final : private QThread {
public:
    NarrationStream(const QString &ffmpeg, const QString &audio, int from, int firstSample, const StreamProgress &activity)
        : program(ffmpeg), url(audio), anchor(from), progress(activity), base(qMax(from, firstSample)) {}

    ~NarrationStream() override {
        requestInterruption();
        demand.release();
        wait();
    }

    const QString program, url;
    const int anchor;

    bool covers(int start) const {
        return start >= base && start <= base + pcm.size() / bytesPerMs;
    }

    // Only one caller per recording. The semaphores transfer ownership of
    // the rolling PCM buffer between that caller and the decoder.
    QByteArray read(int &from, int until, const std::function<bool()> &stale) {
        from = qMax(from, base);
        pcm.remove(0, qsizetype(from - base) * bytesPerMs);
        base = from;
        wanted = qsizetype(until - from) * bytesPerMs;
        if (!ended && pcm.size() < wanted) {
            if (!isRunning()) start();
            demand.release();
            while (!supplied.tryAcquire(1, 100)) {
                if (stale()) { requestInterruption(); return {}; }
            }
            if (!error.isEmpty()) throw error;
        }
        return pcm.left(wanted);
    }

private:
    static constexpr int bytesPerMs = 16 * sizeof(float); // 16 kHz, mono float
    const StreamProgress &progress;
    int base;
    qsizetype wanted = 0;
    QByteArray pcm;
    QString error;
    bool ended = false;
    QSemaphore demand, supplied;

    void run() override {
        QProcess ff;
#ifdef Q_OS_WIN
        // Qt's Windows pipe reader drains stdout into memory even if nobody
        // calls read(). Give FFmpeg a bounded pipe so pause really stops it.
        SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
        HANDLE input = nullptr, output = nullptr;
        if (!CreatePipe(&input, &output, &security, 65536)) {
            error = QStringLiteral("Couldn’t create the audio buffer.");
            supplied.release();
            return;
        }
        SetHandleInformation(input, HANDLE_FLAG_INHERIT, 0);
        ff.setStandardOutputFile(QProcess::nullDevice());
        ff.setCreateProcessArgumentsModifier([output](QProcess::CreateProcessArguments *args) {
            args->startupInfo->hStdOutput = output;
            args->startupInfo->dwFlags |= STARTF_USESTDHANDLES;
            args->inheritHandles = TRUE;
        });
#endif
        QStringList args{"-v", "error", "-nostdin", "-fflags", "+fastseek", "-ss",
            QString::number(anchor / 1000., 'f', 3), "-i", url};
        // Decode the short overlap from the playback anchor. A second input
        // seek would substitute a different VBR frame at the cache boundary.
        if (base > anchor) args << "-ss" << QString::number((base - anchor) / 1000., 'f', 3);
        args << "-map" << "0:a:0" << "-ar" << "16000" << "-ac" << "1" << "-f" << "f32le" << "pipe:1";
        ff.start(program, args);
        if (!ff.waitForStarted(5000)) error = QStringLiteral("The audio decoder is unavailable.");
#ifdef Q_OS_WIN
        CloseHandle(output);
#endif
        while (!isInterruptionRequested()) {
            demand.acquire();
            QElapsedTimer idle;
            idle.start();
            while (!isInterruptionRequested() && error.isEmpty() && pcm.size() < wanted) {
                if (progress.stalled(idle.elapsed())) {
                    error = QStringLiteral("The recording stopped arriving.");
                    break;
                }
#ifdef Q_OS_WIN
                DWORD available = 0, size = 0;
                char block[65536];
                if (PeekNamedPipe(input, nullptr, 0, nullptr, &available, nullptr) && available
                        && ReadFile(input, block, qMin(available, DWORD(sizeof block)), &size, nullptr) && size) {
                    pcm.append(block, size);
                    idle.restart();
                    continue;
                }
                if (ff.state() != QProcess::NotRunning) { ff.waitForFinished(10); continue; }
#else
                if (ff.bytesAvailable() || ff.waitForReadyRead(100)) {
                    pcm.append(ff.readAllStandardOutput());
                    idle.restart();
                    continue;
                }
                if (ff.state() != QProcess::NotRunning) continue;
                pcm.append(ff.readAllStandardOutput());
#endif
                if (ff.exitStatus() != QProcess::NormalExit || ff.exitCode() != 0
                        || ff.readAllStandardError().contains("prematurely"))
                    error = QStringLiteral("The recording stopped arriving.");
                ended = true;
                break;
            }
            const bool finished = ended || !error.isEmpty();
            supplied.release();
            if (finished) break;
        }
        if (ff.state() != QProcess::NotRunning) { ff.kill(); ff.waitForFinished(); }
#ifdef Q_OS_WIN
        CloseHandle(input);
#endif
    }
};
} // namespace alignment
