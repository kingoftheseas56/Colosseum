#include "LiveNarration.h"
#include "EpubTextIndexer.h"
#include <onnxruntime_c_api.h>
#include <QtConcurrent>
#ifdef Q_OS_ANDROID
#include "AndroidNarrationAudio.h"
#else
#include <QProcess>
#endif
#include <QMutex>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QLibrary>
#include <QSaveFile>
#include <QStandardPaths>
#include <algorithm>
#include <cmath>
#include <array>
#include <utility>
namespace {
constexpr int hop = 18000;
// Pairing hears this many passages at a recording's beginning, then as many at its middle, and at each
// one more if the last one was in the book. So a recording of something else costs at most ten.
constexpr int kPassages = 4;
const QByteArray alphabet("_aienoutsrmkldghybpwcvjzf'qx?");
QString pack() {
#if defined(COLOSSEUM_READALONG_PROBE)
    return QStringLiteral("./readalong/");
#elif defined(COLOSSEUM_UNIX_READER)
    return QStringLiteral(":/readalong/");
#elif defined(Q_OS_ANDROID)
    return QStringLiteral("assets:/readalong/");
#else
    return QCoreApplication::applicationDirPath() + "/readalong/";
#endif
}

struct Word { int doc, start, end, sentenceStart, sentenceEnd; };
struct Cue { int word, from, to; };
struct Slice { QVector<Cue> cues; QString error; bool end = false; bool waiting = false; int start = -1; };   // waiting: for a stream
using Frame = std::array<float, 29>;
struct Model {
#ifdef Q_OS_WIN
    QLibrary lib{pack() + "onnxruntime.dll"};
#endif
    const OrtApi *api = nullptr;
    OrtEnv *env = nullptr;
    OrtSession *session = nullptr;
    OrtMemoryInfo *memory = nullptr;
    void check(OrtStatus *s) {
        if (!s) return;
        qWarning() << "Read Along:" << api->GetErrorMessage(s);
        api->ReleaseStatus(s);
        throw QStringLiteral("Couldn’t run the alignment model.");
    }
    void load() {
        // The input/output names, dimensions and alphabet below belong to v1.
        QFile modelFile(pack()+"cavaalign.onnx");
        QCryptographicHash digest(QCryptographicHash::Sha256);
        if (!modelFile.open(QFile::ReadOnly) || !digest.addData(&modelFile) ||
            digest.result().toHex()!="79b0aeafd305ba663a399251e61b3f98be608f16edefa40b73b6e67eddc548be")
            throw QStringLiteral("Install the original CavaAlign v1 model to sync this book.");
#ifndef Q_OS_WIN
        auto base=&OrtGetApiBase;
#else
        auto base = reinterpret_cast<decltype(&OrtGetApiBase)>(lib.resolve("OrtGetApiBase"));
#endif
        if (!base || !(api = base()->GetApi(ORT_API_VERSION)))
            throw QStringLiteral("The local ONNX runtime is missing or incompatible.");
        check(api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "Biblio", &env));
        check(api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memory));
        OrtSessionOptions *opt = nullptr;
        check(api->CreateSessionOptions(&opt));
        auto cleanup = qScopeGuard([&]{ api->ReleaseSessionOptions(opt); });
        check(api->SetIntraOpNumThreads(opt, 2));
        check(api->SetInterOpNumThreads(opt, 1));
        check(api->DisableCpuMemArena(opt));
        check(api->DisableMemPattern(opt));
        check(api->AddSessionConfigEntry(opt, "session.intra_op.allow_spinning", "0"));
#ifndef Q_OS_WIN
        if (!modelFile.seek(0)) throw QStringLiteral("Cannot reopen CavaAlign.");
        const auto bytes=modelFile.readAll();
        check(api->CreateSessionFromArray(env,bytes.constData(),bytes.size(),opt,&session));
#else
        check(api->CreateSession(env, (pack()+"cavaalign.onnx").toStdWString().c_str(), opt, &session));
#endif
    }
    ~Model() {
        if (session) api->ReleaseSession(session);
        if (memory) api->ReleaseMemoryInfo(memory);
        if (env) api->ReleaseEnv(env);
    }
    void infer(float *data, int64_t count, int skip, QVector<Frame> &out) {
        int64_t shape[] = {1, count};
        OrtValue *input[2]{}, *output[2]{};
        auto cleanup = qScopeGuard([&]{
            for (auto *v : input) if (v) api->ReleaseValue(v);
            for (auto *v : output) if (v) api->ReleaseValue(v);
        });
        check(api->CreateTensorWithDataAsOrtValue(memory,data,count*sizeof(float),shape,2,
                                                  ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,&input[0]));
        check(api->CreateTensorWithDataAsOrtValue(memory,&count,sizeof(count),shape,1,
                                                  ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64,&input[1]));
        const char *names[] = {"waveform","lengths"}, *results[] = {"log_probs","out_lengths"};
        check(api->Run(session,nullptr,names,input,2,results,2,output));
        void *raw = nullptr, *n = nullptr;
        check(api->GetTensorMutableData(output[0], &raw));
        check(api->GetTensorMutableData(output[1], &n));
        auto frames = static_cast<const float *>(raw);
        int limit = qMin<int64_t>(*static_cast<int64_t *>(n),skip+320);
        for (int t=skip; t<limit; ++t) {
            Frame f;
            std::copy_n(frames+t*29,29,f.begin());
            out.append(f);
        }
    }
};

