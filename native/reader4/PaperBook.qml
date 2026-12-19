import QtQuick

// Keep the current spread and one lookahead spread. Only Reader4 owns progress.
Item {
    id: book
    property var host
    readonly property var engine: host?.engine
    readonly property bool glossy: host?.glossy ?? false
    readonly property url photo: host?.paperPhoto ?? ""
    readonly property int count: host?.columns ?? 1
    readonly property bool scrolling: host?.scrolling ?? false
    property bool second: false
    property int serial: 0
    property int prepared: -1
    property int direction: 1
    property int corner: 1
    property real progress: 0
    property bool turning: false
    property bool dragging: false
    property bool commit: false
    property int queued: 0
    property int originChapter: 0
    property int originPage: 0
    property int destination: 0
    readonly property bool failed: effect.status===ShaderEffect.Error || grain.status===Image.Error

    function capture(bank,page) {
        const prefix="image://"+engine.provider+"/"+(++serial)+"/"
        const left=bank?b1:a1, right=bank?b2:a2
        left.source=prefix+page
        right.source=count===2 && page+1<engine.pageCount?prefix+(page+1):""
    }
    function refresh() {
        if(!host || turning)return
        prepared=-1
        if(scrolling) {
            a1.source=a2.source=b1.source=b2.source=""
            return
        }
        capture(second,engine.pageIndex)
        fetch.restart()
    }
    Timer {
        id:fetch;interval:195
        onTriggered:{
            if(!book.host || book.scrolling || book.turning || !book.host.prefs.curl)return
            const page=engine.pageIndex+direction*count
            if(page<0 || page>=engine.pageCount || page===prepared)return
            capture(!second,page)
            prepared=page
        }
    }
    function begin(d,side) {
        if(turning || scrolling || !host || !host.prefs.curl || failed)return false
        originPage=engine.pageIndex
        originChapter=engine.chapterIndex
        destination=originPage+d*count
        if(destination<0 && originPage>0)destination=0
        const crossing=destination<0 || destination>=engine.pageCount
        if(crossing && (originChapter+d<0 || originChapter+d>=engine.chapterCount))return false
        direction=d
        corner=side
        fetch.stop()
        turning=true
        host.clearSelection()
        // The engine can rasterize any page of its current chapter. At a
        // boundary load the next chapter, deferring remember() until release.
        if(crossing) {
            engine.navigate(originChapter+d,d<0?-1:0)
            if(engine.chapterIndex===originChapter){turning=false;return false}
            destination=engine.pageIndex
            if(d<0 && count===2)destination-=destination%2
        }
        if(crossing || prepared!==destination)capture(!second,destination)
        prepared=-1
        return true
    }
    function step(d) {
        if(turning){if(!dragging)queued=d;return}
        if(begin(d,1))settle(true)
    }
    function settle(accept) {
        dragging=false
        commit=accept
        curl.from=progress
        curl.to=accept?1:0
        curl.duration=Math.max(110,(glossy?480:610)*Math.abs(curl.to-progress))
        curl.start()
    }
    function finish(accept) {
        if(!turning)return
        curl.stop()
        dragging=false
        if(accept) {
            if(engine.pageIndex!==destination)engine.navigate(engine.chapterIndex,destination)
            if(engine.chapterIndex===originChapter)prepared=originPage
            second=!second
            host.anchor=engine.firstWord(engine.pageIndex,0)
            host.position()
        } else if(engine.chapterIndex!==originChapter) {
            engine.navigate(originChapter,0)
            if(originPage)engine.navigate(originChapter,originPage)
        }
        progress=0
        turning=false
        fetch.restart()
        const d=queued
        queued=0
        if(accept && d)step(d)
    }
    NumberAnimation {id:curl;target:book;property:"progress";easing.type:Easing.InOutSine;onFinished:book.finish(book.commit)}
    Image {id:a1;visible:false;cache:false}
    Image {id:a2;visible:false;cache:false}
    Image {id:b1;visible:false;cache:false}
    Image {id:b2;visible:false;cache:false}
    Image {id:grain;visible:false;source:"grain.png"}
    Image {id:photoStock;visible:false;source:book.photo.toString()?book.photo:"grain.png"}
    ShaderEffectSource {
        id:scrollTexture
        visible:false
        sourceItem:book.scrolling && !book.failed ? book.host.pageView : null
        hideSource:true
    }
    ShaderEffect {
        id:effect;anchors.fill:parent
        property variant aLeft:book.scrolling?scrollTexture:a1
        property variant aRight:a2
        property variant bLeft:b1
        property variant bRight:b2
        property variant field:grain
        property variant photoStock:photoStock
        property real photo:book.photo.toString() && photoStock.status===Image.Ready?1:0
        property color photoInk:book.host?.ink ?? "#141414"
        property real topInset:(book.host?.headSpace??0)/Math.max(1,height)
        property real bottomInset:30/Math.max(1,height)
        property real measure:book.scrolling?1:(engine?.pageWidth??1)*book.count/Math.max(1,width)
        property real progress:book.progress
        property real direction:book.direction
        property real gloss:book.glossy?1:0
        property real aspect:height*book.count/Math.max(1,width)
        property real corner:book.corner
        property real single:book.count===1?1:0
        property real flip:!book.scrolling && book.second?1:0
        fragmentShader:"paper.frag.qsb"
        onStatusChanged:if(status===ShaderEffect.Error)console.warn(log)
    }
}
