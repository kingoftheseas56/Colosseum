#include "LiveNarration.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QTimer>
#include <QDebug>
int main(int argc,char **argv) {
    QCoreApplication app(argc,argv);
    auto args=app.arguments();
    if (args.size()<3) {
        qWarning()<<"readalong_check <epub> <recording> [offset_ms] [seek_ms] [cached|cold]";
        return 2;
    }
    QElapsedTimer timer; timer.start();
    LiveNarration live(&app);
    QObject::connect(&live,&LiveNarration::changed,&app,[&]{
        qInfo()<<timer.elapsed()<<live.scanned()<<live.buffered()<<live.error();
        if (!live.error().isEmpty()) app.exit(1);
    });
    int count=0, holds=0;
    bool sought=false;
    QElapsedTimer seekClock;
    auto checkPaint=[&](qint64 pos){
        for (auto i=pos;i<pos+22000;i+=40) live.setPlayhead("test",0,i);
        qInfo()<<"words"<<count;
        app.exit(count>12?0:3);
    };
    QTimer awaitCues;
    awaitCues.setInterval(100);
    const auto target=args.value(4).toLongLong();
    QObject::connect(&awaitCues,&QTimer::timeout,&app,[&]{
        if (live.buffered()>=22) {
            awaitCues.stop();
            checkPaint(target);
        }
    });
    auto finishSeek=[&]{
        if (live.buffering() || !live.error().isEmpty()) { app.exit(7); return; }
        qInfo()<<"seek released in ms"<<seekClock.elapsed()<<"holds"<<holds;
        if (args.value(5)=="cached") {
            app.exit(holds==0 && count>0 ? 0 : 8);
        } else {
            if (holds!=1 || seekClock.elapsed()>=6500) { app.exit(9); return; }
            // Playback can resume before the first word. Still require catch-up.
            awaitCues.start();
        }
    };
    QObject::connect(&live,&LiveNarration::holdForSeek,&app,[&]{ ++holds; });
    QObject::connect(&live,&LiveNarration::paintRequested,&app,[&](QVariantMap m){
        if (++count<=2) qInfo()<<m;
    });
    QObject::connect(&live,&LiveNarration::readyAt,&app,[&](qint64 pos){
        qInfo()<<"ready"<<pos;
        QTimer::singleShot(0,&app,[&,pos]{
            if (target>0 && !sought) {
                sought=true;
                count=0;
                seekClock.start();
                live.commitTime("test",0,target);
                if (args.value(5)=="cached") { finishSeek(); return; }
                if (!live.buffering() || holds!=1) { app.exit(5); return; }
                // The previous playback position can arrive after a rail seek.
                live.setPlayhead("test",0,pos);
                count=0;
                return;
            }
            if (sought && (pos!=target || holds!=1)) { app.exit(6); return; }
            if (sought) { finishSeek(); return; }
            checkPaint(pos);
        });
    });
    QTimer::singleShot(120000,&app,[&]{app.exit(4);});
    live.begin("test",args[1],args[2],0,args.value(3).toLongLong());
    return app.exec();
}
