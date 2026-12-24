// Page analysis for Guided reading: panels, speech in reading order, a speech pace for every word,
// and each bubble cut out along its drawn outline. Runs on the device; nothing leaves the machine.
//
// Pure and synchronous. One analyzer belongs to one worker thread (CinematicReader owns that thread).
// English lettering only. Manga reads right to left; western comics go through the same rules in a mirror.
#pragma once

#include <QImage>
#include <QRectF>
#include <QString>
#include <QVector>
#include <memory>

namespace comicreader {

struct GuidedWord {
    QRectF box;        // analysis pixels; in GuidedCut, fractions of the cut
    QString text;      // empty when the drawing was found but could not be read
    int from = 0;      // ms after the line starts
    int to = 0;
};

// A bubble lifted off the page. `paper` has its lettering painted out, `ink` is only the lettering.
struct GuidedCut {
    QRectF box;        // fractions of the page
    QImage paper, ink;
    QVector<QRectF> words;
    bool ragged = false;   // the outline is spiked, the way a shout is drawn
    bool bubble = false;   // a balloon, which can be emptied; otherwise lettering over the art
};

struct GuidedLine {
    QRectF box;        // fractions of the page
    QVector<GuidedWord> words;   // readable words only, in order
    GuidedCut cut;     // null images when nothing could be cut
};

struct GuidedPanel {
    QRectF box;        // fractions of the page
    QVector<GuidedLine> lines;
    double loud = 0;   // drawn sound effects in this panel, as a percentage of a page
    double busy = 0;   // how much of it is drawn on, 0 to 1: speed lines and crowds near 1, a still face near .5
};

struct GuidedPage {
    QSize size;
    QVector<GuidedPanel> panels;   // reading order; empty means the analysis failed
    // Looks like a cover, contents or credits page. Only a run of these at the very start (or end) of a
    // book means anything; a silent story page can look the same.
    bool front = false, back = false;
    QString error;
};

class GuidedAnalyzer {
public:
    // `pack` holds panels.onnx, bubbles.onnx, words.onnx and words.txt, and may hold
    // sounds.onnx, without which every panel is silent; `runtime` is the ONNX library.
    GuidedAnalyzer(const QString &pack, const QString &runtime);
    ~GuidedAnalyzer();
    // `opening`: every page before this one was a front page. Another one is then only ever shown, so its
    // words are not read, which is most of the work.
    GuidedPage analyze(const QImage &page, bool opening = false, bool leftToRight = false);

    static bool available(const QString &pack, const QString &runtime);
    // Word timings from the pace formula fitted on natural speech (659 lines, four chapters).
    static void pace(QVector<GuidedWord> &words);

private:
    struct Models;
    std::unique_ptr<Models> m;
};

} // namespace comicreader