// Use speech only to locate text. All displayed ranges are EPUB offsets.
struct Corpus {
    QList<alignment::SpineDocument> prose;
    QStringList hrefs;
    QVector<Word> words;
    QByteArray letters;
    QVector<int> owner;
    QHash<quint64,QVector<int>> anchors;
    static quint64 gram(const char *s) {
        quint64 g = 0;
        for (int i=0;i<7;++i) g = (g << 5) | (s[i]-'a');
        return g;
    }
    void index(const QString &path) {
        auto epub = alignment::EpubTextIndexer().index(path);
        if (!epub.ok) throw QStringLiteral("Couldn’t read this EPUB.");
        QRegularExpression token("[a-z]+(?:'[a-z]+)*");
        for (const auto &doc : epub.documents) {
            int d = hrefs.size();
            hrefs << doc.href;
            for (const auto &s : doc.sentences) {
                auto it = token.globalMatch(s.text);
                while (it.hasNext()) {
                    if (letters.size() > 4000000)
                        throw QStringLiteral("This edition is too large for local sync.");
                    auto m = it.next();
                    int a = s.canonicalStart + m.capturedStart();
                    int b = s.canonicalStart + m.capturedEnd();
                    for (auto c : m.captured().toLatin1()) {
                        if (c == '\'') continue;
                        letters += c;
                        owner.append(words.size());
                    }
                    words.append({d,a,b,int(s.canonicalStart),int(s.canonicalEnd)});
                }
            }
        }
        if (letters.size()<55) throw QStringLiteral("No readable English prose found.");
#ifdef COLOSSEUM_DEVELOPER_EDITION
        if (qEnvironmentVariableIsSet("COLOSSEUM_PLUTOBOOK_READALONG"))
            prose = std::move(epub.documents);
#endif
        for (int i=0;i+7<=letters.size();++i) {
            auto &hits = anchors[gram(letters.constData()+i)];
            if (hits.size()<33) hits.append(i);
        }
    }
    int locate(const QByteArray &q) const {
        if (q.size()<55) return -1;
        QHash<int,int> votes;
        QVector<QPair<int,int>> hits;
        for (int i=0;i+7<=q.size();++i) {
            auto it = anchors.constFind(gram(q.constData()+i));
            if (it == anchors.cend() || it->size()>32) continue;
            for (int at : *it) {
                ++votes[(at-i+16)/32];
                hits.append({i,at-i});
            }
        }
        // Nearby offsets account for contractions and short omissions. Reject
        // competing passages and anchors concentrated in a single short phrase.
        int best=-1, count=0, runner=0;
        for (auto it=votes.cbegin();it!=votes.cend();++it) {
            int score=it.value()+votes.value(it.key()-1)+votes.value(it.key()+1);
            if (score>count) { count=score; best=it.key()*32; }
        }
        if (count<6) return -1;
        for (auto it=votes.cbegin();it!=votes.cend();++it)
            if (qAbs(it.key()*32-best)>qMax(80,int(q.size()/2)))
                runner=qMax(runner,it.value()+votes.value(it.key()-1)+votes.value(it.key()+1));
        if (runner*4>=count*3) return -1;
        QVector<int> offsets;
        int lo=q.size(), hi=0;
        for (auto [i,offset] : hits) if (qAbs(offset-best)<=48) {
            offsets << offset; lo=qMin(lo,i); hi=qMax(hi,i);
        }
        if (hi-lo<q.size()*.35) return -1;
        std::sort(offsets.begin(),offsets.end());
        return qMax(0,offsets[offsets.size()/2]);
    }
    // JSON3 times refer to the streamed recording. Anchor phrases against the
    // actual displayed text, never offsets counted in a provider's HTML.
    QVector<Cue> captionWindow(const QJsonArray &tokens, int start) const {
        QByteArray query;
        QVector<int> at, times;
        for (const auto &token : tokens) {
            const auto row=token.toArray();
            const int ms=row.at(0).toInt(-1);
            const auto word=row.at(1).toString().toLatin1();
            if (ms<start || ms>=start+hop || word.isEmpty() || word.size()>128 ||
                (!times.isEmpty() && ms<=times.last())) continue;
            at.append(query.size());
            times.append(ms);
            query+=word;
        }
        if (at.size()<8 || at.size()>256) return {};
        const int pos=locate(query);
        if (pos<0) return {};
        at.append(query.size());
        QVector<Cue> cues;
        // A word needs an exact four-word context near the voted offset.
        // Leave uncertain words unpainted. Sparse windows go to CavaAlign.
        for (int i=0;i+4<at.size();++i) {
            const auto phrase=query.mid(at[i],at[i+4]-at[i]);
            if (phrase.size()<10) continue;
            const int expected=pos+at[i];
            const int found=letters.indexOf(phrase,qMax(0,expected-32));
            if (found<0 || found>expected+32) continue;
            for (int j=i;j<i+4;++j) {
                const int offset=found+at[j]-at[i], word=owner[offset];
                if ((!cues.isEmpty() && (word<=cues.last().word || times[j]<=cues.last().from)) ||
                    (offset && owner[offset-1]==word)) continue;
                const int end=qMin(times[j]+500,times.value(j+1,times[j]+280));
                cues.append({word,times[j],end});
            }
        }
        if (cues.size()<8 || cues.size()*2<times.size() ||
            cues.last().from-cues.first().from<4000) return {};
        return cues;
    }

