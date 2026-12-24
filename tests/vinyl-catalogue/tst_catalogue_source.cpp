#include <QtTest>
#include <QSignalSpy>
#include <QDateTime>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QUuid>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QElapsedTimer>
#include "vinyl/VinylCatalogueSource.h"
#include "engine/VaultIdentity.h"
#include "CollectionStore.h"
#include <QNetworkReply>
#include <QImage>
#include <QBuffer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QHash>
#include <QScopeGuard>
#include <QProcessEnvironment>

namespace {
qint64 cacheTreeBytes(const QString &root){
    qint64 total=0;QDirIterator files(root,QDir::Files,QDirIterator::Subdirectories);
    while(files.hasNext())total+=QFileInfo(files.next()).size();
    return total;
}
int cacheTreeFileCount(const QString &root){
    int total=0;QDirIterator files(root,QDir::Files,QDirIterator::Subdirectories);
    while(files.hasNext()){files.next();++total;}
    return total;
}
int homeLaunchCount(const QString &path){
    QFile file(path);if(!file.open(QIODevice::ReadOnly))return 0;
    return file.readAll().count('\n');
}
QList<QVariantMap> artistRequestLog(const QString &path){
    QList<QVariantMap> result;
    const QDir dir(path);
    for(const auto &name:dir.entryList({"artist-request-*.json"},QDir::Files)){
        QFile file(dir.filePath(name));
        if(file.open(QIODevice::ReadOnly))
            result.append(QJsonDocument::fromJson(file.readAll()).object().toVariantMap());
    }
    return result;
}

struct EditorialRun {
    QList<QJsonObject> answers;
    QByteArray diagnostics;
    QJsonObject data(int index) const { return answers.value(index).value("data").toObject(); }
    QJsonArray items(int index) const { return data(index).value("items").toArray(); }
};

EditorialRun runEditorialFixtures(const QString &cache, const QList<QJsonObject> &requests, const QString &mode = {}){
    QProcess process;
    auto env=QProcessEnvironment::systemEnvironment();
    env.insert("COLOSSEUM_VINYL_DISCOVER_CACHE_DIR",cache);
    if(!mode.isEmpty()) env.insert(mode,"1");
    process.setProcessEnvironment(env);
    process.start(qEnvironmentVariable("COLOSSEUM_VINYL_PYTHON"),
                  {"-I","-B",QStringLiteral(VINYL_FAKE_TRANSPORT),"--editorial-fixtures"});
    if(!process.waitForStarted(5000)) return {{},process.errorString().toUtf8()};
    for(const auto &request:requests) process.write(QJsonDocument(request).toJson(QJsonDocument::Compact)+'\n');
    if(mode=="VINYL_TEST_TAGS_WAIT_FOR_REPLY" || mode=="VINYL_TEST_ART_WAIT_FOR_REPLY"){
        if(process.bytesAvailable()==0 && !process.waitForReadyRead(3500)){
            process.kill();
            process.waitForFinished(5000);
            return {{},"No page was published while the enrichment fixture was blocked."};
        }
        QFile release(QDir(cache).filePath("page-replied"));
        if(!release.open(QIODevice::WriteOnly)) return {{},release.errorString().toUtf8()};
    }
    process.closeWriteChannel();
    if(!process.waitForFinished(10000)){
        process.kill();
        process.waitForFinished(5000);
        return {{},process.errorString().toUtf8()};
    }
    EditorialRun run{{},process.readAllStandardError()};
    if(process.exitStatus()!=QProcess::NormalExit || process.exitCode()!=0) return run;
    for(const auto &line:process.readAllStandardOutput().trimmed().split('\n')){
        const auto document=QJsonDocument::fromJson(line);
        if(document.isObject()) run.answers.append(document.object());
    }
    return run;
}

QJsonObject chartWeek(const QString &kind, const QString &scope = "global"){
    return {{"operation","chartWeek"},{"value",kind},{"scope",scope}};
}

QJsonObject vinylBrowse(const QString &kind, const QString &list, const QString &genre = "all",
                         int pageSize = 50, const QJsonObject &cursor = {}){
    return {{"operation","browseCatalogue"},{"catalogueSource","vinyl"},{"value",kind},
            {"list",list},{"genre",genre},{"pageSize",pageSize},{"cursor",cursor}};
}

QJsonObject wikipediaList(const QString &key){
    return {{"operation","wikipediaList"},{"value",key}};
}
}

class ArtworkReply : public QNetworkReply {
    QByteArray m_bytes; qint64 m_offset=0;
public:
    ArtworkReply(const QNetworkRequest &request,QByteArray bytes,QObject *parent):QNetworkReply(parent),m_bytes(std::move(bytes)){
        setRequest(request);setUrl(request.url());open(QIODevice::ReadOnly);
        QTimer::singleShot(20,this,[this]{setFinished(true);emit readyRead();emit finished();});
    }
    void abort() override {setError(OperationCanceledError,"cancelled");}
    qint64 bytesAvailable() const override{return m_bytes.size()-m_offset+QNetworkReply::bytesAvailable();}
    qint64 readData(char *data,qint64 max) override{auto n=qMin(max,qint64(m_bytes.size())-m_offset);if(!n)return -1;memcpy(data,m_bytes.constData()+m_offset,size_t(n));m_offset+=n;return n;}
};
class ArtworkNam : public QNetworkAccessManager {
public:bool duplicate=false;bool invalid=false;
protected:
    QNetworkReply *createRequest(Operation,const QNetworkRequest &request,QIODevice *) override {
        int seed=duplicate?0:request.url().fileName().section('.',0,0).toInt();
        QImage image(invalid?32:1280,invalid?32:720,QImage::Format_RGB32);
        for(int y=0;y<image.height();++y)for(int x=0;x<image.width();++x)
            image.setPixel(x,y,((x/142+y/90*7+seed*13)%17)<8?qRgb(240,240,240):qRgb(20,20,20));
        QByteArray bytes;QBuffer buffer(&bytes);buffer.open(QIODevice::WriteOnly);image.save(&buffer,"PNG");
        return new ArtworkReply(request,bytes,this);
    }
};

class TorrentSourceFake : public QObject {
    Q_OBJECT
public:
    int serial=0,cancellations=0;QVariantMap last;
    Q_INVOKABLE int resolve(const QVariantMap &track){last=track;return ++serial;}
    Q_INVOKABLE void cancel(){++cancellations;}
signals:
    void completed(int requestId,const QVariantMap &data,const QString &error);
};

