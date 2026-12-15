#include "LiveNarration.h"
#include "EpubTextIndexer.h"
#include <onnxruntime_c_api.h>
#include <QtConcurrent>
#include <QProcess>
#include <QLibrary>
#include <QSaveFile>
#include <QStandardPaths>
#include <algorithm>
#include <cmath>
#include <array>
namespace {
constexpr int hop = 18000;
const QByteArray alphabet("_aienoutsrmkldghybpwcvjzf'qx?");
QString pack() { return QCoreApplication::applicationDirPath() + "/readalong/"; }

struct Word { int doc, start, end, sentenceStart, sentenceEnd; };
struct Cue { int word, from, to; };
struct Slice { QVector<Cue> cues; QString error; bool end = false; };
using Frame = std::array<float, 29>;
struct Model {
    QLibrary lib{pack() + "onnxruntime.dll"};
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
        auto base = reinterpret_cast<decltype(&OrtGetApiBase)>(lib.resolve("OrtGetApiBase"));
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
        check(api->CreateSession(env, (pack()+"cavaalign.onnx").toStdWString().c_str(), opt, &session));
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
    // Semi-global Viterbi alignment. Each frame can extend the current
    // letter, consume a blank or start a letter. Skips permit edition gaps.
    QVector<Cue> align(const QVector<Frame> &frames, int origin, int nominal) const {
        QByteArray q;
        int last=-1;
        for (const auto &f : frames) {
            int id=std::max_element(f.begin(),f.end())-f.begin();
            if (last!=id && id && id!=25 && id!=28) q+=alphabet[id];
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
                else cues.last().from=ms;
                if (op==1) { --j; ++measured; }
            }
            --t;
        }
        if (measured<q.size()*.63 || cues.size()<6) return {};
        std::reverse(cues.begin(),cues.end());
        cues.removeIf([nominal](Cue c){return c.from<nominal || c.from>=nominal+hop;});
        return cues;
    }
};