    // Semi-global Viterbi alignment. Each frame can extend the current
    // letter, consume a blank or start a letter. Skips permit edition gaps.
    QVector<Cue> align(const QVector<Frame> &frames, int origin, int nominal) const {
        QByteArray q;
        QVector<int> emitted;
        int last=-1;
        for (const auto &f : frames) {
            int id=std::max_element(f.begin(),f.end())-f.begin();
            if (last!=id && id && id!=25 && id!=28) {
                q+=alphabet[id];
                emitted.append(origin+int(&f-frames.constData())*20);
            }
            last=id;
        }
        const int pos=locate(q);
        if (pos<0) return {};
        const int first=qMax(0,pos-42), limit=qMin(int(letters.size()),int(pos+q.size()+72));
        const int width=limit-first+1, n=frames.size();
        QVector<float> prev(width), next(width);
        QVector<unsigned char> trace(n*width);
        QVector<int> ids(width);
        for (int j=1;j<width;++j) {
            ids[j]=alphabet.indexOf(letters[first+j-1]);
            prev[j]=-0.15f*j;
        }
        for (int t=0;t<n;++t) {
            const auto &f=frames[t];
            const float blank=qMax(f[0],*std::max_element(f.begin(),f.end())-5.f);
            next[0]=prev[0]+blank;
            for (int j=1;j<width;++j) {
                float score=prev[j]+blank;
                unsigned char op=0;
                if (prev[j-1]+f[ids[j]]>score) { score=prev[j-1]+f[ids[j]]; op=1; }
                if (prev[j]+f[ids[j]]>score) { score=prev[j]+f[ids[j]]; op=2; }
                if (next[j-1]-4.f>score) { score=next[j-1]-4.f; op=3; }
                next[j]=score; trace[t*width+j]=op;
            }
            prev.swap(next);
        }
        int j=std::max_element(prev.begin(),prev.end())-prev.begin(), measured=0;
        QVector<Cue> cues;
        for (int t=n-1;t>=0 && j>0;) {
            auto op=trace[t*width+j];
            if (op==3) { --j; continue; }
            if (op) {
                int word=owner[first+j-1], ms=origin+t*20;
                if (cues.isEmpty() || cues.last().word!=word) cues.append({word,ms,ms+20});
                // Backtracking runs right to left. Do not stretch a word
                // back across a pause to absorb unrelated opening sounds.
                else if (cues.last().from-ms<=480) cues.last().from=ms;
                if (op==1) { --j; ++measured; }
            }
            --t;
        }
        if (measured<q.size()*.63 || cues.size()<6) return {};
        std::reverse(cues.begin(),cues.end());
        // Forced alignment may assign opening credits to the end of an
        // unrelated EPUB page. Require lexical support before crossing to
        // an earlier document than the first local seven-letter anchor.
        if (nominal<180000 && !cues.isEmpty()) {
            for (int i=0;i+7<=q.size();++i) {
                const auto it=anchors.constFind(gram(q.constData()+i));
                if (it==anchors.cend() || it->size()>32) continue;
                int found=-1;
                for (int offset : *it)
                    if (qAbs(offset-i-pos)<=24 && (found<0 || qAbs(offset-i-pos)<qAbs(found-i-pos))) found=offset;
                if (found<0) continue;
                const int doc=words[owner[found]].doc;
                cues.removeIf([&](const Cue &c) {
                    return words[c.word].doc<doc && c.from<emitted[i];
                });
                break;
            }
        }
        cues.removeIf([nominal](Cue c){return c.from<nominal || c.from>=nominal+hop;});
        return cues;
    }
};


