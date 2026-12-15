// Standalone ARM64 check. Run in a fresh directory with readalong/cavaalign.onnx,
// Qt Core/Concurrent, libc++_shared and libonnxruntime on LD_LIBRARY_PATH.
// Compile the private worker here to avoid exposing a synchronous UI API.
#define COLOSSEUM_READALONG_PROBE
#include "alignment/LiveNarration.cpp"
#include <cstdio>

int main(int argc,char **argv) {
    const int windows=argc==4 ? QByteArray(argv[3]).toInt() : 0;
    if (windows<1 || windows>1000) {
        std::fprintf(stderr,"android_readalong_probe <epub> <recording> <18-second windows>\n");
        return 2;
    }
    Worker worker;
    worker.data=std::make_shared<SessionData>();
    worker.epub=QString::fromUtf8(argv[1]);
    worker.audio=QString::fromUtf8(argv[2]);
    int words=0;
    for (int i=0;i<windows;++i) {
        QElapsedTimer timer;
        timer.start();
        const auto slice=worker.window(i*hop,0);
        if (!worker.saved.isEmpty()) {
            std::fprintf(stderr,"Cached timings found. Use a fresh directory for a cold run.\n");
            return 3;
        }
        if (!slice.error.isEmpty()) {
            std::fprintf(stderr,"window %d: %s\n",i,qPrintable(slice.error));
            return 4;
        }
        std::printf("window=%d elapsed_ms=%lld cues=%lld first_word=%d last_word=%d\n",
                    i,static_cast<long long>(timer.elapsed()),static_cast<long long>(slice.cues.size()),
                    slice.cues.isEmpty() ? -1 : slice.cues.first().word,
                    slice.cues.isEmpty() ? -1 : slice.cues.last().word);
        std::fflush(stdout);
        words+=slice.cues.size();
        if (slice.end) break;
    }
    return words>0 ? 0 : 5;
}
