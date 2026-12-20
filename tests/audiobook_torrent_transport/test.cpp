#include "../../native/engine/AudiobookDownloader.h"
#include "../../native/engine/DownloadMediaPaths.h"
#include <QScopeGuard>
#include "../../native/player/streamserver.h"
#include "../../native/engine/AudiobookTorrentTransport.h"
#include "../../native/AudioPairingStore.h"
#include "fake_engine.h"
#include <QTemporaryDir>
#ifdef Q_OS_WIN
#include <windows.h>
#endif
#include <QtTest>
#include <QNetworkAccessManager>
#include <QTcpServer>
#include <QTcpSocket>
#include <QStandardPaths>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
extern QString stubStreamUrl;
class LocalArchiveNetwork : public QNetworkAccessManager {
public:
 explicit LocalArchiveNetwork(quint16 port) : m_port(port) {}
protected:
 QNetworkReply* createRequest(Operation op, const QNetworkRequest& request, QIODevice* body) override {
  QNetworkRequest local(request);
  QUrl url = request.url();
  url.setScheme("http");
  url.setHost("127.0.0.1");
  url.setPort(m_port);
  local.setUrl(url);
  return QNetworkAccessManager::createRequest(op, local, body);
 }
private:
 quint16 m_port;
};

struct OneDownloadPlace { // every place taken: the next one must wait
 OneDownloadPlace(){DownloadQueue::instance().setLimit(1);} ~OneDownloadPlace(){DownloadQueue::instance().setLimit(3);}
};
class Tests:public QObject {
 Q_OBJECT
private:
 const QString A=QString(40,'a'), B=QString(40,'b'), C=QString(40,'c');
 const QString evidence=QDir::tempPath();
 QVariantMap libriVoxRequest() const {
  return {
   {"pairKey", "pride and prejudice|jane austen"},
   {"recordingKey", "pride and prejudice|jane austen#librivox:1480"},
   {"title", "Pride and Prejudice (version 3)"}, {"author", "Jane Austen"},
   {"sourceKind", "librivox"}, {"sourceRef", "1480"},
   {"chapters", QVariantList{QVariantMap{{"number", 1}, {"title", "Chapter 01"},
                  {"url", "https://www.archive.org/download/fixture/chapter_01.mp3"}}}}
  };
 }
 void clearOwnData() {
  const QString path=QDir::cleanPath(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation));
  QVERIFY(path.endsWith("/qttest/ColosseumNetworkTests/"+QCoreApplication::applicationName()));
  QVERIFY(QCoreApplication::applicationName().startsWith("audiobook-transport-"));
  if(QDir(path).exists()) QVERIFY(QDir(path).removeRecursively());
 }