#ifndef Q_OS_ANDROID
QString decoder() {
#ifdef Q_OS_WIN
    if (QFileInfo::exists(pack()+"ffmpeg.exe")) return pack()+"ffmpeg.exe";
    const auto bundled = QCoreApplication::applicationDirPath() + "/tools/ffmpeg.exe";
    if (QFileInfo::exists(bundled)) return bundled;
#else
    const auto bundled = QCoreApplication::applicationDirPath() + "/ffmpeg";
    if (QFileInfo(bundled).isExecutable()) return bundled;
#endif
    return QStandardPaths::findExecutable("ffmpeg");
}
// Bound HTTPS reads for short narration windows. Older FFmpeg builds lack request_size.
QStringList audioInput(const QString &audio) {
    if (audio.startsWith("https://") && QUrl(audio).host().endsWith(".googlevideo.com")) {
        static const bool chunks = [] {
            QProcess help;
            help.start(decoder(), {"-hide_banner", "-h", "protocol=https"});
            return help.waitForFinished(3000) && help.readAllStandardOutput().contains("-request_size ");
        }();
        if (chunks) return {"-request_size","1048576","-multiple_requests","1","-i",audio};
    }
    return {"-i",audio};
}
void finish(QProcess &ff, const QString &audio, const std::function<bool()> &stale) {
    if (!ff.waitForStarted()) throw QStringLiteral("The audio decoder is unavailable.");
    QElapsedTimer clock; clock.start();
    const int patience=audio.startsWith(QStringLiteral("http://127.0.0.1:")) ? 60000 : 20000;   // a torrent may have to fetch it first
    while (!ff.waitForFinished(100) && ff.state()!=QProcess::NotRunning) {
        if (stale() || clock.elapsed()>patience) {
            ff.kill(); ff.waitForFinished();
            throw QStringLiteral("Audio decoding stopped.");
        }
    }
}
#endif
// How long a recording runs, in ms, as its header says: nothing is decoded. -1: it doesn't say.
qint64 lengthOf([[maybe_unused]] const QString &audio, [[maybe_unused]] const std::function<bool()> &stale) {
#ifndef Q_OS_ANDROID
    QProcess ff;
    ff.start(decoder(),QStringList{"-hide_banner","-nostdin"} + audioInput(audio));   // exits with an error: there is no output
    finish(ff,audio,stale);
    const auto said=QString::fromUtf8(ff.readAllStandardError());
    static const QRegularExpression duration("Duration: (?:(\\d+):(\\d\\d):(\\d\\d\\.\\d+)|N/A)");
    const auto m=duration.match(said);
    if (!m.hasMatch()) throw QStringLiteral("Couldn’t decode this recording.");
    if (!m.captured(1).isEmpty())
        return qint64((m.captured(1).toInt()*3600+m.captured(2).toInt()*60+m.captured(3).toDouble())*1000);
#endif
    return -1;
}
// Where listening goes on when the beginning doesn't match, in ms: the middle. An audiobook may open with
// credits, music or a long foreword that isn't in the book.
int middleOf(qint64 length, bool manyFiles) {
    if (length<0) return manyFiles ? 0 : 33*hop;      // unsaid: the middle file, or ten minutes in
    const int last=int(qMax<qint64>(0,length-kPassages*hop)/hop);
    return qMin(int(length/2/hop),last)*hop;
}
// Shared by every recording of one book, also while several of them race. The lock covers making the
// model and the corpus. Neither changes after that, and one model may run on several threads.
struct SessionData {
    QMutex lock;
    std::shared_ptr<Model> model;
    Corpus corpus;
};
// What the racing recordings said. Listening takes seconds and comparing takes none, so another copy of the
// book is tried against this instead of the audio.
struct Heard {
    struct Passage { QVector<Frame> frames; bool end; };
    QMutex lock;
    QHash<QPair<QString,int>,Passage> passages;
    QHash<QString,qint64> lengths;
    qint64 length(const QString &audio, const std::function<bool()> &stale) {
        {
            QMutexLocker held(&lock);
            const auto it=lengths.constFind(audio);
            if (it!=lengths.cend()) return *it;
        }
        const qint64 ms=lengthOf(audio,stale);
        QMutexLocker held(&lock);
        lengths.insert(audio,ms);
        return ms;
    }
    bool recall(const QString &audio,int start,QVector<Frame> &frames,bool &end) {
        QMutexLocker held(&lock);
        const auto it=passages.constFind({audio,start});
        if (it==passages.cend()) return false;
        frames=it->frames; end=it->end;
        return true;
    }
    void keep(const QString &audio,int start,const QVector<Frame> &frames,bool end) {
        QMutexLocker held(&lock);
        passages.insert({audio,start},{frames,end});
    }
};
bool streamed(const QString &audio) { return audio.startsWith(QStringLiteral("http://127.0.0.1:")); }
QString timingDirectory(const QString &epub, const QString &audio) {
    QCryptographicHash hash(QCryptographicHash::Sha256);
    for (auto path : {epub,audio}) {
        if (path.startsWith("https://") && QUrl(path).host().endsWith(".googlevideo.com")) {
            // Signed stream URLs expire. The CDN path alone is /videoplayback for every book.
            const auto id = QUrlQuery(QUrl(path)).queryItemValue("id");
            hash.addData(id.isEmpty() ? path.toUtf8() : QByteArray("youtube:") + id.toUtf8());
            continue;
        }
        if (streamed(path)) {   // out of a torrent: its hash and file number name it, whatever the engine's port
            hash.addData(QUrl(path).path().toUtf8());
            continue;
        }
        QFile f(path);
        if (!f.open(QFile::ReadOnly)) throw QStringLiteral("The local file is unavailable.");
        hash.addData(QByteArray::number(f.size()));
        hash.addData(QByteArray::number(QFileInfo(f).lastModified().toMSecsSinceEpoch()));
        hash.addData(f.read(65536));
        f.seek(qMax<qint64>(0,f.size()-65536));
        hash.addData(f.read(65536));
    }
#ifdef COLOSSEUM_READALONG_PROBE
    return QStringLiteral("./cache")
#else
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
#endif
        +"/read-along/v2/"+QString::fromLatin1(hash.result().toHex())+"/";
}
struct Worker {
    std::shared_ptr<SessionData> data;
    std::shared_ptr<Heard> heard;        // only while pairing
    QString epub, audio, cache;
    std::atomic_bool cancelled{false};
    bool jump=false;                     // pairing in the middle: found by estimate, so its times aren't kept
    int anchor=0;                        // the window that one jump into the file lands on
    // Published once, after the worker has validated the saved word index.
    QMap<int,QVector<Cue>> saved;
    std::atomic_uint generation{0};
    QVector<Cue> readWindow(int start) const {
        QVector<Cue> cues;
        QFile stored(cache+QString::number(start));
        if (!stored.open(QFile::ReadOnly) || stored.size()<=0 || stored.size()>16000 || stored.size()%12) return {};
        QDataStream in(&stored);
        while (!in.atEnd()) {
            Cue c;
            in>>c.word>>c.from>>c.to;
            if (in.status()!=QDataStream::Ok || c.word<0 || c.word>=data->corpus.words.size() ||
                c.from<start || c.from>=start+hop || c.to<=c.from || c.to>start+hop+2000 ||
                (!cues.isEmpty() && cues.last().from>=c.from)) return {};
            cues << c;
        }
        return cues;
    }
    Slice window(int start, unsigned ticket) {
        auto stale=[&]{ return cancelled || generation!=ticket; };
        if (stale()) return {};
        Slice result;
        try {
            auto &corpus=data->corpus;
            if (cache.isEmpty()) {
                {
                    QMutexLocker making(&data->lock);
                    if (corpus.words.isEmpty()) {
                        Corpus indexed;
                        indexed.index(epub);
                        corpus=std::move(indexed);
                    }
                    cache=timingDirectory(epub,audio);
                    QDir().mkpath(cache);            // fails if two threads make its parents at once
                }
                // Keep all validated ranges searchable even while inference is busy.
                const auto names=QDir(cache).entryList(QDir::Files|QDir::NoSymLinks,QDir::Unsorted);
                for (const auto &name : names) {
                    if (cancelled) return {};
                    bool ok=false;
                    int t=name.toInt(&ok);
                    if (!ok || t<0 || t>INT_MAX-hop-2000 || t%hop || name!=QString::number(t)) continue;
                    auto cues=readWindow(t);
                    if (!cues.isEmpty() || !QFileInfo(cache+name).size()) saved.insert(t,std::move(cues));
                }
#if defined(Q_OS_WIN) && defined(COLOSSEUM_DEVELOPER_EDITION)
                const QDir online(QStandardPaths::writableLocation(QStandardPaths::CacheLocation)+"/read-along/online");
                if (QFileInfo(epub).absoluteDir()==online && QUrl(audio).host().endsWith(".googlevideo.com")) {
                    QFile file(epub+".json");
                    if (file.open(QIODevice::ReadOnly) && file.size()<16*1024*1024) {
                        const auto captions=QJsonDocument::fromJson(file.readAll()).object();
                        QMap<int,QVector<Cue>> candidates;
                        for (auto it=captions.begin();it!=captions.end();++it) {
                            if (stale()) return {};
                            bool ok=false;
                            const int t=it.key().toInt(&ok);
                            if (!ok || t<0 || t>INT_MAX-hop || t%hop) continue;
                            auto cues=corpus.captionWindow(it.value().toArray(),t);
                            if (!cues.isEmpty()) candidates.insert(t,std::move(cues));
                        }
                        for (auto it=candidates.cbegin();it!=candidates.cend();++it) {
                            const auto next=candidates.constFind(it.key()+hop);
                            if (next==candidates.cend()) continue;
                            const int gap=next->first().word-it->last().word;
                            if (gap<0 || gap>60) continue;
                            saved.insert(it.key(),it.value());
                            saved.insert(next.key(),next.value());
                        }
                        qInfo()<<"Read Along caption windows"<<saved.size();
                        if (heard && !saved.isEmpty() && saved.firstKey()<=4*hop) {
                            const int opening=saved.firstKey();
                            for (int t=0;t<opening;t+=hop) saved.insert(t,QVector<Cue>{});
                        }
                    }
                }
#endif
                if (saved.contains(start)) {
                    result.cues=saved.value(start);
                    return result;
                }
            }
            QString path=cache+QString::number(start);
            if (stale()) return {};
            if (epub.contains("/read-along/online/")) qInfo()<<"Read Along CavaAlign fallback at"<<start;
            const int origin=qMax(0,start-2000);
            QVector<Frame> frames;
            if (!heard || !heard->recall(audio,start,frames,result.end)) {
                std::shared_ptr<Model> model;
                {
                    QMutexLocker making(&data->lock);
                    if (!data->model) {
                        auto fresh=std::make_shared<Model>();
                        fresh->load();
                        data->model=std::move(fresh);
                    }
                    model=data->model;
                }
                if (stale()) return {};
#ifdef Q_OS_ANDROID
                QByteArray pcm=alignment::decodeNarration(audio,origin,start+hop+2000-origin,stale);
                if (stale()) return {};
#else
                result.waiting=streamed(audio);   // a decode that fails may only be waiting for the torrent
                QProcess ff;
                // An exact seek reads an MP3 from its beginning, so a torrent would have to fetch all of it
                // first. Pairing goes to the middle by estimate instead, once, and counts its passages
                // from there, so that each carries on where the last stopped.
                const int from=jump ? qMax(0,anchor-2000) : origin;
                QStringList args{"-v","error","-nostdin"};
                if (jump) args<<"-fflags"<<"+fastseek";
                args<<"-ss"<<QString::number(from/1000);
                args+=audioInput(audio);
                if (origin>from) args<<"-ss"<<QString::number(origin/1000-from/1000);
                args<<"-map"<<"0:a:0"<<"-t"<<QString::number((start+hop+2000-origin)/1000)
                    <<"-ar"<<"16000"<<"-ac"<<"1"<<"-f"<<"f32le"<<"pipe:1";
                ff.start(decoder(),args);
                finish(ff,audio,stale);
                if (ff.exitStatus()!=QProcess::NormalExit || ff.exitCode()!=0) {
                    // Never log stderr directly: it includes the signed media URL.
                    if (ff.readAllStandardError().contains("403 Forbidden"))
                        throw QStringLiteral("Audio server refused the stream (HTTP 403).");
                    throw QStringLiteral("Couldn’t decode this recording.");
                }
                if (start==0 && heard && !ff.peek(1).isEmpty())
                    qInfo()<<"Read Along decoded opening"<<(audio.startsWith("https://") ? "HTTPS" : "local or torrent");
                // A stream cut short looks like the end of the recording, but isn't.
                if (streamed(audio) && ff.readAllStandardError().contains("prematurely"))
                    throw QStringLiteral("The recording stopped arriving.");
                QByteArray pcm=ff.readAllStandardOutput();
                result.waiting=false;
#endif
                int samples=pcm.size()/4;
                result.end=samples<(start+hop-origin)*16;
                for (int i=0;i+400<=samples;i+=102400) {
                    if (stale()) return {};
                    int left=qMax(0,i-51200);
                    try {
                        model->infer(reinterpret_cast<float *>(pcm.data())+left,
                                     qMin(samples,i+102480)-left,(i-left)/320,frames);
                    } catch (...) {
                        QMutexLocker making(&data->lock);
                        if (data->model==model) data->model.reset(); // A failed inference session may remain unusable.
                        throw;
                    }
                }
                if (heard && !stale()) heard->keep(audio,start,frames,result.end);
            }
            if (stale()) return {};
            result.cues=corpus.align(frames,origin,start);
            if (!jump && !stale()) {     // empty: heard, and not in this book (credits, or another book)
                QSaveFile file(path);
                if (file.open(QFile::WriteOnly)) {
                    QDataStream out(&file);
                    for (auto c : result.cues) out<<c.word<<c.from<<c.to;
                    file.commit();
                }
            }
        } catch (const QString &message) { result.error=message; }
        catch (...) { result.error=QStringLiteral("Couldn’t prepare Read Along."); }
        return result;
    }
};
QVariantMap span(int a,int b) { return {{"start",a},{"end",b}}; }
}

