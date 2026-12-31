import QtQuick
import QtTest

// Exercises the production seek, transport and Back QML with recording seams
// for the native player and page routing. Run with QML_XHR_ALLOW_FILE_READ=1.
TestCase {
    id: testCase
    name: "PlayerSeekTouch"
    when: windowShown
    visible: true
    width: 792
    height: 354
    property string playerSource: ""
    property var host: null
    property var gesture: null
    property var pendingTouch: null
    SignalSpy { id: seeks; target: host; signalName: "seekCommitted" }
    SignalSpy { id: actions; target: host; signalName: "actionRequested" }
    SignalSpy { id: cancellations; target: gesture; signalName: "canceled" }

    function blockAt(source,start) {
        verify(start>=0,"Required production source block exists")
        const opening=source.indexOf("{",start)
        verify(opening>=0)
        let depth=1
        for (let end=opening+1;end<source.length;++end) {
            if (source[end]==="{") ++depth
            else if (source[end]==="}" && --depth===0)
                return source.slice(start,end+1)
        }
        fail("Unterminated production source block")
        return ""
    }
    function productionFunction(name) {
        return blockAt(playerSource,playerSource.indexOf("function "+name+"("))
    }
    function itemStart(type, marker) {
        const markerOffset = playerSource.indexOf(marker)
        verify(markerOffset >= 0, marker)
        return playerSource.lastIndexOf(type + " {", markerOffset)
    }
    function itemHeader(type, marker, firstChild) {
        const start = itemStart(type, marker)
        const end = playerSource.indexOf(firstChild + " {", start + type.length + 2)
        verify(start >= 0 && end > start, marker)
        return playerSource.slice(start, end)
    }
    function productionProperty(name) {
        const match = playerSource.match(new RegExp("readonly property \\w+ " + name
                                                    + ":[^\\r\\n]*(?:\\r?\\n {8,}[^\\r\\n]+)*"))
        verify(match !== null, name)
        return match[0]
    }
    function initTestCase() {
        const request=new XMLHttpRequest()
        request.open("GET",Qt.resolvedUrl("../../qml/PlayerPage.qml"),false)
        request.send()
        playerSource=request.responseText
        verify(playerSource.length>0,"Read PlayerPage.qml; set QML_XHR_ALLOW_FILE_READ=1")
    }
    function init() {
        const mediaChange=blockAt(playerSource,playerSource.indexOf("onMediaIdChanged:"))
        const chromeEnabled=playerSource.match(/id: chrome\s*\n\s*(enabled:[^\n]*)/)
        verify(chromeEnabled!==null,"Extract the production chrome enabled gate")
        const source=[
            'import QtQuick',
            'import "../../qml"',
            'Item { id: root; width: 792; height: 354; property real chromeVisibleWidth: width',
            'property bool desktopWindowControls: false; property bool tvPlayer: false',
            productionProperty("touchPlayback"),
            productionProperty("tight"),
            productionProperty("phoneTouchTargets"),
            productionProperty("phoneTransportStacked"),
            productionProperty("cinemaHud"),
            productionProperty("utilitySpace"),
            'property bool seeking: false; property real seekPreview: 20',
            'property bool seekSettling: false; property string hoverThumbUrl: ""; property string mediaLocalPath: ""',
            'property bool showRemaining: false; property bool sceneOpen: false; property var tvHudAdjusting: null',
            'property bool touchLocked: false; property bool controlsShown: true',
            'property alias controlsEnabled: chrome.enabled',
            'property real seekBackSeconds: 10; property real seekForwardSeconds: 10; property int thumbRequests: 0',
            'property string mediaId: ""; property bool traktPlaying: false; property string traktVideoId: ""',
            'signal seekCommitted(real seconds)',
            'signal actionRequested(string action)',
            'QtObject { id: mpv; property real duration: 100; property real position: 20; property bool pause: false; property real cacheTime: 0 }',
            'QtObject { id: playerTouchSurface; function cancelGesture() {} }',
            'Item { id: bottomGlass }',
            'Theme { id: theme }',
            'Timer { id: hideTimer; interval: 1000 }',
            'function requestSeekThumb() { thumbRequests++ }',
            'function chapterHoverLabel(seconds) { return "Chapter 1" }',
            'function sendTraktPlayback(playing) {}',
            'function requestUserSeekTo(seconds) { root.seekCommitted(seconds) }',
            'function requestUserSeekStep(seconds) { actionRequested(seconds < 0 ? "rewind" : "forward") }',
            'function hasAdjacentEpisode(direction) { return true }',
            'function goToAdjacentEpisode(direction) { actionRequested(direction) }',
            'function togglePlayPause() { actionRequested("playPause") }',
            'function closeMenus() {}',
            'function backRequested() { actionRequested("back") }',
            productionFunction("clamp"),
            productionFunction("fmtTime"),
            productionFunction("displayPosition"),
            productionFunction("seekFraction"),
            productionFunction("previewAt"),
            productionFunction("cancelSeekGesture"),
            productionFunction("cancelTouchInteraction"),
            productionFunction("wakeChrome"),
            mediaChange,
            'Item { id: chrome; anchors.fill: parent',
            chromeEnabled[1],
            'Item { x: 16; y: 12; height: 44; width: parent.width',
            blockAt(playerSource, itemStart("RoundButton", 'objectName: "playerBackButton"')),
            '}',
            itemHeader("Rectangle", "// NOTE: no layer.enabled here", "Rectangle"),
            blockAt(playerSource, itemStart("Row", "id: seekRow")),
            itemHeader("Item", "id: playerLowerControls", "Row"),
            itemHeader("Row", "id: leftUtilityRow", "VolumeControl"),
            'Item { width: root.tight ? 48 : 244; height: 48; objectName: "leftUtilityProbe" }',
            '}',
            blockAt(playerSource, itemStart("Row", "id: transportRow")),
            itemHeader("Row", "id: playerRightControlCluster", "RoundButton"),
            'Item { width: 100; height: 40; objectName: "rightUtilityProbe" }',
            '}',
            '}',
            '}',
            '}',
            blockAt(playerSource,playerSource.indexOf("component RoundButton:")),
            '}',
        ].join("\n")
        host=Qt.createQmlObject(source,testCase,Qt.resolvedUrl("PlayerSeekProductionExtract.qml"))
        verify(host!==null)
        gesture=findChild(host,"playerSeekGestureArea")
        verify(gesture!==null)
        seeks.clear()
        actions.clear()
        cancellations.clear()
        waitForRendering(host)
    }
    function cleanup() {
        releaseTouch(-50,-50)
        gesture=null
        if (host) host.destroy()
        host=null
    }
    function releaseTouch(x,y) {
        if (!pendingTouch) return
        pendingTouch.release(0,gesture,x,y).commit()
        pendingTouch=null
    }
    function beginDrag() {
        pendingTouch=touchEvent(gesture)
        pendingTouch.press(0,gesture,gesture.width/8,gesture.height/2).commit()
        tryCompare(host,"seeking",true)
        pendingTouch.move(0,gesture,gesture.width/2,gesture.height/2).commit()
        tryVerify(function() { return host.seekPreview>45 && host.seekPreview<55 })
    }
    function test_touch_release_commits_preview_once() {
        beginDrag()
        releaseTouch(300,16)
        tryCompare(seeks,"count",1)
        compare(host.seeking,false)
        verify(seeks.signalArguments[0][0]>45 && seeks.signalArguments[0][0]<55)
    }
    function test_disabled_area_resets_without_seek() {
        beginDrag()
        gesture.enabled=false
        // MouseArea disabling does not guarantee canceled. The production
        // enabled-change hook must revoke the seek before a late release.
        const canceledBeforeRelease=!host.seeking
        releaseTouch(300,16)
        verify(canceledBeforeRelease)
        compare(host.seeking,false)
        compare(host.seekPreview,20)
        wait(20)
        compare(seeks.count,0)
    }
    function test_pointer_ungrab_resets_without_seek() {
        beginDrag()
        gesture.visible=false
        const canceledBeforeRelease=!host.seeking
        releaseTouch(300,16)
        tryCompare(cancellations,"count",1)
        verify(canceledBeforeRelease)
        compare(host.seeking,false)
        compare(host.seekPreview,20)
        compare(seeks.count,0)
    }
    function test_lock_disables_controls_before_release_and_unlock_reenables() {
        beginDrag()
        host.touchLocked=true
        const disabledBeforeRelease=!host.controlsEnabled
        releaseTouch(300,16)
        verify(disabledBeforeRelease,"The production chrome gate takes effect before its visual fade")
        compare(host.seeking,false)
        compare(seeks.count,0)
        host.touchLocked=false
        compare(host.controlsEnabled,true)
        beginDrag()
        releaseTouch(300,16)
        tryCompare(seeks,"count",1)
    }
    function test_media_change_cancels_held_seek() {
        beginDrag()
        host.mediaId="replacement-item"
        const canceledBeforeRelease=!host.seeking
        releaseTouch(300,16)
        verify(canceledBeforeRelease)
        compare(host.seeking,false)
        compare(host.seekPreview,20)
        wait(20)
        compare(seeks.count,0)
    }
    function test_lifecycle_cancel_does_not_commit_on_late_move_or_release() {
        beginDrag()
        host.cancelTouchInteraction()
        pendingTouch.move(0,gesture,500,16).commit()
        wait(20)
        const canceledBeforeRelease=!host.seeking
        releaseTouch(500,16)
        verify(canceledBeforeRelease)
        compare(host.seeking,false)
        compare(host.seekPreview,20)
        wait(20)
        compare(seeks.count,0)
    }
    function test_desktop_mouse_seek_preserved() {
        host.desktopWindowControls=true
        compare(gesture.height,42)
        mouseMove(gesture,gesture.width/2,gesture.height/2)
        const preview=findChild(host,"playerSeekPreview")
        compare(preview.visible,true)
        compare(findChild(host,"playerSeekPreviewTime").font.pixelSize,12)
        verify(host.thumbRequests>0)
        mouseDrag(gesture,gesture.width/8,gesture.height/2,gesture.width*3/8,0,Qt.LeftButton)
        compare(seeks.count,1)
        compare(host.seeking,false)
        verify(seeks.signalArguments[0][0]>45 && seeks.signalArguments[0][0]<55)
    }

    function test_phone_rail_and_transport_data() {
        return [{ tag: "320", width: 320 }, { tag: "360", width: 360 }]
    }

    function test_phone_rail_and_transport(data) {
        host.width=data.width
        wait(0)
        const transport=findChild(host,"playerTransportRow")
        const back=findChild(host,"playerBackButton")
        const play=findChild(host,"playerPlayPauseButton")
        const preview=findChild(host,"playerSeekPreview")
        const previewTime=findChild(host,"playerSeekPreviewTime")
        compare(gesture.height,44)
        compare(back.width,44)
        compare(back.height,44)
        compare(back.size,38)
        compare(transport.children.length,5)
        let previousRight=0
        for (const button of transport.children) {
            const edge=button.mapToItem(host,0,0)
            verify(button.width>=44 && button.height>=44)
            verify(edge.x>=previousRight)
            previousRight=edge.x+button.width
            verify(previousRight<=data.width)
        }
        const railBottom=gesture.mapToItem(host,0,gesture.height).y
        const transportTop=transport.mapToItem(host,0,0).y
        const transportBottom=transportTop+transport.height
        verify(railBottom<=transportTop)
        for (const name of ["leftUtilityProbe","rightUtilityProbe"])
            verify(transportBottom<=findChild(host,name).mapToItem(host,0,0).y)

        pendingTouch=touchEvent(gesture)
        pendingTouch.press(0,gesture,1,1).commit()
        tryCompare(preview,"visible",true)
        compare(preview.x,0)
        verify(preview.mapToItem(gesture,0,preview.height).y<0)
        compare(previewTime.font.pixelSize,18)
        compare(previewTime.text,"0:00")
        pendingTouch.move(0,gesture,gesture.width-1,1).commit()
        tryCompare(previewTime,"text","1:39")
        compare(preview.x+preview.width,gesture.width)
        const playCenter=play.mapToItem(gesture,play.width/2,play.height/2)
        pendingTouch.move(0,gesture,playCenter.x,playCenter.y).commit()
        tryCompare(previewTime,"text","0:50")
        compare(host.seeking,true)
        releaseTouch(playCenter.x,playCenter.y)
        tryCompare(seeks,"count",1)
        compare(actions.count,0)
        compare(preview.visible,false)
        compare(host.thumbRequests,0)

        const expected=["prev","rewind","playPause","forward","next"]
        for (let i=0; i<transport.children.length; ++i) {
            const button=transport.children[i]
            touchEvent(button).press(0,button,1,1).commit()
            touchEvent(button).release(0,button,1,1).commit()
            tryCompare(actions,"count",i+1)
            compare(actions.signalArguments[i][0],expected[i])
        }
        touchEvent(back).press(0,back,1,1).commit()
        touchEvent(back).release(0,back,1,1).commit()
        tryCompare(actions,"count",6)
        compare(actions.signalArguments[5][0],"back")
    }

    function test_landscape_utility_clearance_data() {
        return [{ tag: "679", width: 679, stacked: true },
                { tag: "680", width: 680, stacked: true },
                { tag: "860", width: 860, stacked: false }]
    }

    function test_landscape_utility_clearance(data) {
        host.width=data.width
        wait(0)
        compare(host.phoneTransportStacked,data.stacked)
        const transport=findChild(host,"playerTransportRow")
        const origin=transport.mapToItem(host,0,0)
        const left=findChild(host,"leftUtilityProbe")
        const right=findChild(host,"rightUtilityProbe")
        verify(gesture.mapToItem(host,0,gesture.height).y<=origin.y)
        if (data.stacked) {
            verify(origin.y+transport.height<=left.mapToItem(host,0,0).y)
            verify(origin.y+transport.height<=right.mapToItem(host,0,0).y)
        } else {
            verify(left.mapToItem(host,left.width,0).x<=origin.x)
            verify(origin.x+transport.width<=right.mapToItem(host,0,0).x)
        }
    }
}
