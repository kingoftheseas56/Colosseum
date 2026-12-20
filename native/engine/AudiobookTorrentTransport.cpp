#include "AudiobookTorrentTransport.h"
#include "DownloadQueue.h"
#include "../torrent/BookTorrentMagnet.h"
#include <QDir>
#include <QFileInfo>
#include <QJsonObject>
#include <QSet>
#include <QUuid>
#include <QCollator>
#include <QRegularExpression>
#include <QDebug>
#include <algorithm>
#include <limits>
namespace {
// Never use the torrent root or an ordinal alone to identify a book. Accept
// one named audio file or one named book directory with numbered tracks.
QSet<int> bookFiles(const QStringList& paths, const QVector<int>& priorities,
                    const QString& title, const QString& author)
{
    static const QRegularExpression punctuation(QStringLiteral(R"([^\p{L}\p{M}\p{N}]+)"));
    static const QRegularExpression ordinal(QStringLiteral(R"(^(?:abk ?\d{1,3}(?: \d)?|(?:(?:book|vol|volume) )?\d{1,3}) )"));
    static const QRegularExpression track(QStringLiteral(
        R"(^(?:(?:cd|disc|disk) \d+ )?(?:(?:ch|chapter|track|part|section|cd|disc|disk) ?)?\d{1,4}$)"));
    // Folder extras that never name the book: "(X Series)", "[2010]", "Read by Y".
    static const QRegularExpression extras(QStringLiteral(
        R"([(\[][^)\]]*\b(?:series|\d{4})\b[^)\]]*[)\]]|[,\-\s]+(?:read|narrated) by .*$)"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression disc(QStringLiteral(R"(^(?:disc|disk|cd) ?\d{1,3}$)"));
    const auto normalize = [](QString s) {
        return s.normalized(QString::NormalizationForm_KC).toCaseFolded().replace(punctuation, " ").trimmed();
    };
    const QString book = normalize(title), writer = normalize(author);
    if (book.isEmpty() || writer.isEmpty()) return {};
    const auto named = [&](QString name) {
        auto exact = [&](const QString& text) {
            return text == book || text == writer + " " + book || text == book + " " + writer
                || text == book + " by " + writer;
        };
        if (exact(name)) return true;
        if (name.startsWith(writer + " ")) name.remove(0, writer.size()+1);
        return exact(name.remove(ordinal));
    };
    const auto namedFolder = [&](QString folder) {
        return named(normalize(folder)) || named(normalize(folder.remove(extras)));
    };
    QSet<int> chosen;
    QString group;
    bool unnumbered = false;
    for (int i=0; i<paths.size(); ++i) {
        if (!priorities[i]) continue;
        const QString& path = paths.at(i);
        QStringList folders = path.split('/');
        const QString stem = normalize(QFileInfo(folders.takeLast()).completeBaseName());
        if (folders.size() > 1 && disc.match(normalize(folders.last())).hasMatch())
            folders.removeLast();
        QString identity;
        // A collection's root can itself be named after its first volume.
        if (folders.size() >= 2 && namedFolder(folders.last())) {
            QString suffix = stem;
            if (suffix.startsWith(writer + " ")) suffix.remove(0, writer.size()+1);
            if (suffix.startsWith(book + " ")) suffix.remove(0, book.size()+1);
            else if (suffix.endsWith(" " + book)) suffix.chop(book.size()+1);
            if (!named(stem) && !track.match(suffix).hasMatch()) unnumbered = true;
            identity = folders.join('/') + '/';
        } else if (named(stem)) {
            identity = path;
        } else {
            continue;
        }
        if (!group.isEmpty() && identity != group) return {};
        group = identity;
        chosen.insert(i);
    }
    // A folder's only audio file is the book whatever it is called; several must be tracks.
    if (unnumbered && chosen.size() != 1) return {};
    return chosen;
}

QString canonicalDirectory(const QString& path) { return QFileInfo(path).canonicalFilePath(); }
bool contained(const QString& root,const QString& relative) {
    QString cursor=root;
    for(const QString& part:relative.split('/')) {
        cursor=QDir(cursor).filePath(part);const QFileInfo info(cursor);
        if(info.isSymLink() || (info.exists() && !info.canonicalFilePath().startsWith(root+'/'))) return false;
    }
    return true;
}
bool audio(const QString& path) {
    static const QSet<QString> extensions={"m4b","mp3","m4a","flac","ogg","opus","aac","wav"};
    return extensions.contains(QFileInfo(path).suffix().toLower());
}
// The consumer can die/cancel during addMagnet. Retire a positively-owned late
// admission using captured values, without dereferencing that consumer again.
void retireLateAdmission(QPointer<IAudiobookTorrentEngine> engine,const QString& hash,const QString& path,const QString& added) {
    if(!engine || added!=hash || !engine->hasTorrent(hash)) return;
    if(!engine || canonicalDirectory(engine->actualSavePath(hash))!=path) return;
    if(engine) engine->requestRemoval(QUuid::createUuid().toString(QUuid::WithoutBraces),hash,path,false);
}
}
AudiobookTorrentTransport::AudiobookTorrentTransport(IAudiobookTorrentEngine* e,QObject* parent)
 : AudiobookTorrentTransport(e,Timeouts{},parent) {}
AudiobookTorrentTransport::AudiobookTorrentTransport(IAudiobookTorrentEngine* e,Timeouts t,QObject* parent)
 : QObject(parent),m_engine(e),m_timeouts(t) {
    connect(&m_poll,&QTimer::timeout,this,[this] { pollAll(); });
    if(e) {
        connect(e,&IAudiobookTorrentEngine::changed,this,[this](const QString& hash) {
            pollAll(hash);
        },Qt::QueuedConnection);
        connect(e,&IAudiobookTorrentEngine::removalSettled,this,[this](const QString& token,bool success,int error) {
            for(const auto& [generation,attempt]:m_attempts)
                if(!attempt->token.isEmpty() && attempt->token==token) {finish(generation,success,error);return;}
        },Qt::QueuedConnection);
        connect(e,&IAudiobookTorrentEngine::unavailable,this,&AudiobookTorrentTransport::engineLost);
        connect(e,&QObject::destroyed,this,&AudiobookTorrentTransport::engineLost);
    }
}
AudiobookTorrentTransport::~AudiobookTorrentTransport() { for(const quint64 g:generations()) cancel(g); }
bool AudiobookTorrentTransport::current(quint64 g) const {return m_attempts.count(g)!=0;}
AudiobookTorrentTransport::Attempt* AudiobookTorrentTransport::at(quint64 g) const {return m_attempts.at(g).get();}
QList<quint64> AudiobookTorrentTransport::generations() const {
    QList<quint64> all;for(const auto& attempt:m_attempts)all.append(attempt.first);return all;
}
void AudiobookTorrentTransport::pollAll(const QString& hash) {
    QPointer<AudiobookTorrentTransport> self(this);
    for(const quint64 g:generations()) {
        if(current(g) && (hash.isEmpty() || hash==at(g)->hash))poll(g);
        if(!self)return;
    }
}
std::unique_ptr<AudiobookTorrentTransport::Attempt> AudiobookTorrentTransport::retire(quint64 g) {
    auto attempt=std::move(m_attempts.at(g));m_attempts.erase(g);
    if(m_attempts.empty())m_poll.stop();
    return attempt;
}
void AudiobookTorrentTransport::setSeeking(quint64 g,bool seeking) {
    if(!current(g) || at(g)->seeking==seeking)return;
    at(g)->seeking=seeking;emit seekingChanged(g,seeking);
}
bool AudiobookTorrentTransport::owns(const Attempt& a) const {
    // Copy all state before external methods, which may synchronously cancel us.
    const QString hash=a.hash,path=a.path;const bool added=a.added;QPointer<IAudiobookTorrentEngine> engine=m_engine;
    if(!added || !engine || path.isEmpty() || !engine->hasTorrent(hash)) return false;
    return engine && canonicalDirectory(engine->actualSavePath(hash))==path;
}
bool AudiobookTorrentTransport::setPhase(quint64 g,const QString& phase) {
    if(!current(g)) return false;
    at(g)->phase=phase;QPointer<AudiobookTorrentTransport> self(this);
    emit phaseChanged(g,phase);return self && current(g) && at(g)->phase==phase;
}
void AudiobookTorrentTransport::engineLost() {
    QPointer<AudiobookTorrentTransport> self(this);
    for(const quint64 g:generations()) {
        if(!current(g))continue;
        const auto retired=retire(g);
        emit failed(g,retired->ending
            ? QStringLiteral("Audiobook engine stopped before cleanup was confirmed; removal outcome is unknown.")
            : QStringLiteral("Audiobook torrent engine is unavailable."), StallPhase::None);
        if(!self)return;
    }
}
void AudiobookTorrentTransport::cancel(quint64 g) {
    if(!current(g)) return;
    if(at(g)->parking) { // cancelled while stepping aside: discard instead
        at(g)->parking=false;at(g)->cancelRequested=true;at(g)->sweep=true;return;
    }
    if(at(g)->ending) return; // a requested KEEP may finish normally
    end(g,{},true);
}
bool AudiobookTorrentTransport::park(quint64 g) {
    if(!current(g) || at(g)->ending || !at(g)->added) return false;
    at(g)->parking=true;
    end(g);
    return true;
}
void AudiobookTorrentTransport::end(quint64 g,const QString& failure,bool cancel,const QStringList& result,
                                    StallPhase stallPhase) {
    if(!current(g) || at(g)->ending) return;
    at(g)->ending=true;at(g)->failure=failure;at(g)->cancelRequested=cancel;at(g)->resultFiles=result;
    at(g)->stallPhase = stallPhase;
    at(g)->settling.start();
    if(!setPhase(g,result.isEmpty()?QStringLiteral("stopping"):QStringLiteral("finishing"))) return;
    if(at(g)->inAdd)return; // the captured late admission must return before we can retire it
    requestSettlement(g);
}
void AudiobookTorrentTransport::requestSettlement(quint64 g) {
    if(!current(g) || !at(g)->ending || !at(g)->token.isEmpty() || at(g)->inAdd)return;
    if(!at(g)->added){finish(g,true,0);return;}
    const Attempt snapshot=*at(g);QPointer<AudiobookTorrentTransport> self(this);
    const bool owner=owns(snapshot);
    if(!self || !current(g))return;
    if(!owner) {
        if(!at(g)->settlementWarned) {
            at(g)->settlementWarned=true;
            qWarning()<<"[AudiobookDownloader] cleanup ownership could not be confirmed; keeping job live";
        }
        return; // unknown outcome is live, never permission to sweep directories
    }
    bool erase=snapshot.resultFiles.isEmpty() && snapshot.validManifest && !snapshot.parking;
    for(const QString& path:snapshot.manifestPaths)erase=erase && contained(snapshot.path,path);
    const QString token=QUuid::createUuid().toString(QUuid::WithoutBraces);
    at(g)->token=token;QPointer<IAudiobookTorrentEngine> engine=m_engine;
    const bool accepted=engine && engine->requestRemoval(token,snapshot.hash,snapshot.path,erase);
    if(!self || !current(g))return;
    if(!accepted) {
        at(g)->token.clear();
        if(!at(g)->settlementWarned){at(g)->settlementWarned=true;qWarning()<<"[AudiobookDownloader] owned cleanup request rejected; outcome remains unknown";}
    }
}
void AudiobookTorrentTransport::finish(quint64 g,bool success,int error) {
    if(!current(g))return;
    const auto retired=retire(g);
    // The engine can only erase files it has listed. A continued folder may hold
    // earlier data without a list, so remove that private folder directly.
    if(success && retired->sweep && !retired->parking && retired->resultFiles.isEmpty() && !retired->path.isEmpty())
        QDir(retired->path).removeRecursively();
    if(!success) {emit failed(retired->generation,QStringLiteral("Audiobook file cleanup failed (error %1).").arg(error),StallPhase::None);return;}
    if(!retired->failure.isEmpty()){emit failed(retired->generation,retired->failure,retired->stallPhase);return;}
    if(retired->cancelRequested){emit cancelled(retired->generation);return;}
    if(retired->parking) {
        emit parked(retired->generation,{retired->path,retired->resume.waitedMs+retired->age.elapsed(),
            qMax(retired->resume.received,retired->received),retired->resume.hadFiles || retired->admitted});
        return;
    }
    emit completed(retired->generation,retired->path,retired->resultFiles,retired->total);
}
void AudiobookTorrentTransport::start(quint64 g,const QString& hash,const QString& root,
                                     const QString& packTitle, const QString& packAuthor, const Resume& resume,
                                     const QStringList& trackers) {
    if(current(g))return;
    m_attempts.emplace(g,std::make_unique<Attempt>());at(g)->generation=g;at(g)->hash=hash;at(g)->age.start();at(g)->activity.start();
    at(g)->packTitle=packTitle;
    at(g)->packAuthor=packAuthor;
    at(g)->trackers=trackers;
    const QFileInfo kept(resume.path);
    if(!resume.path.isEmpty() && kept.isDir() && !kept.isSymLink()) {
        at(g)->resume=resume;at(g)->path=kept.canonicalFilePath();at(g)->sweep=true;
    }
    QTimer::singleShot(0,this,[this,g,hash,root] {
        if(!current(g))return;QPointer<AudiobookTorrentTransport> self(this);QPointer<IAudiobookTorrentEngine> engine=m_engine;
        if(!engine){end(g,"Audiobook torrent engine is unavailable.");return;}
        const bool busy=engine->hasTorrent(hash);
        if(!self || !current(g))return;
        if(busy){end(g,"This torrent is already in use by another download.");return;}
        if(!QDir().mkpath(root) || QFileInfo(root).isSymLink()){end(g,"Cannot prepare audiobook storage.");return;}
        if(at(g)->path.isEmpty()) {
            const QString name="attempt-"+QUuid::createUuid().toString(QUuid::WithoutBraces);
            if(!QDir(root).mkdir(name)){end(g,"Cannot prepare audiobook storage.");return;}
            at(g)->path=canonicalDirectory(QDir(root).filePath(name));
        }
        const QString path=at(g)->path;
        if(path.isEmpty()){end(g,"Cannot prepare audiobook storage.");return;}
        const bool running=engine->isRunning();if(!self || !current(g) || at(g)->ending)return;
        if(!running)engine->start();if(!self || !current(g) || at(g)->ending)return;
        at(g)->inAdd=true;
        const QString magnet=BookTorrentMagnet::buildMagnet(hash,at(g)->trackers);
        const QString added=engine ? engine->addMagnet(magnet,path,true) : QString();
        if(!self){retireLateAdmission(engine,hash,path,added);return;}
        if(!current(g)){retireLateAdmission(engine,hash,path,added);return;}
        at(g)->inAdd=false;at(g)->added=added==hash;
        if(!at(g)->added){if(at(g)->ending)finish(g,true,0);else end(g,"Torrent engine rejected the audiobook request.");return;}
        const bool owner=owns(*at(g));if(!self || !current(g))return;
        if(!owner){at(g)->added=false;if(at(g)->ending){at(g)->failure="Torrent storage is owned elsewhere; no files were deleted.";finish(g,true,0);}else end(g,"Torrent storage is already owned elsewhere; audiobook request stopped.");return;}
        if(!m_poll.isActive())m_poll.start(qMax(1,m_timeouts.pollMs));
        if(at(g)->ending)requestSettlement(g);else poll(g);
    });
}
void AudiobookTorrentTransport::admit(quint64 g,const QJsonArray& files) {
    if(!current(g) || at(g)->ending)return;
    if(files.size()>20000){end(g,"Audiobook file manifest is invalid.");return;}
    const QString root=at(g)->path;QSet<QString> paths;QVector<int> priorities(files.size(),0);QList<File> selected;QStringList allPaths;qint64 total=0;
    for(int i=0;i<files.size();++i) {
        const auto row=files[i].toObject();QString path=row.value("name").toString();path.replace('\\','/');
        const qint64 size=row.value("size").toVariant().toLongLong();const auto parts=path.split('/');
        // Padding files (".pad/<bytes>", BitTorrent v2/hybrid alignment, usually inside
        // the torrent's own folder) are never written to disk and may share a name.
        static const QRegularExpression padding(QStringLiteral(R"((?:^|/)\.pad/\d{1,19}$)"));
        const bool pad=padding.match(path).hasMatch();
        if(!row.value("index").isDouble() || row.value("index").toDouble()!=i || !row.value("size").isDouble()
           || row.value("size").toDouble()!=double(size) || path.isEmpty() || path.size()>2048 || QDir::isAbsolutePath(path)
           || path.contains(':') || path.contains(QChar::Null) || parts.contains("..") || parts.contains(".") || parts.contains("")
           || size<0 || (!pad && paths.contains(path.toCaseFolded())) || !contained(root,path)) {
            end(g,"Audiobook file manifest contains an invalid storage path or index.");return;
        }
        paths.insert(path.toCaseFolded());allPaths.append(path);if(!audio(path))continue;
        if(size<=0 || size>std::numeric_limits<qint64>::max()-total){end(g,"Audiobook file sizes are invalid.");return;}
        selected.append({i,QDir(root).filePath(path),size});total+=size;priorities[i]=4;
    }
    at(g)->validManifest=true;at(g)->manifestPaths=allPaths;
    if(selected.isEmpty()){end(g,"This torrent has no audio files.");return;}
    if (!at(g)->packTitle.isEmpty()) {
        const auto chosen = bookFiles(allPaths, priorities, at(g)->packTitle, at(g)->packAuthor);
        if (chosen.isEmpty()) {
            end(g, tr("Could not identify one book in this collection. Choose another edition."));
            return;
        }
        selected.removeIf([&](const File& file) { return !chosen.contains(file.index); });
        priorities.fill(0);
        total = 0;
        for (const auto& file : selected) {
            priorities[file.index] = 4;
            total += file.bytes;
        }
    }
    QCollator order;order.setNumericMode(true);order.setCaseSensitivity(Qt::CaseInsensitive);
    std::stable_sort(selected.begin(),selected.end(),[&](const File& x,const File& y){return order.compare(x.path,y.path)<0;});
    at(g)->selected=selected;at(g)->total=total;QPointer<AudiobookTorrentTransport> self(this);QPointer<IAudiobookTorrentEngine> engine=m_engine;const QString hash=at(g)->hash;
    const bool owner=owns(*at(g));if(!self || !current(g) || at(g)->ending)return;
    if(!owner){end(g,"Audiobook torrent storage ownership changed.");return;}
    auto &queue = DownloadQueue::instance();
    if (!queue.reserveEntry(queue.torrentEntry(hash), root, qMax<qint64>(0,total-at(g)->resume.received))) {
        end(g, tr("There is not enough space for this audiobook."));
        return;
    }
    engine->setPriorities(hash,priorities);if(!self || !current(g) || at(g)->ending)return;
    const bool stillOwner=owns(*at(g));if(!self || !current(g) || at(g)->ending)return;
    if(!stillOwner){end(g,"Audiobook torrent storage ownership changed.");return;}
    if(engine)engine->startPayload(hash);if(!self || !current(g) || at(g)->ending)return;
    at(g)->admitted=true;at(g)->activity.restart();at(g)->seeking=false;emit seekingChanged(g,false);
    if(!self || !current(g) || at(g)->ending)return;
    setPhase(g,"downloading");
}
void AudiobookTorrentTransport::poll(quint64 g) {
    if(!current(g))return;
    if(at(g)->ending) {
        if(at(g)->token.isEmpty())requestSettlement(g);
        if(current(g) && at(g)->settling.elapsed()>=m_timeouts.settlementWarnMs && !at(g)->settlementWarned){at(g)->settlementWarned=true;qWarning()<<"[AudiobookDownloader] waiting for confirmed removal; outcome remains unknown";}
        return;
    }
    QPointer<AudiobookTorrentTransport> self(this);QPointer<IAudiobookTorrentEngine> engine=m_engine;
    const bool owner=owns(*at(g));if(!self || !current(g) || at(g)->ending)return;
    if(!owner){end(g,"Audiobook torrent engine or storage is no longer available.");return;}
    if(!at(g)->admitted) {
        const QString hash=at(g)->hash;const auto files=engine->files(hash);
        if(!self || !current(g) || at(g)->ending)return;
        if (files.isEmpty()) {
            // A torrent that already gave its file list is only slow, never failed.
            if (!at(g)->resume.hadFiles
                && at(g)->resume.waitedMs + at(g)->age.elapsed() >= m_timeouts.metadataMs)
                end(g, QStringLiteral("Audiobook torrent metadata timed out."), false, {}, StallPhase::FileList);
            else if (at(g)->activity.elapsed() >= m_timeouts.idleMs)
                emit idle(g);
            return;
        }
        admit(g,files);if(!self || !current(g) || at(g)->ending || !at(g)->admitted)return;
    }
    const QString hash=at(g)->hash;
    if (auto *entry = DownloadQueue::instance().torrentEntry(hash); entry && entry->stopped) {
        at(g)->activity.restart();
        setSeeking(g,false);
        return;
    }
    const auto counts=engine->verifiedBytes(hash);
    if(!self || !current(g) || at(g)->ending)return;
    qint64 received=0;bool complete=true;
    for(const auto& f:at(g)->selected){const qint64 n=f.index<counts.size()?counts[f.index].toVariant().toLongLong():0;received+=qBound<qint64>(0,n,f.bytes);complete=complete&&n>=f.bytes;}
    if(received!=at(g)->received){at(g)->received=received;at(g)->activity.restart();const qint64 total=at(g)->total;emit progress(g,received,total);if(!self || !current(g) || at(g)->ending)return;}
    setSeeking(g,at(g)->activity.elapsed()>=m_timeouts.quietMs);if(!self || !current(g) || at(g)->ending)return;
    const bool stillOwner=owns(*at(g));if(!self || !current(g) || at(g)->ending)return;
    if(!stillOwner){end(g,"Audiobook torrent storage ownership changed.");return;}
    if(complete) {
        const Attempt snapshot=*at(g);QStringList paths;
        for(const auto& f:snapshot.selected){const QFileInfo info(f.path);if(!contained(snapshot.path,QDir(snapshot.path).relativeFilePath(f.path)) || !info.isFile() || info.isSymLink() || info.size()!=f.bytes || !info.canonicalFilePath().startsWith(snapshot.path+'/')){end(g,"Verified audiobook files are missing, incomplete, or outside private storage.");return;}paths.append(info.absoluteFilePath());}
        end(g,{},false,paths);
    } else if(at(g)->activity.elapsed() >= m_timeouts.idleMs) {
        emit idle(g);
    }
}