struct LiveNarration::State {
    std::shared_ptr<Worker> worker=std::make_shared<Worker>();
    QString book;
    std::shared_ptr<State> upcoming;
    bool seeking=false, continuation=false;
    QStringList recording;                  // the files of the recording that paired, if this is one of them
    bool opening=false;                     // it paired by its beginning, so windows holds where the text starts
    int file=0, position=0, painted=-1, last=-1;
    bool busy=false;
    int active=-1;
    QElapsedTimer wait;
    QTimer deadline;
    QTimer retry;
    int failures=0;
    void resetRetry() {
        retry.stop();
        failures=0;
    }
    bool nearby(int radius) const {
        for (int t=qMax(0,position-radius)/hop*hop; t<=position+radius; t+=hop) {
            auto it=windows.constFind(t);
            if (it==windows.cend()) continue;
            for (const auto &cue : *it)
                if (qAbs(cue.from-position)<=radius) return true;
        }
        return false;
    }
    void redirect() {
        if (busy && active!=nextMissing(position/hop*hop)) ++worker->generation;
        if (upcoming && upcoming->busy) ++upcoming->worker->generation;
    }
    int nextMissing(int start) const {
        while (windows.contains(start)) start+=hop;
        return start;
    }
    void cancel() {
        deadline.stop();
        resetRetry();
        worker->cancelled=true;
        if (upcoming) upcoming->worker->cancelled=true;
    }
    QMap<int,QVector<Cue>> windows;
    const Cue *at(int ms) const {
        const Cue *hit=nullptr;
        for (int t=qMax(0,ms/hop*hop-hop); t<=ms; t+=hop) {
            auto it=windows.constFind(t);
            if (it==windows.cend()) continue;
            for (const Cue &c : *it) {
                if (c.from>ms) break;
                if (ms<c.to+350) hit=&c;
            }
        }
        return hit;
    }
};
struct LiveNarration::Runner {
    QString recording;
    QStringList files;
    std::shared_ptr<State> state;     // of the file being heard
    int file=0, heard=0, failures=0;
    bool middle=false;                // the beginning didn't match
    int next=0;                       // the window to hear next; -1: the middle isn't found yet
};
struct LiveNarration::Race {
    QString book;
    std::shared_ptr<SessionData> data=std::make_shared<SessionData>();
    std::shared_ptr<Heard> heard=std::make_shared<Heard>();
    QList<std::shared_ptr<Runner>> runners;
};
LiveNarration::LiveNarration(QObject *parent):QObject(parent) { m_pool.setMaxThreadCount(1); m_racers.setMaxThreadCount(3); }
LiveNarration::~LiveNarration() {
    if (m_state) m_state->cancel();
    stopPairing();
    m_pool.waitForDone();
    m_racers.waitForDone();
}
void LiveNarration::stopPairing() {
    if (const auto race=std::exchange(m_race,{}))
        for (const auto &runner : std::as_const(race->runners)) runner->state->cancel();
    m_paired.reset();
}
void LiveNarration::pair(const QString &epub, const QString &recording, const QStringList &files) {
    if (!m_race || m_race->book!=epub) {
        auto race=std::make_shared<Race>();
        race->book=epub;
        if (m_race) race->heard=m_race->heard;      // another copy of the book
        stopPairing();
        m_race=race;
    }
    if (files.isEmpty()) { emit unpaired(recording); return; }
    auto runner=std::make_shared<Runner>();
    runner->recording=recording; runner->files=files;
    runner->state=std::make_shared<State>();
    runner->state->worker->epub=epub; runner->state->worker->audio=files.first();
    runner->state->worker->data=m_race->data;
    runner->state->worker->heard=m_race->heard;
    m_race->runners.append(runner);
    listen(m_race,runner);
}
void LiveNarration::listen(const std::shared_ptr<Race> &race,const std::shared_ptr<Runner> &runner) {
    auto *watch=new QFutureWatcher<Slice>(this);
    connect(watch,&QFutureWatcher<Slice>::finished,this,[this,race,runner,watch]{
        watch->deleteLater();
        if (race!=m_race) return;
        const auto s=runner->state;
        const auto slice=watch->result();
        const auto refuse=[&]{
            s->cancel();
            race->runners.removeOne(runner);
            emit unpaired(runner->recording);
        };
        if (slice.start>=0) runner->next=slice.start;      // a retry hears the same passage
        if (!slice.error.isEmpty()) {
            qWarning()<<"Read Along pairing:"<<runner->recording<<slice.error;
            if (++runner->failures>=3) refuse();
            else QTimer::singleShot(1000,this,[this,race,runner]{ if (race==m_race) listen(race,runner); });
            return;
        }
        qInfo()<<"Read Along pairing:"<<runner->recording<<"file"<<runner->file<<"at"<<slice.start/1000<<"s:"
               <<slice.cues.size()<<"words";
        if (!s->worker->saved.isEmpty()) s->windows.swap(s->worker->saved);
        s->windows.insert(slice.start,slice.cues);
        // Two passages in a row, the second carrying on where the first stopped. One could be chance.
        for (auto it=s->windows.cbegin(); it!=s->windows.cend(); ++it) {
            const auto next=s->windows.constFind(it.key()+hop);
            if (it->isEmpty() || next==s->windows.cend() || next->isEmpty()) continue;
            const int gap=next->first().word-it->last().word;
            if (gap<0 || gap>60) continue;
            race->runners.removeOne(runner);
            stopPairing();
            // The reader takes over what was heard at the beginning. From the middle it starts anew,
            // with exact times; the beginning it finds saved.
            const bool opening=!runner->middle;
            if (!opening) { turnTo(runner,runner->file); runner->state->worker->jump=false; }
            runner->state->worker->heard.reset();
            runner->state->recording=runner->files;
            runner->state->opening=opening;
            m_paired=runner->state;
            emit paired(runner->recording);
            return;
        }
        ++runner->heard;
        if (runner->heard<kPassages || (runner->heard==kPassages && !slice.cues.isEmpty())) {
            if (!slice.end) { runner->next=s->nextMissing(slice.start+hop); listen(race,runner); return; }
            if (runner->file+1<runner->files.size()) {     // a short file: the reading goes on in the next
                turnTo(runner,runner->file+1);
                runner->next=0;
                listen(race,runner);
                return;
            }
        }
        if (runner->middle) { refuse(); return; }
        turnTo(runner,runner->files.size()/2);
        runner->middle=true; runner->heard=0; runner->next=-1;
        listen(race,runner);
    });
    const auto &worker=runner->state->worker;
    watch->setFuture(QtConcurrent::run(&m_racers,[worker,next=runner->next,many=runner->files.size()>1]{
        Slice slice;
        int start=next;
        if (start<0) {
            try {
                start=middleOf(worker->heard->length(worker->audio,[&]{ return worker->cancelled.load(); }),many);
                worker->anchor=start;
                worker->jump=true;
            } catch (const QString &message) { slice.error=message; return slice; }
        }
        slice=worker->window(start,0);
        slice.start=start;
        return slice;
    }));
}
void LiveNarration::turnTo(const std::shared_ptr<Runner> &runner,int file) {
    const auto old=runner->state->worker;
    auto s=std::make_shared<State>();
    s->file=runner->file=file;
    s->worker->epub=old->epub; s->worker->audio=runner->files[file];
    s->worker->data=old->data; s->worker->heard=old->heard; s->worker->jump=old->jump;
    runner->state=s;
}
bool LiveNarration::available() const {
#ifdef Q_OS_ANDROID
    return QFileInfo::exists(pack()+"cavaalign.onnx");
#elif defined(COLOSSEUM_UNIX_READER)
    return QFileInfo::exists(pack()+"cavaalign.onnx") && !decoder().isEmpty();
#else
    return QFileInfo::exists(pack()+"cavaalign.onnx") && QFileInfo::exists(pack()+"onnxruntime.dll")
        && !decoder().isEmpty();
#endif
}
void LiveNarration::stop() {
    if (m_state) m_state->cancel();
    m_state.reset();
    m_error.clear(); m_buffering=false; m_scanned=m_ahead=0;
    emit clearRequested(); emit changed();
}
void LiveNarration::begin(QString book, QString epub, QString audio, int file, qint64 ms) {
    auto old=m_state;
    const auto won=std::exchange(m_paired,{});
    const bool heard=won && won->worker->epub==epub;
    const bool same=old && old->book==book && old->worker->epub==epub && m_error.isEmpty();
    std::shared_ptr<State> prepared;
    if (same && old->upcoming && old->upcoming->file==file && old->upcoming->worker->audio==audio)
        prepared=std::move(old->upcoming);
    else if (heard && won->file==file && won->worker->audio==audio)
        prepared=won;
    stop();
    auto s=m_state=prepared ? prepared : std::make_shared<State>();
    s->book=book; s->file=file; s->position=qMax<qint64>(0,ms);
    s->continuation=same && old->file!=file;
    if (heard && won->recording.contains(audio)) s->recording=won->recording;
    else if (same && old->recording.contains(audio)) s->recording=old->recording;
    // The worker may be inside inference. Never tie the listening deadline to it.
    s->deadline.setTimerType(Qt::PreciseTimer);
    connect(&s->deadline,&QTimer::timeout,this,&LiveNarration::pump);
    // Switching tracks in an active book must never wait indefinitely for
    // a missing preview, a spoken intro or a temporarily unavailable file.
    if (s->continuation) {
        s->seeking=true;
        s->wait.start();
        s->deadline.start(100);
    }
    s->retry.setSingleShot(true);
    connect(&s->retry,&QTimer::timeout,this,&LiveNarration::pump);
    if (!prepared) {
        s->worker->epub=epub; s->worker->audio=audio;
        s->worker->data=same ? old->worker->data : heard ? won->worker->data : std::make_shared<SessionData>();
    }
    // A split recording may cut through one spoken word. Keep the stronger
    // cue when the previous file ended with a partial word.
    if (same && prepared && old->last>=0 && !old->windows.isEmpty()) {
        const auto &tail=old->windows.last();
        auto it=s->windows.find(0);
        if (!tail.isEmpty() && it!=s->windows.end() && !it->isEmpty()) {
            const auto a=tail.last(), b=it->first();
            if (a.word==b.word && a.to-a.from>=b.to-b.from) it->removeFirst();
        }
    }
    m_follow=true; m_buffering=true;
    emit followStateChanged(); emit changed();
    pump();
}
void LiveNarration::prepareNext(QString audio) {
    auto s=m_state;
    if (!s || audio.isEmpty() || audio==s->worker->audio || s->upcoming) return;
    auto next=s->upcoming=std::make_shared<State>();
    next->file=s->file+1;
    next->worker->data=s->worker->data;
    next->worker->epub=s->worker->epub;
    next->worker->audio=audio;
    pump();
}

