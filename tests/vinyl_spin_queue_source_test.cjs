// Executes the production QML functions, with only native queue/source boundaries mocked.
// Run from any directory: node tests/vinyl_spin_queue_source_test.cjs
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm"),assert=require("node:assert/strict");
const root=path.resolve(__dirname,"..");
const runtimePath="qml/vinyl/VinylRuntime.qml", sessionPath="qml/vinyl/VinylLiveSession.qml";
const runtime=fs.readFileSync(path.join(root,runtimePath),"utf8");
const sessionSource=fs.readFileSync(path.join(root,sessionPath),"utf8");
function extract(source,name){
    const lines=source.split(/\r?\n/);
    const start=lines.findIndex(line=>line.startsWith("    function "+name+"("));
    assert(start>=0,"Missing source function: "+name);
    if(lines[start].trimEnd().endsWith("}"))return lines[start];
    const end=lines.findIndex((line,i)=>i>start && /^    }\s*$/.test(line));
    assert(end>start,"Cannot find end of "+name);
    return lines.slice(start,end+1).join("\n");
}
function install(ctx,source,names){
    for(const name of names)vm.runInContext(extract(source,name),ctx,{filename:name+".qml.js"});
}
let queue=[],index=-1,replacements=0,registered=[],calls=[],cancels=[],serial=0,occurrence=0,refuseRequest=false,events=[];
function occurrences(rows){
    return Array.from(rows,(row,index)=>{
        const {editionRow,...entry}=row;
        if(editionRow!==undefined){
            assert(editionRow>=0 && editionRow<index);
            entry.edition=rows[editionRow].edition;
            assert(entry.edition);
        }
        return {...entry,queueId:"queue-"+(++occurrence)};
    });
}
const sessionCtx=vm.createContext({
    profileActive:true,shuttingDown:false,browseError:"",
    sourceState:"playing",
    creditGroups:()=>[],formatTime:String,
    snapshot(){},manualPlaybackStarted(){},cancelQueueRequest(){},universeTrailerPlayback:null,
    refreshSource(rows){registered=Array.from(rows || queue,r=>r.trackId);},
    backend:{
        replaceRows(rows,at,shuffle){assert(!shuffle);queue=occurrences(rows);index=at;replacements++;events.push("play:"+queue[index].trackId);return true;},
        appendRows(rows,playNext){assert(!playNext);queue.push(...occurrences(rows));return true;},
        moveQueue(from,to){const active=queue[index].queueId;queue.splice(to,0,queue.splice(from,1)[0]);index=queue.findIndex(row=>row.queueId===active);},
        next(delta){const at=index+delta;if(at>=0&&at<queue.length)index=at;},
        radioContext:{}
    }
});
Object.defineProperty(sessionCtx,"queue",{get:()=>queue});
install(sessionCtx,sessionSource,["plainData","albumData","validAlbum","normalize","rowFor","editionRows","rowsForBackend","playableRows","albumTrackRow","albumEdition","trackRow","rowsForSongs","playHomeSongs","appendHomeSongs","appendRows","moveQueue","playAlbum","next","restoreMusicBeforeQueueEdit"]);
const provider={
    request(lane,operation,value,options){events.push("lookup:"+value);if(refuseRequest)return -1;const id=++serial;calls.push({id,lane,operation,value,options});return id;},
    cancel(lane){cancels.push(lane);}
};
const session={source:provider,profileGeneration:1,profileActive:true,shuttingDown:false,
    unavailableCatalogueIds:{},failedCatalogueOpenIds:{},cancelBrowse(){},
    markCatalogueUnavailable(id){this.unavailableCatalogueIds[id]=true;},
    markCatalogueOpenFailed(id,failed){this.failedCatalogueOpenIds[id]=failed;}
};
for(const name of ["plainData","albumData","validAlbum","albumTrackRow","albumEdition","playHomeSongs","appendHomeSongs","moveQueue","playAlbum","next"])
    session[name]=(...args)=>sessionCtx[name](...args);
