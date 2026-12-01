import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';
const read=path=>fs.readFileSync(new URL(path,import.meta.url),'utf8').replaceAll('\r\n','\n');
const world=read('../qml/vinyl/VinylRuntime.qml');
const song=world.slice(world.indexOf('    VinylSongPage {'));
const hud=world.slice(world.indexOf('    VinylPlayerBar {'));
const timer=world.slice(world.indexOf('        id: videoHudTimer'));
function expr(source,pattern){const match=source.match(pattern);assert.ok(match,pattern.toString());return new vm.Script('('+match[1]+')');}
function method(name,c){const match=world.match(new RegExp('    function '+name+'\\(([^)]*)\\) \\{([\\s\\S]*?)\\n    \\}'));assert.ok(match,name);return vm.runInNewContext('(function('+match[1]+'){'+match[2]+'\n})',c);}
function fixture(){
    const c={height:720,top:{y:0,height:100},bar:{songHeight:100,scrubbing:false},playerBottomMargin:14,playerContentGap:8,
        session:{paused:false,loaded:true,videoBusy:false,ephemeralTrailer:false},song:{pageData:{videoShown:true}},
        trailerSurface:null,page:'song',visible:true,lifecycleActive:true,canEnterVinyl:true,searchOpen:false,artistSearchOpen:false,
        fullWindowDetails:false,videoHudVisible:false,slim:false,dockProgress:0,videoHudHover:{hovered:false},focusInside:()=>false,
        queuePanel:{opened:false},playlistPicker:{opened:false},videoHudTimer:{restarts:0,stops:0,restart(){this.restarts++},stop(){this.stops++}}};
    c.root=c;
    for(const [key,source,pattern] of [
        ['videoDisplayed',world,/readonly property bool videoDisplayed: ([\s\S]*?)\n    readonly property bool videoViewActive:/],
        ['videoViewActive',world,/readonly property bool videoViewActive: ([\s\S]*?)\n    onVideoViewActiveChanged:/],
        ['videoHudHeld',world,/readonly property bool videoHudHeld: ([\s\S]*?)\n    function revealVideoHud/],
        ['y',song,/id:song;x:0;y:([^;]+);width:/],
        ['playerInset',song,/readonly property real playerInset: ([^\n]+)/]
    ]){const binding=expr(source,pattern);Object.defineProperty(c,key,{get:()=>binding.runInNewContext(c)});}
    c.restart=()=>c.videoHudTimer.restart();
    return c;
}
test('one automatic video view occupies the entire window; audio retains its insets',()=>{
    const c=fixture(),height=expr(song,/\n        height:([^\n]+)/);
    assert.equal(c.videoViewActive,true);assert.equal(c.y,0);assert.equal(c.playerInset,0);assert.equal(height.runInNewContext(c),720);
    c.song.pageData.videoShown=false;assert.equal(c.videoViewActive,false);assert.equal(c.y,124);
    assert.equal(c.playerInset,122);assert.equal(height.runInNewContext(c),474);
    c.fullWindowDetails=true;assert.equal(c.y,0);assert.equal(height.runInNewContext(c),720);
});
test('Universe trailer and inactive Vinyl cannot enter immersive song video',()=>{
    const c=fixture();c.session.ephemeralTrailer=true;assert.equal(c.videoViewActive,false);
    c.session.ephemeralTrailer=false;c.trailerSurface={};assert.equal(c.videoViewActive,false);
    c.trailerSurface=null;c.lifecycleActive=false;assert.equal(c.videoViewActive,false);
    c.lifecycleActive=true;c.searchOpen=true;assert.equal(c.videoViewActive,false);
});
test('Theatre idle policy hides both controls, holds paused/busy/menu/interaction, ignores late callbacks',()=>{
    const c=fixture(),interval=expr(timer,/\n        interval: ([^\n]+)/);
    const body=timer.match(/onTriggered: \{([\s\S]*?)\n        \}/);assert.ok(body);
    const trigger=vm.runInNewContext('(function(){'+body[1]+'})',c);
    const reveal=method('revealVideoHud',c);
    assert.equal(interval.runInNewContext(c),1800);reveal();assert.equal(c.videoHudVisible,true);assert.equal(c.videoHudTimer.restarts,1);
    trigger();assert.equal(c.videoHudVisible,false);
    reveal();c.session.paused=true;assert.equal(interval.runInNewContext(c),4500);trigger();assert.equal(c.videoHudVisible,true);
    c.session.paused=false;c.session.videoBusy=true;trigger();assert.equal(c.videoHudVisible,true);
    c.session.videoBusy=false;c.queuePanel.opened=true;trigger();assert.equal(c.videoHudVisible,true);
    c.queuePanel.opened=false;c.bar.scrubbing=true;trigger();assert.equal(c.videoHudVisible,true);
    c.bar.scrubbing=false;trigger();assert.equal(c.videoHudVisible,false);
    c.song.pageData.videoShown=false;reveal();trigger();assert.equal(c.videoHudVisible,true);assert.ok(c.videoHudTimer.stops);
});
test('HUD visibility is shared by top and bottom; audio is unaffected by stale idle flags',()=>{
    const c=fixture(),opacity=expr(hud,/\n        opacity:([^\n]+)/),controls=expr(song,/\n        videoControlsVisible: ([^\n]+)/);
    assert.equal(opacity.runInNewContext(c),0);assert.equal(controls.runInNewContext(c),false);
    c.videoHudVisible=true;assert.equal(opacity.runInNewContext(c),1);assert.equal(controls.runInNewContext(c),true);
    c.videoHudVisible=false;c.song.pageData.videoShown=false;assert.equal(opacity.runInNewContext(c),1);assert.equal(controls.runInNewContext(c),true);
});
test('Back and camera share the request owner, with no separate video mode action',()=>{
    const c=fixture();let requests=0;c.requestHudVideo=()=>requests++;
    assert.equal(method('goBack',c)(),true);assert.equal(requests,1);assert.equal(c.page,'song');
    const handler=hud.match(/onVideoRequested: \{([^\n]+)\}/);assert.ok(handler);
    vm.runInNewContext('(function(){'+handler[1]+'})',c)();assert.equal(requests,2);
    for(const path of ['VinylSongPage.qml','VinylSongActionMenu.qml','VinylPlayerBar.qml','VinylRuntime.qml'])
        assert.doesNotMatch(read('../qml/vinyl/'+path),/vinylBarFullscreen|videoFullscreenRequested|toggleVideoFullscreen/);
});