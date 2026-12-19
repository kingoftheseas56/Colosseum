#pragma once
#include "AudiobookTorrentEngineAdapter.h"
#include <QElapsedTimer>
#include <QTimer>
#include <QStringList>
#include <map>
#include <memory>
class AudiobookTorrentTransport final : public QObject {
    Q_OBJECT
public:
    enum class StallPhase { None, FileList };
    Q_ENUM(StallPhase)

    // Only the file list has a deadline. Once the files are known, a slow or
    // temporarily seedless torrent keeps waiting until it finishes or is cancelled.
    struct Timeouts { int metadataMs=600000; int settlementWarnMs=120000; int pollMs=250; int idleMs=120000; int quietMs=10000; };
    // What a parked attempt needs to continue where it stopped.
    struct Resume { QString path; qint64 waitedMs=0, received=0; bool hadFiles=false; };
    explicit AudiobookTorrentTransport(IAudiobookTorrentEngine*,QObject* parent=nullptr);
    AudiobookTorrentTransport(IAudiobookTorrentEngine*,Timeouts,QObject* parent=nullptr);
    ~AudiobookTorrentTransport() override;
    void start(quint64 generation,const QString& hash,const QString& privateRoot,
               const QString& packTitle = {}, const QString& packAuthor = {}, const Resume& resume = {QString(), 0, 0, false},
               const QStringList& trackers = {});
    void cancel(quint64 generation);
    // Release the torrent but keep its partial files for a later start().
    bool park(quint64 generation);
signals:
    void phaseChanged(quint64 generation,const QString& phase);
    void seekingChanged(quint64 generation,bool seeking); // nobody is sending anything yet
    void progress(quint64 generation,qint64 received,qint64 total);
    void completed(quint64 generation,const QString& directory,const QStringList& files,qint64 bytes);
    void cancelled(quint64 generation);
    void idle(quint64 generation); // repeated while nothing has arrived for idleMs
    void parked(quint64 generation,const AudiobookTorrentTransport::Resume& resume);
    void failed(quint64 generation,const QString& reason,StallPhase stallPhase);
private:
    struct File { int index=0; QString path; qint64 bytes=0; };
    struct Attempt {
        quint64 generation=0; QString hash,path,packTitle,packAuthor; QStringList trackers; QList<File> selected;
        bool added=false,admitted=false,validManifest=false,inAdd=false;
        bool ending=false,cancelRequested=false,settlementWarned=false;
        bool seeking=true;
        bool parking=false,sweep=false; // sweep: remove the folder itself when the attempt is discarded
        Resume resume;
        QString phase="resolving",token,failure;QStringList manifestPaths,resultFiles;
        StallPhase stallPhase = StallPhase::None;
        qint64 total=0,received=-1; QElapsedTimer age,activity,settling;
    };
    bool current(quint64 generation) const;
    Attempt* at(quint64 generation) const;
    QList<quint64> generations() const;
    std::unique_ptr<Attempt> retire(quint64 generation);
    void pollAll(const QString& hash={});
    void setSeeking(quint64,bool);
    bool owns(const Attempt&) const;
    bool setPhase(quint64,const QString&);
    void admit(quint64,const QJsonArray&);
    void poll(quint64);
    void end(quint64,const QString& failure={},bool cancel=false,const QStringList& result={},
             StallPhase stallPhase=StallPhase::None);
    void requestSettlement(quint64);
    void finish(quint64,bool success,int errorCode);
    void engineLost();
    QPointer<IAudiobookTorrentEngine> m_engine;
    Timeouts m_timeouts;
    QTimer m_poll;
    std::map<quint64,std::unique_ptr<Attempt>> m_attempts; // by generation
};