void LiveNarration::pump() {
    auto s=m_state;
    if (!s) return;
    if (s->seeking) {
        const auto elapsed=s->wait.elapsed();
        if (elapsed>=6000 || s->nearby(4000+int(elapsed))) {
            s->deadline.stop();
            s->seeking=false;
            m_buffering=false;
            emit changed();
            emit readyAt(s->position);
            if (s!=m_state) return;
            paint();
        }
    }
    if (s->busy || !m_error.isEmpty()) return;
    const int previous=m_ahead;
    int base=s->position/hop*hop, next=base, first=-1;
    while (s->windows.contains(next)) {
        const auto &cues=s->windows.constFind(next).value();
        if (first<0) for (const auto &cue : cues) {
            if (cue.to>s->position) { first=cue.from; break; }
        }
        next+=hop;
    }
    m_scanned=(next-base)/1000;
    m_ahead=first<0 ? 0 : qMax(0,next-qMax(first,s->position))/1000;
    // A short decoder read can look like EOF. Trust a confirmed playhead
    // beyond that window over the earlier estimate.
    if (s->last>=0 && base>s->last) s->last=-1;
    bool end=s->last>=0 && next>s->last;
    // Pairing already heard this recording read the book: the voice needn't wait for the opening to match.
    // It starts once that has been heard, and the highlighting joins where the text begins.
    const bool proven=!s->recording.isEmpty();
    if (m_buffering && !s->seeking && (proven ? m_scanned>0 : first>=0 && (m_ahead>=25 || end))) {
        m_buffering=false;
        // After a win from the middle the voice starts at the beginning, unless the text does too.
        if (first>=0 && !s->continuation && s->position<1500 && (!proven || s->opening || first<hop))
            s->position=qMax(0,first-1250);
        emit changed(); emit readyAt(s->position);
        if (s!=m_state) return;
        paint();
    } else if (m_buffering && !s->seeking && end && s->upcoming) {
        m_buffering=false;               // a file of credits: it plays, and the next one is followed
        emit changed(); emit readyAt(s->position);
        if (s!=m_state) return;
    } else if (m_buffering && !s->seeking && (end || m_scanned>=180)) {
        m_error=tr("No reliable match here. Try another position or edition.");
        emit changed(); return;
    }
    if (m_buffering || previous!=m_ahead) emit changed();
    if (s!=m_state || s->retry.isActive() || s->busy) return;
    if (end || (!m_buffering && next-s->position>=65000)) {
        // Speculative work never competes with playback for a second model.
        // Warm at most three windows. A failed preview is retried on activation.
        auto ahead=s->upcoming;
        if (!ahead || ahead->busy || ahead->last>=0 || ahead->windows.size()>=3) return;
        schedule(ahead,ahead->nextMissing(0));
        return;
    }
    schedule(s,next);
}

