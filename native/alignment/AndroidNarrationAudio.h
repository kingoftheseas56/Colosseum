#pragma once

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
#include <cstring>
#include <functional>
#include <memory>

namespace alignment {
// Some M4Bs have a two-byte AAC-LC AudioSpecificConfig with dependsOnCoreCoder
// set, but no space for the required coreCoderDelay. Android rejects the track.
// Only when extraction fails, inspect the audio sample description, never mdat.
inline qint64 shortAacConfig(QFile &file) {
    int budget=4096;
    auto find=[&](auto &self,qint64 pos,qint64 end,int depth)->qint64 {
        static constexpr const char *path[]={"moov","trak","mdia","minf","stbl","stsd","mp4a","esds"};
        while (end-pos>=8 && --budget>0) {
            if (!file.seek(pos)) return -1;
            const auto head=file.read(8);
            if (head.size()!=8) return -1;
            const qint64 size=qFromBigEndian<quint32>(head.constData());
            if (size<8 || size>end-pos) return -1;
            if (!std::memcmp(head.constData()+4,path[depth],4)) {
                if (depth==7) {
                    if (size>512) return -1;
                    const auto data=file.read(size-8);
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
    return find(find,0,file.size(),0);
}

// Decode independently of the audible player. Seeking the extractor must never
// move the user's playhead. Use presentation timestamps to discard seek preroll.
inline QByteArray decodeNarration(const QString &path, int originMs, int durationMs,
                                  const std::function<bool()> &cancelled) {
    const auto error=QStringLiteral("Couldn’t decode this recording on Android.");
    QFile file(path);
    if (!file.open(QFile::ReadOnly)) throw error;
    using Extractor=std::unique_ptr<AMediaExtractor,decltype(&AMediaExtractor_delete)>;
    using Format=std::unique_ptr<AMediaFormat,decltype(&AMediaFormat_delete)>;
    using Codec=std::unique_ptr<AMediaCodec,decltype(&AMediaCodec_delete)>;
    struct Input { int fd; qint64 length,fix; } inputFile{file.handle(),file.size(),-1};
    std::unique_ptr<AMediaDataSource,decltype(&AMediaDataSource_delete)> custom(nullptr,AMediaDataSource_delete);
    Extractor source(AMediaExtractor_new(),AMediaExtractor_delete);
    if (!source) throw error;
    if (AMediaExtractor_setDataSourceFd(source.get(),file.handle(),0,file.size())!=AMEDIA_OK
        || !AMediaExtractor_getTrackCount(source.get())) {
        inputFile.fix=shortAacConfig(file);
        if (inputFile.fix<0) throw error;
        source.reset(AMediaExtractor_new());
        custom.reset(AMediaDataSource_new());
        if (!custom || !source) throw error;
        AMediaDataSource_setUserdata(custom.get(),&inputFile);
        AMediaDataSource_setGetSize(custom.get(),[](void *ctx)->ssize_t {return static_cast<Input *>(ctx)->length;});
        AMediaDataSource_setClose(custom.get(),[](void *){});
        AMediaDataSource_setReadAt(custom.get(),[](void *ctx,off64_t at,void *data,size_t size)->ssize_t {
            auto &src=*static_cast<Input *>(ctx);
            if (!size) return 0;
            if (at<0) return -1;
            // The Android MP4 sniffer reads past the final moov atom. Report
            // an empty read there, reserving negative results for I/O errors.
            if (at>=src.length) return 0;
            const auto n=pread64(src.fd,data,size,at);
            if (at<=src.fix && src.fix-at<n) static_cast<unsigned char *>(data)[src.fix-at]=0x10;
            return n>0 ? n : -1;
        });
        if (AMediaExtractor_setDataSourceCustom(source.get(),custom.get())!=AMEDIA_OK) throw error;
    }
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
        if (clock.elapsed()>20000) throw error;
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
    pcm.resize(used*int(sizeof(float)));
    return pcm;
}
}
