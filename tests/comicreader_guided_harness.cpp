// Guided reading's page analysis.
//   comicreader_guided_harness                               checks the pace formula
//   comicreader_guided_harness <pack> <runtime> <out> <page>...   analyses pages, one JSON file each
#include "comicreader/GuidedAnalyzer.h"

#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstdio>

using namespace comicreader;

static int failures = 0;
static void expect(bool ok, const char *what) {
    std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}
static QJsonArray json(const QRectF &r) { return {r.left(), r.top(), r.right(), r.bottom()}; }

int main(int argc, char **argv) {
    QVector<GuidedWord> words{{{}, "WAIT,"}, {{}, "NO..."}, {{}, "STOP!"}, {{}, "GO"}};
    GuidedAnalyzer::pace(words);
    expect(words[0].from == 0 && words[0].to == 243, "a word costs 51 ms plus 48 ms a letter");
    expect(words[1].from - words[0].to == 357, "comma pause");
    expect(words[2].from - words[1].to == 239, "ellipsis pause");
    expect(words[3].from - words[2].to == 551, "sentence pause");
    expect(!GuidedAnalyzer::available("missing", "missing"), "a missing model pack is reported");
    if (argc < 5) return failures;

    try {
        GuidedAnalyzer analyzer(argv[1], argv[2]);
        for (int k = 4; k < argc; ++k) {
            QElapsedTimer clock;
            clock.start();
            const GuidedPage page = analyzer.analyze(QImage(argv[k]));
            const qint64 ms = clock.elapsed();
            const QString name = QFileInfo(argv[k]).completeBaseName();
            QJsonArray panels;
            for (const GuidedPanel &p : page.panels) {
                QJsonArray lines;
                for (const GuidedLine &l : p.lines) {
                    QJsonArray said;
                    for (const GuidedWord &w : l.words) said.append(QJsonObject{{"text", w.text}, {"box", json(w.box)}, {"from", w.from}, {"to", w.to}});
                    lines.append(QJsonObject{{"box", json(l.box)}, {"words", said}, {"cut", json(l.cut.box)}, {"lifted", !l.cut.paper.isNull()}, {"ragged", l.cut.ragged}});
                    if (!l.cut.paper.isNull())
                        l.cut.paper.save(QString("%1/%2-%3-%4.png").arg(argv[3], name).arg(panels.size()).arg(lines.size()));
                }
                panels.append(QJsonObject{{"box", json(p.box)}, {"lines", lines}, {"loud", p.loud}});
            }
            QFile out(QString("%1/%2.json").arg(argv[3], name));
            if (out.open(QFile::WriteOnly)) out.write(QJsonDocument(QJsonObject{{"panels", panels}, {"ms", ms}, {"error", page.error}}).toJson());
            expect(page.error.isEmpty() && !page.panels.isEmpty(), qPrintable(QString("page %1 in %2 ms %3").arg(name).arg(ms).arg(page.error)));
        }
    } catch (const QString &message) {
        expect(false, qPrintable(message));
    }
    return failures;
}