Object.defineProperty(session,"browseError",{get:()=>sessionCtx.browseError,set:v=>{sessionCtx.browseError=v;}});
Object.defineProperties(session,{queue:{get:()=>queue},activeQueueRow:{get:()=>queue[index] || null}});
session.shuffleEnabled=false;
const scope={session,homeActivationAllowed:true,canEnterVinyl:true,visible:true,lifecycleActive:true,
    page:"home",searchOpen:false,artistSearchOpen:false,world:{currentTab:"home",listKey:""},
    worldData:{findAlbum:()=>undefined},Presentation:{kind:item=>item.kind},pendingDiscoverItem:null,
    pendingSpinRequest:null,browseSpinContext:null,browsingSong:false,pendingAlbumRoute:null,
    qsTr:s=>s,Qt:{callLater(){}},pushRoute(){},parkFocus(){},resetUnavailableSession(){},
    browseSong:{album:{},trackIndex:0,editionId:""}
};
Object.defineProperty(scope.browseSong,"playingTrack",{get(){return this.album.tracks[this.trackIndex];}});
scope.browseSong.play=function(){session.playAlbum(this.album,this.trackIndex,this.editionId);};
scope.root=scope;
const ctx=vm.createContext(scope);
sessionCtx.manualPlaybackStarted=()=>{if(typeof scope.cancelSpinRequest==="function")scope.cancelSpinRequest();};
install(ctx,runtime,["performHomeRecordAction","activateHomeItem","spinSongEntry","spinCatalogueCard","spinItemEligible","requestSpinMatch","startSpinSongAction","startSpinRequest","cancelSpinRequest","failSpinRequest","finishSpinSelection","spinQueueKey","advanceSpinRequest","insertSpinNeighbor","acceptSpinResolution","playBrowsedSong","cancelDiscoverItem","showBrowseSong"]);
function cards(count){
    return Array.from({length:count},(_,i)=>({id:"card-"+i,kind:"songs",title:"Spin "+i,trackIndex:0,
        record:{id:"album-"+i,title:"Spin "+i,origin:"youtube-music",artists:["Artist"],
            tracks:[{id:"track-"+i,title:"Spin "+i,videoId:"SPIN"+String(i).padStart(7,"0"),available:true,seconds:120}]}}));
}
function ids(){return queue.map(row=>row.trackId);}
function selected(){return queue[index]?.trackId;}
function reset(){queue=[];index=-1;replacements=0;registered=[];calls=[];cancels=[];events=[];refuseRequest=false;scope.page="home";scope.browsingSong=false;scope.browseSpinContext=null;scope.pendingDiscoverItem=null;scope.pendingSpinRequest=null;scope.searchOpen=false;scope.world.currentTab="home";session.profileGeneration=1;session.source=provider;session.shuffleEnabled=false;session.browseError="";session.unavailableCatalogueIds={};session.failedCatalogueOpenIds={};}
let list=cards(3);
ctx.activateHomeItem(list[1],"play");
assert.deepEqual(ids(),["track-1"]);assert.equal(index,0);
session.next(1);assert.equal(selected(),"track-1");
session.next(-1);assert.equal(selected(),"track-1");
console.log("PASS unchanged generic Home single-record route: one row (mock native backend)");
const binding=runtime.match(/    readonly property bool spinRequestAllowed: \{([\s\S]*?)\n    \}/);
assert(binding,"missing gate");
vm.runInContext("function computeSpinRequestAllowed(){"+binding[1]+"\n}",ctx);
Object.defineProperty(scope,"spinRequestAllowed",{get:()=>ctx.computeSpinRequestAllowed()});
reset();list=cards(14);list[11].available=false;
ctx.startSpinSongAction(list,12,"play");
assert.equal(index,11);assert.equal(queue.length,13);assert.equal(selected(),"track-12");assert.deepEqual(registered,ids());
assert.equal(calls.length,0);
session.next(1);assert.equal(selected(),"track-13");
session.next(-1);assert.equal(selected(),"track-12");
session.next(-1);assert.equal(selected(),"track-10");
console.log("PASS 13/14 known rows in displayed order, selected index, source registration, Next/Previous across page boundary; zero catalogue lookups");
reset();list=cards(3);session.playAlbum(list[0].record,0);
ctx.startSpinSongAction(list,1,"open");
assert.equal(scope.page,"song");assert(scope.browsingSong);assert.equal(scope.browseSong.trackIndex,0);
assert.equal(selected(),"track-0");assert.equal(replacements,1);
ctx.playBrowsedSong();assert.deepEqual(ids(),["track-0","track-1","track-2"]);
assert.equal(selected(),"track-1");assert.equal(scope.browsingSong,false);
session.next(1);assert.equal(selected(),"track-2");
session.next(-1);assert.equal(selected(),"track-1");
console.log("PASS open keeps existing queue; Play installs captured Spin order at selected track; page follows playback");
function external(i){return {id:"wrapper-"+i,kind:"song",requiresResolution:true,catalogueItem:{id:"lastfm:songs:"+i,kind:"songs",catalogueCard:true,source:"lastfm",title:"Song "+i,artist:"Artist",sourceIds:{id:"id-"+i},hints:{artists:["Artist"]}}};}
function match(call,record){ctx.acceptSpinResolution(call.id,{version:1,id:call.value,kind:"songs",matched:true,record},"");}
function assertQueue(expected,at){assert.deepEqual(ids(),expected);assert.equal(index,at);assert.equal(selected(),expected[at]);}
reset();list=cards(5);list[0]=external(0);list[4]=external(4);
ctx.startSpinSongAction(list,2,"play");
const known=["track-1","track-2","track-3"],active=session.activeQueueRow.queueId;
assertQueue(known,1);assert.equal(calls.length,1);
assert.deepEqual(events,["play:track-2","lookup:lastfm:songs:0"]);
ctx.acceptSpinResolution(calls[0].id,{},"Provider timeout");
assert.equal(calls.length,2);
ctx.acceptSpinResolution(calls[1].id,{version:0,id:calls[1].value,kind:"songs",matched:true},"");
assertQueue(known,1);assert.equal(session.activeQueueRow.queueId,active);assert.equal(replacements,1);
assert.equal(scope.pendingSpinRequest,null);assert.equal(session.browseError,"");
assert.equal(session.failedCatalogueOpenIds[calls[0].value],true);assert.equal(session.failedCatalogueOpenIds[calls[1].value],true);
assert.equal(session.unavailableCatalogueIds[calls[0].value],undefined);
session.next(-1);assertQueue(known,0);session.next(1);assertQueue(known,1);session.next(1);assertQueue(known,2);
console.log("PASS unrelated provider timeout and malformed reply occur after selection; existing occurrence and all known neighbors retained, Previous/Next correct");
reset();const five=cards(5);list=five.slice();list[1]=external(1);list[2]=external(2);list[3]=external(3);
session.playAlbum(five[0].record,0);
ctx.startSpinSongAction(list,2,"play");
assert.equal(calls.length,1);assert.equal(calls[0].value,list[2].catalogueItem.id);assertQueue(["track-0"],0);
assert.deepEqual(JSON.parse(JSON.stringify(calls[0].options)),{item:list[2].catalogueItem});
match(calls[0],five[2].record);
assertQueue(["track-0","track-2","track-4"],1);const selectedOccurrence=session.activeQueueRow.queueId;
assert.equal(calls[1].value,list[1].catalogueItem.id);
match(calls[1],five[1].record);assertQueue(["track-0","track-1","track-2","track-4"],2);
assert.equal(session.activeQueueRow.queueId,selectedOccurrence);
assert.equal(calls[2].value,list[3].catalogueItem.id);
match(calls[2],five[3].record);const ordered=["track-0","track-1","track-2","track-3","track-4"];
assertQueue(ordered,2);assert.equal(session.activeQueueRow.queueId,selectedOccurrence);assert.equal(replacements,2);
session.next(-1);assertQueue(ordered,1);session.next(1);assertQueue(ordered,2);session.next(1);assertQueue(ordered,3);
assert.equal(scope.pendingSpinRequest,null);
console.log("PASS selected external card resolves first; canonical append/move preserves active occurrence and displayed order");
reset();list=cards(3);list[1]=external(1);session.playAlbum(list[0].record,0);
const old=session.activeQueueRow.queueId;ctx.startSpinSongAction(list,1,"play");
ctx.acceptSpinResolution(calls[0].id,{},"Provider timeout");
assertQueue(["track-0"],0);assert.equal(session.activeQueueRow.queueId,old);
assert.equal(replacements,1);assert.match(session.browseError,/could not be prepared/);assert.equal(scope.pendingSpinRequest,null);
ctx.startSpinSongAction(list,1,"play");
ctx.acceptSpinResolution(calls[1].id,{version:1,id:calls[1].value,kind:"songs",matched:false},"");
assertQueue(["track-0"],0);assert.equal(session.activeQueueRow.queueId,old);assert.match(session.browseError,/unavailable/);
console.log("PASS selected timeout and confirmed miss preserve previous occurrence and report distinct failure");
reset();list=cards(4);list[0]=external(0);list[3]=external(3);refuseRequest=true;
ctx.startSpinSongAction(list,1,"play");assertQueue(["track-1","track-2"],0);assert.equal(scope.pendingSpinRequest,null);assert.equal(session.browseError,"");
console.log("PASS rejected optional requests leave known queue and selection intact");
reset();list=cards(3);const first=list[0].record;list[0]=external(0);
ctx.startSpinSongAction(list,1,"play");assertQueue(["track-1","track-2"],0);session.next(1);
assert.equal(scope.spinRequestAllowed,false);match(calls[0],first);assertQueue(["track-1","track-2"],1);
ctx.cancelSpinRequest();assert.equal(scope.pendingSpinRequest,null);
console.log("PASS late optional match cannot edit the queue after transport changes the active occurrence");
for (const changed of ["source","profile"]) {
    reset();list=cards(3);const unresolved=list[0].record;list[0]=external(0);
    ctx.startSpinSongAction(list,1,"play");const oldCall=calls[0],oldOccurrence=session.activeQueueRow.queueId;
    if (changed==="source") session.source={request(){throw Error("stale source request");},cancel(){throw Error("wrong source cancelled");}};
    else session.profileGeneration++;
    assert.equal(scope.spinRequestAllowed,false);
    match(oldCall,unresolved);assertQueue(["track-1","track-2"],0);
    assert.equal(session.activeQueueRow.queueId,oldOccurrence);
    ctx.cancelSpinRequest();assert.deepEqual(cancels,["catalogue-item"]);assert.equal(scope.pendingSpinRequest,null);
}
console.log("PASS stale background source and profile completions cannot insert; cancellation reaches original source");
reset();list=cards(3);const record=list[1].record;list[1]=external(1);
ctx.startSpinSongAction(list,1,"open");assert.equal(calls.length,1);
ctx.acceptSpinResolution(calls[0].id,{version:1,id:list[1].catalogueItem.id,kind:"songs",matched:true,record},"");
assert.equal(scope.page,"song");assert.equal(queue.length,0);
ctx.playBrowsedSong();assert.deepEqual(ids(),["track-0","track-1","track-2"]);assert.equal(selected(),"track-1");assert.equal(calls.length,1);
console.log("PASS resolved catalogue Open is browse-only; Play reuses resolved selected identity");
reset();list=cards(3);session.playAlbum(list[0].record,0);list[1]=external(1);
ctx.startSpinSongAction(list,1,"play");const pendingId=calls[0].id;session.profileGeneration++;
assert.equal(scope.spinRequestAllowed,false);
ctx.acceptSpinResolution(pendingId,{version:1,id:list[1].catalogueItem.id,kind:"songs",matched:true,record},"");
assert.equal(selected(),"track-0");assert.equal(replacements,1);
ctx.cancelSpinRequest();assert.equal(scope.pendingSpinRequest,null);assert.deepEqual(cancels,["catalogue-item"]);
console.log("PASS stale profile completion cannot replace existing queue; cancellation targets existing lane (reactive QML binding not exercised)");
reset();list=cards(3);session.playAlbum(list[0].record,0);list[1].available=false;
ctx.startSpinSongAction(list,1,"play");assert.equal(replacements,1);assert.equal(selected(),"track-0");
reset();list=cards(3);list[1].trackId="incorrect";ctx.startSpinSongAction(list,1,"play");assert.equal(replacements,0);
console.log("PASS unavailable/stale selected track never starts another row");
reset();list=cards(3);ctx.activateHomeItem(list[1],"play");assert.deepEqual(ids(),["track-1"]);
reset();const multi=cards(1)[0].record;multi.tracks.push({id:"album-second",title:"Second",seconds:100});
ctx.activateHomeItem({kind:"albums",id:"album",record:multi,resumeTrack:2},"play");assert.deepEqual(ids(),["track-0","album-second"]);assert.equal(selected(),"album-second");
console.log("PASS generic Home song and album actions retain original behavior");
console.log("All source-level checks passed. Actual QML functions executed in Node with mocked native queue/provider. This does not qualify full application or native playback.");