private slots:
 void sourceConsentBlocksNewAcquisition() {
  QNetworkAccessManager nam;
  AudiobookDownloader downloader(&nam,nullptr);
  bool enabled=false;
  downloader.setSourceEnabledCheck([&enabled]{return enabled;});
  QSignalSpy failure(&downloader,&AudiobookDownloader::failed);
  downloader.downloadAudiobook("consent",A,"Fixture","Author");
  QCOMPARE(failure.count(),1);
  QVERIFY(failure.at(0).at(1).toString().contains("Enable AudioBookBay"));
  QCOMPARE(downloader.activeCount(),0);
  enabled=true;
  downloader.downloadAudiobook("consent",A,"Fixture","Author");
  QCOMPARE(failure.count(),2);
  QCOMPARE(failure.at(1).at(1).toString(),QStringLiteral("stream engine unavailable"));
 }
 void init(){clearOwnData();}
 void cleanup(){clearOwnData();}
 void retiredSourceCannotStartNewAcquisition() {
  QTcpServer server;
  QVERIFY(server.listen(QHostAddress::LocalHost));
  LocalArchiveNetwork network(server.serverPort());
  AudiobookDownloader books(&network,nullptr);
  QSignalSpy failure(&books,&AudiobookDownloader::failed);
  books.downloadRecording(libriVoxRequest());
  QCOMPARE(failure.size(),1);
  QCOMPARE(failure.first().first().toString(),libriVoxRequest().value("recordingKey").toString());
  QCOMPARE(books.activeCount(),0);
  QVERIFY(!server.hasPendingConnections());
 }

 void retiredSourceLocalRecordingsKeepTheirKeysAndOrderedFiles() {
  const QString pairKey="pride and prejudice|jane austen";
  const QString legacyKey=pairKey+"#lv:4023", shippedKey=pairKey+"#librivox:1480";
  const QString root=QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)+"/audiobooks";
  const QString legacyDir=root+"/legacy", shippedDir=root+"/shipped";
  QVERIFY(QDir().mkpath(legacyDir));
  QVERIFY(QDir().mkpath(shippedDir));
  const QStringList legacyFiles{legacyDir+"/02.mp3",legacyDir+"/10.mp3"};
  const QStringList shippedFiles{shippedDir+"/01.mp3",shippedDir+"/02.mp3"};
  for (const auto& path : legacyFiles + shippedFiles) {
   QFile file(path);
   QVERIFY(file.open(QIODevice::WriteOnly));
   QCOMPARE(file.write("ID3fixture"),qint64(10));
  }
  QJsonObject legacy{{"title","Pride and Prejudice"},{"author","Jane Austen"},{"dir",legacyDir},
                     {"files",QJsonArray::fromStringList(legacyFiles)}};
  QJsonObject shipped{{"title","Pride and Prejudice"},{"author","Jane Austen"},{"dir",shippedDir},
                      {"pairKey",pairKey},{"sourceKind","librivox"},{"sourceRef","1480"},
                      {"narrators",QJsonArray{"Karen Savage"}},
                      {"files",QJsonArray::fromStringList(shippedFiles)}};
  QFile index(root+"/index.json");
  QVERIFY(index.open(QIODevice::WriteOnly));
  QVERIFY(index.write(QJsonDocument(QJsonObject{{legacyKey,legacy},{shippedKey,shipped}}).toJson())>0);
  index.close();
  {
   AudiobookDownloader books(nullptr,nullptr);
   QCOMPARE(books.recordingsForWork(pairKey).size(),2);
   QCOMPARE(books.localFiles(legacyKey),legacyFiles);
   QCOMPARE(books.localFiles(shippedKey),shippedFiles);
   QVERIFY(books.markRecordingPlayed(shippedKey));
   QCOMPARE(books.resolveRecordingKey(pairKey),shippedKey);
   QVERIFY(books.deleteAudiobook(legacyKey).value("success").toBool());
   QVERIFY(!QDir(legacyDir).exists());
  }
  AudiobookDownloader restarted(nullptr,nullptr);
  QCOMPARE(restarted.downloadedAudiobooks().size(),1);
  const auto retained=restarted.downloadedAudiobooks().first().toMap();
  QCOMPARE(retained.value("recordingKey").toString(),shippedKey);
  QCOMPARE(retained.value("sourceKind").toString(),QString("librivox"));
  QCOMPARE(retained.value("narrators").toStringList(),QStringList{"Karen Savage"});
  QCOMPARE(restarted.localFiles(shippedKey),shippedFiles);
  QVERIFY(QFile::remove(shippedFiles.last()));
  QVERIFY(restarted.localFiles(shippedKey).isEmpty());
  QVERIFY(restarted.downloadedAudiobooks().first().toMap().value("missing").toBool());
 }
 void incompleteRecordingKeepsItsTrackOrderAcrossRestart() {
  const QString pairKey = "fixture|author";
  const QString key = pairKey + "#src:" + A;
  const QString root = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/audiobooks";
  const QString dir = root + "/recording";
  QVERIFY(QDir().mkpath(dir));
  const QStringList files{dir + "/01.mp3", dir + "/02.mp3", dir + "/10.mp3"};
  const auto restoreTrack = [](const QString& path) {
   QFile file(path);
   return file.open(QIODevice::WriteOnly) && file.write("ID3fixture") == 10;
  };
  for (const auto& path : files) QVERIFY(restoreTrack(path));
  const QJsonObject entry{{"pairKey",pairKey},{"dir",dir},{"sourceKind","abb"},
                          {"files",QJsonArray::fromStringList(files)}};
  QFile index(root + "/index.json");
  QVERIFY(index.open(QIODevice::WriteOnly));
  QVERIFY(index.write(QJsonDocument(QJsonObject{{key,entry}}).toJson()) > 0);
  index.close();

  for (const auto& missing : files) {
   QVERIFY(QFile::remove(missing));
   AudiobookDownloader restarted(nullptr,nullptr);
   QVERIFY(!restarted.isDownloaded(key));
   QVERIFY(restarted.localFiles(key).isEmpty());
   QCOMPARE(restarted.statusOf(key).value("state").toString(), QStringLiteral("none"));
   const auto rows = restarted.recordingsForWork(pairKey);
   QCOMPARE(rows.size(), 1);
   QVERIFY(!rows.first().toMap().value("local").toBool());
   const auto downloads = restarted.downloadedAudiobooks();
   QCOMPARE(downloads.size(), 1);
   const auto download = downloads.first().toMap();
   QVERIFY(download.value("missing").toBool());
   QCOMPARE(download.value("fileCount").toInt(), 3);
   QFile empty(missing);
   QVERIFY(empty.open(QIODevice::WriteOnly));
   empty.close();
   QVERIFY(!restarted.isDownloaded(key));
   QVERIFY(restoreTrack(missing));
   QVERIFY(restarted.isDownloaded(key));
   QCOMPARE(restarted.localFiles(key), files);
  }
 }
 void nativeNestedSuccessPreservesIndexAndPairing() {
  QTemporaryDir root(evidence+"/success-XXXXXX");QVERIFY(root.isValid());
  FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.autoComplete=true;
  QNetworkAccessManager nam;AudioPairingStore pairing(root.path()+"/pairing.ini");
  QStringList original;
  {
   AudiobookDownloader books(&nam,nullptr);books.setPairing(&pairing);
   books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
   QSignalSpy done(&books,&AudiobookDownloader::finished),failed(&books,&AudiobookDownloader::failed),progress(&books,&AudiobookDownloader::progress);
   books.downloadAudiobook("one|author",A,"One","Author","reader-id","/synthetic/book.epub");
   QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);QCOMPARE(failed.size(),0);
   QCOMPARE(engine.priorities,QList<QVector<int>>({{0,4,4}}));QCOMPARE(engine.payloadStarts,1);
   QCOMPARE(engine.deletions,QList<bool>({false}));
   original=books.localFiles("one|author");QCOMPARE(original.size(),2);
   QVERIFY(original[0].endsWith("/Book/Chapter 2.mp3"));QVERIFY(original[1].endsWith("/Book/Chapter 10.mp3"));
   QCOMPARE(progress.last()[1].toLongLong(),5);QCOMPARE(progress.last()[2].toLongLong(),5);
   QCOMPARE(pairing.getPairing("reader-id").value("audioDir").toString(),books.localAudiobook("one|author"));
  }
  AudiobookDownloader restarted(&nam,nullptr);QCOMPARE(restarted.localFiles("one|author"),original);
  QCOMPARE(pairing.getPairing("reader-id").value("pairKey").toString(),"one|author");
 }
 void namedBookOnlyFromSeries() {
  QTemporaryDir root(evidence+"/bookpack-XXXXXX"); FakeEngine engine;
  QJsonArray files;
  for (QString name : {"Series/01 Slow Horses/02.mp3", "Series/02 Dead Lions/01.mp3",
                       "Series/01 Slow Horses/01.mp3","Series/cover.jpg"})
   files.append(QJsonObject{{"index",int(files.size())},{"name",name},{"size",10}});
  engine.manifests[A]=files;
  AudiobookTorrentTransport transport(&engine,{1500,1500,5});
  transport.start(1,A,root.path(),"Slow Horses","Mick Herron");
  QTRY_COMPARE_WITH_TIMEOUT(engine.payloadStarts,1,1000);
  QCOMPARE(engine.priorities,QList<QVector<int>>({{4,0,4,0}}));
  transport.cancel(1);
 }
 void realCollectionGivesOneBook_data() {
  QTest::addColumn<QString>("title");QTest::addColumn<QString>("folder");QTest::addColumn<int>("count");
  QTest::newRow("slow-horses")<<"Slow Horses"<<"ABK01 Slow Horses"<<10;
  QTest::newRow("dead-lions")<<"Dead Lions"<<"ABK02 Dead Lions"<<10;
  QTest::newRow("spook-street")<<"Spook Street"<<"ABK04 Spook Street"<<17;
  QTest::newRow("london-rules")<<"London Rules"<<"ABK05 London Rules"<<1;
  QTest::newRow("slough-house")<<"Slough House"<<"ABK07 Slough House"<<1;
  QTest::newRow("bad-actors")<<"Bad Actors"<<"ABK08 Bad Actors"<<15;
  QTest::newRow("the-drop")<<"The Drop"<<"ABK5.5 The Drop"<<1;
  QTest::newRow("secret-hours")<<"The Secret Hours"<<"The Secret Hours"<<13;
 }
 void realCollectionGivesOneBook() {
  // The real 326-entry list of torrent d47299fb: 163 padding files in its own folder, some sharing a name.
  QFETCH(QString,title);QFETCH(QString,folder);QFETCH(int,count);
  QFile list(QFINDTESTDATA("slough_house_manifest.tsv"));QVERIFY(list.open(QIODevice::ReadOnly));
  QJsonArray files;QStringList names;
  while(!list.atEnd()) {
   const auto row=QString::fromUtf8(list.readLine()).trimmed().split('\t');names.append(row[1]);
   files.append(QJsonObject{{"index",int(files.size())},{"name",row[1]},{"size",row[0].toDouble()}});
  }
  QCOMPARE(files.size(),326);
  QTemporaryDir root(evidence+"/collection-XXXXXX");FakeEngine engine;engine.manifests[A]=files;
  AudiobookTorrentTransport transport(&engine,{1500,1500,5});
  QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path(),title,"Mick Herron");
  QTRY_VERIFY_WITH_TIMEOUT(engine.payloadStarts==1 || failed.size()==1,1000);
  QVERIFY2(failed.isEmpty(),failed.isEmpty()?"":qPrintable(failed[0][1].toString()));
  int chosen=0;
  for(int i=0;i<names.size();++i)if(engine.priorities[0][i]) {
   ++chosen;QVERIFY2(names[i].section('\\',1,1).startsWith(folder),qPrintable(names[i]));
  }
  QCOMPARE(chosen,count);transport.cancel(1);
 }
 void ambiguousPackDoesNotStart() {
  for(QString other: {"Pack/02 - Slow Horses.m4b","Pack/Slow Horses/other.mp3","Pack/02 - Dead Lions.m4b"}) {
   QTemporaryDir root(evidence+"/ambiguous-XXXXXX"); FakeEngine engine;
   QString first=other.contains("Dead Lions") ? "Pack/01 - Slow Horses Returns.m4b" : "Pack/01 - Slow Horses.m4b";
   engine.manifests[A]={QJsonObject{{"index",0},{"name",first},{"size",10}},
                        QJsonObject{{"index",1},{"name",other},{"size",10}}};
   AudiobookTorrentTransport transport(&engine,{1500,1500,5});
   QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
   transport.start(1,A,root.path(),"Slow Horses","Mick Herron");
   QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,1000);
   QCOMPARE(engine.payloadStarts,0);
   QVERIFY(engine.priorities.isEmpty());
  }
 }
 void preownedHashIsUntouched() {
  QTemporaryDir root(evidence+"/owned-XXXXXX");FakeEngine engine;engine.paths[A]=root.path();
  AudiobookTorrentTransport transport(&engine,{60,60,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path()+"/request");QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);
  QVERIFY(failed[0][1].toString().contains("already in use"));
  QCOMPARE(engine.adds.size(),0);QCOMPARE(engine.priorities.size(),0);QCOMPARE(engine.payloadStarts,0);QCOMPARE(engine.deletions.size(),0);QCOMPARE(engine.paths[A],root.path());
 }
 void duplicateActualPathIsUntouched() {
  QTemporaryDir root(evidence+"/duplicate-XXXXXX");FakeEngine engine;engine.duplicatePath=root.path();
  AudiobookTorrentTransport transport(&engine,{60,60,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path()+"/request");QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);
  QCOMPARE(engine.adds.size(),1);QCOMPARE(engine.priorities.size(),0);QCOMPARE(engine.payloadStarts,0);QCOMPARE(engine.deletions.size(),0);
 }
 void aggregateFinishDoesNotPublishIncompleteFiles() {
  QTemporaryDir root(evidence+"/incomplete-XXXXXX");FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();
  AudiobookTorrentTransport transport(&engine,{500,500,5});QSignalSpy done(&transport,&AudiobookTorrentTransport::completed),failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(engine.payloadStarts,1,500);
  engine.complete(A);engine.counts[A]=QJsonArray{1,3,1};emit engine.changed(A);
  QTest::qWait(40);QCOMPARE(done.size(),0);QCOMPARE(failed.size(),0);
  engine.counts[A]=QJsonArray{1,3,2};emit engine.changed(A);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,500);
 }
 void verifiedBytesNeedExactContainedDiskFiles() {
  QTemporaryDir root(evidence+"/missing-XXXXXX");FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.counts[A]={1,3,2};
  AudiobookTorrentTransport transport(&engine,{60,60,5});QSignalSpy done(&transport,&AudiobookTorrentTransport::completed),failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);QCOMPARE(done.size(),0);
 }
 void invalidManifest_data() {
  QTest::addColumn<QString>("path");
  QTest::newRow("traversal")<<"../outside.mp3";QTest::newRow("absolute")<<"C:/outside.mp3";
  QTest::newRow("unc")<<"//server/outside.mp3";QTest::newRow("empty-segment")<<"Book//one.mp3";
  QTest::newRow("padding-traversal")<<".pad/../outside.mp3";
  QTest::newRow("traversal-to-padding")<<"../.pad/12";QTest::newRow("absolute-padding")<<"C:/Book/.pad/12";
  QTest::newRow("nested-traversal")<<"Book/../../.pad/12";
 }
 void paddingFilesAreSkipped() {
  // BitTorrent v2/hybrid padding: ".pad/<bytes>", never on disk, names may repeat.
  QTemporaryDir root(evidence+"/padding-XXXXXX");FakeEngine engine;
  engine.manifests[A]={QJsonObject{{"index",0},{"name","Book/one.mp3"},{"size",2}},
                       QJsonObject{{"index",1},{"name",".pad/1043394"},{"size",1043394}},
                       QJsonObject{{"index",2},{"name","Book/two.mp3"},{"size",3}},
                       QJsonObject{{"index",3},{"name",".pad/1043394"},{"size",1043394}}};
  AudiobookTorrentTransport transport(&engine,{500,500,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(engine.priorities.size(),1,500);
  QCOMPARE(failed.size(),0);QCOMPARE(engine.priorities[0],QVector<int>({4,0,4,0}));
 }
 void invalidManifest() {
  QFETCH(QString,path);QTemporaryDir root(evidence+"/invalid-XXXXXX");FakeEngine engine;
  engine.manifests[A]={QJsonObject{{"index",0},{"name",path},{"size",2}}};
  AudiobookTorrentTransport transport(&engine,{60,60,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);
  QCOMPARE(engine.priorities.size(),0);QCOMPARE(engine.deletions,QList<bool>({false}));
 }
 void slowPayloadKeepsWaitingAndNoAudioFails() {
  QTemporaryDir root(evidence+"/stall-XXXXXX");FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();
  AudiobookTorrentTransport transport(&engine,{70,40,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  QSignalSpy cancelled(&transport,&AudiobookTorrentTransport::cancelled);
  // No bytes arrive for far longer than either limit: the download must stay alive.
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);QTest::qWait(300);
  QCOMPARE(failed.size(),0);QVERIFY(engine.deletions.isEmpty());
  transport.cancel(1);QTRY_COMPARE_WITH_TIMEOUT(cancelled.size(),1,500);QCOMPARE(engine.deletions,QList<bool>({true}));
  engine.manifests[A]={QJsonObject{{"index",0},{"name","cover.jpg"},{"size",2}}};
  transport.start(2,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);QVERIFY(failed[0][1].toString().contains("no audio"));
 }
 void symlinkCannotEscapeOrDeleteOtherFiles() {
  QTemporaryDir root(evidence+"/symlink-XXXXXX");const QString outside=root.path()+"/outside.mp3";
  QFile file(outside);QVERIFY(file.open(QIODevice::WriteOnly));file.write("safe");file.close();
  FakeEngine engine;engine.manifests[A]={QJsonObject{{"index",0},{"name","linked.mp3"},{"size",4}}};
  bool linked=false;
  engine.afterAdd=[&](const QString&,const QString& path) {
   const QString dest=path+"/linked.mp3";
#ifdef Q_OS_WIN
   linked=CreateSymbolicLinkW(reinterpret_cast<LPCWSTR>(dest.utf16()),reinterpret_cast<LPCWSTR>(outside.utf16()),2)!=0;
#else
   linked=QFile::link(outside,dest);
#endif
  };
  AudiobookTorrentTransport transport(&engine,{80,80,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed);
  transport.start(1,A,root.path()+"/private");QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);
  if(!linked) {transport.cancel(1);QSKIP("Host does not permit a real file symlink");}
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);QCOMPARE(engine.deletions,QList<bool>({false}));
  QVERIFY(file.open(QIODevice::ReadOnly));QCOMPARE(file.readAll(),"safe");
 }
 void queuedCancellationAndRemovedObserverRetireFirst() {
  FakeEngine engine;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy failed(&books,&AudiobookDownloader::failed),removed(&books,&AudiobookDownloader::removed);
  connect(&books,&AudiobookDownloader::removed,&books,[&](const QString& key){QCOMPARE(books.statusOf(key).value("state").toString(),"none");});
  books.downloadAudiobook("a|author",A,"A","Author");books.downloadAudiobook("b|author",B,"B","Author");
  books.cancelDownload("b|author");QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);
  QCOMPARE(engine.adds[0],A);books.cancelDownload("a|author");QTest::qWait(30);
  QTRY_COMPARE_WITH_TIMEOUT(removed.size(),2,500);QCOMPARE(failed.size(),0);QCOMPARE(books.activeCount(),0);
  QVERIFY(books.removeIncompleteDownloads().value("success").toBool());
 }
 void ownershipChangedByProgressObserverCannotPublishOrRemove() {
  QTemporaryDir root(evidence+"/changed-XXXXXX");FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.autoComplete=true;
  AudiobookTorrentTransport transport(&engine,{100,100,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed),done(&transport,&AudiobookTorrentTransport::completed);
  connect(&transport,&AudiobookTorrentTransport::progress,&transport,[&](quint64,qint64,qint64){engine.paths[A]=root.path();});
  transport.start(1,A,root.path()+"/private");QTest::qWait(100);
  QCOMPARE(failed.size(),0);QCOMPARE(done.size(),0);QCOMPARE(engine.deletions.size(),0);
 }
 void failureObserverSameKeyRetryHasNoLateFailure() {
  FakeEngine engine;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{40,100,5}));
  QSignalSpy failed(&books,&AudiobookDownloader::failed),done(&books,&AudiobookDownloader::finished);
  bool retried=false;connect(&books,&AudiobookDownloader::failuresChanged,&books,[&]{
   if(retried)return;retried=true;engine.manifests[A]=FakeEngine::mixed();engine.autoComplete=true;
   books.downloadAudiobook("a|author",A,"A","Author");
  });
  books.downloadAudiobook("a|author",A,"A","Author");QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
  QCOMPARE(failed.size(),0);QCOMPARE(engine.adds.size(),2);
 }
 void activeFacadeAndEngineDestructionOrders() {
  QNetworkAccessManager nam;FakeEngine engine;auto books=new AudiobookDownloader(&nam,nullptr);
  books->setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));books->downloadAudiobook("a|author",A,"A","Author");
  QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);delete books;QCOMPARE(engine.deletions.size(),1);emit engine.changed(A);QTest::qWait(10);
  auto other=new FakeEngine;AudiobookDownloader survivor(&nam,nullptr);survivor.setTorrentTransport(new AudiobookTorrentTransport(other,{300,300,5}));
  QSignalSpy failed(&survivor,&AudiobookDownloader::failed);survivor.downloadAudiobook("b|author",B,"B","Author");QTRY_COMPARE_WITH_TIMEOUT(other->adds.size(),1,500);
  delete other;QCOMPARE(failed.size(),1);QCOMPARE(survivor.activeCount(),0);
 }
 void settlementRetainsFacadeAndIgnoresOldTokens() {
  FakeEngine engine;engine.holdRemovals=true;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy removed(&books,&AudiobookDownloader::removed),failed(&books,&AudiobookDownloader::failed);
  books.downloadAudiobook("a|author",A,"A","Author");QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);
  books.cancelDownload("a|author");QCOMPARE(books.activeCount(),1);QCOMPARE(books.activeDownloads()[0].toMap()["state"].toString(),"stopping");
  QCOMPARE(removed.size(),0);QVERIFY(!books.removeIncompleteDownloads()["success"].toBool());
  const QString old=engine.tokens[0];engine.ack(old);QTRY_COMPARE_WITH_TIMEOUT(removed.size(),1,500);QCOMPARE(books.activeCount(),0);
  books.downloadAudiobook("a|author",A,"A","Author");QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),2,500);
  emit engine.removalSettled(old,true,0);QTest::qWait(10);QCOMPARE(books.activeCount(),1);QCOMPARE(removed.size(),1);QCOMPARE(failed.size(),0);
  books.cancelDownload("a|author");engine.ack(engine.tokens.last());QTRY_COMPARE_WITH_TIMEOUT(removed.size(),2,500);
  QVERIFY(books.removeIncompleteDownloads()["success"].toBool());
 }
 void deleteFailureIsRealAndFinishingCancelMayComplete() {
  FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.autoComplete=true;engine.holdRemovals=true;
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished),failed(&books,&AudiobookDownloader::failed);
  books.downloadAudiobook("a|author",A,"A","Author");QTRY_COMPARE_WITH_TIMEOUT(engine.tokens.size(),1,500);
  QCOMPARE(books.activeDownloads()[0].toMap()["state"].toString(),"finishing");QCOMPARE(done.size(),0);
  books.cancelDownload("a|author");QCOMPARE(engine.tokens.size(),1);QCOMPARE(engine.deletions[0],false);
  engine.ack(engine.tokens[0]);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,500);
  engine.autoComplete=false;engine.manifests[B]=FakeEngine::mixed();books.downloadAudiobook("b|author",B,"B","Author");QTRY_COMPARE_WITH_TIMEOUT(engine.payloadStarts,2,500);
  books.cancelDownload("b|author");QCOMPARE(books.activeCount(),1);engine.ack(engine.tokens.last(),false,13);
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);QVERIFY(failed[0][1].toString().contains("13"));QCOMPARE(books.activeCount(),0);
 }
 void reentrantCancellationDuringEngineCalls_data() {
  QTest::addColumn<int>("stage");QTest::newRow("start")<<0;QTest::newRow("add")<<1;QTest::newRow("priorities")<<2;QTest::newRow("payload")<<3;
 }
 void reentrantCancellationDuringEngineCalls() {
  QFETCH(int,stage);QTemporaryDir root(evidence+"/reentrant-XXXXXX");FakeEngine engine;engine.running=stage!=0;engine.manifests[A]=FakeEngine::mixed();
  AudiobookTorrentTransport transport(&engine,{100,100,5});QSignalSpy cancelled(&transport,&AudiobookTorrentTransport::cancelled),failed(&transport,&AudiobookTorrentTransport::failed);
  auto cancel=[&]{transport.cancel(1);};
  if(stage==0)engine.duringStart=cancel;
  if(stage==1)engine.afterAdd=[&](const QString&,const QString&){cancel();};
  if(stage==2)engine.onPriorities=cancel;
  if(stage==3)engine.onPayload=cancel;
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(cancelled.size(),1,500);QCOMPARE(failed.size(),0);
  QCOMPARE(engine.paths.size(),0);QCOMPARE(engine.adds.size(),stage==0?0:1);
 }
 void destructionDuringAddRetiresCapturedAdmission() {
  QTemporaryDir root(evidence+"/destroy-add-XXXXXX");FakeEngine engine;auto transport=new AudiobookTorrentTransport(&engine,{100,100,5});
  engine.afterAdd=[&](const QString&,const QString&){delete transport;transport=nullptr;};
  transport->start(1,A,root.path());QTRY_VERIFY_WITH_TIMEOUT(transport==nullptr,500);
  QCOMPARE(engine.paths.size(),0);QCOMPARE(engine.tokens.size(),1);QCOMPARE(engine.deletions[0],false);
 }
 void audiobooksDownloadSideBySide() {
  QTemporaryDir location;DownloadMediaPaths::install(location.path(), {}, {});
  FakeEngine engine;engine.manifests[A]=engine.manifests[B]=engine.manifests[C]=FakeEngine::mixed();
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{5000,5000,5,60}));
  QSignalSpy done(&books,&AudiobookDownloader::finished),failed(&books,&AudiobookDownloader::failed),removed(&books,&AudiobookDownloader::removed);
  books.downloadAudiobook("a|author",A,"A","Author");books.downloadAudiobook("b|author",B,"B","Author");books.downloadAudiobook("c|author",C,"C","Author");
  QTRY_COMPARE_WITH_TIMEOUT(engine.payloadStarts,3,1000);QCOMPARE(books.activeCount(),3);
  // Nothing is waiting, so quiet torrents keep their places.
  QTest::qWait(200);QCOMPARE(engine.adds.size(),3);QCOMPARE(engine.deletions.size(),0);
  // Each finishes or stops on its own.
  engine.complete(B);QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,500);QCOMPARE(done[0][0].toString(),QString("b|author"));
  books.cancelDownload("a|author#src:"+A);QTRY_COMPARE_WITH_TIMEOUT(removed.size(),1,500);
  QCOMPARE(books.statusOf("c|author").value("state").toString(),QString("downloading"));
  engine.complete(C);QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,500);QCOMPARE(failed.size(),0);QCOMPARE(books.activeCount(),0);
 }
 void booksFromOneCollectionTakeTurns() {
  QTemporaryDir location;DownloadMediaPaths::install(location.path(), {}, {});
  FakeEngine engine;engine.manifests[A]={QJsonObject{{"index",0},{"name","Pack/One.m4b"},{"size",3}},QJsonObject{{"index",1},{"name","Pack/Two.m4b"},{"size",2}}};
  engine.afterAdd=[&](const QString&,const QString&){engine.counts.clear();}; // a new folder starts empty
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);books.setTankorentEnabledCheck([]{return true;});
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{5000,5000,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished),failed(&books,&AudiobookDownloader::failed);
  for(const QString title:{"One","Two"})
   QVERIFY(books.downloadRecording({{"sourceKind","tankorent"},{"selectFromPack",true},{"pairKey",title.toLower()+"|author"},
    {"recordingKey",title.toLower()+"|author#src:"+A},{"infoHash",A},{"title",title},{"author","Author"}}));
  QTRY_COMPARE_WITH_TIMEOUT(engine.payloadStarts,1,500);QTest::qWait(50);QCOMPARE(engine.adds.size(),1);QCOMPARE(failed.size(),0);
  engine.complete(A);QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),2,1000);
  QTRY_COMPARE_WITH_TIMEOUT(done.size()>=1,true,500);QCOMPARE(failed.size(),0);
 }
 void stuckAudiobookYieldsToOtherDownloads() {
  QTemporaryDir location;DownloadMediaPaths::install(location.path(), {}, {});
  FakeEngine engine;const OneDownloadPlace place;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{5000,5000,5,60}));
  books.downloadAudiobook("a|author",A,"A","Author");QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);
  QObject other;DownloadQueue::Ticket ticket;bool entered=false;
  std::function<void()> enter=[&]{entered=DownloadQueue::instance().enter(ticket,&other,"music:song",enter);};enter();
  QVERIFY(!entered);QTRY_VERIFY_WITH_TIMEOUT(entered,1000);
  QCOMPARE(books.statusOf("a|author").value("state").toString(),QString("queued"));
  ticket.reset();QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),2,500);
 }
 void statusSaysWhenNobodyIsSending() {
  FakeEngine engine;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{5000,5000,5,5000,60}));
  const auto seeking=[&]{return books.statusOf("a|author").value("seeking").toBool();};
  books.downloadAudiobook("a|author",A,"A","Author");QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);QVERIFY(seeking());
  engine.manifests[A]=FakeEngine::mixed();
  QTRY_COMPARE_WITH_TIMEOUT(books.statusOf("a|author").value("state").toString(),QString("downloading"),500);QVERIFY(!seeking());
  QSignalSpy told(&books,&AudiobookDownloader::resolving);
  QTRY_VERIFY_WITH_TIMEOUT(seeking(),500);QCOMPARE(told.size(),1);
  engine.counts[A]={0,2,0};QTRY_VERIFY_WITH_TIMEOUT(!seeking(),500);QCOMPARE(books.statusOf("a|author").value("received").toInt(),2);
 }
 void sourceTrackersReachTheEngine() {
  FakeEngine engine;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);books.setSourceEnabledCheck([]{return true;});
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{5000,5000,5}));
  QVERIFY(books.downloadRecording({{"sourceKind","abb"},{"sourceRef","slug"},{"pairKey","a|author"},{"recordingKey","a|author#src:"+A},{"infoHash",A},{"title","A"},{"author","Author"},
   {"trackers",QVariantList{"udp://tracker.dler.org:6969/announce","http://tracker.bt4g.com:2095/announce","file:///etc/x","http://u:p@h/announce","udp://tracker.opentrackr.org:1337/announce"}}}));
  QTRY_COMPARE_WITH_TIMEOUT(engine.magnets.size(),1,500);
  const auto trackers=QUrlQuery(QUrl(engine.magnets[0])).allQueryItemValues("tr",QUrl::FullyDecoded);
  QVERIFY(trackers.contains("udp://tracker.dler.org:6969/announce"));QVERIFY(trackers.contains("http://tracker.bt4g.com:2095/announce"));
  QCOMPARE(trackers.count("udp://tracker.opentrackr.org:1337/announce"),1);QVERIFY(!trackers.join(' ').contains("file:"));QVERIFY(!trackers.join(' ').contains("u:p@"));
 }
 void stuckAudiobookLetsTheNextGoAhead() {
  QTemporaryDir location;DownloadMediaPaths::install(location.path(), {}, {});
  FakeEngine engine;engine.manifests[A]=engine.manifests[B]=engine.manifests[C]=FakeEngine::mixed();
  engine.counts[A]={0,2,0};
  engine.onPayload=[&]{if(engine.adds.last()==B)engine.complete(B);};
  const OneDownloadPlace place;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{200,200,5,60}));
  QSignalSpy done(&books,&AudiobookDownloader::finished),failed(&books,&AudiobookDownloader::failed);
  books.downloadAudiobook("a|author",A,"A","Author");
  // Alone, a stuck audiobook simply waits.
  QTest::qWait(250);QCOMPARE(engine.adds,QList<QString>({A}));QCOMPARE(failed.size(),0);
  const QString kept=engine.paths[A];
  QFile partial(kept+"/partial");QVERIFY(partial.open(QIODevice::WriteOnly));partial.write("half");partial.close();
  books.downloadAudiobook("b|author",B,"B","Author");
  QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1500);QCOMPARE(done[0][0].toString(),QString("b|author"));
  // A comes back in the same folder with its data, and no file-list deadline the second time.
  QTRY_COMPARE_WITH_TIMEOUT(engine.adds,QList<QString>({A,B,A}),1500);
  QCOMPARE(engine.paths[A],kept);QVERIFY(QFileInfo::exists(kept+"/partial"));
  QCOMPARE(failed.size(),0);QCOMPARE(books.statusOf("a|author").value("received").toInt(),2);
  engine.complete(A);QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,1500);QCOMPARE(failed.size(),0);
 }
 void steppedAsideAudiobookCanBeCancelledOrTimeOut() {
  QTemporaryDir location;DownloadMediaPaths::install(location.path(), {}, {});
  FakeEngine engine;engine.manifests[A]=engine.manifests[B]=FakeEngine::mixed();
  const OneDownloadPlace place;QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{5000,5000,5,150}));
  QSignalSpy removed(&books,&AudiobookDownloader::removed),failed(&books,&AudiobookDownloader::failed);
  books.downloadAudiobook("a|author",A,"A","Author");books.downloadAudiobook("b|author",B,"B","Author");
  QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);const QString kept=engine.paths[A];
  QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),2,1500);
  QCOMPARE(books.statusOf("a|author").value("state").toString(),QString("queued"));QVERIFY(QFileInfo::exists(kept));
  books.cancelDownload("a|author#src:"+A);
  QTRY_COMPARE_WITH_TIMEOUT(removed.size(),1,500);QVERIFY(!QFileInfo::exists(kept));QCOMPARE(failed.size(),0);
  // Cancel during the hand-over must win over stepping aside.
  AudiobookTorrentTransport transport(&engine,{5000,5000,5,5000});
  QSignalSpy cancelled(&transport,&AudiobookTorrentTransport::cancelled),parked(&transport,&AudiobookTorrentTransport::parked);
  transport.start(7,C,location.path()+"/c");QTRY_VERIFY_WITH_TIMEOUT(engine.paths.contains(C),500);
  QTest::qWait(20);const QString path=engine.paths[C];
  transport.park(7);transport.cancel(7);
  QTRY_COMPARE_WITH_TIMEOUT(cancelled.size(),1,500);QCOMPARE(parked.size(),0);QVERIFY(!QFileInfo::exists(path));
  // Turns without a file list add up to one deadline; a known list removes it.
  AudiobookTorrentTransport late(&engine,{200,200,5,5000});QSignalSpy lateFailed(&late,&AudiobookTorrentTransport::failed);
  late.start(8,C,location.path()+"/c",{},{},{location.path()+"/missing",0,0,false});
  QTRY_COMPARE_WITH_TIMEOUT(lateFailed.size(),1,1000);
  QDir().mkpath(location.path()+"/known");
  late.start(9,C,location.path()+"/c",{},{},{location.path()+"/known",9000,2,true});
  QTest::qWait(350);QCOMPARE(lateFailed.size(),1);
  QDir().mkpath(location.path()+"/waited");
  late.cancel(9);QTRY_VERIFY_WITH_TIMEOUT(!engine.paths.contains(C),500);QTest::qWait(20);
  late.start(10,C,location.path()+"/c",{},{},{location.path()+"/waited",9000,0,false});
  QTRY_COMPARE_WITH_TIMEOUT(lateFailed.size(),2,150);
 }
 void deadlinesAndCancelGeneration() {
  QTemporaryDir root(evidence+"/deadline-XXXXXX");FakeEngine engine;
  AudiobookTorrentTransport transport(&engine,{70,70,5});QSignalSpy failed(&transport,&AudiobookTorrentTransport::failed),cancelled(&transport,&AudiobookTorrentTransport::cancelled);
  transport.start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),1,500);
  QTest::qWait(30);transport.cancel(1);QTRY_COMPARE_WITH_TIMEOUT(cancelled.size(),1,500);transport.start(2,A,root.path());
  QTRY_COMPARE_WITH_TIMEOUT(engine.adds.size(),2,500);emit engine.changed(A);QTest::qWait(35);QCOMPARE(failed.size(),0);
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,500);QCOMPARE(failed[0][0].toULongLong(),quint64(2));QVERIFY(failed[0][1].toString().contains("metadata timed out"));
 }
 void failureObserverAndFifo() {
  FakeEngine engine;engine.manifests[B]=FakeEngine::mixed();engine.manifests[C]=FakeEngine::mixed();engine.autoComplete=true;
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{60,60,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished),failed(&books,&AudiobookDownloader::failed);
  bool inserted=false;connect(&books,&AudiobookDownloader::failuresChanged,&books,[&] {
   if(inserted)return;inserted=true;QCOMPARE(books.statusOf("a|author").value("state").toString(),"none");books.downloadAudiobook("c|author",C,"C","Author");
  });
  books.downloadAudiobook("a|author",A,"A","Author");books.downloadAudiobook("b|author",B,"B","Author");
  QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,1500);QCOMPARE(failed.size(),1);QCOMPARE(engine.adds,QList<QString>({A,B,C}));
  QCOMPARE(done[0][0].toString(),"b|author");QCOMPARE(done[1][0].toString(),"c|author");
 }
 void engineAndTransportDestructionOrders() {
  QTemporaryDir root(evidence+"/lifetime-XXXXXX");auto engine=new FakeEngine;
  auto transport=new AudiobookTorrentTransport(engine,{300,300,5});QSignalSpy failed(transport,&AudiobookTorrentTransport::failed);
  transport->start(1,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(engine->adds.size(),1,500);
  delete engine;QCOMPARE(failed.size(),1);delete transport;
  FakeEngine second;auto other=new AudiobookTorrentTransport(&second,{300,300,5});other->start(2,A,root.path());QTRY_COMPARE_WITH_TIMEOUT(second.adds.size(),1,500);delete other;QCOMPARE(second.deletions.size(),1);
 }

 void catalogueWorkIdentitySurvivesCompletionAndReload() {
  FakeEngine engine;
  engine.manifests[A]=FakeEngine::mixed();
  engine.autoComplete=true;
  QNetworkAccessManager nam;
  QTemporaryDir root(evidence+"/identity-XXXXXX");QVERIFY(root.isValid());
  AudioPairingStore pairing(root.path()+"/pairs.ini");
  const QString key="one|author#as:recording-123";
  const QString workId="work-456";
  {
   AudiobookDownloader books(&nam,nullptr);books.setPairing(&pairing);
   books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
   QSignalSpy done(&books,&AudiobookDownloader::finished);
   QVariantMap request{{"pairKey","one|author"},{"infoHash",A},{"title","One"},
                       {"author","Author"},{"workId",workId},{"bookId","reader-id"},
                       {"audiosiloRecordingId","recording-123"}};
   books.downloadRecording(request);
   request["workId"]="different-work";
   books.downloadRecording(request);
   QCOMPARE(books.activeDownloads().size(),1);
   QCOMPARE(books.activeDownloads()[0].toMap().value("workId").toString(),workId);
   QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
   QCOMPARE(done[0][0].toString(),key);
   QCOMPARE(engine.adds,QList<QString>{A});
   QCOMPARE(books.downloadedAudiobooks()[0].toMap().value("workId").toString(),workId);
   QCOMPARE(pairing.getPairing("reader-id").value("recordingKey").toString(),key);
   QVERIFY(pairing.getPairing(workId).isEmpty());
  }
  AudiobookDownloader restarted(&nam,nullptr);
  QCOMPARE(restarted.downloadedAudiobooks().size(),1);
  const QVariantMap downloaded=restarted.downloadedAudiobooks()[0].toMap();
  QCOMPARE(downloaded.value("workId").toString(),workId);
  QCOMPARE(downloaded.value("bookId").toString(),"reader-id");
  QCOMPARE(restarted.recordingsForWork("one|author").size(),1);
  QCOMPARE(restarted.recordingsForWork("one|author")[0].toMap().value("workId").toString(),workId);
 }
 void failedRecordingRetainsCatalogueWorkIdentity() {
  FakeEngine engine;
  engine.manifests[A]={QJsonObject{{"index",0},{"name","cover.jpg"},{"size",1}}};
  QNetworkAccessManager nam;
  AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy failed(&books,&AudiobookDownloader::failed);
  books.downloadRecording({{"pairKey","one|author"},{"infoHash",A},{"title","One"},
                           {"author","Author"},{"workId","work-456"}});
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,1000);
  QCOMPARE(books.activeDownloads().size(),1);
  const QVariantMap row=books.activeDownloads()[0].toMap();
  QCOMPARE(row.value("state").toString(),"failed");
  QCOMPARE(row.value("workId").toString(),"work-456");
  QVERIFY(books.downloadedAudiobooks().isEmpty());
 }
 void cancellingStalledSmartAttemptInvalidatesFallback() {
  FakeEngine engine;
  QNetworkAccessManager nam;
  AudiobookDownloader books(&nam, nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine, {60, 60, 5}));
  QSignalSpy failed(&books, &AudiobookDownloader::failed);
  const QString key = "one|author#as:edition";
  const QString intent = "smart-original";
  QVariantMap request{{"pairKey", "one|author"}, {"recordingKey", key}, {"infoHash", A},
                      {"title", "One"}, {"author", "Author"}, {"workId", "one"},
                      {"sourceKind", "abb"}, {"sourceRef", "original"}};
  QVERIFY(books.downloadRecording(request, intent));
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(), 1, 1000);
  const QVariantMap stalled = books.activeDownloads().first().toMap();
  QCOMPARE(stalled.value("smartIntent").toString(), intent);
  const QString attempt = stalled.value("attempt").toString();

  request["infoHash"] = B;
  request["sourceRef"] = "alternate";
  QVERIFY(!books.replaceStalledDownload(key, attempt, request, "smart-unrelated"));
  auto otherEdition = request;
  otherEdition["recordingKey"] = "one|author#as:other-edition";
  QVERIFY(!books.replaceStalledDownload(key, attempt, otherEdition, intent));
  books.cancelDownload(key);
  QVERIFY(books.activeDownloads().isEmpty());
  QVERIFY(!books.replaceStalledDownload(key, attempt, request, intent));
  QCOMPARE(engine.adds, QList<QString>{A});
 }

 void stalledRecordingCanBeReplaced_data() {
  QTest::addColumn<bool>("catalogue");
  QTest::addColumn<bool>("bundle");
  QTest::newRow("file list, title and author") << false << false;
  QTest::newRow("file list, catalogue recording") << true << false;
  QTest::newRow("bundle kept independent of catalogue recording") << true << true;
 }

 void stalledRecordingCanBeReplaced() {
  QFETCH(bool, catalogue);
  QFETCH(bool, bundle);
  QTemporaryDir root;
  QVERIFY(root.isValid());
  AudioPairingStore pairing(root.path()+"/pairs.ini");
  FakeEngine engine;
  engine.manifests[B] = engine.manifests[C] = FakeEngine::mixed();
  QNetworkAccessManager nam;
  AudiobookDownloader books(&nam, nullptr);
  books.setPairing(&pairing);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine, {60, 60, 5}));
  bool enabled = true;
  books.setSourceEnabledCheck([&enabled] { return enabled; });
  QSignalSpy finished(&books, &AudiobookDownloader::finished);
  QSignalSpy failed(&books, &AudiobookDownloader::failed);
  const QString pairKey = "one|author";
  const QString edition = "recording-123";
  const QString workId = catalogue ? "work-456" : "";
  const QString firstKey = pairKey + (catalogue ? "#as:" + edition : "#src:" + A);
  const QString nextKey = bundle ? "bundle#src:" + B
     : pairKey + (catalogue ? "#as:" + edition : "#src:" + B);
  if (catalogue) {
   books.downloadRecording({{"pairKey", pairKey}, {"recordingKey", firstKey}, {"infoHash", A}, {"title", "One"},
                            {"author", "Author"}, {"workId", workId}, {"sourceKind", "abb"},
                            {"sourceRef", "original"}, {"bookId", "reader-id"}, {"bookPath", "/fixture/book.epub"}});
  } else {
   books.downloadAudiobook(pairKey, A, "One", "Author", "reader-id", "/fixture/book.epub");
  }
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(), 1, 1000);
  QCOMPARE(books.activeDownloads().size(), 1);
  const QVariantMap stall = books.activeDownloads().first().toMap();
  const QString attempt = stall.value("attempt").toString();
  QVERIFY(!attempt.isEmpty());
  QCOMPARE(stall.value("id").toString(), firstKey);
  QCOMPARE(stall.value("pairKey").toString(), pairKey);
  QCOMPARE(stall.value("workId").toString(), workId);
  QCOMPARE(stall.value("infoHash").toString(), A);
  QCOMPARE(stall.value("stallPhase").toString(), "file-list");
  QCOMPARE(stall.value("received").toInt(), 0);
  QCOMPARE(stall.value("total").toInt(), 0);

  // Add an owned copy before replacing the failed release. Its files must survive.
  engine.autoComplete = true;
  const QString ownedKey = pairKey + "#src:" + C;
  books.downloadAudiobook(pairKey, C, "One", "Author");
  QTRY_COMPARE_WITH_TIMEOUT(finished.size(), 1, 1000);
  const QStringList ownedFiles = books.localFiles(ownedKey);
  QVERIFY(!ownedFiles.isEmpty());

  QVariantMap alternate{{"pairKey", pairKey}, {"workId", workId}, {"recordingKey", nextKey},
                        {"infoHash", B}, {"title", bundle ? "Trilogy" : "One"}, {"author", "Author"},
                        {"sourceKind", "abb"}, {"sourceRef", "alternate"}};
  if (bundle) {
   alternate.insert("bundle", true);
   alternate.insert("bookId", "reader-id");
   alternate.insert("bookPath", "/fixture/book.epub");
   auto wrongKey = alternate;
   wrongKey["recordingKey"] = firstKey;
   QVERIFY(!books.replaceStalledDownload(firstKey, attempt, wrongKey));
   auto wrongRecording = alternate;
   wrongRecording["audiosiloRecordingId"] = edition;
   QVERIFY(!books.replaceStalledDownload(firstKey, attempt, wrongRecording));
  }
  QVERIFY(!books.replaceStalledDownload(firstKey, attempt + "0", alternate));
  auto wrongBook = alternate;
  wrongBook["pairKey"] = "two|author";
  QVERIFY(!books.replaceStalledDownload(firstKey, attempt, wrongBook));
  auto sameRelease = alternate;
  sameRelease["infoHash"] = A;
  QVERIFY(!books.replaceStalledDownload(firstKey, attempt, sameRelease));
  auto owned = alternate;
  owned["infoHash"] = C;
  owned["recordingKey"] = ownedKey;
  QVERIFY(!books.replaceStalledDownload(firstKey, attempt, owned));
  enabled = false;
  QVERIFY(!books.replaceStalledDownload(firstKey, attempt, alternate));
  QCOMPARE(books.activeDownloads().first().toMap().value("attempt").toString(), attempt);
  enabled = true;

  QVERIFY(books.replaceStalledDownload(firstKey, attempt, alternate));
  QVERIFY(!books.replaceStalledDownload(firstKey, attempt, alternate));
  QTRY_COMPARE_WITH_TIMEOUT(finished.size(), 2, 1000);
  QCOMPARE(finished.last().first().toString(), nextKey);
  QVERIFY(books.activeDownloads().isEmpty());
  QCOMPARE(engine.adds, (QList<QString>{A, C, B}));
  QCOMPARE(books.localFiles(ownedKey), ownedFiles);
  if (bundle) {
   QVERIFY(pairing.getPairing("reader-id").isEmpty());
   QVariantMap item;
   for (const auto& entry : books.downloadedAudiobooks()) {
    const auto row = entry.toMap();
    if (row.value("recordingKey").toString() == nextKey) item = row;
   }
   QCOMPARE(item.value("title").toString(), "Trilogy");
   QVERIFY(item.value("bundle").toBool());
   QVERIFY(item.value("pairKey").toString().isEmpty());
   QVERIFY(item.value("workId").toString().isEmpty());
  } else {
   QCOMPARE(pairing.getPairing("reader-id").value("recordingKey").toString(), nextKey);
   QCOMPARE(pairing.getPairing("reader-id").value("bookPath").toString(), "/fixture/book.epub");
  }
 }

 void distinctRecordingsAndDeletion_data() {
  QTest::addColumn<bool>("managed");
  QTest::newRow("profile storage") << false;
  QTest::newRow("movable download storage") << true;
 }

 void distinctRecordingsAndDeletion() {
  QFETCH(bool, managed);
  QTemporaryDir location;
  QVERIFY(location.isValid());
  const QString jobPaths = QDir(location.path()).filePath("job-paths.json");
  const auto clearLocation = qScopeGuard([managed] {
   if (!managed) return;
   auto& state = DownloadMediaPaths::state();
   const QMutexLocker lock(&state.mutex);
   state.enabled = false;
   state.root.clear();
   state.knownLocations.clear();
   state.reserved.clear();
   state.reservationFile.clear();
   state.jobPaths.clear();
  });
  if (managed) {
   DownloadMediaPaths::install(location.path(), {}, {});
   DownloadMediaPaths::loadJobPaths(jobPaths);
  }
  FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.manifests[B]=FakeEngine::mixed();engine.autoComplete=true;
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished);
  books.downloadAudiobook("one|author",A,"One","Author");
  QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
  books.downloadAudiobook("one|author",B,"One","Author");
  QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,1000);
  const QString ka="one|author#src:"+A,kb="one|author#src:"+B;
  const QString first=books.localAudiobook(ka),second=books.localAudiobook(kb);
  QVERIFY(!first.isEmpty());QVERIFY(!second.isEmpty());QVERIFY(first!=second);
  if (managed) {
   QVERIFY(DownloadMediaPaths::isWithin(location.path(), first));
   QVERIFY(DownloadMediaPaths::isWithin(location.path(), second));
   QFile reservations(jobPaths);
   QVERIFY(reservations.open(QIODevice::ReadOnly));
   const auto paths = QJsonDocument::fromJson(reservations.readAll()).object();
   QCOMPARE(paths.value("audiobook:" + ka).toString(), QFileInfo(first).path());
   QCOMPARE(paths.value("audiobook:" + kb).toString(), QFileInfo(second).path());
  }
  QCOMPARE(books.recordingsForWork("one|author").size(),2);
  QCOMPARE(books.localFiles(ka).size(),2);QCOMPARE(books.localFiles(kb).size(),2);
  QVERIFY(books.deleteAudiobook(ka).value("success").toBool());
  QVERIFY(books.localFiles(ka).isEmpty());QCOMPARE(books.localFiles(kb).size(),2);
  QCOMPARE(books.recordingsForWork("one|author").size(),1);
 }
 void recordingDefaultAndRecentPlay() {
  FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.manifests[B]=FakeEngine::mixed();engine.autoComplete=true;
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished);
  books.downloadAudiobook("same|author",A,"Same","Author");QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
  books.downloadAudiobook("same|author",B,"Same","Author");QTRY_COMPARE_WITH_TIMEOUT(done.size(),2,1000);
  const QString ka="same|author#src:"+A,kb="same|author#src:"+B;
  QCOMPARE(books.resolveRecordingKey("same|author"),QString());
  QVERIFY(books.markRecordingPlayed(kb));QCOMPARE(books.resolveRecordingKey("same|author"),kb);
  QVERIFY(books.setDefaultRecording("same|author",ka));
  QCOMPARE(books.resolveRecordingKey("same|author"),ka);
  QVERIFY(!books.setDefaultRecording("other|author",kb));
  QCOMPARE(books.localFiles("same|author"),books.localFiles(ka));
  QVERIFY(books.deleteAudiobook(ka).value("success").toBool());
  QCOMPARE(books.resolveRecordingKey("same|author"),kb);
 }
 void legacyIndexKeepsBarePairKey() {
  const QString appDir=QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
  const QString dir=appDir+"/audiobooks/legacy";QVERIFY(QDir().mkpath(dir));
  const QString path=dir+"/chapter.mp3";
  QFile audio(path);QVERIFY(audio.open(QIODevice::WriteOnly));audio.write("fixture");audio.close();
  const QJsonObject legacy{{"dir",dir},{"title","Legacy"},{"author","Writer"},
                           {"bytes",7},{"addedAt",1234},{"files",QJsonArray{path}}};
  QFile f(appDir+"/audiobooks/index.json");QVERIFY(f.open(QIODevice::WriteOnly));
  f.write(QJsonDocument(QJsonObject{{"legacy|writer",legacy}}).toJson());f.close();
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  QCOMPARE(books.resolveRecordingKey("legacy|writer"),"legacy|writer");
  QCOMPARE(books.localFiles("legacy|writer"),QStringList{path});
  QCOMPARE(books.recordingsForWork("legacy|writer").size(),1);
  QCOMPARE(books.recordingsForWork("legacy|writer")[0].toMap().value("recordingKey").toString(),"legacy|writer");
  QVERIFY(books.downloadedAudiobooks()[0].toMap().value("workId").toString().isEmpty());
 }
 void legacyAndModernRecordingCoexistWithoutImplicitPreference() {
  const QString root=QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
  const QString dir=root+"/audiobooks/old";QVERIFY(QDir().mkpath(dir));
  const QString file=dir+"/narration.mp3";
  QFile f(file);QVERIFY(f.open(QIODevice::WriteOnly));f.write("legacy");f.close();
  const QJsonObject old{{"dir",dir},{"title","Old"},{"author","Writer"},
                        {"files",QJsonArray{file}}};
  QFile index(root+"/audiobooks/index.json");
  QVERIFY(index.open(QIODevice::WriteOnly));
  index.write(QJsonDocument(QJsonObject{{"old|writer",old}}).toJson());index.close();
  FakeEngine engine;engine.manifests[A]=FakeEngine::mixed();engine.autoComplete=true;
  QNetworkAccessManager nam;AudiobookDownloader books(&nam,nullptr);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished);
  books.downloadAudiobook("old|writer",A,"Old","Writer");
  QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
  const QString modern="old|writer#src:"+A;
  QCOMPARE(books.recordingsForWork("old|writer").size(),2);
  QCOMPARE(books.resolveRecordingKey("old|writer"),QString());
  QVERIFY(books.setDefaultRecording("old|writer","old|writer"));
  QCOMPARE(books.resolveRecordingKey("old|writer"),"old|writer");
  QVERIFY(books.markRecordingPlayed(modern));
  QCOMPARE(books.resolveRecordingKey("old|writer"),"old|writer");
  QVERIFY(books.deleteAudiobook("old|writer").value("success").toBool());
  QCOMPARE(books.resolveRecordingKey("old|writer"),modern);
  QCOMPARE(books.localFiles(modern).size(),2);
 }
 void manualSyncPointsSurviveRecordingChangesAndStoreReload() {
  QTemporaryDir root;
  QVERIFY(root.isValid());
  const QString path = root.filePath("pairs.ini");
  const QString bookId = "ebook";
  const QString firstRecording = "work#src:first";
  const QString secondRecording = "work#src:second";
  const QVariantMap point{{"cfi", "epubcfi(/6/4!/4/2:8)"}, {"fileIndex", 1}, {"position", 71.25}};
  const QVariantMap points{{firstRecording, point}};
  {
   AudioPairingStore store(path);
   store.savePairing(bookId, {{"recordingKey", firstRecording}, {"manualSyncPoints", points}});
   store.savePairing(bookId, {{"detached", true}});
   store.savePairing(bookId, {{"recordingKey", secondRecording}});
  }
  AudioPairingStore reopened(path);
  const auto recording = reopened.getPairing(bookId);
  QCOMPARE(recording.value("recordingKey").toString(), secondRecording);
  QCOMPARE(recording.value("manualSyncPoints").toMap(), points);
  QVERIFY(reopened.getPairing("another-ebook").isEmpty());
 }

 void bundleNeverAttachesToWork() {
  FakeEngine engine;engine.manifests[C]=FakeEngine::mixed();engine.autoComplete=true;
  QTemporaryDir root(evidence+"/bundle-XXXXXX");QVERIFY(root.isValid());
  QNetworkAccessManager nam;AudioPairingStore pairing(root.path()+"/pairs.ini");
  AudiobookDownloader books(&nam,nullptr);books.setPairing(&pairing);
  books.setTorrentTransport(new AudiobookTorrentTransport(&engine,{300,300,5}));
  QSignalSpy done(&books,&AudiobookDownloader::finished);
  books.downloadRecording({{"pairKey","one|author"},{"infoHash",C},{"title","Books 1-4"},
                           {"author","Author"},{"bookId","reader-id"},{"workId","work-456"},{"bundle",true},
                           {"sourceKind","abb"},{"sourceRef","bundle-post"}});
  QTRY_COMPARE_WITH_TIMEOUT(done.size(),1,1000);
  const QString key="bundle#src:"+C;
  QCOMPARE(done[0][0].toString(),key);
  QCOMPARE(books.localFiles(key).size(),2);
  QCOMPARE(books.recordingsForWork("one|author").size(),0);
  QCOMPARE(books.downloadedAudiobooks()[0].toMap().value("bundle").toBool(),true);
  QVERIFY(!books.downloadedAudiobooks()[0].toMap().contains("workId"));
  AudiobookDownloader restarted(&nam,nullptr);
  QCOMPARE(restarted.downloadedAudiobooks().size(),1);
  QVERIFY(!restarted.downloadedAudiobooks()[0].toMap().contains("workId"));
  QVERIFY(pairing.getPairing("reader-id").isEmpty());
 }
 void desktopHttpErrorsAreHonest() {
  QTcpServer server; QVERIFY(server.listen(QHostAddress::LocalHost));
  connect(&server,&QTcpServer::newConnection,&server,[&] { auto s=server.nextPendingConnection(); connect(s,&QTcpSocket::readyRead,s,[s] { s->readAll();s->write("HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");s->disconnectFromHost(); });connect(s,&QTcpSocket::disconnected,s,&QObject::deleteLater); });
  stubStreamUrl=QString("http://127.0.0.1:%1/stream/opaque").arg(server.serverPort());
  QNetworkAccessManager nam; StreamServer stream; AudiobookDownloader books(&nam,&stream);
  QSignalSpy failed(&books,&AudiobookDownloader::failed);
  books.downloadAudiobook("synthetic|author",QString(40,'a'),"Synthetic","Author");
  QTRY_COMPARE_WITH_TIMEOUT(failed.size(),1,9000);
  QVERIFY(failed[0][1].toString().contains("405"));
  QVERIFY(!failed[0][1].toString().contains("no peers"));
 }
};
int main(int argc,char**argv) { QCoreApplication app(argc,argv); app.setOrganizationName("ColosseumNetworkTests");app.setApplicationName("audiobook-transport-"+QString::number(app.applicationPid()));QStandardPaths::setTestModeEnabled(true); Tests tests;return QTest::qExec(&tests,argc,argv); }
#include "test.moc"