QString decoder() {
    if (QFileInfo::exists(pack()+"ffmpeg.exe")) return pack()+"ffmpeg.exe";
    return QStandardPaths::findExecutable("ffmpeg");
}
struct Worker {
    Model model;
    Corpus corpus;
    QString epub, audio, cache;
    std::atomic_bool cancelled{false};
    Slice window(int start) {
        Slice result;
        try {
            if (corpus.words.isEmpty()) {
                corpus.index(epub);
                QCryptographicHash hash(QCryptographicHash::Sha256);
                for (auto path : {epub,audio}) {
                    QFile f(path);
                    if (!f.open(QFile::ReadOnly)) throw QStringLiteral("The local file is unavailable.");
                    hash.addData(QByteArray::number(f.size()));
                    hash.addData(QByteArray::number(QFileInfo(f).lastModified().toMSecsSinceEpoch()));
                    hash.addData(f.read(65536));
                    f.seek(qMax<qint64>(0,f.size()-65536));
                    hash.addData(f.read(65536));
                }
                cache=QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
                    +"/read-along/v1/"+QString::fromLatin1(hash.result().toHex())+"/";
                QDir().mkpath(cache);
            }
            QString path=cache+QString::number(start);
            QFile stored(path);
            if (stored.open(QFile::ReadOnly) && stored.size()>0 && stored.size()<=16000 && stored.size()%12==0) {
                QDataStream in(&stored);
                while (!in.atEnd()) {
                    Cue c;
                    in>>c.word>>c.from>>c.to;
                    if (c.word<0 || c.word>=corpus.words.size() || c.from<start ||
                        c.from>=start+hop || c.to<=c.from || c.to>start+hop+2000 ||
                        (!result.cues.isEmpty() && result.cues.last().from>=c.from)) {
                        result.cues.clear(); break;
                    }
                    result.cues << c;
                }
                if (!result.cues.isEmpty()) return result;
            }
            stored.close();
            if (!model.session) model.load();
            if (cancelled) return {};
            int origin=qMax(0,start-2000);
            QProcess ff;
            ff.start(decoder(),{"-v","error","-nostdin","-ss",QString::number(origin/1000),
                "-i",audio,"-map","0:a:0","-t",QString::number((start+hop+2000-origin)/1000),
                "-ar","16000","-ac","1","-f","f32le","pipe:1"});
            if (!ff.waitForStarted()) throw QStringLiteral("The audio decoder is unavailable.");
            QElapsedTimer clock; clock.start();
            while (!ff.waitForFinished(100) && ff.state()!=QProcess::NotRunning) {
                if (cancelled || clock.elapsed()>20000) {
                    ff.kill(); ff.waitForFinished();
                    throw QStringLiteral("Audio decoding stopped.");
                }
            }
            if (ff.exitCode()!=0) throw QStringLiteral("Couldn’t decode this recording.");
            QByteArray pcm=ff.readAllStandardOutput();
            int samples=pcm.size()/4;
            result.end=samples<(start+hop-origin)*16;
            QVector<Frame> frames;
            for (int i=0;i+400<=samples;i+=102400) {
                if (cancelled) return {};
                int left=qMax(0,i-51200);
                model.infer(reinterpret_cast<float *>(pcm.data())+left,
                            qMin(samples,i+102480)-left,(i-left)/320,frames);
            }
            result.cues=corpus.align(frames,origin,start);
            if (!cancelled && !result.cues.isEmpty()) {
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
    int file=0, position=0, painted=-1, last=-1;
    bool busy=false;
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
LiveNarration::LiveNarration(QObject *parent):QObject(parent) { m_pool.setMaxThreadCount(1); }
LiveNarration::~LiveNarration() { if (m_state) m_state->worker->cancelled=true; m_pool.waitForDone(); }
bool LiveNarration::available() const {
    return QFileInfo::exists(pack()+"cavaalign.onnx") && QFileInfo::exists(pack()+"onnxruntime.dll")
        && !decoder().isEmpty();
}
void LiveNarration::stop() {
    if (m_state) m_state->worker->cancelled=true;
    m_state.reset();
    m_error.clear(); m_buffering=false; m_scanned=m_ahead=0;
    emit clearRequested(); emit changed();
}
void LiveNarration::begin(QString book, QString epub, QString audio, int file, qint64 ms) {
    stop();
    auto s=m_state=std::make_shared<State>();
    s->book=book; s->file=file; s->position=qMax<qint64>(0,ms);
    s->worker->epub=epub; s->worker->audio=audio;
    m_follow=true; m_buffering=true;
    emit followStateChanged(); emit changed();
    pump();
}
void LiveNarration::pump() {
    auto s=m_state;
    if (!s || s->busy || !m_error.isEmpty()) return;
    const int previous=m_ahead;
    int base=s->position/hop*hop, next=base, first=-1;
    while (s->windows.contains(next)) {
        const auto &cues=s->windows.constFind(next).value();
        if (!cues.isEmpty() && first<0) first=cues.first().from;
        next+=hop;
    }
    m_scanned=(next-base)/1000;
    m_ahead=first<0 ? 0 : qMax(0,next-qMax(first,s->position))/1000;
    bool end=s->last>=0 && next>s->last;
    if (m_buffering && first>=0 && (m_ahead>=25 || end)) {
        m_buffering=false;
        if (s->position<1500) s->position=qMax(0,first-1250);
        emit changed(); emit readyAt(s->position);
        if (s!=m_state) return;
        paint();
    } else if (m_buffering && (end || m_scanned>=180)) {
        m_error=tr("No reliable match here. Try another position or edition.");
        emit changed(); return;
    }
    if (m_buffering || previous!=m_ahead) emit changed();
    if (end || (!m_buffering && next-s->position>=65000)) return;
    s->busy=true;
    auto *watch=new QFutureWatcher<Slice>(this);
    connect(watch,&QFutureWatcher<Slice>::finished,this,[this,s,watch,next]{
        watch->deleteLater();
        if (s!=m_state) return;
        auto slice=watch->result();
        s->busy=false;
        if (!slice.error.isEmpty()) {
            m_error=slice.error;
            emit changed();
            return;
        }
        if (slice.end) s->last=next;
        s->windows.insert(next,slice.cues);
        if (!m_buffering) paint();
        pump();
    });
    watch->setFuture(QtConcurrent::run(&m_pool,[worker=s->worker,next]{return worker->window(next);}));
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
    const auto &corpus=s->worker->corpus;
    const auto w=corpus.words[cue->word];
    const auto href=corpus.hrefs[w.doc];
    QVariantMap location{{"spineHref",href},{"canonicalStart",w.start},{"canonicalEnd",w.end}};
    QVariantMap value{{"spineHref",href},{"sentence",span(w.sentenceStart,w.sentenceEnd)},{"word",span(w.start,w.end)}};
    emit navigationRequested(location);
    emit paintRequested(value);
}
void LiveNarration::setPlayhead(QString book,int file,qint64 ms) {
    auto s=m_state;
    if (!s || book!=s->book || file!=s->file || m_buffering) return;
    s->position=qMax<qint64>(0,ms);
    paint(); pump();
}
void LiveNarration::detachFollow() { m_follow=false; emit clearRequested(); emit followStateChanged(); }
void LiveNarration::returnToNarration() {
    m_follow=true; emit followStateChanged();
    if (m_state) { m_state->painted=-1; paint(); }
}
void LiveNarration::previewTime(QString book,int file,qint64 ms) {
    auto s=m_state;
    m_preview={{"timeMs",ms},{"chapter",file},{"synced",bool(s && s->book==book && s->file==file && s->at(ms))}};
    emit previewChanged();
}
void LiveNarration::commitTime(QString book,int file,qint64 ms) {
    if (!m_state || book!=m_state->book) return;
    emit audioSeekRequested(file,ms,false);
    setPlayhead(book,file,ms);
}
void LiveNarration::commitLocation(QString book,QVariantMap location) {
    auto s=m_state;
    if (!s || s->book!=book || m_buffering) return;
    const auto &corpus=s->worker->corpus;
    for (const auto &list : std::as_const(s->windows)) for (auto c : list) {
        const auto w=corpus.words[c.word];
        if (corpus.hrefs[w.doc]==location["spineHref"].toString() && w.start>=location["canonicalStart"].toInt()
            && w.start<location["canonicalEnd"].toInt()) {
            emit audioSeekRequested(s->file,c.from,true); return;
        }
    }
}
