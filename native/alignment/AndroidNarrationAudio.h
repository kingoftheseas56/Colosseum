#pragma once

#include "NarrationRanges.h"
#include <QByteArray>
#include <QElapsedTimer>
#include <QFile>
#include <QScopeGuard>
#include <QtEndian>
#include <media/NdkMediaDataSource.h>
#include <unistd.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <algorithm>
#include <atomic>
#include <cstring>
#include <functional>
#include <memory>

namespace alignment {
// Some M4Bs have a two-byte AAC-LC AudioSpecificConfig with dependsOnCoreCoder
// set, but no space for the required coreCoderDelay. Android rejects the track.
// Only when extraction fails, inspect the audio sample description, never mdat.
template<class Read>
inline qint64 shortAacConfig(qint64 length, Read read) {
    int budget=4096;
    auto find=[&](auto &self,qint64 pos,qint64 end,int depth)->qint64 {
        static constexpr const char *path[]={"moov","trak","mdia","minf","stbl","stsd","mp4a","esds"};
        while (end-pos>=8 && --budget>0) {
            const auto head=read(pos,8);
            if (head.size()!=8) return -1;
            const qint64 size=qFromBigEndian<quint32>(head.constData());
            if (size<8 || size>end-pos) return -1;
            if (!std::memcmp(head.constData()+4,path[depth],4)) {
                if (depth==7) {
                    if (size>512) return -1;
                    const auto data=read(pos+8,size-8);
                    // DecoderSpecificInfo, length 2 (padded or short), AAC-LC,
                    // 44.1 kHz stereo. Change just that impossible flag on read.
                    for (const auto &tag:{QByteArray::fromHex("05808080021212"),QByteArray::fromHex("05021212")}) {
                        auto i=data.indexOf(tag);
                        if (i>=0) return pos+8+i+tag.size()-1;
                    }
                    return -1;
                }
                const auto skip=depth==5 ? 8 : depth==6 ? 28 : 0;
                auto hit=self(self,pos+8+skip,pos+size,depth+1);
                if (hit>=0) return hit;
            }
            pos+=size;
        }
        return -1;
    };
    return find(find,0,length,0);
}

// Keep the source and its callback state alive until the extractor has closed.
class NarrationInput {
    QFile file;
    std::unique_ptr<NarrationRanges> ranges;
    std::atomic_bool readFailed{false};
    qint64 length=0, fix=-1;
    std::unique_ptr<AMediaDataSource,decltype(&AMediaDataSource_delete)> custom{nullptr,AMediaDataSource_delete};
    ssize_t readAt(off64_t at,void *data,size_t size) {
        if (!size) return 0;
        if (at<0) return -1;
        // The MP4 sniffer reads past the final moov atom.
        if (at>=length) return 0;
        const auto n=ranges ? ranges->readAt(at,data,qint64(size)) : pread64(file.handle(),data,size,at);
        // Extractors can translate a failed read into end-of-stream. Never
        // cache an alignment for a window whose audio we did not receive.
        if (n<=0) readFailed=true;
        if (at<=fix && fix-at<n) static_cast<unsigned char *>(data)[fix-at]=0x10;
        return n>0 ? n : -1;
    }
    bool openCustom() {
        source.reset(AMediaExtractor_new());
        custom.reset(AMediaDataSource_new());
        if (!custom || !source) return false;
        AMediaDataSource_setUserdata(custom.get(),this);
        AMediaDataSource_setGetSize(custom.get(),[](void *ctx)->ssize_t {return static_cast<NarrationInput *>(ctx)->length;});
        AMediaDataSource_setClose(custom.get(),[](void *){});
        AMediaDataSource_setReadAt(custom.get(),[](void *ctx,off64_t at,void *data,size_t size)->ssize_t {
            return static_cast<NarrationInput *>(ctx)->readAt(at,data,size);
        });
        return AMediaExtractor_setDataSourceCustom(source.get(),custom.get())==AMEDIA_OK
            && AMediaExtractor_getTrackCount(source.get());
    }
public:
    bool failed() const { return readFailed.load(); }
    std::unique_ptr<AMediaExtractor,decltype(&AMediaExtractor_delete)> source{nullptr,AMediaExtractor_delete};
    NarrationInput(const QString &path,const NarrationRanges::Expired &expired) : file(path) {
        const auto error=QStringLiteral("Couldn’t open this recording on Android.");
        if (path.startsWith(QStringLiteral("http://127.0.0.1:"))) {
            ranges=std::make_unique<NarrationRanges>(path,expired);
            length=ranges->size();
            if (openCustom()) return;
        } else {
            if (!file.open(QFile::ReadOnly)) throw error;
            length=file.size();
            source.reset(AMediaExtractor_new());
            if (source && AMediaExtractor_setDataSourceFd(source.get(),file.handle(),0,length)==AMEDIA_OK
                && AMediaExtractor_getTrackCount(source.get())) return;
        }
        source.reset();
        fix=shortAacConfig(length,[this](qint64 at,qint64 n) {
            QByteArray bytes(n,Qt::Uninitialized);
            for (qint64 used=0;used<n;) {
                const auto count=readAt(at+used,bytes.data()+used,n-used);
                if (count<=0) return QByteArray();
                used+=count;
            }
            return bytes;
        });
        if (failed() || fix<0 || !openCustom()) throw error;
    }
};

using Format=std::unique_ptr<AMediaFormat,decltype(&AMediaFormat_delete)>;
inline qint64 narrationLength(const QString &path,const NarrationRanges::Expired &expired) {
    NarrationInput input(path,expired);
    for (size_t i=0;i<AMediaExtractor_getTrackCount(input.source.get());++i) {
        Format track(AMediaExtractor_getTrackFormat(input.source.get(),i),AMediaFormat_delete);
        const char *mime=nullptr;
        int64_t duration=0;
        if (track && AMediaFormat_getString(track.get(),AMEDIAFORMAT_KEY_MIME,&mime)
            && !std::strncmp(mime,"audio/",6)
            && AMediaFormat_getInt64(track.get(),AMEDIAFORMAT_KEY_DURATION,&duration) && duration>0 && !input.failed())
            return duration/1000;
    }
    return -1;
}

// Decode independently of the audible player. Seeking the extractor must never
// move the user's playhead. Use presentation timestamps to discard seek preroll.
inline QByteArray decodeNarration(const QString &path, int originMs, int durationMs,
                                  const std::function<bool()> &cancelled,
                                  const NarrationRanges::Expired &expired) {
    const auto error=QStringLiteral("Couldn’t decode this recording on Android.");
    NarrationInput inputFile(path,expired);
    const auto &source=inputFile.source;
    using Codec=std::unique_ptr<AMediaCodec,decltype(&AMediaCodec_delete)>;
    Codec codec(nullptr,AMediaCodec_delete);
    for (size_t i=0;i<AMediaExtractor_getTrackCount(source.get());++i) {
        Format track(AMediaExtractor_getTrackFormat(source.get(),i),AMediaFormat_delete);
        const char *mime=nullptr;
        if (!track || !AMediaFormat_getString(track.get(),AMEDIAFORMAT_KEY_MIME,&mime)
            || std::strncmp(mime,"audio/",6)) continue;
        codec.reset(AMediaCodec_createDecoderByType(mime));
        if (!codec || AMediaExtractor_selectTrack(source.get(),i)!=AMEDIA_OK ||
            AMediaCodec_configure(codec.get(),track.get(),nullptr,nullptr,0)!=AMEDIA_OK) throw error;
        break;
    }
    const int64_t origin=int64_t(originMs)*1000;
    if (!codec || (origin && AMediaExtractor_seekTo(source.get(),origin,AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC)!=AMEDIA_OK)
        || AMediaCodec_start(codec.get())!=AMEDIA_OK) throw error;
    auto stop=qScopeGuard([&]{AMediaCodec_stop(codec.get());});
    QElapsedTimer clock;
    clock.start();
    const int limit=durationMs*16;
    QByteArray pcm(limit*int(sizeof(float)),0);
    auto *out=reinterpret_cast<float *>(pcm.data());
    bool eos=false;
    int rate=0,channels=0,encoding=2,used=0,bin=-1,count=0;
    float sum=0;
    while (used<limit) {
        if (cancelled()) return {};
        if (expired(clock.elapsed())) throw error;
        if (!eos) {
            const auto slot=AMediaCodec_dequeueInputBuffer(codec.get(),1000);
            if (slot>=0) {
                size_t size=0;
                auto *input=AMediaCodec_getInputBuffer(codec.get(),slot,&size);
                if (!input) throw error;
                const auto pts=AMediaExtractor_getSampleTime(source.get());
                // AAC priming packets may have a negative timestamp.
                eos=AMediaExtractor_getSampleTrackIndex(source.get())<0 || pts>=origin+int64_t(durationMs)*1000+100000;
                const auto n=eos ? 0 : AMediaExtractor_readSampleData(source.get(),input,size);
                if (n<0 || size_t(n)>size || AMediaCodec_queueInputBuffer(codec.get(),slot,0,n,
                    eos ? 0 : std::max<int64_t>(0,pts),eos ? AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM : 0)!=AMEDIA_OK) throw error;
                if (!eos) AMediaExtractor_advance(source.get());
            } else if (slot!=AMEDIACODEC_INFO_TRY_AGAIN_LATER) throw error;
        }
        AMediaCodecBufferInfo info{};
        const auto slot=AMediaCodec_dequeueOutputBuffer(codec.get(),&info,2000);
        if (slot==AMEDIACODEC_INFO_TRY_AGAIN_LATER || slot==AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) continue;
        if (slot==AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED || (slot>=0 && !rate)) {
            Format format(AMediaCodec_getOutputFormat(codec.get()),AMediaFormat_delete);
            if (!format || !AMediaFormat_getInt32(format.get(),AMEDIAFORMAT_KEY_SAMPLE_RATE,&rate)
                || !AMediaFormat_getInt32(format.get(),AMEDIAFORMAT_KEY_CHANNEL_COUNT,&channels)
                || rate<8000 || rate>384000 || channels<1 || channels>32) throw error;
            encoding=2; // Android PCM 16-bit, or PCM float (4).
            AMediaFormat_getInt32(format.get(),"pcm-encoding",&encoding);
            if (encoding!=2 && encoding!=4) throw error;
            if (slot<0) continue;
        }
        if (slot<0) throw error;
        auto release=qScopeGuard([&]{ AMediaCodec_releaseOutputBuffer(codec.get(),slot,false); });
        if (info.size>0) {
            size_t capacity=0;
            const auto *raw=AMediaCodec_getOutputBuffer(codec.get(),slot,&capacity);
            if (!raw || info.offset<0 || size_t(info.offset)+size_t(info.size)>capacity) throw error;
            raw+=info.offset;
            const int frames=info.size/(channels*encoding);
            const auto first=qRound64((info.presentationTimeUs-origin)*double(rate)/1000000);
            // Average the channels and all source frames in each 16 kHz bin.
            for (int i=0;i<frames;++i) {
                if (first+i<0) continue;
                const auto target=(first+i)*16000/rate;
                if (target>=limit) break;
                if (target!=bin) { bin=int(target); count=0; sum=0; }
                for (int j=i*channels;j<(i+1)*channels;++j)
                    sum+=encoding==2 ? reinterpret_cast<const int16_t *>(raw)[j]/32768.f
                                     : reinterpret_cast<const float *>(raw)[j];
                count+=channels;
                while (used<bin && used>0 && bin-used<=2) { out[used]=out[used-1]; ++used; }
                out[bin]=sum/count;
                used=std::max(used,bin+1);
            }
        }
        if (info.flags&AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) break;
    }
    if (inputFile.failed()) throw error;
    pcm.resize(used*int(sizeof(float)));
    return pcm;
}
}
