#include "LiveNarration.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QTimer>
#include <QDebug>
int main(int argc,char **argv) {
    QCoreApplication app(argc,argv);
    auto args=app.arguments();
    if (args.size()<3) {
        qWarning()<<"readalong_check <epub> <recording> [offset_ms] [uncached_seek_ms]";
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
    const auto target=args.value(4).toLongLong();
    QObject::connect(&live,&LiveNarration::holdForSeek,&app,[&]{ ++holds; });
    QObject::connect(&live,&LiveNarration::paintRequested,&app,[&](QVariantMap m){
        if (++count<=2) qInfo()<<m;
    });
    QObject::connect(&live,&LiveNarration::readyAt,&app,[&](qint64 pos){
        qInfo()<<"ready"<<pos;
        QTimer::singleShot(0,&app,[&,pos]{
            if (target>0 && !sought) {
                sought=true;
                live.commitTime("test",0,target);
                if (!live.buffering() || holds!=1) { app.exit(5); return; }
                // The previous playback position can arrive after a rail seek.
                live.setPlayhead("test",0,pos);
                count=0;
                return;
            }
            if (sought && (pos!=target || holds!=1)) { app.exit(6); return; }
            for (auto i=pos;i<pos+22000;i+=40) live.setPlayhead("test",0,i);
            qInfo()<<"words"<<count;
            app.exit(count>12?0:3);
        });
    });
    QTimer::singleShot(120000,&app,[&]{app.exit(4);});
    live.begin("test",args[1],args[2],0,args.value(3).toLongLong());
    return app.exec();
}