class CatalogueSourceTest : public QObject {
    Q_OBJECT
private slots:
    void chartWeekUsesKworbOnlyInRankOrder_data(){
        QTest::addColumn<QString>("kind");
        QTest::addColumn<int>("count");
        QTest::addColumn<QString>("kworbTitle");
        QTest::addColumn<QString>("artist");
        QTest::newRow("songs")<<QString("songs")<<4<<QString("BbY WOW")<<QString("KAROL G, Judeline, rusowsky");
        QTest::newRow("albums")<<QString("albums")<<3<<QString("Grand Theft Auto VI: The Album")<<QString("Various Artists");
        QTest::newRow("artists")<<QString("artists")<<3<<QString("Bad Bunny")<<QString("Bad Bunny");
    }
    void chartWeekUsesKworbOnlyInRankOrder(){
        QFETCH(QString,kind);
        QFETCH(int,count);
        QFETCH(QString,kworbTitle);
        QFETCH(QString,artist);
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto run=runEditorialFixtures(cache.path(),{chartWeek(kind)});
        QVERIFY2(!run.diagnostics.contains("chart country:"),run.diagnostics.constData());
        QVERIFY2(run.answers.size()==1,run.diagnostics.constData());
        const auto data=run.data(0);
        const auto items=run.items(0);
        QCOMPARE(items.size(),count);
        QCOMPARE(data.value("kind").toString(),kind);
        QVERIFY(data.value("complete").toBool());
        QVERIFY(data.value("warning").toString().isEmpty());
        QCOMPARE(items.at(0).toObject().value("title").toString(),kworbTitle);
        QCOMPARE(items.at(0).toObject().value("rank").toInt(),1);
        QCOMPARE(items.at(0).toObject().value("artist").toString(),artist);
        QCOMPARE(items.at(0).toObject().value("subtitle").toString(),artist);
        QVERIFY(!items.at(0).toObject().value("hints").toObject().value("artists").toArray().isEmpty());
        int rank=0;
        for(const auto &item:items){
            const auto card=item.toObject();
            QCOMPARE(card.value("source").toString(),QString("kworb"));
            QVERIFY(card.value("rank").toInt()>rank);
            rank=card.value("rank").toInt();
        }
        if(kind=="songs") QCOMPARE(rank,56); // Preserve Kworb ranks even when the fixture has gaps.
    }
    void vinylRoutesThisWeekAndNewForEveryKind(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto run=runEditorialFixtures(cache.path(),{vinylBrowse("songs","chartWeek","all",2),
            vinylBrowse("albums","chartWeek"),vinylBrowse("artists","chartWeek"),vinylBrowse("songs","new"),
            vinylBrowse("albums","new"),vinylBrowse("artists","new")});
        QVERIFY2(run.answers.size()==6,run.diagnostics.constData());
        for(int i=0;i<6;++i){
            QVERIFY2(run.answers.at(i).value("ok").toBool(),qPrintable(QJsonDocument(run.answers.at(i)).toJson()));
            QCOMPARE(run.data(i).value("source").toString(),QString("vinyl"));
            QCOMPARE(run.data(i).value("genre").toString(),QString("all"));
            QCOMPARE(run.data(i).value("list").toString(),i<3?QString("chartWeek"):QString("new"));
            QVERIFY(!run.items(i).isEmpty());
        }
        QCOMPARE(run.items(0).size(),2);
        QCOMPARE(run.items(0).at(0).toObject().value("source").toString(),QString("kworb"));
        QCOMPARE(run.items(0).at(1).toObject().value("source").toString(),QString("kworb"));
        QVERIFY(!run.data(0).value("complete").toBool());
        for(int i=1;i<6;++i) QVERIFY(run.data(i).value("complete").toBool());
        QCOMPARE(run.items(3).first().toObject().value("title").toString(),QString("Fixture new track"));
        QCOMPARE(run.items(4).first().toObject().value("title").toString(),QString("Fixture new album"));
        QCOMPARE(run.items(5).first().toObject().value("title").toString(),QString("Fixture new artist"));
        QCOMPARE(run.diagnostics.count("YouTube Music new releases"),1);

        const auto cursor=run.data(0).value("nextCursor").toObject();
        QList<QJsonObject> requests{vinylBrowse("songs","chartWeek","all",2,cursor),
                                    vinylBrowse("albums","chartWeek","all",2,cursor)};
        for(int i : {0,3,4,5}){
            const auto item=run.items(i).at(i==0?1:0).toObject();
            requests.append(QJsonObject{{"operation","resolveCatalogueItem"},{"value",item.value("id")},{"item",item}});
        }
        const auto next=runEditorialFixtures(cache.path(),requests);
        QVERIFY2(next.answers.size()==requests.size(),next.diagnostics.constData());
        QVERIFY(!next.items(0).isEmpty());
        QVERIFY(next.items(0).first()!=run.items(0).first());
        QCOMPARE(next.answers.at(1).value("errorCode").toString(),QString("invalid_argument"));
        for(int i=2;i<6;++i) QVERIFY2(next.data(i).value("matched").toBool(),qPrintable(QJsonDocument(next.answers.at(i)).toJson()));
        QCOMPARE(next.data(3).value("record").toObject().value("tracks").toArray().first().toObject()
                     .value("videoId").toString(),QString("abcdefghijk"));
        QCOMPARE(next.data(4).value("record").toObject().value("browseId").toString(),QString("MPRE_fixture"));
        QCOMPARE(next.data(5).value("artistId").toString(),QString("ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"));
    }
    void vinylSnapshotFiltersByLastfmTagsAndReusesPerItemCache(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto weeklyMetal=vinylBrowse("songs","chartWeek","metal",1);
        const auto cold=runEditorialFixtures(cache.path(),{weeklyMetal},"VINYL_TEST_TAGS_WAIT_FOR_REPLY");
        QVERIFY2(cold.answers.size()==1,cold.diagnostics.constData());
        QVERIFY(cold.answers.at(0).value("ok").toBool());
        QVERIFY(cold.data(0).value("genresPending").toBool());
        QVERIFY(cold.items(0).isEmpty());
        QVERIFY(cold.diagnostics.contains("track.getTopTags"));

        const auto warm=runEditorialFixtures(cache.path(),{weeklyMetal,vinylBrowse("songs","chartWeek")});
        QVERIFY2(warm.answers.size()==2,warm.diagnostics.constData());
        QCOMPARE(warm.items(0).size(),1);
        const auto item=warm.items(0).first().toObject();
        QCOMPARE(item.value("title").toString(),QString("BbY WOW"));
        QCOMPARE(item.value("genres").toArray(),QJsonArray({"metal","rnb"}));
        QVERIFY(!warm.data(0).value("genresPending").toBool());
        QVERIFY(!warm.diagnostics.contains("getTopTags"));
        bool untagged=false, pop=false;
        for(const auto &value:warm.items(1)){
            const auto card=value.toObject();
            if(card.value("title")=="Housewife") untagged=card.value("genres").toArray().isEmpty();
            if(card.value("title")=="Stop The Wedding!") pop=card.value("genres").toArray()==QJsonArray({"pop"});
        }
        QVERIFY(untagged);
        QVERIFY(pop);
        const auto cursor=warm.data(0).value("nextCursor").toObject();
        QVERIFY(!cursor.isEmpty());
        const auto next=runEditorialFixtures(cache.path(),{vinylBrowse("songs","chartWeek","metal",1,cursor),
                                                           vinylBrowse("songs","chartWeek","all",1,cursor)});
        QVERIFY2(next.answers.size()==2,next.diagnostics.constData());
        QCOMPARE(next.items(0).size(),1);
        QCOMPARE(next.items(0).first().toObject().value("title").toString(),QString("Dai Dai"));
        QVERIFY(next.data(0).value("complete").toBool());
        QCOMPARE(next.answers.at(1).value("errorCode").toString(),QString("invalid_argument"));
    }
    void vinylWeekArtFillsFromBackgroundAndReusesThirtyDayCache(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const QList<QJsonObject> pages{vinylBrowse("songs","chartWeek","all",1),
            vinylBrowse("albums","chartWeek","all",1),vinylBrowse("artists","chartWeek","all",1)};
        const auto cold=runEditorialFixtures(cache.path(),pages,"VINYL_TEST_ART_WAIT_FOR_REPLY");
        QVERIFY2(cold.answers.size()==3,cold.diagnostics.constData());
        QVERIFY(cold.diagnostics.contains("iTunes song artwork: KAROL G BbY WOW"));
        const auto primary=cold.diagnostics.indexOf("iTunes album artwork: Various Artists Grand Theft Auto VI");
        QVERIFY(primary>=0);
        QVERIFY(cold.diagnostics.indexOf("YouTube Music album artwork: Various Artists Grand Theft Auto VI")>primary);
        QVERIFY(cold.diagnostics.contains("Deezer artist artwork: Bad Bunny"));
        QVERIFY(!cold.diagnostics.contains("YouTube Music artist artwork: Bad Bunny"));
        const QStringList expected{"https://is1-ssl.mzstatic.com/bby-wow/600x600bb.jpg",
            "https://lh3.googleusercontent.com/album.jpg","https://cdn-images.dzcdn.net/bad-bunny/1000x1000.jpg"};
        QJsonArray items;
        for(int i=0;i<3;++i){
            QCOMPARE(cold.items(i).size(),1);
            const auto item=cold.items(i).first().toObject();
            QVERIFY(item.value("artPending").toBool());
            QVERIFY(item.value("cover").toString().isEmpty());
            items.append(item);
        }
        auto requests=pages;
        requests.append(QJsonObject{{"operation","resolveCatalogueArt"},{"value","kworb"},{"items",items}});
        const auto warm=runEditorialFixtures(cache.path(),requests);
        QVERIFY2(warm.answers.size()==4,warm.diagnostics.constData());
        QVERIFY2(warm.diagnostics.isEmpty(),warm.diagnostics.constData());
        QCOMPARE(warm.data(3).value("settled").toArray().size(),3);
        for(int i=0;i<3;++i){
            const auto item=warm.items(i).first().toObject();
            QCOMPARE(item.value("id"),items.at(i).toObject().value("id"));
            QCOMPARE(item.value("cover").toString(),expected.at(i));
            QCOMPARE(warm.data(3).value("covers").toObject().value(item.value("id").toString()).toString(),expected.at(i));
        }
        const auto track=warm.items(0).first().toObject();
        QCOMPARE(track.value("hints").toObject().value("album").toString(),QString("Fixture song album"));
        QCOMPARE(warm.data(3).value("albums").toObject().value(track.value("id").toString()).toString(),QString("Fixture song album"));
        QDirIterator art(QDir(cache.path()).filePath("art"),{"discover-v1-*.json"},QDir::Files,QDirIterator::Subdirectories);
        int entries=0;
        while(art.hasNext()){
            QFile file(art.next());
            QVERIFY(file.open(QIODevice::ReadOnly));
            QCOMPARE(QJsonDocument::fromJson(file.readAll()).object().value("ttl").toInt(),30*86400);
            ++entries;
        }
        QCOMPARE(entries,3);
    }
    void vinylWeekArtPollRestartsMissingWorkWithoutBrowse(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        // A raw chart has not seeded the browse helper's artwork queue.
        const auto chart=runEditorialFixtures(cache.path(),{chartWeek("albums")});
        QVERIFY2(chart.items(0).size()>1,chart.diagnostics.constData());
        const auto item=chart.items(0).at(1);
        const auto id=item.toObject().value("id").toString();
        const QJsonObject poll{{"operation","resolveCatalogueArt"},{"value","kworb"},{"items",QJsonArray{item}}};
        const auto cold=runEditorialFixtures(cache.path(),{poll});
        QVERIFY2(cold.answers.size()==1,cold.diagnostics.constData());
        QVERIFY(cold.answers.at(0).value("ok").toBool());
        QVERIFY(cold.data(0).value("covers").toObject().isEmpty());
        QVERIFY2(cold.diagnostics.contains("iTunes album artwork: Stray Kids SUIATSU"),cold.diagnostics.constData());
        const auto warm=runEditorialFixtures(cache.path(),{poll});
        QVERIFY2(warm.answers.size()==1,warm.diagnostics.constData());
        QCOMPARE(warm.data(0).value("settled").toArray(),QJsonArray{id});
        QCOMPARE(warm.data(0).value("covers").toObject().value(id).toString(),
            QString("https://is1-ssl.mzstatic.com/suiatsu/600x600bb.jpg"));
        QVERIFY2(warm.diagnostics.isEmpty(),warm.diagnostics.constData());
    }
    void vinylNewGenresUseTrackAlbumAndArtistTopTags(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto cold=runEditorialFixtures(cache.path(),{vinylBrowse("songs","new"),vinylBrowse("albums","new"),
                                                           vinylBrowse("artists","new")});
        QVERIFY2(cold.answers.size()==3,cold.diagnostics.constData());
        QVERIFY(cold.diagnostics.contains("track.getTopTags"));
        QVERIFY(cold.diagnostics.contains("album.getTopTags"));
        QVERIFY(cold.diagnostics.contains("artist.getTopTags"));
        const auto warm=runEditorialFixtures(cache.path(),{vinylBrowse("songs","new","metal"),
            vinylBrowse("albums","new","metal"),vinylBrowse("artists","new","metal"),
            vinylBrowse("artists","new","hip-hop")});
        QVERIFY2(warm.answers.size()==4,warm.diagnostics.constData());
        const QStringList titles{"Fixture new track","Fixture new album","Fixture new artist","Fixture new artist"};
        for(int i=0;i<titles.size();++i){
            QCOMPARE(warm.items(i).size(),1);
            QCOMPARE(warm.items(i).first().toObject().value("title").toString(),titles.at(i));
        }
        QVERIFY(!warm.diagnostics.contains("getTopTags"));
    }
    void vinylPopularUsesLastfmAndContinuesPastTheOldTwentyPageCap(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto first=runEditorialFixtures(cache.path(),{vinylBrowse("songs","popular","metal",1),
            vinylBrowse("albums","popular","rock",1),vinylBrowse("artists","popular","all",1)});
        QVERIFY2(first.answers.size()==3,first.diagnostics.constData());
        QVERIFY(first.diagnostics.contains("tag.gettoptracks metal"));
        QVERIFY(first.diagnostics.contains("tag.gettopalbums rock"));
        QVERIFY(first.diagnostics.contains("chart.gettopartists"));
        for(int i=0;i<3;++i){
            QCOMPARE(first.items(i).size(),1);
            QCOMPARE(first.items(i).first().toObject().value("source").toString(),QString("lastfm"));
            QVERIFY(!first.data(i).value("complete").toBool());
        }
        auto cursor=first.data(0).value("nextCursor").toObject();
        QCOMPARE(cursor.value("page").toInt(),2);
        cursor["page"]=21;
        const auto later=runEditorialFixtures(cache.path(),{vinylBrowse("songs","popular","metal",1,cursor),
                                                            vinylBrowse("songs","popular","rock",1,cursor)});
        QVERIFY2(later.answers.size()==2,later.diagnostics.constData());
        QCOMPARE(later.items(0).first().toObject().value("title").toString(),QString("Fixture track 21-0"));
        QCOMPARE(later.data(0).value("nextCursor").toObject().value("page").toInt(),22);
        QCOMPARE(later.answers.at(1).value("errorCode").toString(),QString("invalid_argument"));
    }
    void vinylMissingLastfmKeyIsLoggedOnceAndDoesNotBlockWeeklyOrNew(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto popular=vinylBrowse("songs","popular");
        const auto run=runEditorialFixtures(cache.path(),{popular,popular,vinylBrowse("songs","chartWeek","metal"),
            vinylBrowse("songs","new","metal"),vinylBrowse("songs","chartWeek"),vinylBrowse("songs","new")},
            "VINYL_TEST_MISSING_LASTFM");
        QVERIFY2(run.answers.size()==6,run.diagnostics.constData());
        for(int i=0;i<4;++i){
            QCOMPARE(run.answers.at(i).value("errorCode").toString(),QString("catalogue_key_missing"));
            QCOMPARE(run.answers.at(i).value("error").toString(),QString("Vinyl's catalogue key is missing"));
        }
        QCOMPARE(run.diagnostics.count("Vinyl's catalogue key is missing"),1);
        QVERIFY(!run.items(4).isEmpty());
        QVERIFY(!run.items(5).isEmpty());
        QVERIFY(!run.diagnostics.contains("getTopTags"));
    }
    void editorialProviderReusesDailyAndWeeklyCaches(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const QList<QJsonObject> requests{chartWeek("songs"),chartWeek("artists"),chartWeek("songs","us"),
                                         wikipediaList("hot100-2025"),wikipediaList("mainstream-rock-2020s")};
        const auto first=runEditorialFixtures(cache.path(),requests);
        QVERIFY2(first.answers.size()==requests.size(),first.diagnostics.constData());
        for(const auto &answer:first.answers) QVERIFY2(answer.value("ok").toBool(),first.diagnostics.constData());
        QVERIFY(!first.diagnostics.contains("chart country:"));
        QCOMPARE(first.diagnostics.count("chart path: /spotify/country/us_weekly.html"),1);
        QCOMPARE(first.data(2).value("scope").toString(),QString("US"));
        const auto second=runEditorialFixtures(cache.path(),requests);
        QCOMPARE(second.answers,first.answers);
        QVERIFY2(second.diagnostics.isEmpty(),second.diagnostics.constData());
        int daily=0,weekly=0;
        const QDir dir(cache.path());
        for(const auto &name:dir.entryList({"discover-v1-*.json"},QDir::Files)){
            QFile file(dir.filePath(name));
            QVERIFY(file.open(QIODevice::ReadOnly));
            const int ttl=QJsonDocument::fromJson(file.readAll()).object().value("ttl").toInt();
            QVERIFY(ttl==86400 || ttl==604800);
            ttl==86400 ? ++daily : ++weekly;
        }
        QCOMPARE(daily,3);
        QCOMPARE(weekly,2);
    }
    void chartWeekKworbLayoutChangeFailsClosedAndLogsOnce(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto songs=chartWeek("songs");
        const auto run=runEditorialFixtures(cache.path(),{songs,chartWeek("artists"),songs,
            vinylBrowse("songs","chartWeek")},"VINYL_TEST_KWORB_CHANGED");
        QVERIFY2(run.answers.size()==4,run.diagnostics.constData());
        QVERIFY(run.answers.at(3).value("ok").toBool());
        QCOMPARE(run.items(3).size(),run.items(0).size());
        QCOMPARE(run.items(0).size(),6);
        QCOMPARE(run.items(1).size(),3);
        QCOMPARE(run.answers.at(2),run.answers.at(0));
        for(int i=0;i<run.answers.size();++i){
            QCOMPARE(run.data(i).value("warning").toString(),QString("Kworb chart layout changed."));
            for(const auto &item:run.items(i)) QCOMPARE(item.toObject().value("source").toString(),QString("youtube-music"));
        }
        QCOMPARE(run.diagnostics.count("Vinyl: Kworb chart layout changed"),1);
        QCOMPARE(run.diagnostics.count("fixture: kworb-songs.html"),1);
    }
    void wikipediaListDiscoversArticleAndParsesChartRows_data(){
        QTest::addColumn<QString>("key");
        QTest::addColumn<int>("count");
        QTest::addColumn<QString>("firstTitle");
        QTest::addColumn<QString>("firstArtist");
        QTest::addColumn<QString>("firstYear");
        QTest::addColumn<QString>("lastYear");
        QTest::newRow("hot100")<<QString("hot100-2025")<<3<<QString("All I Want for Christmas Is You")
                               <<QString("Mariah Carey")<<QString("2025")<<QString("2025");
        QTest::newRow("rock")<<QString("mainstream-rock-2020s")<<6<<QString("Under the Graveyard")
                             <<QString("Ozzy Osbourne")<<QString("2020")<<QString("2021");
        QTest::newRow("global")<<QString("global-200-2025")<<3<<QString("All I Want for Christmas Is You")
                               <<QString("Mariah Carey")<<QString("2025")<<QString("2025");
        QTest::newRow("year-end")<<QString("year-end-100-2025")<<3<<QString("Die with a Smile")
                                 <<QString("Lady Gaga, Bruno Mars")<<QString("2025")<<QString("2025");
        QTest::newRow("nineties")<<QString("hot100-1990s")<<4<<QString("How Am I Supposed to Live Without You")
                                 <<QString("Michael Bolton")<<QString("1990")<<QString("1999");
    }
    void wikipediaListDiscoversArticleAndParsesChartRows(){
        QFETCH(QString,key);
        QFETCH(int,count);
        QFETCH(QString,firstTitle);
        QFETCH(QString,firstArtist);
        QFETCH(QString,firstYear);
        QFETCH(QString,lastYear);
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto run=runEditorialFixtures(cache.path(),{wikipediaList(key)});
        QVERIFY2(run.answers.size()==1,run.diagnostics.constData());
        QCOMPARE(run.data(0).value("attribution").toString(),QString("Wikipedia"));
        QCOMPARE(run.data(0).value("license").toString(),QString("CC BY-SA"));
        QVERIFY(run.data(0).value("title").toString().contains("Billboard"));
        const auto items=run.items(0);
        QCOMPARE(items.size(),count);
        QCOMPARE(items.first().toObject().value("title").toString(),firstTitle);
        QCOMPARE(items.first().toObject().value("artist").toString(),firstArtist);
        QCOMPARE(items.first().toObject().value("year").toString(),firstYear);
        QCOMPARE(items.last().toObject().value("year").toString(),lastYear);
        if(key=="global-200-2025") QCOMPARE(items.at(2).toObject().value("title").toString(),QString("DTMF"));
        QVERIFY(run.diagnostics.indexOf("-directory.json")>=0);
        QVERIFY(run.diagnostics.indexOf("-directory.json")<run.diagnostics.lastIndexOf("fixture:"));
    }
    void mostStreamedParsesRanksCachesAndFailsClosed(){
        QTemporaryDir cache, changed;
        QVERIFY(cache.isValid()&&changed.isValid());
        const QJsonObject request{{"operation","mostStreamed"},{"value","songs"}};
        const auto run=runEditorialFixtures(cache.path(),{request,request});
        QVERIFY2(run.answers.size()==2,run.diagnostics.constData());
        QCOMPARE(run.answers[0],run.answers[1]);
        QCOMPARE(run.diagnostics.count("fixture: kworb-most-streamed.html"),1);
        QCOMPARE(run.data(0).value("source").toString(),QString("kworb"));
        const auto items=run.items(0);
        QCOMPARE(items.size(),4);
        QCOMPARE(items.first().toObject().value("title").toString(),QString("Blinding Lights"));
        QCOMPARE(items.last().toObject().value("rank").toInt(),4);
        const auto bad=runEditorialFixtures(changed.path(),{request},"VINYL_TEST_KWORB_CHANGED");
        QCOMPARE(bad.answers.size(),1);
        QCOMPARE(bad.answers[0].value("errorCode").toString(),QString("unavailable"));
    }
    void exploreRequestsTravelOnIndependentNativeLanes(){
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        qputenv("VINYL_TEST_EDITORIAL_TRANSPORT","1");
        const auto restore=qScopeGuard([]{qunsetenv("VINYL_TEST_EDITORIAL_TRANSPORT");});
        VaultIdentity identity(dir.filePath("identity.json"));
        VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy replies(&source,&VinylCatalogueSource::completed);
        const QVariantMap chillPage{{"catalogueSource","lastfm"},{"list","chill"},
                                    {"cursor",QVariantMap{}},{"pageSize",50}};
        const auto chill=source.request("explore-tag-chill","browseCatalogue","songs",chillPage);
        const auto wiki=source.request("explore-year-end-100-2025","wikipediaList","year-end-100-2025",{});
        const auto streamed=source.request("explore-most-streamed","mostStreamed","songs",{});
        QVERIFY(chill>0&&wiki>0&&streamed>0);
        QCOMPARE(source.request("explore-tag-happy","browseCatalogue","songs",chillPage),-1);
        QCOMPARE(source.request("catalogue-songs","wikipediaList","year-end-100-2025",{}),-1);
        QTRY_COMPARE_WITH_TIMEOUT(replies.size(),3,12000);
        QHash<int,QVariantMap> pages;
        for(const auto &reply:replies){
            QVERIFY2(reply[3].toString().isEmpty(),qPrintable(reply[3].toString()));
            pages.insert(reply[1].toInt(),reply[2].toMap());
        }
        const auto mood=pages.value(chill);
        QCOMPARE(mood.value("version").toInt(),1);
        QCOMPARE(mood.value("source").toString(),QString("lastfm"));
        QCOMPARE(mood.value("kind").toString(),QString("songs"));
        QCOMPARE(mood.value("list").toString(),QString("chill"));
        const auto moodItems=mood.value("items").toList();
        QCOMPARE(moodItems.size(),2);
        const auto song=moodItems.first().toMap();
        QCOMPARE(song.value("title").toString(),QString("Sweater Weather"));
        QCOMPARE(song.value("source").toString(),QString("lastfm"));
        QVERIFY(song.value("catalogueCard").toBool());
        QVERIFY(song.value("cover").toString().isEmpty());
        const auto wikiItems=pages.value(wiki).value("items").toList();
        QCOMPARE(wikiItems.size(),3);
        QCOMPARE(pages.value(streamed).value("items").toList().size(),4);

        const QVariantMap artwork{{"items",QVariantList{song}}};
        const QVariantMap editorialArtwork{{"items",QVariantList{wikiItems.first()}}};
        QCOMPARE(source.request("catalogue-art","resolveCatalogueArt","editorial",editorialArtwork),-1);
        QCOMPARE(source.request("explore-art-lastfm","resolveCatalogueArt","editorial",editorialArtwork),-1);
        QCOMPARE(source.request("explore-art","resolveCatalogueArt","lastfm",artwork),-1);
        replies.clear();
        const auto editorialArt=source.request("explore-art","resolveCatalogueArt","editorial",editorialArtwork);
        const auto lastfmArt=source.request("explore-art-lastfm","resolveCatalogueArt","lastfm",artwork);
        QVERIFY(editorialArt>0&&lastfmArt>0);
        QTRY_COMPARE_WITH_TIMEOUT(replies.size(),2,12000);
        QHash<int,QList<QVariant>> artReplies;
        for(const auto &reply:replies){
            QVERIFY2(reply[3].toString().isEmpty(),qPrintable(reply[3].toString()));
            artReplies.insert(reply[1].toInt(),reply);
        }
        QVERIFY(artReplies.contains(editorialArt)&&artReplies.contains(lastfmArt));
        QCOMPARE(artReplies.value(editorialArt)[0].toString(),QString("explore-art"));
        QCOMPARE(artReplies.value(lastfmArt)[0].toString(),QString("explore-art-lastfm"));
        const auto covers=artReplies.value(lastfmArt)[2].toMap().value("covers").toMap();
        QCOMPARE(covers.value(song.value("id").toString()).toString(),
            QString("https://lastfm-img.freetls.fastly.net/chill.jpg"));
    }
    void exploreTagsDoNotOpenUnknownTagsOrDiscoverGenres(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const QJsonObject unknown{{"operation","browseCatalogue"},{"catalogueSource","lastfm"},
                                  {"value","songs"},{"list","not-an-explore-tag"}};
        const auto run=runEditorialFixtures(cache.path(),{unknown,vinylBrowse("songs","popular","chill")});
        QVERIFY2(run.answers.size()==2,run.diagnostics.constData());
        for(const auto &answer:run.answers){
            QVERIFY(!answer.value("ok").toBool());
            QCOMPARE(answer.value("errorCode").toString(),QString("invalid_argument"));
        }
        QCOMPARE(run.answers[0].value("error").toString(),QString("Unsupported Last.fm list."));
        QCOMPARE(run.answers[1].value("error").toString(),QString("Unsupported Vinyl catalogue list or genre."));
        QVERIFY(run.diagnostics.isEmpty());
    }
    void editorialProviderRejectsInvalidOrUndiscoveredLists(){
        QTemporaryDir cache;
        QVERIFY(cache.isValid());
        const auto run=runEditorialFixtures(cache.path(),{chartWeek("tracks"),chartWeek("songs","../"),
            wikipediaList("unknown"),wikipediaList("hot100-2025")},"VINYL_TEST_WIKI_UNLISTED");
        QVERIFY2(run.answers.size()==4,run.diagnostics.constData());
        for(int i=0;i<3;++i) QCOMPARE(run.answers.at(i).value("errorCode").toString(),QString("invalid_argument"));
        QCOMPARE(run.answers.last().value("errorCode").toString(),QString("unavailable"));
        QCOMPARE(run.diagnostics.trimmed(),QByteArray("fixture: wikipedia-hot100-directory.json"));
    }
    void providerNeverReferencesBillboardHost(){
        const QDir tests(QFileInfo(QStringLiteral(VINYL_FAKE_TRANSPORT)).absolutePath());
        QFile provider(tests.filePath("../../scripts/vinyl/provider.py"));
        QVERIFY(provider.open(QIODevice::ReadOnly));
        QVERIFY(!provider.readAll().toLower().contains("billboard.com"));
    }
    void downloadedRecordingResolvesOfflineThroughTheSameTrackIdentity(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QVariantMap track{{"id","owned-youtube-track"},{"videoId","abcdefghijk"},{"title","Owned song"}};
        source.setAlbums({QVariantMap{{"id","owned-album"},{"origin","youtube-music"},{"tracks",QVariantList{track}}}});
        QFile file(dir.filePath("owned.m4a"));QVERIFY(file.open(QIODevice::WriteOnly));file.write("fixture");file.close();
        source.setDownloadedMusicResolver([&](const QString &videoId)->QVariantMap{
            if(videoId!="abcdefghijk")return {};
            return {{"url",QUrl::fromLocalFile(file.fileName()).toString()},{"videoId",videoId},
                {"headers",QVariantMap{}},{"qualityLabel","Downloaded"}};
        });
        const auto prior=qgetenv("COLOSSEUM_VINYL_PYTHON");
        const auto restore=qScopeGuard([prior]{qputenv("COLOSSEUM_VINYL_PYTHON",prior);});
        qputenv("COLOSSEUM_VINYL_PYTHON","missing-offline-runtime.exe");
        const int request=source.request("play","resolve","owned-youtube-track",{{"source","youtube"}});
        QVERIFY(request>0);QTRY_COMPARE(done.size(),1);
        QVERIFY(done.last()[3].toString().isEmpty());const auto resource=done.last()[2].toMap();
        QCOMPARE(resource.value("trackId").toString(),QString("owned-youtube-track"));
        QCOMPARE(resource.value("videoId").toString(),QString("abcdefghijk"));
        QCOMPARE(resource.value("provider").toString(),QString("local"));
        QCOMPARE(QUrl(resource.value("url").toString()).toLocalFile(),file.fileName());
        source.request("play","resolve","owned-youtube-track");source.cancel("play");
        QCoreApplication::processEvents();QCOMPARE(done.size(),1);
    }
    void remoteDownloadRegistrationPreservesExistingLocalRecording(){
        QTemporaryDir dir;QVERIFY(dir.isValid());
        VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        const auto path=dir.filePath("local-song.wav");QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));file.write("RIFFtestfixture");file.close();
        const auto albums=local.importFiles({path}).value("albums").toList();QCOMPARE(albums.size(),1);
        const auto localTrack=albums.first().toMap().value("tracks").toList().first().toMap().value("id").toString();
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);source.setAlbums(albums);
        QSignalSpy done(&source,&VinylCatalogueSource::completed),helper(&provider,&VinylProvider::completed);
        const int baseline=source.request("play","resolve",localTrack);QVERIFY(baseline>0);
        QTRY_COMPARE(done.size(),1);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(QUrl(done.last()[2].toMap().value("url").toString()).toLocalFile(),path);
        done.clear();
        const QVariantMap remote{{"id","remote-download-album"},{"browseId","MPRE_download"},
            {"origin","youtube-music"},{"tracks",QVariantList{QVariantMap{
                {"id","remote-download-track"},{"videoId","abcdefghijk"},{"title","Remote song"}}}}};
        source.registerRemoteAlbum(remote);
        const int retained=source.request("play","resolve",localTrack);QVERIFY(retained>0);
        QTRY_COMPARE(done.size(),1);QVERIFY2(done.last()[3].toString().isEmpty(),qPrintable(done.last()[3].toString()));
        QCOMPARE(done.last()[1].toInt(),retained);
        QCOMPARE(done.last()[2].toMap().value("trackId").toString(),localTrack);
        QCOMPARE(QUrl(done.last()[2].toMap().value("url").toString()).toLocalFile(),path);
        QCOMPARE(helper.size(),0);
        const int download=source.request("download","resolve","remote-download-track",
            {{"source","youtube"},{"downloadVideoId","abcdefghijk"}});
        QVERIFY(download>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QVERIFY2(done.last()[3].toString().isEmpty(),qPrintable(done.last()[3].toString()));
        QCOMPARE(done.last()[0].toString(),QString("download"));QCOMPARE(done.last()[1].toInt(),download);
        const auto resource=done.last()[2].toMap();
        QCOMPARE(resource.value("trackId").toString(),QString("remote-download-track"));
        QCOMPARE(resource.value("videoId").toString(),QString("abcdefghijk"));
        QCOMPARE(resource.value("provider").toString(),QString("youtube"));
    }
    void youtubeBrowseRegistersTracksAndUsesIndependentCachedLanes(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);
        QVERIFY(source.request("catalogue-songs","browseCatalogue","songs",{{"refresh",true}})>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("items").toList().size(),1);
        QVERIFY(source.request("play","resolve","provider-recording")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QCOMPARE(done.last()[2].toMap().value("videoId").toString(),QString("abcdefghijk"));
        const auto python=qgetenv("COLOSSEUM_VINYL_PYTHON");
        const auto restore=qScopeGuard([python]{qputenv("COLOSSEUM_VINYL_PYTHON",python);});
        qputenv("COLOSSEUM_VINYL_PYTHON","missing-browse-runtime.exe");
        QVERIFY(source.request("catalogue-songs","browseCatalogue","songs")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);
        QVERIFY(done.last()[3].toString().isEmpty());
        QVERIFY(done.last()[2].toMap().value("_cached").toBool());
        QCOMPARE(provider.requestPayload("catalogue-artists","browseCatalogue","songs",{}),-1);
        QCOMPARE(provider.requestPayload("catalogue-songs","resolve","abcdefghijk",{}),-1);
        QCOMPARE(provider.requestPayload("browse","browseCatalogue","songs",{}),-1);
        QCOMPARE(provider.requestPayload("catalogue-categories","browseCategories","query",{}),-1);
        source.request("catalogue-songs","browseCatalogue","songs");source.cancel("catalogue-songs");
        QTest::qWait(50);QCOMPARE(done.size(),3);
    }
    void musicDiscoverTransportUsesDedicatedLanesAndRemembersMatches(){
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto priorKeyFile=qgetenv("COLOSSEUM_VINYL_LASTFM_KEY_FILE");
        const auto priorEnvProbe=qgetenv("VINYL_TEST_DISCOVER_ENV_FILE");
        const auto restoreEnvironment=qScopeGuard([priorKeyFile,priorEnvProbe]{
            if(priorKeyFile.isNull())qunsetenv("COLOSSEUM_VINYL_LASTFM_KEY_FILE");else qputenv("COLOSSEUM_VINYL_LASTFM_KEY_FILE",priorKeyFile);
            if(priorEnvProbe.isNull())qunsetenv("VINYL_TEST_DISCOVER_ENV_FILE");else qputenv("VINYL_TEST_DISCOVER_ENV_FILE",priorEnvProbe);
        });
        const auto keyFile=dir.filePath("lastfm-key.txt");const auto envProbe=dir.filePath("discover-env.json");
        qputenv("COLOSSEUM_VINYL_LASTFM_KEY_FILE",keyFile.toUtf8());qputenv("VINYL_TEST_DISCOVER_ENV_FILE",envProbe.toUtf8());
        const auto cacheRoot=dir.filePath("cache");
        VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},cacheRoot);
        VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);

        const QVariantMap item{{"id","jiosaavn:songs:fixture"},{"kind","songs"},{"title","Track"},{"artist","Artist"}};
        const QVariantMap itemOptions{{"item",item}};
        QCOMPARE(provider.requestPayload("browse","resolveCatalogueItem",item.value("id").toString(),itemOptions),-1);
        QCOMPARE(provider.requestPayload("catalogue-art","resolveCatalogueItem",item.value("id").toString(),itemOptions),-1);
        auto extraItemOptions=itemOptions;extraItemOptions["refresh"]=true;
        QCOMPARE(provider.requestPayload("catalogue-item","resolveCatalogueItem",item.value("id").toString(),extraItemOptions),-1);
        QCOMPARE(provider.requestPayload("catalogue-item","resolveCatalogueItem","other-id",itemOptions),-1);

        const int tapId=source.request("catalogue-item","resolveCatalogueItem",item.value("id").toString(),itemOptions);
        QVERIFY(tapId>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.last()[0].toString(),QString("catalogue-item"));QCOMPARE(done.last()[1].toInt(),tapId);
        QVERIFY(done.last()[3].toString().isEmpty());
        const auto match=done.last()[2].toMap();
        QCOMPARE(match.value("id").toString(),item.value("id").toString());
        QCOMPARE(match.value("matched").toBool(),true);
        QCOMPARE(match.value("request").toMap().value("item").toMap(),item);
        QCOMPARE(match.value("record").toMap().value("id").toString(),QString("discover-album-uuid"));
        QFile envFile(envProbe);QVERIFY(envFile.open(QIODevice::ReadOnly));
        const auto processEnvironment=QJsonDocument::fromJson(envFile.readAll()).object();
        QCOMPARE(QDir::cleanPath(processEnvironment.value("cacheDir").toString()),QDir::cleanPath(cacheRoot+"/discover-v1"));
        QCOMPARE(processEnvironment.value("lastfmKeyFile").toString(),keyFile);
        QCOMPARE(cacheTreeFileCount(cacheRoot),0);

        const QVariantList artItems{QVariantMap{{"id",item.value("id")},{"cover","https://last.fm/image.jpg"}}};
        QCOMPARE(provider.requestPayload("catalogue-item","resolveCatalogueArt","lastfm",{{"items",artItems}}),-1);
        QCOMPARE(provider.requestPayload("catalogue-art","resolveCatalogueArt","jiosaavn",{{"items",artItems}}),-1);
        QVariantList tooManyArtItems;for(int i=0;i<13;++i)tooManyArtItems.append(QVariantMap{});
        int replies=1;
        for(const auto &artSource:{QString("lastfm"),QString("kworb")}){
            QCOMPARE(provider.requestPayload("catalogue-art","resolveCatalogueArt",artSource,{{"items",tooManyArtItems}}),-1);
            QVERIFY(source.request("catalogue-art","resolveCatalogueArt",artSource,{{"items",artItems}})>0);
            ++replies;QTRY_COMPARE_WITH_TIMEOUT(done.size(),replies,10000);QVERIFY(done.last()[3].toString().isEmpty());
            QCOMPARE(done.last()[2].toMap().value("request").toMap().value("items").toList(),artItems);
            QCOMPARE(cacheTreeFileCount(cacheRoot),0);
        }

        const QVariantMap browseOptions{{"catalogueSource","lastfm"},{"kind","songs"},{"list","tag:rock"},
            {"cursor",QVariantMap{{"offset",0},{"token","next"}}}};
        for(const auto &catalogueSource:{QString("lastfm"),QString("jiosaavn"),QString("vinyl")}){
            auto options=browseOptions;options["catalogueSource"]=catalogueSource;
            for(int attempt=0;attempt<2;++attempt){
                QVERIFY(source.request("catalogue-songs","browseCatalogue","songs",options)>0);
                ++replies;QTRY_COMPARE_WITH_TIMEOUT(done.size(),replies,10000);
                QVERIFY(done.last()[3].toString().isEmpty());
                const auto browse=done.last()[2].toMap();
                QVERIFY(!browse.value("_cached").toBool());
                QCOMPARE(browse.value("request").toMap().value("list").toString(),QString("tag:rock"));
                QCOMPARE(browse.value("request").toMap().value("cursor").toMap(),browseOptions.value("cursor").toMap());
                QCOMPARE(cacheTreeFileCount(cacheRoot),0);
            }
        }

        QVERIFY(source.request("browse","album","discover-album-uuid")>0);
        ++replies;QTRY_COMPARE_WITH_TIMEOUT(done.size(),replies,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("browseId").toString(),QString("MPRE_discover_album"));
        QVERIFY(source.request("play","resolve","discover-track")>0);
        ++replies;QTRY_COMPARE_WITH_TIMEOUT(done.size(),replies,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("trackId").toString(),QString("discover-track"));
        QCOMPARE(done.last()[2].toMap().value("videoId").toString(),QString("abcdefghijk"));
    }
    void dockProviderRequestsStayIsolatedFromBrowse(){
        QTemporaryDir dir;QVERIFY(dir.isValid());
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},dir.filePath("cache"));
        QSignalSpy done(&provider,&VinylProvider::completed);

        const QVariantMap chartPayload{{"catalogueSource","vinyl"},{"list","chartWeek"},{"genre","all"},
            {"cursor",QVariantMap{}},{"pageSize",5.0}};
        const int browseId=provider.requestPayload("browse","catalogueSearch","slow",{});
        QVERIFY(browseId>0);
        const int chartId=provider.requestPayload("dock-songs","browseCatalogue","songs",chartPayload);
        QVERIFY(chartId>0);
        auto oversizedChart=chartPayload;oversizedChart["pageSize"]=6.0;
        QCOMPARE(provider.requestPayload("dock-songs","browseCatalogue","songs",oversizedChart),-1);
        auto alteredChart=chartPayload;alteredChart["list"]="popular";
        QCOMPARE(provider.requestPayload("dock-songs","browseCatalogue","songs",alteredChart),-1);
        QCOMPARE(provider.requestPayload("browse","browseCatalogue","songs",chartPayload),-1);
        QCOMPARE(provider.requestPayload("dock-songs","resolveCatalogueItem","song-1",{}),-1);

        provider.cancel("browse");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.last()[0].toString(),QString("dock-songs"));
        QCOMPARE(done.last()[1].toInt(),chartId);
        QVERIFY(done.last()[3].toString().isEmpty());

        const QVariantMap chartCard{{"id","song-1"},{"kind","songs"},{"catalogueCard",true},
            {"title","Track"},{"artist","Artist"}};
        const QVariantList artItems{chartCard};
        const int artId=provider.requestPayload("dock-song-art","resolveCatalogueArt","kworb",{{"items",artItems}});
        QVERIFY(artId>0);
        QCOMPARE(provider.requestPayload("dock-song-art","resolveCatalogueArt","lastfm",{{"items",artItems}}),-1);
        auto coveredCard=chartCard;coveredCard["cover"]="already-has-art";
        QCOMPARE(provider.requestPayload("dock-song-art","resolveCatalogueArt","kworb",{{"items",QVariantList{coveredCard}}}),-1);
        auto albumCard=chartCard;albumCard["kind"]="albums";
        QCOMPARE(provider.requestPayload("dock-song-art","resolveCatalogueArt","kworb",{{"items",QVariantList{albumCard}}}),-1);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QCOMPARE(done.last()[0].toString(),QString("dock-song-art"));
        QCOMPARE(done.last()[1].toInt(),artId);
        QVERIFY(done.last()[3].toString().isEmpty());

        const QVariantMap resolvePayload{{"item",chartCard}};
        QCOMPARE(provider.requestPayload("dock-song","resolveCatalogueItem","other-song",resolvePayload),-1);
        auto albumSelection=chartCard;albumSelection["kind"]="albums";
        QCOMPARE(provider.requestPayload("dock-song","resolveCatalogueItem","song-1",{{"item",albumSelection}}),-1);
        const int selectedId=provider.requestPayload("dock-song","resolveCatalogueItem","song-1",resolvePayload);
        QVERIFY(selectedId>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);
        QCOMPARE(done.last()[0].toString(),QString("dock-song"));
        QCOMPARE(done.last()[1].toInt(),selectedId);
        QVERIFY(done.last()[3].toString().isEmpty());
        const auto selected=done.last()[2].toMap();
        QCOMPARE(selected.value("matched").toBool(),true);
        QCOMPARE(selected.value("record").toMap().value("tracks").toList().size(),1);
    }
    void searchPagesRegisterExactSourcesAndPlaylistContinuation(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QVariantMap cursor{{"token","next"},{"offset",20}};
        QVERIFY(source.request("search-songs","cataloguePage","Nas",{{"kind","songs"},{"cursor",cursor}})>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.last()[2].toMap().value("request").toMap().value("cursor").toMap(),cursor);
        QCOMPARE(done.last()[2].toMap().value("offset").toInt(),20);
        QVERIFY(source.request("play","resolve","provider-recording")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QCOMPARE(done.last()[2].toMap().value("videoId").toString(),QString("abcdefghijk"));
        source.setAlbums({QVariantMap{{"id","public-playlist"},{"browseId","ytm:playlist:PLtest"},{"playlistId","PLtest"},{"type","Playlist"},{"origin","youtube-music"}}});
        QVERIFY(source.request("browse","album","public-playlist")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);
        QCOMPARE(done.last()[2].toMap().value("offset").toInt(),0);
        QVERIFY(source.request("playlist-page","playlistPage","PLtest",{{"cursor",QVariantMap{{"offset",1}}}})>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),4,10000);
        QVERIFY(source.request("play","resolve","later-recording")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),5,10000);
        QCOMPARE(done.last()[2].toMap().value("videoId").toString(),QString("lmnopqrstuv"));
        // Reopening the first page must preserve a retained complete source,
        // including the server's explicit count of omitted private/deleted rows.
        QVERIFY(source.request("browse","album","public-playlist")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),6,10000);
        const auto retained=done.last()[2].toMap();
        QCOMPARE(retained.value("tracks").toList().size(),2);
        QVERIFY(retained.value("complete").toBool());
        QCOMPARE(retained.value("totalTracks").toInt(),5);
        QCOMPARE(retained.value("omittedTracks").toInt(),3);
    }
    void discoveryRegistersExactTracksAndPublicPlaylistRoutes(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        QVERIFY(source.request("discover-trending","discover","trending",{{"refresh",true}})>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("records").toList().size(),1);
        QVERIFY(source.request("play","resolve","provider-recording")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QCOMPARE(done.last()[2].toMap().value("videoId").toString(),QString("abcdefghijk"));
        QCOMPARE(done.last()[2].toMap().value("trackId").toString(),QString("provider-recording"));
        QVERIFY(source.request("discover-charts","discover","charts",{{"refresh",true}})>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);
        QVERIFY(source.request("browse","album","public-playlist")>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),4,10000);
        QVERIFY(done.last()[3].toString().isEmpty());
        const auto playlist=done.last()[2].toMap();
        QCOMPARE(playlist.value("id").toString(),QString("public-playlist"));
        QCOMPARE(playlist.value("type").toString(),QString("Playlist"));
        QCOMPARE(playlist.value("browseId").toString(),QString("ytm:playlist:PLtest"));
        QCOMPARE(playlist.value("tracks").toList().size(),1);
    }
    void discoveryCacheIsFastRefreshableAndCancellable(){
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));QSignalSpy done(&provider,&VinylProvider::completed);
        QVERIFY(provider.requestPayload("discover-trending","discover","trending",{{"refresh",true}})>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        const auto python=qgetenv("COLOSSEUM_VINYL_PYTHON");
        qputenv("COLOSSEUM_VINYL_PYTHON","missing-discovery-runtime.exe");
        provider.request("discover-trending","discover","trending");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QVERIFY(done.last()[3].toString().isEmpty());
        QVERIFY(done.last()[2].toMap().value("_cached").toBool());
        QVERIFY(done.last()[2].toMap().value("_cacheError").toString().isEmpty());
        provider.requestPayload("discover-trending","discover","trending",{{"refresh",true}});
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);
        QVERIFY(done.last()[2].toMap().value("_cached").toBool());
        QVERIFY(!done.last()[2].toMap().value("_cacheError").toString().isEmpty());
        provider.request("discover-trending","discover","trending");provider.cancel("discover-trending");
        QTest::qWait(50);QCOMPARE(done.size(),3);
        qputenv("COLOSSEUM_VINYL_PYTHON",python);
    }
    void summariesPreserveQueuedReleaseContext(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        TorrentSourceFake torrent;source.setTorrentProvider(&torrent);
        const QVariantMap track{{"id","shared-song"},{"videoId","abcdefghijk"},{"title","Song"},{"artists",QStringList{"Artist"}},{"seconds",180}};
        source.setAlbums({QVariantMap{{"id","original"},{"browseId","MPRE_original"},{"title","Original"},{"year",1994},{"tracks",QVariantList{track}}}});
        source.setAlbums({QVariantMap{{"id","other"},{"browseId","MPRE_other"},{"title","Compilation"},{"year",2024},{"tracks",QVariantList{track}}}});
        source.setAlbums({QVariantMap{{"id","original"},{"browseId","MPRE_original"},{"title","Original"},{"tracks",QVariantList{}}}});
        QVERIFY(source.request("play","resolve","shared-song",{{"browseId","MPRE_original"},{"source","torrent"}})>0);
        QCOMPARE(torrent.last.value("album").toString(),QString("Original"));
        QCOMPARE(torrent.last.value("releaseYear").toInt(),1994);
        source.cancel("play");
        QVERIFY(source.request("play","resolve","shared-song",{{"browseId","MPRE_other"},{"source","torrent"}})>0);
        QCOMPARE(torrent.last.value("album").toString(),QString("Compilation"));
        source.cancel("play");
        auto listed=track;listed["id"]="listed-song";listed["albumName"]="Original";
        auto single=track;single["id"]="single-song";single["albumName"]="Song";
        source.setAlbums({QVariantMap{{"id","mix"},{"browseId","VL_mix"},{"title","My Mix"},{"type","Playlist"},{"year",2026},{"tracks",QVariantList{single,listed}}}});
        QVERIFY(source.request("play","resolve","listed-song",{{"source","torrent"}})>0);
        QCOMPARE(torrent.last.value("album").toString(),QString("Original"));
        QCOMPARE(torrent.last.value("trackNumber").toInt(),0);
        QCOMPARE(torrent.last.value("releaseYear").toInt(),0);
        source.cancel("play");
        QVERIFY(source.request("play","resolve","single-song",{{"source","torrent"}})>0);
        QVERIFY(torrent.last.value("album").toString().isEmpty());
        source.cancel("play");
    }
    void remotePlaybackDefaultsToYoutube_data(){
        QTest::addColumn<QVariantMap>("options");
        QTest::newRow("default")<<QVariantMap{};
        QTest::newRow("explicit-youtube")<<QVariantMap{{"source","youtube"}};
    }
    void remotePlaybackDefaultsToYoutube(){
        QFETCH(QVariantMap,options);
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        TorrentSourceFake torrent;source.setTorrentProvider(&torrent);
        const QVariantMap track{{"id","remote-song"},{"videoId","abcdefghijk"},{"title","Song"}};
        source.setAlbums({QVariantMap{{"id","remote-album"},{"origin","youtube-music"},{"tracks",QVariantList{track}}}});
        QSignalSpy done(&source,&VinylCatalogueSource::completed),helper(&provider,&VinylProvider::completed);
        const int request=source.request("play","resolve","remote-song",options);
        QVERIFY(request>0);QCOMPARE(torrent.serial,0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.first()[1].toInt(),request);
        QCOMPARE(done.first()[2].toMap().value("provider").toString(),QString("youtube"));
        QCOMPARE(done.first()[2].toMap().value("trackId").toString(),QString("remote-song"));
        QCOMPARE(helper.size(),1);QCOMPARE(helper.first()[0].toString(),QString("play"));
        QCOMPARE(torrent.serial,0);
    }
    void pairedDownloadsResolveOfflineByAlbumRecording(){
        QTemporaryDir dir;
        VaultIdentity identity(dir.filePath("identity.json"));
        VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128LL*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed), helper(&provider,&VinylProvider::completed);
        const QString video="musicVideo1", audio="audioTrack1", alternate="audioTrack2", id="paired-song";
        QVariantMap track{{"id",id},{"videoId",video},{"audioVideoId",audio},{"musicVideoId",video},{"title","Same title"}};
        source.registerRemoteAlbum({{"id","album-1"},{"browseId","MPRE_first"},
            {"origin","youtube-music"},{"tracks",QVariantList{track}}});
        track["audioVideoId"]=alternate;
        source.registerRemoteAlbum({{"id","album-2"},{"browseId","MPRE_second"},
            {"origin","youtube-music"},{"tracks",QVariantList{track}}});
        track["id"]="ytm:video:"+video;
        source.registerRemoteAlbum({{"id","video-album"},{"browseId","MPRE_video"},
            {"origin","youtube-music"},{"tracks",QVariantList{track}}});
        QStringList lookedUp;
        source.setDownloadedMusicResolver([&](const QString &recording) -> QVariantMap {
            lookedUp.append(recording);
            if(recording!=video&&recording!=audio&&recording!=alternate)return {};
            return {{"url",QUrl::fromLocalFile(dir.filePath(recording+".m4a")).toString()},
                {"videoId",recording},{"qualityLabel","Downloaded"}};
        });
        const auto prior=qgetenv("COLOSSEUM_VINYL_PYTHON");
        const auto restore=qScopeGuard([prior]{qputenv("COLOSSEUM_VINYL_PYTHON",prior);});
        qputenv("COLOSSEUM_VINYL_PYTHON","missing-offline-runtime.exe");
        const auto verifyLocal = [&](const QString &browseId,const QString &trackId,const QString &recording) {
            QVERIFY(source.request("play","resolve",trackId,{{"browseId",browseId}})>0);
            QTRY_VERIFY(!done.isEmpty());
            const auto reply=done.takeFirst();
            QVERIFY(reply[3].toString().isEmpty());
            const auto resource=reply[2].toMap();
            QCOMPARE(resource.value("trackId").toString(),trackId);
            QCOMPARE(resource.value("videoId").toString(),recording);
            QCOMPARE(resource.value("provider").toString(),QString("local"));
            QCOMPARE(QUrl(resource.value("url").toString()).toLocalFile(),dir.filePath(recording+".m4a"));
        };
        verifyLocal("MPRE_first",id,audio);
        verifyLocal("MPRE_second",id,alternate);
        verifyLocal("MPRE_video","ytm:video:"+video,video);
        QCOMPARE(lookedUp,(QStringList{audio,alternate,video}));
        QCOMPARE(helper.size(),0);
    }

    void playbackKeepsTheAlbumRecordingAndOfficialVideoSeparate(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        const QString id="paired-song",audio="audioTrack1",video="musicVideo1";
        const QVariantMap options{{"browseId","MPRE_paired"},{"source","youtube"}};
        const QVariantMap track{{"id",id},{"videoId",video},{"audioVideoId",audio},{"musicVideoId",video},
            {"title","Many Men"},{"seconds",257}};
        source.registerRemoteAlbum({{"id","paired-album"},{"browseId","MPRE_paired"},
            {"origin","youtube-music"},{"tracks",QVariantList{track}}});
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QList<QPair<QString,QString>> audioRoutes{{"play","resolve"},{"prepare-next","resolve"},
            {"video-stream","resolveFallback"}};
        for(const auto &route:audioRoutes){
            const int request=source.request(route.first,route.second,id,options);
            QVERIFY(request>0);QTRY_VERIFY_WITH_TIMEOUT(!done.isEmpty(),10000);
            const auto reply=done.takeFirst();
            QVERIFY2(reply[3].toString().isEmpty(),qPrintable(reply[3].toString()));
            QCOMPARE(reply[1].toInt(),request);
            QCOMPARE(reply[2].toMap().value("trackId").toString(),id);
            QCOMPARE(reply[2].toMap().value("videoId").toString(),audio);
        }
        for (const auto &recording : {audio, video}) {
            QVERIFY(source.request("download","resolve",id,{{"source","youtube"},{"downloadVideoId",recording}})>0);
            QTRY_VERIFY_WITH_TIMEOUT(!done.isEmpty(),10000);
            const auto reply=done.takeFirst();
            QVERIFY2(reply[3].toString().isEmpty(),qPrintable(reply[3].toString()));
            QCOMPARE(reply[2].toMap().value("trackId").toString(),id);
            QCOMPARE(reply[2].toMap().value("videoId").toString(),recording);
        }
        QVERIFY(source.request("video-match","relatedVideo",id,options)>0);
        QTRY_VERIFY_WITH_TIMEOUT(!done.isEmpty(),10000);
        const auto candidate=done.takeFirst()[2].toMap();
        QCOMPARE(candidate.value("sourceVideoId").toString(),video);
        QCOMPARE(candidate.value("videoId").toString(),video);
        QVERIFY(source.request("video-stream","resolveVideo",id,{{"videoId",candidate.value("videoId")}})>0);
        QTRY_VERIFY_WITH_TIMEOUT(!done.isEmpty(),10000);
        QCOMPARE(done.takeFirst()[2].toMap().value("videoId").toString(),video);

        auto unpaired=track;unpaired.remove("audioVideoId");unpaired.remove("musicVideoId");
        source.registerRemoteAlbum({{"id","unpaired-album"},{"browseId","MPRE_unpaired"},
            {"origin","youtube-music"},{"tracks",QVariantList{unpaired}}});
        QVERIFY(source.request("play","resolve",id,{{"browseId","MPRE_unpaired"}})>0);
        QTRY_VERIFY_WITH_TIMEOUT(!done.isEmpty(),10000);
        const auto fallback=done.takeFirst()[2].toMap();
        QCOMPARE(fallback.value("videoId").toString(),video);
        QCOMPARE(fallback.value("audioTrack").toMap().value("seconds").toInt(),257);
    }
    void invalidPlaybackSourceIsRejected_data(){
        QTest::addColumn<QVariant>("choice");
        QTest::newRow("unknown")<<QVariant("automatic");
        QTest::newRow("empty")<<QVariant("");
        QTest::newRow("wrong-case")<<QVariant("Torrent");
        QTest::newRow("number")<<QVariant(1);
        QTest::newRow("boolean")<<QVariant(true);
    }
    void invalidPlaybackSourceIsRejected(){
        QFETCH(QVariant,choice);
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        TorrentSourceFake torrent;source.setTorrentProvider(&torrent);
        QSignalSpy helper(&provider,&VinylProvider::completed);
        QVERIFY(source.request("play","resolve","unknown-track",{{"source",choice}})<0);
        QTest::qWait(40);QCOMPARE(torrent.serial,0);QCOMPARE(helper.size(),0);
    }
    void sourceChoiceCannotRerouteLocalFiles_data(){
        QTest::addColumn<QString>("choice");
        QTest::newRow("youtube")<<QString("youtube");
        QTest::newRow("torrent")<<QString("torrent");
    }
    void sourceChoiceCannotRerouteLocalFiles(){
        QFETCH(QString,choice);
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        const auto path=dir.filePath("song.wav");QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));file.write("RIFFtestfixture");file.close();
        const auto albums=local.importFiles({path}).value("albums").toList();QCOMPARE(albums.size(),1);
        const auto trackId=albums.first().toMap().value("tracks").toList().first().toMap().value("id").toString();
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        TorrentSourceFake torrent;source.setTorrentProvider(&torrent);source.setAlbums(albums);
        QSignalSpy done(&source,&VinylCatalogueSource::completed),helper(&provider,&VinylProvider::completed);
        const int request=source.request("play","resolve",trackId,{{"source",choice}});QVERIFY(request>0);
        QTRY_COMPARE(done.size(),1);QVERIFY2(done.first()[3].toString().isEmpty(),qPrintable(done.first()[3].toString()));
        QCOMPARE(done.first()[1].toInt(),request);
        QCOMPARE(done.first()[2].toMap().value("trackId").toString(),trackId);
        QCOMPARE(QUrl(done.first()[2].toMap().value("url").toString()).toLocalFile(),path);
        QCOMPARE(torrent.serial,0);QCOMPARE(helper.size(),0);
    }
    void explicitTorrentFailureFallsBackWithoutChangingTrack(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        TorrentSourceFake torrent;source.setTorrentProvider(&torrent);
        const QVariantMap track{{"id","remote-song"},{"videoId","abcdefghijk"},{"title","Song"},{"artists",QStringList{"Artist"}},{"seconds",180}};
        source.setAlbums({QVariantMap{{"id","remote-album"},{"browseId","MPRE_album"},{"origin","youtube-music"},{"title","Album"},{"artists",QStringList{"Artist"}},{"year","1994"},{"tracks",QVariantList{track}}}});
        QSignalSpy done(&source,&VinylCatalogueSource::completed),helper(&provider,&VinylProvider::completed);
        const auto first=source.request("play","resolve","remote-song",{{"source","torrent"}});
        QCOMPARE(torrent.serial,1);QCOMPARE(helper.size(),0);QCOMPARE(torrent.last.value("title").toString(),QString("Song"));
        QCOMPARE(torrent.last.value("releaseYear").toInt(),1994);
        emit torrent.completed(1,{{"provider","torrent"},{"url","http://127.0.0.1:9999/torrent/1"}},{});
        QTRY_COMPARE(done.size(),1);QCOMPARE(done.last()[1].toInt(),first);QCOMPARE(done.last()[2].toMap().value("trackId").toString(),QString("remote-song"));
        QCOMPARE(helper.size(),0);
        const auto second=source.request("play","resolve","remote-song",{{"source","torrent"}});
        emit torrent.completed(2,{},"No matching file");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);QCOMPARE(done.last()[1].toInt(),second);
        QCOMPARE(done.last()[2].toMap().value("provider").toString(),QString("youtube"));
        QCOMPARE(done.last()[2].toMap().value("fallbackReason").toString(),QString("No matching file"));
        QVERIFY(done.last()[3].toString().isEmpty());QCOMPARE(helper.size(),1);
        source.request("play","resolve","remote-song",{{"source","torrent"}});source.cancel("play");
        emit torrent.completed(3,{{"provider","torrent"},{"url","http://127.0.0.1/stale"}},{});
        QTest::qWait(40);QCOMPARE(done.size(),2);QVERIFY(torrent.cancellations>0);
        source.request("play","resolveFallback","remote-song");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);QCOMPARE(torrent.serial,3);
        QCOMPARE(done.last()[2].toMap().value("provider").toString(),QString("youtube"));
        source.request("play","resolve","remote-song",{{"source","torrent"}});
        emit local.profileLeaving();
        emit torrent.completed(4,{{"provider","torrent"},{"url","http://127.0.0.1/stale-profile"}},{});
        QTest::qWait(40);QCOMPARE(done.size(),3);
    }
    void cleanup(){qunsetenv("VINYL_TEST_IDENTITY_UNAVAILABLE");qunsetenv("VINYL_TEST_PHOTOS");
        qunsetenv("VINYL_TEST_ARTIST_REQUEST_LOG");qunsetenv("VINYL_TEST_ARTIST_CONTINUATIONS");
        qunsetenv("VINYL_TEST_ARTIST_CONTINUATION_DELAY");qunsetenv("VINYL_TEST_ARTIST_CHANNEL_MISMATCH");
        qunsetenv("VINYL_TEST_ARTIST_RELEASE_MISMATCH");qunsetenv("VINYL_TEST_ARTWORK_MALFORMED");
        qunsetenv("VINYL_TEST_HOME_FAIL");qunsetenv("VINYL_TEST_HOME_SEED_MISMATCH");
        qunsetenv("VINYL_TEST_HOME_WRONG_SHAPE");qunsetenv("VINYL_TEST_HOME_OVERSIZE");
        qunsetenv("VINYL_TEST_HOME_SLOW");qunsetenv("VINYL_TEST_HOME_UNAVAILABLE");
        qunsetenv("VINYL_TEST_HOME_EMPTY");qunsetenv("VINYL_TEST_HOME_RATE");qunsetenv("VINYL_TEST_HOME_COUNTER");}
    void initTestCase(){QStandardPaths::setTestModeEnabled(true);QCoreApplication::setApplicationName("VinylCatalogueContract-"+QUuid::createUuid().toString());}
    void independentChannelsAndPayload(){
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));QSignalSpy done(&provider,&VinylProvider::completed);
        QVERIFY(provider.request("browse","invalid","x")<0);
        const int a=provider.request("browse","catalogueSearch","Artist");
        const int b=provider.requestPayload("artist-albums","artistReleases","UCedvOgsKFzcK3hA5taf3KoQ",{{"kind","albums"}});
        QVERIFY(a>0&&b>a);QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QSet<QString> lanes;for(const auto &row:done){lanes.insert(row[0].toString());QVERIFY(row[3].toString().isEmpty());}
        QCOMPARE(lanes,QSet<QString>({"browse","artist-albums"}));
    }
    void cancellationAndBounds(){
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));QSignalSpy done(&provider,&VinylProvider::completed);
        provider.request("browse","catalogueSearch","slow");provider.cancel("browse");QTest::qWait(1200);QCOMPARE(done.size(),0);
        provider.request("browse","catalogueSearch","oversize");QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(!done.first()[3].toString().isEmpty());
    }
    void catalogueMetadataUsesFreshCache_data(){
        QTest::addColumn<QString>("operation");
        for(const auto &operation:{"cataloguePage","catalogueSearch","artist","artistReleases","album","artistVideos"})
            QTest::newRow(operation)<<QString(operation);
    }
    void catalogueMetadataUsesFreshCache(){
        QFETCH(QString,operation);
        QTemporaryDir dir;const auto root=dir.filePath("cache"),counter=dir.filePath("launches.txt");
        qputenv("VINYL_TEST_HOME_COUNTER",counter.toUtf8());
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},root);
        QSignalSpy done(&provider,&VinylProvider::completed);
        const QString value="cache-request";const QVariantMap payload{{"kind","albums"}};
        QVERIFY(provider.requestPayload("browse",operation,value,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(homeLaunchCount(counter),1);QVERIFY(!done.last()[2].toMap().isEmpty());
        const auto original=done.last()[2].toMap();
        QVERIFY(provider.requestPayload("browse",operation,value,payload)>0);
        QCOMPARE(done.size(),1); // Cached completion must remain asynchronous.
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QCOMPARE(homeLaunchCount(counter),1);auto cached=done.last()[2].toMap();
        QVERIFY(cached.take("_cached").toBool());QCOMPARE(cached,original);
        auto refreshed=payload;refreshed["refresh"]=true;
        QVERIFY(provider.requestPayload("browse",operation,value,refreshed)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(homeLaunchCount(counter),2);QVERIFY(!done.last()[2].toMap().value("_cached").toBool());
        const auto files=QDir(root).entryList({"*.json"},QDir::Files);QCOMPARE(files.size(),1);
        QFile entry(root+"/"+files.first());QVERIFY(entry.open(QIODevice::ReadWrite));
        QVERIFY(entry.setFileTime(QDateTime::currentDateTime().addSecs(-901),QFileDevice::FileModificationTime));entry.close();
        QVERIFY(provider.requestPayload("browse",operation,value,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),4,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(homeLaunchCount(counter),3);QVERIFY(!done.last()[2].toMap().value("_cached").toBool());
    }
    void catalogueCacheSeparatesKindsAndCursors(){
        QTemporaryDir dir;const auto counter=dir.filePath("launches.txt");qputenv("VINYL_TEST_HOME_COUNTER",counter.toUtf8());
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));
        QSignalSpy done(&provider,&VinylProvider::completed);
        const QVariantList pages{QVariantMap{{"kind","songs"}},
            QVariantMap{{"kind","songs"},{"cursor",QVariantMap{{"offset",20},{"token","next"}}}},
            QVariantMap{{"kind","artists"}}};
        int responses=0,launches=0;
        for(const auto &page:pages){
            const auto payload=page.toMap();
            QVERIFY(provider.requestPayload("browse","cataloguePage","same-query",payload)>0);
            ++responses;QTRY_COMPARE_WITH_TIMEOUT(done.size(),responses,10000);QVERIFY(done.last()[3].toString().isEmpty());
            QCOMPARE(homeLaunchCount(counter),++launches);
            QCOMPARE(done.last()[2].toMap().value("kind").toString(),payload.value("kind").toString());
            QCOMPARE(done.last()[2].toMap().value("offset").toInt(),payload.value("cursor").toMap().value("offset",0).toInt());
            QVERIFY(provider.requestPayload("browse","cataloguePage","same-query",payload)>0);
            ++responses;QTRY_COMPARE_WITH_TIMEOUT(done.size(),responses,10000);
            QCOMPARE(homeLaunchCount(counter),launches);QVERIFY(done.last()[2].toMap().value("_cached").toBool());
        }
    }
    void signedStreamResolutionsAndGenericSearchNeverUseFreshCache(){
        QTemporaryDir dir;const auto root=dir.filePath("cache"),counter=dir.filePath("launches.txt");
        qputenv("VINYL_TEST_HOME_COUNTER",counter.toUtf8());
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},root);
        QSignalSpy done(&provider,&VinylProvider::completed);int responses=0;
        for(const auto &operation:{"resolve","resolveVideo"})for(int attempt=0;attempt<2;++attempt){
            QVERIFY(provider.request("play",operation,"abcdefghijk")>0);
            ++responses;QTRY_COMPARE_WITH_TIMEOUT(done.size(),responses,10000);QVERIFY(done.last()[3].toString().isEmpty());
            if(QString(operation)=="resolve")QVERIFY(done.last()[2].toMap().value("url").toString().contains("TRANSIENT_ONLY"));
            QCOMPARE(homeLaunchCount(counter),responses);QCOMPARE(cacheTreeFileCount(root),0);
        }
        for(int attempt=0;attempt<2;++attempt){
            QVERIFY(provider.request("browse","search","same-query")>0);
            ++responses;QTRY_COMPARE_WITH_TIMEOUT(done.size(),responses,10000);QVERIFY(done.last()[3].toString().isEmpty());
            QCOMPARE(homeLaunchCount(counter),responses);QVERIFY(!done.last()[2].toMap().value("_cached").toBool());
        }
    }
    void cachedMetadataSurvivesUnavailableRuntimeButStreamsDoNot(){
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));QSignalSpy done(&provider,&VinylProvider::completed);
        const auto python=qgetenv("COLOSSEUM_VINYL_PYTHON");QVERIFY(!python.isEmpty());
        provider.request("browse","catalogueSearch","cache-contract");QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QVERIFY(done.first()[3].toString().isEmpty());
        provider.request("play","resolve","abcdefghijk");QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QVERIFY(done.last()[3].toString().isEmpty());QVERIFY(done.last()[2].toMap().value("url").toString().contains("TRANSIENT_ONLY"));
        qputenv("COLOSSEUM_VINYL_PYTHON","missing-runtime-for-contract.exe");
        provider.request("browse","catalogueSearch","cache-contract");QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);
        QVERIFY(done.last()[3].toString().isEmpty());QVERIFY(done.last()[2].toMap().value("_cached").toBool());
        provider.request("play","resolve","abcdefghijk");QTRY_COMPARE_WITH_TIMEOUT(done.size(),4,10000);
        QVERIFY(!done.last()[3].toString().isEmpty());QVERIFY(done.last()[2].toMap().isEmpty());
        qputenv("COLOSSEUM_VINYL_PYTHON",python);
    }
    void facadeReceivesMissingRuntimeCompletionAfterRequestReturns(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const auto python=qgetenv("COLOSSEUM_VINYL_PYTHON");qputenv("COLOSSEUM_VINYL_PYTHON","missing-runtime-for-facade.exe");
        const int id=source.request("browse","catalogueSearch","missing-facade-runtime");
        qputenv("COLOSSEUM_VINYL_PYTHON",python);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,2000);QCOMPARE(done.first()[1].toInt(),id);QVERIFY(!done.first()[3].toString().isEmpty());
    }
    void freshArtistCacheDoesNotClaimOfflineButStaleFallbackDoes(){
        QTemporaryDir dir;const auto root=dir.filePath("cache");
        VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},root);
        VinylCatalogueSource source(&local,&provider,nullptr);
        const QVariantMap intent{{"id","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"},{"name","Artist"}};
        QSignalSpy overview(&source,&VinylCatalogueSource::completed);
        const QString channel=QStringLiteral("UCedvOgsKFzcK3hA5taf3KoQ");
        QCOMPARE(source.request("named-collections","artist",channel),-1);
        QCOMPARE(source.request("named-collections","artist","Artist",{{"overview",true}}),-1);
        const int request=source.request("named-collections","artist",channel,{{"overview",true},{"refresh",true}});
        QVERIFY(request>=0);
        QTRY_COMPARE_WITH_TIMEOUT(overview.size(),1,15000);
        const auto reply=overview.takeFirst();
        QCOMPARE(reply.at(0).toString(),QStringLiteral("named-collections"));
        QCOMPARE(reply.at(1).toInt(),request);
        QVERIFY2(reply.at(3).toString().isEmpty(),qPrintable(reply.at(3).toString()));
        QCOMPARE(reply.at(2).toMap().value("requestedChannelId").toString(),channel);
        source.openArtist(intent);
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QVERIFY(source.artistError().isEmpty());
        QVERIFY(source.artist().value("_cached").toBool());
        QVERIFY(!source.cached());QCOMPARE(source.artistAlbums().size(),1);
        source.openArtist(intent);
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QVERIFY(source.artistError().isEmpty());
        QVERIFY(source.artist().value("_cached").toBool());
        QVERIFY(!source.cached()); // A fresh local cache hit is not evidence of offline fallback.
        QStringList artistCacheFiles;
        for(const auto &name:QDir(root).entryList({"*.json"},QDir::Files)){
            QFile file(root+"/"+name);QVERIFY(file.open(QIODevice::ReadOnly));
            const auto cached=QJsonDocument::fromJson(file.readAll()).object();
            if(cached.value("requestedChannelId")=="UCedvOgsKFzcK3hA5taf3KoQ"&&cached.value("albumShelf").isObject())
                artistCacheFiles.append(file.fileName());
        }
        QCOMPARE(artistCacheFiles.size(),1);
        QFile artistCache(artistCacheFiles.first());QVERIFY(artistCache.open(QIODevice::ReadWrite));
        QVERIFY(artistCache.setFileTime(QDateTime::currentDateTime().addSecs(-901),QFileDevice::FileModificationTime));
        artistCache.close();
        const auto python=qgetenv("COLOSSEUM_VINYL_PYTHON");
        const auto restoreRuntime=qScopeGuard([python]{qputenv("COLOSSEUM_VINYL_PYTHON",python);});
        qputenv("COLOSSEUM_VINYL_PYTHON","missing-artist-cache-runtime.exe");
        source.openArtist(intent);
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QVERIFY(source.artistError().isEmpty());
        QVERIFY(source.artist().value("_cached").toBool());QVERIFY(source.artist().value("_stale").toBool());
        QVERIFY(source.cached());QCOMPARE(source.artistAlbums().size(),1);
    }
    // An artist page opened by name only (the Now Playing credit) must land on the right catalogue
    // artist without ever asking the listener to choose and without any error sentence.
    void artistOpenedByNameTakesTheBestCatalogueMatch_data(){
        QTest::addColumn<QString>("name");QTest::addColumn<bool>("opens");
        QTest::newRow("ampersand credit vs 'and' title")<<QStringLiteral("Nick Cave & The Bad Seeds")<<true;
        QTest::newRow("duplicate same-name results, top ranked wins")<<QStringLiteral("Duplicate Name")<<true;
        QTest::newRow("exact normalised match beats a better-ranked inexact one")<<QStringLiteral("Beyonce")<<true;
        QTest::newRow("no exact match, close top result")<<QStringLiteral("Nick Cave Bad Seeds")<<true;
        QTest::newRow("nothing plausible keeps the empty page")<<QStringLiteral("Entirely Unrelated Name")<<false;
    }
    void artistOpenedByNameTakesTheBestCatalogueMatch(){
        QFETCH(QString,name);QFETCH(bool,opens);
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));VinylCatalogueSource source(&local,&provider,nullptr);
        source.openArtist({{"name",name}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);
        QVERIFY2(source.artistError().isEmpty(),qPrintable(source.artistError()));   // never a sentence
        if(opens){
            QCOMPARE(source.artist().value("channelId").toString(),QStringLiteral("UCedvOgsKFzcK3hA5taf3KoQ"));
            QCOMPARE(source.artistAlbums().size(),1);
        }else{
            QVERIFY(source.artist().value("channelId").toString().isEmpty());
            QVERIFY(source.artistAlbums().isEmpty());
        }
    }
    void canonicalBridgeUsesCollectionAndProviderPlaybackIds(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        CollectionStore collection(dir.filePath("collection.ini"));VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));
        VinylCatalogueSource source(&local,&provider,&collection);
        source.openArtist({{"id","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"},{"name","Artist"}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QVERIFY2(source.artistError().isEmpty(),qPrintable(source.artistError()));
        QCOMPARE(source.artistAlbums().size(),1);QCOMPARE(source.artistSingles().size(),1);
        auto *bridge=qobject_cast<vinyl::artist::ArtistServiceBridge *>(source.canonicalArtistService());QVERIFY(bridge);
        QTRY_COMPARE(bridge->artistState(),vinyl::artist::State::Ready);QTRY_COMPARE(bridge->discography().size(),1);
        QVERIFY(bridge->toggleSavedArtist());QVERIFY(collection.has("Vinyl","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"));
        const auto savedArtist=collection.items("Vinyl").first().toMap();
        QCOMPARE(savedArtist.value("payload").toMap().value("externalIds").toMap().value("musicbrainz").toString(),bridge->artistMbid());
        QVERIFY(!bridge->selectRelease(bridge->artistMbid(),"22222222-2222-4222-8222-222222222222","33333333-3333-4333-8333-333333333333"));
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const int album=source.request("browse","album","provider-release");QVERIFY(album>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        const int play=source.request("play","resolve","provider-recording");QVERIFY(play>album);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);QCOMPARE(done.last()[2].toMap().value("trackId").toString(),QString("provider-recording"));
        source.leaveArtist();QCOMPARE(bridge->artistState(),vinyl::artist::State::Idle);
        source.openArtist({{"id","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"},{"name","Artist"}});
        emit local.profileLeaving();QTest::qWait(500);
        QVERIFY(!source.artistBusy());QVERIFY(source.artist().isEmpty());QVERIFY(source.artistAlbums().isEmpty());QVERIFY(!bridge->active());
    }
    void primaryCatalogueSurvivesOptionalMusicBrainzFailure(){
        qputenv("VINYL_TEST_IDENTITY_UNAVAILABLE","1");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        source.openArtist({{"id","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"},{"name","No MB mapping"}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QCOMPARE(source.artistAlbums().size(),1);QCOMPARE(source.artistSingles().size(),1);
        QVERIFY(source.artistIdentity().value("unavailable").toBool());QVERIFY(source.artistError().isEmpty());
        QVERIFY(!qobject_cast<vinyl::artist::ArtistServiceBridge *>(source.canonicalArtistService())->active());
        QSignalSpy done(&source,&VinylCatalogueSource::completed);source.request("browse","album","provider-release");
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        QCOMPARE(done.first()[2].toMap().value("tracks").toList().size(),1);
    }
    void artistOverviewPublishesPreviewThenFollowsExactContinuations(){
        qputenv("VINYL_TEST_ARTIST_CONTINUATIONS","1");qputenv("VINYL_TEST_ARTIST_CONTINUATION_DELAY","1");
        QTemporaryDir dir;const auto log=dir.path();qputenv("VINYL_TEST_ARTIST_REQUEST_LOG",log.toUtf8());
        VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ",cover="https://lh3.googleusercontent.com/seed-cover";
        source.openArtist({{"id","ytm:artist:"+channel},{"name","Artist"},{"cover",cover}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistCatalogueBusy(),10000);
        QVERIFY(source.artistBusy()); // The overview is visible while continuation requests are still running.
        QCOMPARE(source.artistAlbums().size(),1);QCOMPARE(source.artistSingles().size(),1);
        QCOMPARE(source.artistMedia().value("items").toList().size(),1);
        QCOMPARE(source.artist().value("channelId").toString(),channel);
        QCOMPARE(source.artist().value("id").toString(),"ytm:artist:"+channel);
        QCOMPARE(source.artist().value("cover").toString(),cover);
        const auto songs=source.artist().value("songs").toList();QCOMPARE(songs.size(),1);
        const auto record=songs.first().toMap().value("record").toMap();
        QCOMPARE(record.value("id").toString(),"ytm:track:abcdefghijk");
        QCOMPARE(record.value("tracks").toList().first().toMap().value("id").toString(),"artist-recording");
        const int play=source.request("play","resolve","artist-recording");QVERIFY(play>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QCOMPARE(done.first()[1].toInt(),play);
        QVERIFY(done.first()[3].toString().isEmpty());QCOMPARE(done.first()[2].toMap().value("videoId").toString(),"abcdefghijk");
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QVERIFY(source.artistError().isEmpty());
        QCOMPARE(source.artistAlbums().size(),2);QCOMPARE(source.artistSingles().size(),2);
        QCOMPARE(source.artistMedia().value("items").toList().size(),2);

        int overviewCount=0,albumContinuations=0,singleContinuations=0,videoContinuations=0;
        for(const auto &request:artistRequestLog(log)){
            const auto operation=request.value("operation").toString();
            if(operation=="artist"){
                ++overviewCount;QVERIFY(request.value("overview").toBool());QCOMPARE(request.value("value").toString(),channel);
            }else if(operation=="artistReleases"){
                QCOMPARE(request.value("channelId").toString(),channel);const auto continuation=request.value("continuation").toMap();
                if(request.value("kind").toString()=="albums"){
                    ++albumContinuations;QCOMPARE(continuation.value("browseId").toString(),"MPRE_albums_next");QCOMPARE(continuation.value("params").toString(),"CgQ=");
                }else{
                    QCOMPARE(request.value("kind").toString(),"singles");++singleContinuations;
                    QCOMPARE(continuation.value("browseId").toString(),"MPSP_singles_next");QCOMPARE(continuation.value("params").toString(),"CgU=");
                }
            }else if(operation=="artistVideos"){
                ++videoContinuations;QCOMPARE(request.value("channelId").toString(),channel);
                QCOMPARE(request.value("continuation").toMap().value("browseId").toString(),"VLartistvideos");
                QVERIFY(!request.contains("kind"));
            }
        }
        QCOMPARE(overviewCount,1);QCOMPARE(albumContinuations,1);QCOMPARE(singleContinuations,1);QCOMPARE(videoContinuations,1);
    }
    void artistOverviewAndContinuationRejectChannelMismatchWithoutDroppingPreview(){
        qputenv("VINYL_TEST_ARTIST_CONTINUATIONS","1");qputenv("VINYL_TEST_ARTIST_RELEASE_MISMATCH","1");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        source.openArtist({{"id","ytm:artist:"+channel},{"name","Artist"}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);
        QVERIFY(!source.artistError().isEmpty());QCOMPARE(source.artistAlbums().size(),1);
        QCOMPARE(source.artistSingles().size(),2);QCOMPARE(source.artist().value("channelId").toString(),channel);
        QCOMPARE(source.artist().value("id").toString(),"ytm:artist:"+channel);

        qputenv("VINYL_TEST_ARTIST_CHANNEL_MISMATCH","1");
        QTemporaryDir mismatchDir;VaultIdentity mismatchIdentity(mismatchDir.filePath("identity.json"));
        VinylLocalSource mismatchLocal(&mismatchIdentity);
        VinylProvider mismatchProvider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},mismatchDir.filePath("cache"));
        VinylCatalogueSource mismatchSource(&mismatchLocal,&mismatchProvider,nullptr);
        mismatchSource.openArtist({{"id","ytm:artist:"+channel},{"name","Artist"}});
        QTRY_VERIFY_WITH_TIMEOUT(!mismatchSource.artistBusy(),15000);
        QVERIFY(!mismatchSource.artistError().isEmpty());QVERIFY(mismatchSource.artistAlbums().isEmpty());
        QCOMPARE(mismatchSource.artist().value("channelId").toString(),channel);
        QCOMPARE(mismatchSource.artist().value("id").toString(),"ytm:artist:"+channel);
    }
    void malformedOptionalArtworkDoesNotBreakArtistCatalogue(){
        qputenv("VINYL_TEST_ARTWORK_MALFORMED","1");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));
        ArtworkNam nam;VinylCatalogueSource source(&local,&provider,nullptr);source.setArtworkNetworkManager(&nam);
        source.openArtist({{"id","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"},{"name","Artist"}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);QVERIFY(source.artistError().isEmpty());
        QCOMPARE(source.artistAlbums().size(),1);QVERIFY(!source.artistIdentity().value("unavailable").toBool());
        QVERIFY(source.artistArtwork().isEmpty());
    }
    void homeArtistCandidatesForwardAndNormalizeProviderIdentity(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const int id=source.request("home-seed-0","artistCandidates",channel,{{"seed",seed}});
        QVERIFY(id>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.first()[0].toString(),QString("home-seed-0"));QCOMPARE(done.first()[1].toInt(),id);
        QVERIFY(done.first()[3].toString().isEmpty());
        const auto response=done.first()[2].toMap();
        QCOMPARE(response.value("version").toInt(),1);QCOMPARE(response.value("seed").toMap(),seed);
        QVERIFY(!response.value("complete").toBool());QCOMPARE(response.value("status").toString(),QString("ready"));
        QVERIFY(QDateTime::fromString(response.value("fetchedAt").toString(),Qt::ISODateWithMs).isValid());
        QCOMPARE(response.value("provenance").toMap().value("source").toString(),QString("youtube-music"));
        QCOMPARE(response.value("provenance").toMap().value("generator").toString(),QString("artist-catalogue"));
        const auto items=response.value("items").toList();QCOMPARE(items.size(),1);
        const auto item=items.first().toMap();
        QCOMPARE(item.value("provider").toString(),QString("youtube-music"));
        QCOMPARE(item.value("providerId").toString(),QString("MPRE_test"));
        QCOMPARE(item.value("kind").toString(),QString("album"));
        QCOMPARE(item.value("id").toString(),QString("ytm:album:MPRE_test"));
        QCOMPARE(item.value("relation").toString(),QString("own-release"));
        QCOMPARE(item.value("artistRefs").toList().first().toMap(),seed);
        const auto ref=item.value("ref").toMap();
        QCOMPARE(ref.value("identity").toString(),QString("provider"));
        QCOMPARE(ref.value("kind").toString(),QString("release"));
        QCOMPARE(ref.value("providerId").toString(),QString("youtube-music"));
        QCOMPARE(ref.value("itemId").toString(),QString("MPRE_test"));
        const auto expectedKey=QString::fromUtf8(QJsonDocument(QJsonArray{"provider","release","youtube-music","MPRE_test"}).toJson(QJsonDocument::Compact));
        QCOMPARE(item.value("key").toString(),expectedKey);
        const auto destination=item.value("destination").toMap();
        QCOMPARE(destination.value("id").toString(),QString("ytm:album:MPRE_test"));
        QCOMPARE(destination.value("kind").toString(),QString("album"));
        QVERIFY(!destination.value("playable").toBool());
        const auto artists=item.value("artists").toList();QCOMPARE(artists.size(),1);
        QCOMPARE(artists.first().toMap().value("ref").toMap().value("providerId").toString(),QString("youtube-music"));
        QCOMPARE(artists.first().toMap().value("ref").toMap().value("itemId").toString(),channel);
        QVERIFY(source.request("browse","album",destination.value("id").toString())>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("browseId").toString(),QString("MPRE_test"));
    }
    void homeListeningMetadataLanesAreAllowlistedAndIsolated(){
        QTemporaryDir dir;QVERIFY(dir.isValid());
        VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));
        VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};

        const int browseId=source.request("browse","catalogueSearch","slow");
        const int queueId=source.request("queue","album","queue-release");
        const int albumId=source.request("home-listening-0","album","MPRE_test");
        const int candidateId=source.request("home-listening-1","artistCandidates",channel,{{"seed",seed}});
        QVERIFY(browseId>0);QVERIFY(queueId>0);QVERIFY(albumId>0);QVERIFY(candidateId>0);

        QHash<QString,int> expectedIds{{"browse",browseId},{"queue",queueId},
            {"home-listening-0",albumId},{"home-listening-1",candidateId}};
        QHash<QString,QVariantMap> responses;
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),expectedIds.size(),10000);
        for(const auto &completion:done){
            const auto lane=completion[0].toString();
            QVERIFY(expectedIds.contains(lane));
            QCOMPARE(completion[1].toInt(),expectedIds.value(lane));
            QVERIFY2(completion[3].toString().isEmpty(),qPrintable(completion[3].toString()));
            responses.insert(lane,completion[2].toMap());
        }
        QCOMPARE(responses.size(),expectedIds.size());

        const auto homeAlbum=responses.value("home-listening-0");
        QCOMPARE(homeAlbum.value("id").toString(),QString("provider-release"));
        QCOMPARE(homeAlbum.value("browseId").toString(),QString("MPRE_test"));
        QCOMPARE(homeAlbum.value("tracks").toList().size(),1);

        const auto candidateResponse=responses.value("home-listening-1");
        QCOMPARE(candidateResponse.value("seed").toMap(),seed);
        const auto items=candidateResponse.value("items").toList();QCOMPARE(items.size(),1);
        const auto item=items.first().toMap();
        QCOMPARE(item.value("kind").toString(),QString("album"));
        QCOMPARE(item.value("ref").toMap().value("kind").toString(),QString("release"));
        QCOMPARE(item.value("ref").toMap().value("itemId").toString(),QString("MPRE_test"));
        QCOMPARE(item.value("destination").toMap().value("id").toString(),QString("ytm:album:MPRE_test"));
        QVERIFY(!item.value("destination").toMap().value("playable").toBool());

        const auto browse=responses.value("browse");
        QCOMPARE(browse.value("request").toMap().value("operation").toString(),QString("catalogueSearch"));
        const auto queue=responses.value("queue");
        QCOMPARE(queue.value("browseId").toString(),QString("queue-release"));
        QCOMPARE(queue.value("tracks").toList().size(),1);

        const int lane0CandidateId=source.request("home-listening-0","artistCandidates",channel,{{"seed",seed}});
        QVERIFY(lane0CandidateId>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),5,10000);
        QCOMPARE(done.last()[0].toString(),QString("home-listening-0"));
        QCOMPARE(done.last()[1].toInt(),lane0CandidateId);QVERIFY(done.last()[3].toString().isEmpty());
        const auto lane0Items=done.last()[2].toMap().value("items").toList();QCOMPARE(lane0Items.size(),1);
        QCOMPARE(lane0Items.first().toMap().value("destination").toMap().value("id").toString(),QString("ytm:album:MPRE_test"));

        const int lane1AlbumId=source.request("home-listening-1","album","MPRE_test");
        QVERIFY(lane1AlbumId>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),6,10000);
        QCOMPARE(done.last()[0].toString(),QString("home-listening-1"));
        QCOMPARE(done.last()[1].toInt(),lane1AlbumId);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("browseId").toString(),QString("MPRE_test"));

        QVERIFY(source.request("home-listening-2","album","MPRE_test")<0);
        QVERIFY(source.request("home-listening-0","resolve","provider-recording")<0);
        QVERIFY(source.request("home-listening-1","resolve","provider-recording")<0);
        QTest::qWait(50);
        QCOMPARE(done.size(),expectedIds.size()+2);
    }
    void matchedRecordingIsRequestBoundAndUsesExistingResolver(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QVariantMap artist{{"provider","youtube-music"},{"providerId","UCedvOgsKFzcK3hA5taf3KoQ"},{"kind","artist"},{"name","Artist"}};
        const QVariantMap recording{{"title","Track"},{"seconds",180},{"version","studio"},{"artistRefs",QVariantList{artist}}};
        const QVariantMap options{{"recording",recording},{"seed",QVariantMap()}};
        QVERIFY(source.request("home-seed-0","recordingMatch","Track",options)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        const auto response=done.first()[2].toMap();const auto destination=response.value("items").toList().first().toMap().value("destination").toMap();
        QVERIFY(destination.value("playable").toBool());
        QVERIFY(source.request("play","resolve",destination.value("id").toString())>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(done.last()[2].toMap().value("videoId").toString(),QString("abcdefghijk"));
        for(const auto &field:{"title","seconds","artistRefs","version"}){
            auto bad=recording;
            if(QString(field)=="title")bad[field]="Different";
            else if(QString(field)=="seconds")bad[field]=120;
            else if(QString(field)=="version")bad[field]="radio edit";
            else bad[field]=QVariantList{QVariantMap{{"provider","youtube-music"},{"kind","artist"},{"providerId","UCPoQYATXIYvN5WB0c4f6jfQ"}}};
            auto badOptions=options;badOptions["recording"]=bad;QVariantMap result;
            QVERIFY2(!VinylProvider::normalizeHome("recordingMatch","Track",badOptions,response,&result),field);
        }
        auto badResponse=response;auto badItem=response.value("items").toList().first().toMap();badItem["version"]="cover";
        badResponse["items"]=QVariantList{badItem};QVariantMap result;
        QVERIFY(!VinylProvider::normalizeHome("recordingMatch","Track",options,badResponse,&result));
        auto malformedArtist=artist;malformedArtist["providerId"]="bad";
        auto malformedRecording=recording;malformedRecording["artistRefs"]=QVariantList{malformedArtist};
        auto malformedOptions=options;malformedOptions["recording"]=malformedRecording;
        badItem=response.value("items").toList().first().toMap();badItem["artistRefs"]=QVariantList{malformedArtist};
        badResponse=response;badResponse["items"]=QVariantList{badItem};
        QVERIFY(!VinylProvider::normalizeHome("recordingMatch","Track",malformedOptions,badResponse,&result));
        TorrentSourceFake torrent;source.setTorrentProvider(&torrent);done.clear();
        QVERIFY(source.request("play","resolve",destination.value("id").toString(),{{"source","torrent"}})>0);
        QCOMPARE(torrent.last.value("artist").toString(),QString("Artist"));
        QCOMPARE(torrent.last.value("title").toString(),QString("Track"));
        source.cancel("play");
    }
    void canonicalPopulationEvidenceHasNoInventedPlayableDestination(){
        const QString mbid="cfbc0924-0035-4d6c-8197-f024653af823";
        const QVariantMap seed{{"identity","canonical"},{"kind","artist"},{"mbid",mbid}};
        const QVariantMap recording{{"identity","canonical"},{"kind","recording"},{"mbid","f4fe1d03-6170-40fd-b86a-68e8d7599afd"}};
        QVariantMap data{{"version",1},{"seed",seed},{"complete",true},{"status","ready"},{"provenance",QVariantMap{{"source","listenbrainz"}}},
            {"fetchedAt",QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs)},
            {"items",QVariantList{QVariantMap{{"ref",recording},{"artistMbid",mbid},{"destination",QVariantMap{{"playable",true}}},{"available",true}}}}};
        QVariantMap normalized;QVERIFY(VinylProvider::normalizeHome("populationCandidates",mbid,{{"seed",seed}},data,&normalized));
        const auto item=normalized.value("items").toList().first().toMap();QVERIFY(!item.value("available").toBool());
        QVERIFY(item.value("destination").toMap().isEmpty());QVERIFY(!item.value("key").toString().isEmpty());
        QVERIFY(!VinylProvider::normalizeHome("populationCandidates","different",{{"seed",seed}},data,&normalized));
    }
    void liveSelectedArtistCandidates(){
        const auto helper=qEnvironmentVariable("VINYL_LIVE_CANDIDATE_HELPER");
        if(helper.isEmpty())QSKIP("Opt-in live provider qualification only.");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(helper,nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QStringList channels{"UCPoQYATXIYvN5WB0c4f6jfQ","UCwzzSiogpjsYBMoyVcwDXwQ","UCl4iPtukwe7m0kIxUMskkgA"};
        for(const auto &channel:channels){
            const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"}};
            done.clear();QElapsedTimer timer;timer.start();
            QVERIFY(source.request("home-seed-0","artistCandidates",channel,{{"seed",seed}})>0);
            QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,9500);
            QVERIFY2(done.first()[3].toString().isEmpty(),qPrintable(done.first()[3].toString()));
            const auto data=done.first()[2].toMap();
            QCOMPARE(data.value("status").toString(),QString("ready"));QCOMPARE(data.value("seed").toMap(),seed);
            const auto items=data.value("items").toList();QVERIFY(!items.isEmpty());QVERIFY(items.size()<=60);
            int own=0;QString album;
            for(const auto &entry:items){const auto item=entry.toMap();QVERIFY(!item.value("key").toString().isEmpty());
                if(item.value("relation")=="own-release"){++own;if(album.isEmpty())album=item.value("destination").toMap().value("id").toString();}}
            QVERIFY(own>0);qInfo()<<"LIVE"<<channel<<"candidates"<<items.size()<<"own releases"<<own<<"ms"<<timer.elapsed();
            QVERIFY(!album.isEmpty());done.clear();QVERIFY(source.request("browse","album",album)>0);
            QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,15000);
            QVERIFY2(done.first()[3].toString().isEmpty(),qPrintable(done.first()[3].toString()));
            QVERIFY(!done.first()[2].toMap().value("tracks").toList().isEmpty());
        }
    }
    void homeIdentityForwardsTypedSeedAndPreservesUnresolvedState(){
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const int id=source.request("home-identity","recommendationIdentity",channel,{{"seed",seed}});
        QVERIFY(id>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.first()[0].toString(),QString("home-identity"));QCOMPARE(done.first()[1].toInt(),id);
        QVERIFY(done.first()[3].toString().isEmpty());
        const auto response=done.first()[2].toMap();
        QCOMPARE(response.value("version").toInt(),1);QCOMPARE(response.value("seed").toMap(),seed);
        QCOMPARE(response.value("mappingStatus").toString(),QString("unresolved"));
        QCOMPARE(response.value("status").toString(),QString("unresolved"));
        QVERIFY(response.value("complete").toBool());QVERIFY(response.value("items").toList().isEmpty());
        QCOMPARE(response.value("provenance").toMap().value("source").toString(),QString("musicbrainz"));
        QVERIFY(QDateTime::fromString(response.value("fetchedAt").toString(),Qt::ISODateWithMs).isValid());
    }
    void unavailableHomeCandidateIsValidEmptyEnvelope(){
        qputenv("VINYL_TEST_HOME_UNAVAILABLE","1");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const int id=source.request("home-seed-0","artistCandidates",channel,{{"seed",seed},{"refresh",true}});
        QVERIFY(id>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.first()[1].toInt(),id);QVERIFY(done.first()[3].toString().isEmpty());
        const auto response=done.first()[2].toMap();
        QCOMPARE(response.value("status").toString(),QString("unavailable"));
        QCOMPARE(response.value("sourceStatus").toString(),QString("unavailable"));
        QVERIFY(!response.value("error").toString().isEmpty());
        QVERIFY(response.value("items").toList().isEmpty());
    }
    void homeCandidatesRejectSeedMismatchWrongShapeAndOversize_data(){
        QTest::addColumn<QByteArray>("fault");
        QTest::newRow("seed-mismatch")<<QByteArray("VINYL_TEST_HOME_SEED_MISMATCH");
        QTest::newRow("wrong-shape")<<QByteArray("VINYL_TEST_HOME_WRONG_SHAPE");
        QTest::newRow("oversize")<<QByteArray("VINYL_TEST_HOME_OVERSIZE");
    }
    void homeCandidatesRejectSeedMismatchWrongShapeAndOversize(){
        QFETCH(QByteArray,fault);qputenv(fault.constData(),"1");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const int id=source.request("home-seed-0","artistCandidates",channel,{{"seed",seed},{"refresh",true}});
        QVERIFY(id>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.first()[1].toInt(),id);QVERIFY(!done.first()[3].toString().isEmpty());
        QVERIFY(done.first()[2].toMap().isEmpty());
    }
    void leaveArtistDoesNotCancelIndependentHomeCandidateLane(){
        qputenv("VINYL_TEST_HOME_SLOW","1");
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));VinylCatalogueSource source(&local,&provider,nullptr);
        QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const int id=source.request("home-seed-0","artistCandidates",channel,{{"seed",seed},{"refresh",true}});
        QVERIFY(id>0);source.leaveArtist();
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QCOMPARE(done.first()[0].toString(),QString("home-seed-0"));QCOMPARE(done.first()[1].toInt(),id);
        QVERIFY(done.first()[3].toString().isEmpty());
        QCOMPARE(done.first()[2].toMap().value("items").toList().size(),1);
    }
    void homeCandidateSubprocessesStayWithinTwoSlots(){
        qputenv("VINYL_TEST_HOME_SLOW","1");
        QTemporaryDir cache;QVERIFY(cache.isValid());
        qint64 nowMs=1800000000000LL;
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,[&nowMs]{return nowMs;},cache.path());
        QSignalSpy done(&provider,&VinylProvider::completed);
        const QStringList lanes{"home-seed-0","home-seed-1","home-population"};
        for(int i=0;i<lanes.size();++i){
            const QString channel="UC"+QString(20,'0')+QString::number(i).rightJustified(2,'0');
            const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name",QString("Artist %1").arg(i)}};
            QVERIFY(provider.requestPayload(lanes[i],"artistCandidates",channel,{{"seed",seed},{"refresh",true}})>0);
        }
        auto runningCount=[&provider]{
            int active=0;
            for(auto *process:provider.findChildren<QProcess*>())if(process->state()!=QProcess::NotRunning)++active;
            return active;
        };
        QElapsedTimer elapsed;elapsed.start();int maximumRunning=0;
        while(done.size()<lanes.size()&&elapsed.elapsed()<10000){
            maximumRunning=qMax(maximumRunning,runningCount());QTest::qWait(5);
        }
        maximumRunning=qMax(maximumRunning,runningCount());
        QCOMPARE(done.size(),lanes.size());QVERIFY(maximumRunning<=2);
        QSet<QString> completedLanes;
        for(const auto &completion:done){
            completedLanes.insert(completion[0].toString());QVERIFY(completion[3].toString().isEmpty());
        }
        QCOMPARE(completedLanes.size(),lanes.size());
    }
    void incompleteHomeCandidateResultCanUseBoundedCacheAfterFailure(){
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));QSignalSpy done(&provider,&VinylProvider::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const QVariantMap payload{{"seed",seed}};
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        QVERIFY(!done.first()[2].toMap().value("complete").toBool());
        qputenv("VINYL_TEST_HOME_FAIL","1");
        auto refreshPayload=payload;refreshPayload["refresh"]=true;
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,refreshPayload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);QVERIFY(done.last()[3].toString().isEmpty());
        const auto cached=done.last()[2].toMap();
        QVERIFY(cached.value("_cached").toBool());QVERIFY(!cached.value("_cacheError").toString().isEmpty());
        QVERIFY(!cached.value("complete").toBool());QCOMPARE(cached.value("items").toList().size(),1);
    }
    void homeCandidateCacheServesFreshThenStaleAfterExpiry(){
        QTemporaryDir cache;QVERIFY(cache.isValid());
        qint64 nowMs=1800000000000LL;
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,[&nowMs]{return nowMs;},cache.path());
        QSignalSpy done(&provider,&VinylProvider::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        QVariantMap payload{{"seed",seed}};
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        QVERIFY(cacheTreeFileCount(cache.path())>0);
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QVERIFY(done.last()[2].toMap().value("_cached").toBool());
        QVERIFY(done.last()[2].toMap().value("_cacheError").toString().isEmpty());
        nowMs+=7*60*60*1000LL;qputenv("VINYL_TEST_HOME_FAIL","1");payload["refresh"]=true;
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);QVERIFY(done.last()[3].toString().isEmpty());
        const auto stale=done.last()[2].toMap();
        QVERIFY(stale.value("_cached").toBool());QVERIFY(!stale.value("_cacheError").toString().isEmpty());
        QCOMPARE(stale.value("items").toList().size(),1);
    }
    void incompleteEmptyHomeCandidateResultIsNeverNegativeCached(){
        QTemporaryDir cache;QVERIFY(cache.isValid());
        qint64 nowMs=1800000000000LL;
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,4*1024*1024,[&nowMs]{return nowMs;},cache.path());
        QSignalSpy done(&provider,&VinylProvider::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        QVariantMap payload{{"seed",seed},{"refresh",true}};qputenv("VINYL_TEST_HOME_EMPTY","1");
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        QVERIFY(done.first()[2].toMap().value("items").toList().isEmpty());
        QVERIFY(!done.first()[2].toMap().value("complete").toBool());
        QCOMPARE(cacheTreeFileCount(cache.path()),0);
        qunsetenv("VINYL_TEST_HOME_EMPTY");qputenv("VINYL_TEST_HOME_FAIL","1");payload["refresh"]=true;
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);
        QVERIFY(!done.last()[3].toString().isEmpty());QVERIFY(done.last()[2].toMap().isEmpty());
        QCOMPARE(cacheTreeFileCount(cache.path()),0);
    }
    void homeRateLimitDefersNewProcessUntilRetryWindowEnds(){
        QTemporaryDir cache;QVERIFY(cache.isValid());
        qint64 nowMs=1800000000000LL;
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,4*1024*1024,[&nowMs]{return nowMs;},cache.path());
        QSignalSpy done(&provider,&VinylProvider::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        QVariantMap payload{{"seed",seed},{"refresh",true}};
        const auto counter=cache.filePath("launches.txt");qputenv("VINYL_TEST_HOME_COUNTER",counter.toUtf8());
        qputenv("VINYL_TEST_HOME_RATE","1");
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);QVERIFY(done.first()[3].toString().isEmpty());
        QCOMPARE(done.first()[2].toMap().value("status").toString(),QString("unavailable"));
        QCOMPARE(done.first()[2].toMap().value("sourceStatus").toString(),QString("rate_limited"));
        QCOMPARE(done.first()[2].toMap().value("retryAfterSeconds").toInt(),60);
        QCOMPARE(homeLaunchCount(counter),1);
        qunsetenv("VINYL_TEST_HOME_RATE");
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,10000);QCOMPARE(homeLaunchCount(counter),1);
        QCOMPARE(done.last()[2].toMap().value("sourceStatus").toString(),QString("rate_limited"));
        nowMs+=61000;
        QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,payload)>0);
        QTRY_COMPARE_WITH_TIMEOUT(done.size(),3,10000);QVERIFY(done.last()[3].toString().isEmpty());
        QCOMPARE(homeLaunchCount(counter),2);
        QCOMPARE(done.last()[2].toMap().value("status").toString(),QString("ready"));
    }
    void cacheEvictsCandidateResponsesWithinConfiguredBudget(){
        QTemporaryDir cache;QVERIFY(cache.isValid());
        qint64 nowMs=1800000000000LL;constexpr qint64 budget=4096;constexpr int requests=24;
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,budget,[&nowMs]{return nowMs;},cache.path());
        QSignalSpy done(&provider,&VinylProvider::completed);
        for(int i=0;i<requests;++i){
            const QString channel="UC"+QString(20,'0')+QString::number(i).rightJustified(2,'0');
            const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name",QString("Artist %1").arg(i)}};
            QVERIFY(provider.requestPayload("home-seed-0","artistCandidates",channel,{{"seed",seed}})>0);
            QTRY_COMPARE_WITH_TIMEOUT(done.size(),i+1,10000);QVERIFY(done.last()[3].toString().isEmpty());
        }
        QVERIFY(cacheTreeBytes(cache.path())>0);QVERIFY(cacheTreeBytes(cache.path())<=budget);
        QVERIFY(cacheTreeFileCount(cache.path())<requests);
    }
    void malformedHomeEnvelopeIsNotWrittenToDurableCache(){
        qputenv("VINYL_TEST_HOME_WRONG_SHAPE","1");
        QTemporaryDir dir;QVERIFY(dir.isValid());
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT),nullptr,128*1024*1024,{},dir.filePath("cache"));
        VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylCatalogueSource source(&local,&provider,nullptr);QSignalSpy done(&source,&VinylCatalogueSource::completed);
        const QString channel="UCedvOgsKFzcK3hA5taf3KoQ";
        const QVariantMap seed{{"provider","youtube-music"},{"providerId",channel},{"kind","artist"},{"name","Artist"}};
        const int id=source.request("home-seed-0","artistCandidates",channel,{{"seed",seed},{"refresh",true}});
        QVERIFY(id>0);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,10000);
        QVERIFY(!done.first()[3].toString().isEmpty());QVERIFY(done.first()[2].toMap().isEmpty());
        QCOMPARE(cacheTreeFileCount(dir.filePath("cache")),0);
    }
    void artworkAdmission_data(){
        QTest::addColumn<int>("count");QTest::addColumn<bool>("duplicate");QTest::addColumn<bool>("invalid");QTest::addColumn<int>("expected");
        QTest::newRow("four")<<4<<false<<false<<4;
        QTest::newRow("one")<<1<<false<<false<<1;
        QTest::newRow("none")<<0<<false<<false<<0;
        QTest::newRow("duplicates")<<4<<true<<false<<1;
        QTest::newRow("bad-geometry")<<4<<false<<true<<0;
    }
    void artworkAdmission(){
        QFETCH(int,count);QFETCH(bool,duplicate);QFETCH(bool,invalid);QFETCH(int,expected);
        qputenv("VINYL_TEST_PHOTOS",QByteArray::number(count));
        QTemporaryDir dir;VaultIdentity identity(dir.filePath("identity.json"));VinylLocalSource local(&identity);
        VinylProvider provider(QStringLiteral(VINYL_FAKE_TRANSPORT));ArtworkNam nam;nam.duplicate=duplicate;nam.invalid=invalid;
        VinylCatalogueSource source(&local,&provider,nullptr);source.setArtworkNetworkManager(&nam);
        source.openArtist({{"id","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ"},{"name","Artist"}});
        QTRY_VERIFY_WITH_TIMEOUT(!source.artistBusy(),15000);
        QCOMPARE(source.artistArtwork().value("photos").toList().size(),expected);
        QCOMPARE(source.artistArtwork().value("distributionCleared").toBool(),false);
        auto *bridge=qobject_cast<vinyl::artist::ArtistServiceBridge *>(source.canonicalArtistService());
        QTRY_COMPARE(bridge->artwork().value("photos").toList().size(),expected);
        emit local.profileLeaving();QVERIFY(source.artistArtwork().isEmpty());
    }
};
QTEST_GUILESS_MAIN(CatalogueSourceTest)
#include "tst_catalogue_source.moc"
