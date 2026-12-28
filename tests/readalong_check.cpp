#include "LiveNarration.h"
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QDateTime>
#include <atomic>
#include <cstdio>
#include <QTemporaryDir>
#include <QTimer>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
// Several recordings at once; a folder counts as one recording, by its files. Prints who follows the book, in
// what order the others gave up, and how soon the reader can start with the winner. Exit 0: one was found.
// Several books, joined by |, are copies to try in turn when no recording follows the one before.
static int race(QCoreApplication &app,QStringList books,const QStringList &recordings) {
    QString epub=books.takeFirst();
    QElapsedTimer timer; timer.start();
    LiveNarration live(&app);
    QHash<QString,QStringList> files;
    int left=recordings.size();
    QObject::connect(&live,&LiveNarration::pairingUnavailable,&app,[&](const QString &who){
        qInfo().noquote()<<timer.elapsed()<<"ms unavailable"<<who;
        if (!--left) app.exit(5);
    });
    QObject::connect(&live,&LiveNarration::unpaired,&app,[&](const QString &who){
        qInfo().noquote()<<timer.elapsed()<<"ms refused"<<who;
        if (--left) return;
        if (books.isEmpty()) { app.exit(1); return; }
        epub=books.takeFirst(); left=recordings.size(); timer.restart();
        qInfo().noquote()<<"next copy"<<epub;
        for (const auto &recording : recordings) live.pair(epub,recording,files[recording]);
    });
    QObject::connect(&live,&LiveNarration::paired,&app,[&](const QString &who){
        qInfo().noquote()<<timer.elapsed()<<"ms PAIRED"<<who;
        timer.restart();
        const int priming=qEnvironmentVariableIntValue("READALONG_CHECK_PRIMING_MS");
        live.begin("test",epub,files[who].first(),0,priming);
        if (priming>0 && live.buffering()) {
            qWarning()<<"a primed player discarded the opening it just matched";
            app.exit(17);
            return;
        }
        if (files[who].size()>1) live.prepareNext(files[who][1]);
    });
    // The voice then plays, so that the highlighting is seen to join it. READALONG_CHECK_SPEED plays faster.
    const int speed=qMax(1,qEnvironmentVariableIntValue("READALONG_CHECK_SPEED"));
    QTimer voice; voice.setInterval(200);
    QElapsedTimer playing;
    qint64 from=0;
    QObject::connect(&voice,&QTimer::timeout,&app,[&]{
        if (!live.error().isEmpty()) { qInfo().noquote()<<"the reader gave up:"<<live.error(); app.exit(2); return; }
        live.setPlayhead("test",0,from+playing.elapsed()*speed);
    });
    QObject::connect(&live,&LiveNarration::readyAt,&app,[&](qint64 at){
        if (playing.isValid()) return;
        qInfo().noquote()<<timer.elapsed()<<"ms more until the reader starts, at"<<at;
        if (!live.error().isEmpty()) { app.exit(2); return; }
        from=at; playing.start(); voice.start();
    });
    QObject::connect(&live,&LiveNarration::paintRequested,&app,[&]{
        const auto at=from+(playing.isValid() ? playing.elapsed()*speed : 0);
        qInfo().noquote()<<timer.elapsed()<<"ms until the highlight joins, at"<<at;
        app.exit(0);
    });
    QTimer::singleShot(480000,&app,[&]{app.exit(4);});
    for (const auto &recording : recordings) {
        const QDir folder(recording);
        auto &list=files[recording];
        if (QFileInfo(recording).isDir()) for (const auto &name : folder.entryList(QDir::Files,QDir::Name)) list<<folder.filePath(name);
        else list<<recording;
        live.pair(epub,recording,list);
    }
    return app.exec();
}
int main(int argc,char **argv) {
    QCoreApplication app(argc,argv);
    auto args=app.arguments();
    if (args.value(1)=="race" && args.size()>3) return race(app,args[2].split('|'),args.mid(3));
    if (args.size()<3) {
        qWarning()<<"readalong_check <epub> <recording> [offset_ms] [seek_ms] [cached|cold|recover|transition|continuous]\n"
                    "readalong_check race <epub[|another copy]> <recording or folder>...";
        return 2;
    }
    QElapsedTimer timer; timer.start();
    const bool recover=args.value(5)=="recover";
    const bool continuous=args.value(5)=="continuous";
    static std::atomic_bool retryObserved=false;
    QTemporaryDir fixture;
    QString audio=args[2];
    if (recover) {
        // Use a fresh, disposable copy of a spoken excerpt at least 90s long.
        audio=fixture.filePath("recording");
        if (!fixture.isValid() || !QFile::copy(args[2],audio)) return 10;
        // Copy can preserve the source timestamp. Avoid a fully cached run.
        QFile copy(audio);
        if (!copy.open(QFile::ReadWrite) ||
            !copy.setFileTime(QDateTime::currentDateTimeUtc(),QFileDevice::FileModificationTime)) return 10;
        qInstallMessageHandler([](QtMsgType type,const QMessageLogContext &,const QString &msg){
            if (type==QtWarningMsg && msg.startsWith("Read Along retry in ms")) retryObserved=true;
            std::fprintf(stderr,"%s\n",qPrintable(msg));
        });
    }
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
        if (!recover && (continuous ? live.scanned()>=72 : live.buffered()>=22)) {
            awaitCues.stop();
            count=0;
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
        qInfo()<<"ready"<<pos<<"scanned"<<live.scanned();
        if (continuous) {
            // Cross from cached to newly aligned passages on a single clock.
            if (holds) { app.exit(16); return; }
            awaitCues.start();
            return;
        }
        if (args.value(5)=="transition") {
            if (!sought) {
                sought=true;
                seekClock.start();
                live.begin("test",args[1],fixture.filePath("missing-track"),1,0);
            } else {
                if (pos!=0 || live.buffering() || seekClock.elapsed()>=6500) { app.exit(14); return; }
                live.stop();
                // Let the first pending retry expire. Stop must cancel it.
                QTimer::singleShot(1500,&app,[&]{ app.exit(live.scanned() || count ? 15 : 0); });
            }
            return;
        }
        if (recover) {
            // The next look-ahead decode is scheduled just after readyAt.
            // No player callbacks or manual restart can rescue a latched error.
            if (sought || !QFile::rename(audio,audio+".offline")) { app.exit(11); return; }
            sought=true;
            live.detachFollow();
            const int initial=live.scanned();
            QObject::connect(&awaitCues,&QTimer::timeout,&app,[&,pos,initial]{
                if (!retryObserved) return;
                if (!QFile::exists(audio) && !QFile::rename(audio+".offline",audio)) {
                    app.exit(12); return;
                }
                if (live.scanned()<=initial) return;
                awaitCues.stop();
                if (count || holds || live.buffering()) { app.exit(13); return; }
                live.returnToNarration();
                checkPaint(pos);
                live.stop();
            });
            awaitCues.start();
            return;
        }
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
    live.begin("test",args[1],audio,0,args.value(3).toLongLong());
    return app.exec();
}
