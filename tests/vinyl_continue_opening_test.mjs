import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const main=fs.readFileSync(new URL('../qml/Main.qml',import.meta.url),'utf8');
const adapter=fs.readFileSync(new URL('../qml/vinyl/VinylLiveSession.qml',import.meta.url),'utf8');
function load(source,name,context) {
    const match=source.match(new RegExp('    function '+name+'\\(([^)]*)\\) \\{([\\s\\S]*?)\\n    \\}'));
    assert.ok(match, name);
    return vm.runInNewContext('(function('+match[1]+'){'+match[2]+'\n})',context);
}
function fixture() {
    const session={profileActive:true,shuttingDown:false,browseError:'',paused:true,
        queueIndex:0,queue:[{trackId:'old'}],playingEdition:{id:'old'},playingDisc:0,
        plainData:v=>v,refreshLibrary(){},editionSelected(){},snapshot(){},queueSerial:0,
        qsTr:s=>s,progressStore:{get:()=>({}),recent:()=>[]}};
    session.backend={
        checkpointSummary:r=>r.valid ? {row:{edition:{id:r.editionId || 'saved-edition'}}} : {},
        restoreCheckpoint(r) {
            if(!r.valid || r.rejected) return false;
            session.queue=[{trackId:r.trackId}];session.playingEdition={id:r.trackId};session.paused=true;
            return true;
        },
        restoreLegacy(rows,index) {session.queue=rows;session.queueIndex=index;session.paused=true;return true;}
    };
    session.rowFor=(edition,discIndex,trackIndex)=>({edition,discIndex,trackIndex,trackId:edition.discs[discIndex][trackIndex].id});
    session.restore=load(adapter,'restore',session);
    const win={vinylEnabled:true,vinylProfileActive:true,vinylShellGeneration:4,vinylResumeSerial:0,pendingVinylResume:null,
        pendingUniverseVinyl:null,vinylContinueOpenStates:{},worldStack:{current:''},currentSurface:'Home',
        continueSeeAllLayer:{active:true},vinylContinueOpenDeadline:{stop(){},restart(){}},ensureVinylOpenLoader(){},
        catalogueRouteSnapshot(){return JSON.stringify([win.currentSurface,win.continueSeeAllLayer.active]);},
        vinylWorld:{session,page:'home',canEnterVinyl:true},qsTr:s=>s,
        openWorld(medium){win.worldStack.current=medium;win.currentSurface=medium;}};
    win.win=win;
    for(const name of ['traceVinylResume','openVinylResume','hasPendingVinylResume','hasPendingUniverseVinyl',
        'applyVinylResume','vinylContinueOpenState','setVinylContinueOpenState','finishVinylContinueOpen',
        'cancelPendingVinylContinueOpen','closeContinueSeeAll'])win[name]=load(main,name,win);
    return {session,win};
}
const entry={id:'saved-edition',kind:'music',title:'Requested song',resume:{version:3,valid:true,trackId:'requested'}};
{
    const {win}=fixture();
    win.vinylWorld.canEnterVinyl=false;
    win.openVinylResume(entry,true);
    assert.equal(win.hasPendingVinylResume(),true,'incubation keeps the opening request');
    assert.equal(win.worldStack.current,'','incubation preserves the invoking world');
    assert.equal(win.continueSeeAllLayer.active,true);
    assert.equal(win.vinylContinueOpenState(entry,true),'pending');
    win.vinylWorld.canEnterVinyl=true;
    let pending=win.pendingVinylResume;const releasePages=[];
    Object.defineProperty(win,'pendingVinylResume',{get:()=>pending,set:value=>{pending=value;if(!value)releasePages.push(win.vinylWorld.page);}});
    win.applyVinylResume();assert.deepEqual(releasePages,['song'],'presentation releases only after committing requested destination');
    assert.equal(win.hasPendingVinylResume(),false);
    assert.equal(win.vinylContinueOpenState(entry,true),'');
    assert.equal(win.worldStack.current,'Vinyl');
    assert.equal(win.continueSeeAllLayer.active,false,'success removes the shared Continue cover');
}
for(const [resume,state] of [
    [{version:3,valid:false},'unavailable'],[{version:3,valid:true,rejected:true},'retry'],
    [{version:3,valid:true,editionId:'another-edition'},'unavailable'],
    [null,'unavailable'],[{version:99},'unavailable']
]) {
    const {session,win}=fixture();const item={...entry,resume};win.openVinylResume(item,true);
    assert.equal(session.paused,true);assert.equal(session.queue[0].trackId,'old');
    assert.equal(win.vinylWorld.page,'home');assert.equal(session.browseError,'');
    assert.equal(win.continueSeeAllLayer.active,true);
    assert.equal(win.worldStack.current,'');
    assert.equal(win.vinylContinueOpenState(item,true),state);
    assert.equal(win.vinylContinueOpenState(item,false),'','Play and cover retain separate states');
    assert.equal(win.pendingVinylResume,null,'failed request resolves visibly rather than starting old audio');
}
{
    const {session,win}=fixture();const progress=session.progressStore;
    session.progressStore=null;
    win.openVinylResume(entry,true);
    assert.equal(win.vinylContinueOpenState(entry,true),'retry');
    session.progressStore=progress;
    win.openVinylResume(entry,true);
    assert.equal(win.vinylContinueOpenState(entry,true),'');
    assert.equal(session.queue[0].trackId,'requested');
    assert.equal(session.paused,false);
}
{
    const {win}=fixture();
    const obsolete={...entry,updatedAt:1,resume:{version:99}};
    const replacement={...entry,updatedAt:2};
    win.openVinylResume(obsolete,true);
    assert.equal(win.vinylContinueOpenState(obsolete,true),'unavailable');
    assert.equal(win.vinylContinueOpenState(replacement,true),'');
    win.openVinylResume(replacement,true);
    assert.equal(win.worldStack.current,'Vinyl','a newly stored checkpoint can replace a terminal failure');
}
for(const play of [false,true]) {
    const {session,win}=fixture();win.openVinylResume(entry,play);
    assert.equal(session.queue[0].trackId,'requested');assert.equal(session.paused,!play);
    assert.equal(win.vinylWorld.page,play?'song':'album');assert.equal(session.browseError,'');
}
{
    const {win}=fixture();const world=win.vinylWorld;
    Object.assign(world,{browsingSong:true,searchOpen:true,artistSearchOpen:true});
    let pending=null,releaseState;
    Object.defineProperty(win,'pendingVinylResume',{get:()=>pending,set:value=>{
        pending=value;if(!value)releaseState=[world.browsingSong,world.searchOpen,world.artistSearchOpen,world.page];
    }});
    win.openVinylResume({...entry,id:'invalid-edition',resume:{version:99}},true);
    assert.deepEqual(releaseState,[true,true,true,'home'],'restore failure preserves prior browse/search state');
    win.openVinylResume(entry,true);
    assert.deepEqual(releaseState,[false,false,false,'song'],'successful restore clears stale browse/search context before presentation release');
}
{
    const {session,win}=fixture();
    win.pendingVinylResume={entry,play:true,generation:3};win.applyVinylResume();
    assert.equal(session.queue[0].trackId,'old');assert.equal(session.paused,true);
    win.pendingVinylResume={entry,play:true,generation:4};win.vinylProfileActive=false;win.applyVinylResume();
    assert.equal(session.paused,true);assert.equal(session.queue[0].trackId,'old');
    session.profileActive=false;assert.equal(session.restore(entry),false);
    session.profileActive=true;session.shuttingDown=true;assert.equal(session.restore(entry),false);
}
{
    const {session,win}=fixture();win.vinylWorld.canEnterVinyl=false;
    win.openVinylResume({...entry,id:'first-edition',resume:{version:3,valid:true,trackId:'first'}},true);
    assert.equal(win.hasPendingVinylResume(),true);assert.equal(session.queue[0].trackId,'old');
    win.openVinylResume(entry,false);win.vinylWorld.canEnterVinyl=true;win.applyVinylResume();
    assert.equal(session.queue[0].trackId,'requested');assert.equal(session.paused,true);
    assert.equal(win.vinylContinueOpenState({kind:'music',id:'first-edition'},true),'');
}
// Execute the production Loader initial-property setup and its live binding while
// simulating incubation: a request can arrive after setSource and before completion.
{
    const {win}=fixture();let initial;
    const thatObject={kind:'fixture-backdrop'};
    const hudHost={kind:'shell-hud'};
    win.vinylWorldFront=true;
    win.worldSourceFor=()=> 'VinylLiveWorld.qml';
    const setup=main.match(/                    var initialProperties = \{([\s\S]*?)                    active = true/);
    assert.ok(setup);
    vm.runInNewContext('(function(){var initialProperties = {'+setup[1]+'})',{
        win,worldStack:{current:'Vinyl'},mode:'Vinyl',wall:thatObject,vinylWall:thatObject,vinylWallImage:thatObject,
        worldLoader:{continuousVinylLoading:true},shellVinylHud:hudHost,Qt:{binding:f=>f},
        setSource:(_url,props)=>initial=props,active:false
    })();
    assert.equal(initial.shellHudHost,hudHost);
    assert.equal(initial.shellHudOutsideWorld(),false);
    win.vinylWorldFront=false;
    assert.equal(initial.shellHudOutsideWorld(),true);
    assert.strictEqual(initial.backdrop,thatObject);
    assert.equal(initial.homeLanding,true);assert.equal(initial.deferInitialRestore(),false);
    assert.equal(initial.resumePresentationPending(),false);
    win.vinylWorld=null;win.openVinylResume(entry,true);
    assert.equal(initial.deferInitialRestore(),true);
    assert.equal(initial.resumePresentationPending(),true,'presentation hold is provided before component completion');
    let restored=0;
    const completed=adapter.match(/Component.onCompleted: \{([^\n]*)\}/);
    const startup={restore(){restored++;},refreshLibrary(){},get deferInitialRestore(){return initial.deferInitialRestore();}};
    const finish=vm.runInNewContext('(function(){'+completed[1]+'})',startup);
    finish();assert.equal(restored,0,'explicit request defers the old session at completion');
    win.pendingVinylResume=null;assert.equal(initial.deferInitialRestore(),false,'cancellation releases startup defer');
    assert.equal(initial.resumePresentationPending(),false,'cancellation releases initial presentation binding');
    finish();assert.equal(restored,1,'ordinary completion still restores the default');
}
// Exercise the legacy migration and ordinary default restore production paths.
{
    const {session}=fixture();
    session.progressStore.get=()=>({kind:'music-session',id:'vinyl',resume:entry.resume});
    assert.equal(session.restore(),true);assert.equal(session.queue[0].trackId,'requested');
    const edition={discs:[[{id:'legacy'}]]};
    assert.equal(session.restore({resume:{version:1,queue:[0],edition,queueIndex:0,trackId:'legacy',position:8}}),true);
    assert.equal(session.queue[0].trackId,'legacy');assert.equal(session.paused,true);
    session.progressStore.get=()=>({kind:'music-session',id:'vinyl',resume:{version:2,queue:[],queueIndex:-1,position:0}});
    assert.equal(session.restore(),true);assert.equal(session.queue.length,0);
}
{
    const {session,win}=fixture();
    const registrations=[];
    session.libraryDirty=false;
    session.updateShownSaved=()=>{};
    session.refreshSource=()=>registrations.push({track:session.queue[0].trackId,paused:session.paused});
    session.refreshLibrary=load(adapter,'refreshLibrary',session);
    session.refreshLibrary();
    assert.deepEqual(registrations,[],'an ordinary clean Library refresh does not register sources again');
    win.openVinylResume(entry,true);
    assert.equal(session.paused,false);
    assert.deepEqual(registrations,[{track:'requested',paused:true}],
        'v3 Continue registers the restored occurrence before requesting playback even with a clean Library');
    const edition={discs:[[{id:'legacy'}]]};
    assert.equal(session.restore({resume:{version:1,queue:[0],edition,queueIndex:0,trackId:'legacy',position:8}}),true);
    assert.deepEqual(registrations.at(-1),{track:'legacy',paused:true},
        'legacy restore registers the migrated occurrence even with a clean Library');
}
{
    const {win}=fixture();win.pendingVinylResume={entry,play:true,generation:4};
    Object.assign(win,{androidHost:false,guardNamedCollectionsNavigation:()=>false,cancelCatalogueRoute(){},
        parkFeria(){},refreshWallpaper(){},armHomeIntroWidgets(){},armHomeContinueRail(){},
        worldStack:{current:'Vinyl'},setGuiStallContext(){},currentSurface:'Vinyl'});
    load(main,'closeWorld',win)();assert.equal(win.pendingVinylResume,null,'Back cancels an incubating request');
    assert.equal(win.worldStack.current,'');
}
{
    const {win,session}=fixture();const messages=[],contexts=[];
    win.CatalogueTraceEnabled=true;win.console={info:m=>messages.push(m)};
    win.setGuiStallContext=(operation,surface)=>contexts.push([operation,surface]);
    win.openVinylResume(entry,false);
    assert.equal(messages.length,3);assert.match(messages[0],/phase=pending serial=1 entryId=saved-edition track=requested/);
    assert.deepEqual(contexts,[['vinyl-pending','Vinyl'],['vinyl-restore','Vinyl'],['vinyl-commit','Vinyl']]);
    // Real v3 checkpoints omit top-level trackId: pending identifies the entry,
    // while commit identifies the song actually selected by the native backend.
    messages.length=0;
    session.playingTrack={id:'old-track'};
    session.backend.restoreCheckpoint=()=>{session.playingTrack={id:'actual-requested-track'};return true;};
    win.openVinylResume({id:'requested-entry',kind:'music',resume:{version:3,valid:true,editionId:'requested-entry',backendState:'native-checkpoint'}},false);
    assert.match(messages[0],/phase=pending serial=2 entryId=requested-entry track=unavailable/);
    assert.match(messages[1],/phase=restore serial=2 entryId=requested-entry track=unavailable/);
    assert.match(messages[2],/phase=commit serial=2 entryId=requested-entry track=actual-requested-track/);
    session.root=session;session.CatalogueTraceEnabled=true;session.console=win.console;
    session.playingTrack={id:'requested'};session.sourceState='resolving';session.loaded=false;
    const phase=load(adapter,'tracePlaybackPhase',session);phase('source-state');
    assert.match(messages.at(-1),/phase=source-state track=requested sourceState=resolving loaded=false paused=true atMs=\d+/);
    session.playingTrack={id:'https://invalid.test/private'};phase('active-song');
    assert.match(messages.at(-1),/track=unavailable/);assert.ok(!messages.at(-1).includes('https:'));
}
{
    const {session,win}=fixture();
    win.vinylWorld.canEnterVinyl=false;
    win.openVinylResume(entry,true);
    win.closeContinueSeeAll();
    win.vinylWorld.canEnterVinyl=true;
    win.applyVinylResume();
    assert.equal(win.continueSeeAllLayer.active,true,'Back first cancels the pending open without closing the source');
    assert.equal(win.vinylContinueOpenState(entry,true),'');
    assert.equal(session.queue[0].trackId,'old');
    win.closeContinueSeeAll();
    assert.equal(win.continueSeeAllLayer.active,false,'Back then leaves the idle source');
}
{
    const {session,win}=fixture();
    win.vinylWorld.canEnterVinyl=false;
    win.openVinylResume(entry,false);
    win.currentSurface='Downloads';
    win.vinylWorld.canEnterVinyl=true;
    win.applyVinylResume();
    assert.equal(win.currentSurface,'Downloads','an obscured origin may not steal presentation');
    assert.equal(win.vinylContinueOpenState(entry,false),'');
    assert.equal(session.queue[0].trackId,'old');
}
console.log('PASS Continue failure/profile fences, selected song/play intent, newest provider-pending request, live incubation startup binding, default/legacy restoration');