void LiveNarration::schedule(const std::shared_ptr<State>& s,int next) {
    s->busy=true;
    s->active=next;
    const auto ticket=s->worker->generation.load();
    auto *watch=new QFutureWatcher<Slice>(this);
    connect(watch,&QFutureWatcher<Slice>::finished,this,[this,s,watch,next,ticket]{
        watch->deleteLater();
        if (!m_state || (s!=m_state && s!=m_state->upcoming)) return;
        auto slice=watch->result();
        s->busy=false;
        if (!s->worker->saved.isEmpty()) s->windows.swap(s->worker->saved);
        if (ticket!=s->worker->generation) { pump(); return; }
        if (!slice.error.isEmpty()) {
            if (s!=m_state) { m_state->upcoming.reset(); return; }
            // Keep the initial setup error visible for an unreadable book.
            // Once playing, never latch an error or restart the audio. Retry
            // from the latest position, even if position notifications stop.
            if (m_buffering && !s->seeking && s->failures>=3 && !slice.waiting) {
                m_error=slice.error;
                emit changed();
                return;
            }
            const int delay=qMin(30000,1000 << s->failures);
            s->failures=qMin(5,s->failures+1);
            s->retry.start(delay);
            qWarning()<<"Read Along retry in ms"<<delay<<"window"<<next
                      <<"playhead"<<s->position<<slice.error;
            if (s->seeking) {
                s->deadline.stop();
                s->seeking=false;
                m_buffering=false;
                emit changed(); emit readyAt(s->position);
                return;
            }
            return;
        }
        if (s->failures) {
            qInfo()<<"Read Along resumed at window"<<next<<"playhead"<<s->position;
            s->resetRetry();
        }
        if (slice.end) s->last=next;
        s->windows.insert(next,slice.cues);
        if (s==m_state && !m_buffering) paint();
        pump();
    });
    watch->setFuture(QtConcurrent::run(&m_pool,[worker=s->worker,next,ticket]{return worker->window(next,ticket);}));
}
alignment::SpineDocument LiveNarration::currentProse() const {
    const auto s = m_state;
    if (!s || s->painted < 0) return {};
    const auto &corpus = s->worker->data->corpus;
    return corpus.prose.value(corpus.words.at(s->painted).doc);
}
void LiveNarration::paint() {
    auto s=m_state;
    if (!s || !m_follow || m_buffering) return;
    const auto *cue=s->at(s->position);
    if (!cue) {
        if (s->painted!=-1) { s->painted=-1; emit clearRequested(); }
        return;
    }
    if (s->painted==cue->word) return;
    s->painted=cue->word;
    const auto &corpus=s->worker->data->corpus;
    const auto w=corpus.words[cue->word];
    const auto href=corpus.hrefs[w.doc];
    QVariantMap location{{"spineHref",href},{"canonicalStart",w.start},{"canonicalEnd",w.end}};
    QVariantMap value{{"spineHref",href},{"sentence",span(w.sentenceStart,w.sentenceEnd)},{"word",span(w.start,w.end)}};
    value.insert(QStringLiteral("durationMs"), qMax<qint64>(0, cue->to - s->position));
    emit navigationRequested(location);
    emit paintRequested(value);
}
void LiveNarration::setPlayhead(QString book,int file,qint64 ms) {
    auto s=m_state;
    if (!s || book!=s->book || file!=s->file || m_buffering) return;
    const bool jump=qAbs(ms-s->position)>2000;
    s->position=qMax<qint64>(0,ms);
    if (jump) {
        s->resetRetry();
        m_error.clear();
        s->redirect();
    }
    if (jump && m_follow && !s->nearby(4000)) {
        s->wait.start();
        s->deadline.start(100);
        s->seeking=true;
        s->painted=-1;
        m_buffering=true;
        m_ahead=m_scanned=0;
        emit clearRequested();
        emit holdForSeek();
        emit changed();
    } else paint();
    pump();
}
void LiveNarration::detachFollow() { m_follow=false; emit clearRequested(); emit followStateChanged(); }
void LiveNarration::returnToNarration() {
    m_follow=true; emit followStateChanged();
    if (m_state) {
        m_state->resetRetry();
        m_state->painted=-1;
        paint();
        pump();
    }
}
void LiveNarration::previewTime(QString book,int file,qint64 ms) {
    auto s=m_state;
    m_preview={{"timeMs",ms},{"chapter",file},{"synced",bool(s && s->book==book && s->file==file && s->at(ms))}};
    emit previewChanged();
}
void LiveNarration::commitTime(QString book,int file,qint64 ms) {
    if (!m_state || book!=m_state->book) return;
    emit audioSeekRequested(file,ms,false);
    auto s=m_state;
    if (s && s->book==book && s->file==file && s->seeking) {
        // A second deliberate seek replaces the target. Late player callbacks
        // still cannot replace it, and the original play intent stays intact.
        s->position=qMax<qint64>(0,ms);
        s->wait.restart();
        s->resetRetry();
        s->redirect();
        pump();
        return;
    }
    setPlayhead(book,file,ms);
}
void LiveNarration::commitLocation(QString book,QVariantMap location) {
    auto s=m_state;
    if (!s || s->book!=book || m_buffering) return;
    const auto &corpus=s->worker->data->corpus;
    for (const auto &list : std::as_const(s->windows)) for (auto c : list) {
        const auto w=corpus.words[c.word];
        if (corpus.hrefs[w.doc]==location["spineHref"].toString() && w.start>=location["canonicalStart"].toInt()
            && w.start<location["canonicalEnd"].toInt()) {
            emit audioSeekRequested(s->file,c.from,true); return;
        }
    }
}
