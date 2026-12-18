import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Window

import Reader4 1.0

// Optional desktop surface. The shell owns the book, profile boundary and writes.
Pane {
    id: win
    objectName: "nativeEpubReader"
    padding: 0
    focus: true
    signal leave()
    signal useFoliate()
    signal listen()
    signal minimize()
    signal fullScreen()
    property var bookDefaults: ({})
    signal saveDefaults(var values)
    signal updated(var data, real fraction, string chapter)
    property bool paired: false
    property bool loaded: false
    readonly property int chapterIndex:reader.chapterIndex
    readonly property int pageIndex:visiblePage
    readonly property string bookTitle:reader.title
    property string bookPath: ""
    property var initialState: ({})
    property url audioIcon
    EpubEngine { id: reader }
    function openBook() {
        if (!reader.open(bookPath,initialState)) return false
        anchor=reader.savedAnchor()
        try {
            prefs=Object.assign({custom:[],marker:0},defaults,layoutDefaults,reader.settings()?JSON.parse(reader.settings()):bookDefaults)
        } catch(e) { console.warn("Reader 4: invalid saved preferences") }
        entries=reader.entries()
        fraction=initialState.fraction||0
        loaded=true
        apply()
        if(reader.pageCount<1){loaded=false;return false}
        forceActiveFocus()
        return true
    }
    function handleEscape() {
        if(panel) panel=""
        else if(term) clearSelection()
        else if(marking) marking=false
        else leave()
    }
    font.family: "Segoe UI"
    font.pixelSize: 14

    property var presets: [
        ["White","#ffffff","#24262a"], ["Silver","#e4e6e8","#232931"],
        ["Sepia","#f6ecd7","#493523"], ["Night","#191c22","#d5d8df"],
        ["Solarized","#002b36","#a9bdbc"]]
    property var defaults: ({size:20,css:"",weight:0,face:"Book Default",line:1.5,word:0,para:0,align:"left"})
    property var layoutDefaults: ({invert:false,ruler:false,band:92,dim:42,bandY:40,mode:1,measure:80,follow:false,theme:0,light:0,dark:3})
    property var prefs: Object.assign({custom:[],marker:0},defaults,layoutDefaults)
    readonly property var themes: presets.concat(prefs.custom)
    readonly property bool darkOS: Application.styleHints.colorScheme === Qt.Dark
    readonly property int requestedTheme: prefs.follow ? (darkOS ? prefs.dark : prefs.light) : prefs.theme
    // Publish the palette only after synchronous page images have been replaced.
    property int currentTheme: 0
    readonly property color paper: themes[currentTheme][1]
    readonly property color ink: themes[currentTheme][2]
    readonly property bool night: brightness(paper)<0.5
    readonly property color surface: night ? "#25292f" : "#fffefa"
    readonly property color primary: night ? "#f4f3ee" : "#242527"
    readonly property color secondary: night ? "#b3b7bf" : "#62676c"
    readonly property color edge: night ? "#424750" : "#deded8"
    readonly property color accent: night ? "#82dcca" : "#116c61"
    readonly property color tint: night ? "#304d4b" : "#e2f2ee"
    readonly property var markers: night ? ["#ffcb39","#50c790","#63adfa","#fa77ab"] : ["#fbc636","#52d397","#62b2ff","#ff83a4"]
    background: Rectangle {color: win.paper}
    palette.window: surface
    palette.base: surface
    palette.text: primary
    palette.buttonText: primary
    palette.button: surface
    palette.highlight: accent
    palette.windowText: primary
    function brightness(c) {return c.r*.299+c.g*.587+c.b*.114}
    readonly property bool indexed: reader.indexed
    readonly property var engine: reader
    property Component rulerComponent
    property real fraction: 0
    property var entries: []
    property var target: ({})
    property int matchStart: -1
    property int matchEnd: -1
    readonly property bool bookmarked: entries.some(e=>e.kind==="bookmarks" && e.chapter===chapterIndex && e.a===anchor)
    readonly property bool typing: query.activeFocus || noteField.activeFocus || (editor.visible && panel==="layout")
    function publish() {
        if(!loaded || reader.pageCount<1) return
        if(indexed) fraction=reader.progress(anchor,visiblePage)
        win.updated(Object.assign({},reader.state,{fraction:fraction}),fraction,reader.chapterLabel)
    }
    function bookmark() {
        const entry={kind:"bookmarks",chapter:chapterIndex,a:anchor,b:anchor,
            text:reader.selectedText(anchor,anchor+10)||reader.chapterLabel||"Page "+(visiblePage+1)}
        reader.editEntry(entry,bookmarked)
    }
    function openNote(entry) {
        target=entry
        noteField.text=entry.note||""
        toggle("note")
        noteField.forceActiveFocus()
    }
    function saveNote() {
        reader.editEntry(Object.assign({},target,{note:noteField.text.trim()}),false)
        panel=""
    }
    function jumpTo(entry,remember=true) {
        if(entry.chapter===undefined || entry.chapter<0)return
        const prior={chapter:chapterIndex,a:anchor}
        syncing=true
        const point=reader.jump(entry)
        if(point.a!==undefined) {
            if(remember) history=history.slice(-49).concat([prior])
            anchor=point.a
            position()
            panel=""
            if(entry.until!==undefined || entry.kind==="marks") {
                matchStart=point.a
                matchEnd=point.b
            }
        }
        syncing=false
    }
    function followLink(link) {
        if(link.chapter===undefined)return false
        clearSelection()
        if(link.note && link.text) {target=link;noteField.text=link.text;panel="footnote"}
        else jumpTo(link)
        return true
    }
    function previousPassage() {
        if(!history.length)return
        const h=history[history.length-1]
        history=history.slice(0,-1)
        jumpTo(h,false)
    }
    function beginFind() {
        if(panel!=="find")toggle("find")
        query.forceActiveFocus()
        query.selectAll()
    }
    function refreshResults() {
        results.model=panel==="find" ? (indexed ? reader.findText(query.text) : []) : entries
    }
    onPanelChanged: {
        if(panel==="find" || panel==="entries") refreshResults()
        if(!panel) win.forceActiveFocus()
    }
    onEntriesChanged: if(panel==="entries") refreshResults()

    property string panel: ""
    property bool marking: false
    property int firstSelected: -1
    property int end: -1
    property int hoverWord: -1
    property bool editing: false
    property bool selecting: false
    property bool waiting: false
    property string term: ""
    property string result: ""
    property var saved: []
    property real popX: 0
    property real popY: 0
    property int generation: 0
    property int anchor: 0
    property int columns: 1
    property bool scrolling: false
    property bool syncing: false
    property var history: []
    readonly property int visiblePage: scrolling ? Math.min(reader.pageCount-1,Math.max(0,Math.floor(view.contentY/reader.pageHeight))) : reader.pageIndex
    function clearSelection() {
        firstSelected=-1; end=-1; term=""; result=""; editing=false; selecting=false; reader.lookup("")
    }
    function toggle(name) {
        clearSelection(); panel=panel===name ? "" : name
    }
    function change(values) {
        prefs=Object.assign({},prefs,values)
        reader.saveSettings(JSON.stringify(prefs))
        if(!reflow.running) reflow.start()
    }
    function apply() {
        if(!loaded) return
        syncing=true
        scrolling=prefs.mode===0
        columns=prefs.mode===2 && view.width>=820 ? 2 : 1
        let maxWidth=view.width-72-(columns-1)*42
        let w=Math.floor(Math.min(maxWidth/columns,Math.max(245,maxWidth*prefs.measure/(100*columns))))
        let h=Math.max(240,Math.floor(view.height))
        const next = requestedTheme
        const colors = themes[next]
        reader.configure(w,h,Screen.devicePixelRatio,Object.assign({},prefs,{paper:colors[1],ink:colors[2],scroll:scrolling}),anchor)
        currentTheme = next
        if(anchor<0) anchor=reader.firstWord(reader.pageIndex,0)
        position()
        syncing=false
    }
    function position() {
        let y=reader.pageIndex*reader.pageHeight
        if(scrolling && anchor>0) y+=Math.max(0,reader.topOf(reader.pageIndex,anchor)-2)
        view.contentY=scrolling ? Math.min(Math.max(0,view.contentHeight-view.height),y) : 0
        reader.remember(anchor)
        if(indexed) fraction=reader.progress(anchor,visiblePage)
    }
    function go(chapter,page) {
        if(chapter<0 || chapter>=reader.chapterCount) return
        syncing=true
        anchor=-1
        reader.navigate(chapter,page)
        anchor=reader.firstWord(reader.pageIndex,0)
        position()
        if(scrolling && page<0) view.contentY=Math.max(0,view.contentHeight-view.height)
        syncing=false
        track()
    }
    function track() {
        if(!scrolling || syncing || reader.pageCount===0 || reflow.running) return
        let p=visiblePage
        anchor=reader.firstWord(p,view.contentY-p*reader.pageHeight)
        reader.remember(anchor)
    }
    function step(d) {
        clearSelection()
        if(scrolling) {
            let bottom=Math.max(0,view.contentHeight-view.height)
            if((d>0 && view.contentY<bottom-1)||(d<0 && view.contentY>1)) {
                view.contentY=Math.max(0,Math.min(bottom,view.contentY+d*view.height*.88))
                return
            }
        } else {
            let p=reader.pageIndex+d*columns
            if(p>=0 && p<reader.pageCount) {go(reader.chapterIndex,p);return}
            if(p<0 && reader.pageIndex>0){go(reader.chapterIndex,0);return}
        }
        go(reader.chapterIndex+d,d<0?-1:0)
        if(!scrolling && d<0 && columns===2 && reader.pageIndex%2 && reader.pageIndex===reader.pageCount-1) go(reader.chapterIndex,reader.pageIndex-1)
    }
    function selectAt(point) {
        selecting=false
        if(firstSelected<0 || end<0) return
        if(marking && !editing){paint(prefs.marker);return}
        popX=point.x; popY=point.y
        term=reader.selectedText(firstSelected,end)
        waiting=firstSelected===end && !editing
        if(waiting) reader.lookup(term)
    }
    function paint(i) {
        reader.mark(firstSelected,end,i)
        if(i>=0 && i!==prefs.marker) change({marker:i})
        clearSelection()
    }
    Connections {
        target: reader
        function onPageChanged() {
            win.clearSelection(); hoverWord=-1
            matchStart=-1;matchEnd=-1
            generation++; saved=reader.marks()
        }
        function onIndexReady() {
            publish()
            if(panel==="find") refreshResults()
        }
        function onEntriesChanged() {
            entries=reader.entries()
            saved=reader.marks()
        }
        function onStateChanged() { publish() }
        function onDefined(value) {result=value;waiting=false}
    }
    Timer {id:reflow;interval:65;onTriggered:win.apply()}
    Timer {id:wheelDelay;interval:220}
    onDarkOSChanged: if(prefs.follow) reflow.restart()
    component LabelText: Text {
        color: win.primary; font.pixelSize:14; font.family:"Segoe UI"
        verticalAlignment:Text.AlignVCenter; elide:Text.ElideRight
    }
    component ReaderButton: Button {
        id: act
        property bool chosen:false
        property string hint:""
        implicitHeight:34; implicitWidth:Math.max(34,contentItem.implicitWidth+20)
        hoverEnabled:true
        opacity:enabled?1:.45
        ToolTip.visible:hovered && hint.length>0
        ToolTip.delay:500
        ToolTip.text:hint
        contentItem:LabelText {
            text:act.text; font:act.font; horizontalAlignment:Text.AlignHCenter
            color:act.chosen ? win.accent : win.primary
        }
        background:Rectangle {
            radius:7
            color:act.chosen?win.tint:act.hovered||act.down?win.edge:"transparent"
            border.color:act.chosen||act.visualFocus?win.accent:"transparent"
        }
    }
    component Card: Rectangle {
        radius:10; color:surface; border.color:edge
        Rectangle {z:-1; x:-3;y:3;width:parent.width+6;height:parent.height+2;radius:13;color:"#13000000"}
        MouseArea {anchors.fill:parent; onWheel:wheel=>wheel.accepted=true}
    }

    Rectangle {
        id:top; width:parent.width;height:50;color:surface;z:5
        Rectangle {anchors.bottom:parent.bottom;width:parent.width;height:1;color:edge}
        Row {
            id:leftTools;x:10;anchors.verticalCenter:parent.verticalCenter;spacing:4
            ReaderButton {text:qsTr("Back");objectName:"reader4Back";onClicked:win.leave()}
            ReaderButton {text:qsTr("Foliate");objectName:"reader4Foliate";onClicked:win.useFoliate()}
            ReaderButton {text:"☰";font.pixelSize:19;hint:"Table of contents";chosen:panel==="toc";onClicked:win.toggle("toc")}
            ReaderButton {text:"←";visible:history.length>0;hint:"Return to previous passage";onClicked:previousPassage()}
        }
        LabelText {
            anchors.left:leftTools.right;anchors.leftMargin:12;anchors.right:rightTools.left;anchors.rightMargin:8
            anchors.verticalCenter:parent.verticalCenter
            text:reader.title+(reader.chapterLabel?"    ·    "+reader.chapterLabel:"")
            font.weight:Font.DemiBold
        }
        Row {
            id:rightTools;anchors.right:parent.right;anchors.rightMargin:10;anchors.verticalCenter:parent.verticalCenter;spacing:5
            ReaderButton {
                objectName:"reader4Listen"
                enabled:win.paired
                icon.source:win.audioIcon; icon.width:18; icon.height:18
                hint:qsTr("Read Along")
                contentItem:Image {source:win.audioIcon;sourceSize:Qt.size(18,18);fillMode:Image.PreserveAspectFit}
                background:Rectangle {radius:7;color:win.night?win.edge:"#43505b"}
                onClicked:win.listen()
            }
            ReaderButton {visible:marking;text:"Highlighting  ×";chosen:true;onClicked:marking=false}
            ReaderButton {visible:win.width>840;text:bookmarked?"★":"☆";font.pixelSize:20;hint:"Bookmark page";onClicked:bookmark()}
            ReaderButton {objectName:"reader4Typography";text:"Aa";font.family:"Georgia";font.pixelSize:20;hint:"Text & spacing";chosen:panel==="text";onClicked:win.toggle("text")}
            ReaderButton {objectName:"reader4Layout";text:win.width>680?"Layout":"◫";hint:"Layout & themes";chosen:panel==="layout";onClicked:win.toggle("layout")}
            ReaderButton {text:"•••";hint:"More";chosen:panel==="more";onClicked:win.toggle("more")}
        }
    }
                component Stripes:Repeater {
                    id:strip
                    required property var pageItem
                    property int a
                    property int b
                    property color shade
                    property bool outline:false
                    model:pageItem.visible && generation>0 && a>=0 && b>=0 ? reader.bars(pageItem.num,a,b) : []
                    Rectangle {
                        required property var modelData
                        x:modelData.x-1;y:modelData.y;width:modelData.w+2;height:modelData.h
                        radius:2;color:strip.outline?"transparent":strip.shade
                        border.width:strip.outline?1:0;border.color:strip.shade
                        opacity:strip.outline?.68:(night?.36:.44)
                    }
                }
    Flickable {
        id:view
        anchors {left:parent.left;right:parent.right;top:top.bottom;bottom:foot.top}
        clip:true; boundsBehavior:Flickable.StopAtBounds
        contentWidth:width;contentHeight:scrolling?reader.pageCount*reader.pageHeight:height
        interactive:scrolling
        onContentYChanged: {if(!syncing) {track();if(term)clearSelection()}}
        onWidthChanged:reflow.restart()
        onHeightChanged:reflow.restart()
        ScrollBar.vertical:ScrollBar {visible:scrolling}
        Repeater {
            model:scrolling?Math.min(5,reader.pageCount):columns
            delegate:Item {
                id:sheet
                required property int index
                readonly property int num:scrolling?base+((index-base%5+5)%5):reader.pageIndex+index
                readonly property int base:Math.max(0,Math.min(reader.pageCount-5,visiblePage-2))
                width:reader.pageWidth;height:reader.pageHeight
                x:Math.round((view.width-width)/2+(index-(columns-1)/2)*(scrolling?0:width+42))
                y:scrolling?num*height:0
                visible:num>=0 && num<reader.pageCount && (!scrolling || Math.abs(num-visiblePage)<=2)
                clip:true
                Image {
                    anchors.fill:parent;cache:false;asynchronous:false
                    source:sheet.visible && generation>0?"image://"+reader.provider+"/"+generation+"/"+sheet.num:""
                }
                Repeater {
                    model:sheet.visible?saved:[]
                    Item {
                        id:annotation
                        required property var modelData
                        anchors.fill:parent
                        Stripes {pageItem:sheet;a:annotation.modelData.a;b:annotation.modelData.b;shade:markers[annotation.modelData.color]}
                    }
                }
                Stripes {pageItem:sheet;a:win.matchStart;b:win.matchEnd;shade:"#ffc040"}
                Stripes {pageItem:sheet;a:win.firstSelected;b:win.end;shade:"#53aef7"}
                Stripes {pageItem:sheet;a:win.firstSelected<0?hoverWord:-1;b:a;shade:night?"#8fd7ff":"#367bbe";outline:true}
                MouseArea {
                    anchors.fill:parent;hoverEnabled:true;preventStealing:true
                    cursorShape:hoverWord>=0?Qt.IBeamCursor:Qt.ArrowCursor
                    onExited:hoverWord=-1
                    onPressed:m=>{
                        clearSelection();matchStart=-1
                        let w=reader.wordAt(sheet.num,m.x,m.y)
                        firstSelected=w;end=w;selecting=w>=0
                    }
                    onPositionChanged:m=>{
                        let pos=mapToItem(view.contentItem,m.x,m.y)
                        let n=scrolling?Math.floor(pos.y/sheet.height):sheet.num

                        if(!scrolling && columns===2) {
                            let i=pos.x<view.width/2?0:1
                            n=reader.pageIndex+i
                        }
                        let w=reader.wordAt(n,m.x-(scrolling?0:(n-sheet.num)*(sheet.width+42)),m.y-(scrolling?(n-sheet.num)*sheet.height:0))
                        hoverWord=w
                        if(selecting && w>=0) end=w
                    }
                    onReleased:m=>{
                        if(firstSelected===end && firstSelected>=0) {
                            for(let v of saved) if(firstSelected>=v.a && firstSelected<=v.b) {
                                firstSelected=v.a;end=v.b;editing=true;break
                            }
                        }
                        if(!editing && !marking && firstSelected===end && followLink(reader.linkAt(firstSelected)))return
                        win.selectAt(mapToItem(win,m.x,m.y))
                    }
                    onWheel:e=>{
                        let d=e.angleDelta.y<0?1:-1
                        if(scrolling && !((d<0 && view.atYBeginning)||(d>0 && view.atYEnd))) {e.accepted=false;return}
                        e.accepted=true
                        if(!wheelDelay.running) {step(d);wheelDelay.restart()}
                    }
                }
            }
        }
    }
    Rectangle {visible:columns===2;anchors.centerIn:view;width:1;height:view.height*.91;color:ink;opacity:.15}
    Repeater {
        model:2
        ReaderButton {
            required property int index
            x:index?win.width-35:1;y:view.y+view.height/2-30
            width:34;height:60;text:index?"›":"‹";font.pixelSize:28
            hint:index?"Next page":"Previous page";onClicked:win.step(index?1:-1)
            contentItem:Text {text:parent.text;color:ink;opacity:.62;font:parent.font;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
            background:Rectangle {radius:8;color:ink;opacity:parent.hovered?.1:0}
        }
    }
    Loader {
        objectName:"reader4Ruler"
        anchors.fill:view
        active:!!rulerComponent && !!prefs.ruler && generation>0 && reader.hasWords(visiblePage)
        sourceComponent:rulerComponent
        onLoaded:{
            item.on=true
            item.heightPx=Qt.binding(()=>prefs.band)
            item.yPct=Qt.binding(()=>prefs.bandY)
            item.dimPct=Qt.binding(()=>prefs.dim)
        }
    }
    Item {
        id:foot;anchors.bottom:parent.bottom;width:parent.width;height:46
        Slider {
            id:seek;objectName:"reader4Seek"
            x:16;y:0;width:parent.width-92;height:20;enabled:indexed
            from:0;to:1;live:false
            value:win.fraction
            onMoved:if(!pressed)jumpTo(reader.destination(value))
            onPressedChanged:if(!pressed && indexed)jumpTo(reader.destination(position))
            ToolTip.visible:pressed
            ToolTip.text:Math.round(position*100)+"%  ·  "+reader.sectionName(reader.destination(position).chapter??0)
            background:Rectangle {
                x:seek.leftPadding;y:seek.height/2-1;height:2;width:seek.availableWidth;color:win.edge
                Rectangle {width:seek.visualPosition*parent.width;height:2;color:accent}
            }
        }
        LabelText {x:seek.width+26;y:1;color:ink;text:indexed?Math.floor(fraction*100)+"%":"…"}

        LabelText {anchors.horizontalCenter:parent.horizontalCenter;y:23;color:ink;opacity:.65;font.pixelSize:12
            text:(visiblePage+1)+(columns===2 && visiblePage+1<reader.pageCount?" – "+(visiblePage+2):"")+"   /   "+reader.pageCount}
    }
    MouseArea {
        anchors.top:top.bottom;anchors.bottom:parent.bottom;width:parent.width
        visible:panel!=="" || term!==""
        onClicked:{panel="";clearSelection()}
        onWheel:e=>{panel="";clearSelection();e.accepted=false}
    }
    Card {
        id:pop
        visible:term!==""
        width:Math.min(win.width-16,314)
        height:body.height+24
        x:Math.min(win.width-width-8,Math.max(8,popX-width/2))
        y:Math.max(54,Math.min(win.height-height-6,popY>height+75?popY-height-18:popY+20))
        Column {
            id:body;x:12;y:12;width:parent.width-24;spacing:8
            Row {
                spacing:5
                Repeater {
                    model:markers
                    ReaderButton {
                        required property int index
                        required property string modelData
                        width:34;hint:editing?"Change color":"Highlight"
                        id:colorButton
                        contentItem:Item {Rectangle {width:19;height:19;anchors.centerIn:parent;radius:10;color:colorButton.modelData}}
                        onClicked:win.paint(index)
                    }
                }
                ReaderButton {visible:editing;text:"Delete";onClicked:win.paint(-1)}
                ReaderButton {visible:!editing;text:"Search web ↗";onClicked:if(reader.search(term,false)) clearSelection()}
            }
            Row {
                spacing:5
                ReaderButton {text:"Copy";onClicked:{reader.copySelection(firstSelected,end);clearSelection()}}
                ReaderButton {text:editing?"Edit note":"Add note";onClicked:{
                    const a=Math.min(firstSelected,end),b=Math.max(firstSelected,end)
                    openNote(entries.find(e=>e.kind==="marks" && e.chapter===chapterIndex && e.a===a && e.b===b)
                             || {kind:"marks",chapter:chapterIndex,a:a,b:b,color:prefs.marker,text:reader.quote(a,b)})
                }}
            }
            LabelText {width:parent.width;textFormat:Text.PlainText;text:term;font.weight:Font.DemiBold}
            Rectangle {visible:!editing && firstSelected===end;width:parent.width;height:1;color:edge}
            Flickable {
                visible:!editing && firstSelected===end;width:parent.width
                height:Math.min(def.implicitHeight,150,win.height*.29)
                clip:true;contentHeight:def.implicitHeight;contentWidth:width
                ScrollBar.vertical:ScrollBar{}
                Text {id:def;font.family:"Segoe UI";font.pixelSize:14;width:parent.width-10;wrapMode:Text.Wrap;color:primary;textFormat:Text.StyledText
                    text:waiting?"Looking up…":result||"No definition found"
                    onTextChanged:parent.contentY=0}
            }
            LabelText {visible:!editing && firstSelected===end && !!result;text:"WordNet 3.0   ·   Offline";color:secondary;font.pixelSize:12}
            ReaderButton {visible:!editing && firstSelected===end && !waiting && !result;text:"Look this up on the web ↗";onClicked:if(reader.search(term,true)) clearSelection()}
        }
    }
    Card {
        visible:panel==="entries" || panel==="find"
        x:10;y:56;width:Math.min(430,win.width-20);height:win.height-66
        Column {
            anchors.fill:parent;anchors.margins:12;spacing:8
            Row {
                id:tabs;spacing:6
                ReaderButton {text:"Search";chosen:panel==="find";onClicked:beginFind()}
                ReaderButton {text:"Saved passages";chosen:panel==="entries";onClicked:win.toggle("entries")}
                ReaderButton {text:"×";hint:"Close";onClicked:panel=""}
            }
            TextField {
                id:query;objectName:"reader4Find";width:parent.width
                visible:panel==="find";placeholderText:"Search this book"
                onTextChanged:lookupDelay.restart()
                onAccepted:{lookupDelay.stop();refreshResults();if(results.count)jumpTo(results.model[0])}
                Timer {id:lookupDelay;interval:150;onTriggered:if(panel==="find")refreshResults()}
            }
            LabelText {
                id:summary;width:parent.width;color:secondary
                text:panel==="entries" ? "Bookmarks, notes and highlights  ·  "+results.count
                    : !indexed?"Indexing book…":!query.text.trim()?"Enter a word or phrase"
                    :results.count>500?"Showing the first 500 matches":results.count+" matches"
            }
            ListView {
                id:results;objectName:"reader4Results";width:parent.width;clip:true
                height:parent.height-y;spacing:4
                ScrollBar.vertical:ScrollBar {}
                delegate:Rectangle {
                    required property var modelData
                    required property int index
                    id:resultRow
                    visible:index<500 || panel!=="find"
                    width:results.width-10;height:visible?description.height+41:0
                    color:rowMouse.containsMouse?tint:"transparent";radius:5
                    MouseArea {id:rowMouse;anchors.fill:parent;hoverEnabled:true;onClicked:jumpTo(resultRow.modelData)}
                    LabelText {
                        x:8;y:4;height:28;width:parent.width-95;color:accent;font.pixelSize:12
                        text:(modelData.kind==="bookmarks"?"Bookmark  ·  ":modelData.note?"Note  ·  ":modelData.kind?"Highlight  ·  ":"")+
                            (reader.sectionName(modelData.chapter))
                    }
                    LabelText {
                        id:description;x:8;y:32;width:parent.width-16
                        textFormat:Text.PlainText;wrapMode:Text.Wrap;maximumLineCount:4
                        text:(modelData.note?modelData.note+"\n":"")+modelData.text
                    }
                    Row {
                        visible:!!resultRow.modelData.kind
                        anchors.right:parent.right
                        ReaderButton {text:"Edit";hint:"Edit note";onClicked:openNote(resultRow.modelData)}
                        ReaderButton {text:"×";hint:"Remove";onClicked:reader.editEntry(resultRow.modelData,true)}
                    }
                }
            }
        }
    }
    Card {
        visible:panel==="note" || panel==="footnote" || panel==="css"
        width:Math.min(450,win.width-24);height:Math.min(330,win.height-80)
        anchors.centerIn:parent
        Column {
            anchors.fill:parent;anchors.margins:16;spacing:10
            LabelText {width:parent.width;font.weight:Font.DemiBold;text:panel==="css"?"Custom CSS":panel==="note"?"Note":"Footnote"}
            LabelText {visible:panel==="note";width:parent.width;textFormat:Text.PlainText;text:target.text||"";color:secondary}
            ScrollView {
                width:parent.width;height:parent.height-y-46;clip:true
                TextArea {
                    id:noteField;objectName:"reader4Note"
                    wrapMode:TextEdit.Wrap;textFormat:TextEdit.PlainText
                    readOnly:panel==="footnote";selectByMouse:true
                    placeholderText:readOnly?"":panel==="css"?"p { text-indent: 1em }":"Write a note…"
                }
            }
            Row {
                spacing:6
                ReaderButton {visible:panel==="css";text:"Apply";onClicked:{change({css:noteField.text});panel=""}}
                ReaderButton {visible:panel==="note";text:"Save";onClicked:saveNote()}
                ReaderButton {visible:panel==="footnote" && target.chapter>=0;text:"Go to passage";onClicked:jumpTo(target)}
                ReaderButton {text:panel==="note"?"Cancel":"Close";onClicked:panel=""}
            }
        }
    }
    Card {
        visible:panel==="more";x:win.width-width-10;y:55;width:236;height:218
        Column {anchors.centerIn:parent
            ReaderButton {text:"Search book    Ctrl+F";onClicked:beginFind()}
            ReaderButton {text:bookmarked?"Remove bookmark":"Bookmark page    Ctrl+D";onClicked:{bookmark();panel=""}}
            ReaderButton {text:"Saved passages";onClicked:toggle("entries")}
            ReaderButton {text:qsTr("Toggle fullscreen");onClicked:{panel="";win.fullScreen()}}
            ReaderButton {text:qsTr("Minimize");onClicked:{panel="";win.minimize()}}
        ReaderButton {text:marking?"Disable highlight mode":"Enable highlight mode";onClicked:{marking=!marking;panel=""}}
        }
    }
    Card {
        visible:panel==="toc";x:8;y:56;width:310;height:win.height-y-10
        LabelText {x:18;y:15;text:"Contents";font.pixelSize:19;font.weight:Font.DemiBold}
        ListView {
            id:tocView;x:8;y:54;width:parent.width-16;height:parent.height-y-8;clip:true
            property var collapsed:({})
            property int active:-1
            function refresh() {
                let entries=[],skip=999,activeIndex=-1
                for(let [i,row] of reader.toc.entries()){
                    if(row.depth>skip) continue
                    if(row.chapter>=0 && row.chapter<=reader.chapterIndex)activeIndex=entries.length
                    entries.push(Object.assign({key:i},row))
                    skip=collapsed[i]?row.depth:999
                }
                model=entries;active=activeIndex
                if(active>=0)positionViewAtIndex(active,ListView.Contain)
            }
            onVisibleChanged:if(visible)refresh()
            ScrollBar.vertical:ScrollBar{}
            delegate:Item {
                id:tocRow
                required property var modelData
                required property int index
                width:tocView.width-8;height:42
                ReaderButton {
                    anchors.fill:parent;chosen:tocRow.index===tocView.active
                    contentItem:LabelText {leftPadding:28+tocRow.modelData.depth*12;text:tocRow.modelData.label;color:parent.chosen?accent:primary}
                    onClicked:{
                        const dest=reader.resolveLink(tocRow.modelData.href)
                        jumpTo(dest.chapter>=0?dest:tocRow.modelData)
                    }
                }
                ReaderButton {visible:tocRow.modelData.parentRow;x:tocRow.modelData.depth*12;y:4
                    text:tocView.collapsed[tocRow.modelData.key]?"›":"⌄"
                    onClicked:{let k=tocRow.modelData.key;tocView.collapsed[k]=!tocView.collapsed[k];tocView.refresh()}}
            }
        }
    }
    component Scale:Column {
        id:scaleRow
        required property string key
        required property string caption
        property real low:0
        property real high:10
        property real increment:1
        property string suffix:""
        width:parent.width
        readonly property bool compact:win.height<520
        LabelText {visible:!scaleRow.compact;width:parent.width;text:scaleRow.caption}
        Row {
            width:parent.width;height:36
            LabelText {visible:scaleRow.compact;width:scaleRow.key==="size"?70:112;height:34;text:scaleRow.caption}
            ReaderButton {visible:scaleRow.key==="size";text:"A−";onClicked:change({size:Math.max(12,prefs.size-1)})}
            Slider {
                id:slider
                width:parent.width-(scaleRow.key==="size"?84:0)-(scaleRow.compact?(scaleRow.key==="size"?70:112):0);height:34
                from:scaleRow.low;to:scaleRow.high;stepSize:scaleRow.increment
                value:prefs[scaleRow.key];snapMode:Slider.SnapAlways;hoverEnabled:true
                onMoved:{let v={};v[scaleRow.key]=Math.round(value*10)/10;change(v)}
                background:Rectangle {
                    x:slider.leftPadding;y:slider.height/2-2;width:slider.availableWidth;height:4;radius:2;color:edge
                    Rectangle {width:parent.width*slider.position;height:4;radius:2;color:accent}
                }
                handle:Rectangle {
                    x:slider.leftPadding+(slider.availableWidth-width)*slider.position;y:8
                    width:18;height:18;radius:10;color:surface;border.width:4;border.color:accent
                    ToolTip.visible:slider.hovered || slider.pressed
                    ToolTip.text:String(Math.round(slider.value*10)/10)+scaleRow.suffix
                }
            }
            ReaderButton {visible:scaleRow.key==="size";text:"A+";onClicked:change({size:Math.min(40,prefs.size+1)})}
        }
    }
    component Options:Row {
        id:opts
        required property var labels
        required property var hints
        required property int selected
        signal pick(int idx)
        width:parent.width;spacing:6
        Repeater {
            model:opts.labels
            ReaderButton {
                required property int index
                required property string modelData
                width:(opts.width-(opts.labels.length-1)*6)/opts.labels.length
                chosen:index===opts.selected
                hint:opts.hints[index];text:opts.labels.length===4?"":modelData
                id:choice
                Accessible.name:hint
                Column {
                    visible:opts.labels.length===4;anchors.centerIn:parent;spacing:3;width:20
                    Repeater {
                        model:4
                        Rectangle {
                            required property int index
                            height:1;width:index%2===0 || choice.index===2?20:13
                            x:choice.index===3?20-width:choice.index===1?(20-width)/2:0
                            color:choice.chosen?accent:primary
                        }
                    }
                }
                font.pixelSize:opts.labels.length===4?17:13
                onClicked:opts.pick(index)
            }
        }
    }
    Card {
        id:fly
        visible:panel==="text" || panel==="layout"
        x:win.width-width-10;y:56;width:330
        height:Math.min(win.height-y-8,settingsBody.height+28)
        Flickable {
            anchors.fill:parent;anchors.margins:14
            clip:true;contentWidth:width;contentHeight:settingsBody.height
            boundsBehavior:Flickable.StopAtBounds
            ScrollBar.vertical:ScrollBar{}
            Connections {target:win;function onPanelChanged(){settingsBody.parent.contentY=0}}
            Column {
                id:settingsBody;width:parent.width-6;spacing:win.height<520?4:10
                Item {
                    width:parent.width;height:34
                    LabelText {height:34;text:panel==="text"?"Text & spacing":"Layout & themes";font.pixelSize:18;font.weight:Font.DemiBold}
                    ReaderButton {anchors.right:parent.right;text:"Reset";onClicked:change(panel==="text"?defaults:layoutDefaults)}
                }
                Column {
                    visible:panel==="text";spacing:win.height<520?3:6;width:parent.width
                    Scale {caption:"Text size";key:"size";low:12;high:40}
                    LabelText {text:"Font style"}
                    ComboBox {
                        id:faces;width:parent.width;height:36
                        model:reader.fonts().filter(name=>!/MDL2|Icons|Wingdings|Webdings|Marlett|Dingbats|Symbol|Emoji|Assets/i.test(name))
                        currentIndex:Math.max(0,model.indexOf(prefs.face))
                        onActivated:change({face:currentText})
                        font.family:prefs.face==="Book Default"?"Segoe UI":prefs.face
                        popup.height:Math.min(300,win.height*.45)
                        delegate:ItemDelegate {
                            required property int index
                            required property string modelData
                            width:faces.width-4;height:36
                            contentItem:LabelText {text:parent.modelData;font.family:parent.index===0?"Segoe UI":parent.modelData}
                            highlighted:index===faces.highlightedIndex
                            Rectangle {width:3;height:parent.height;color:accent;visible:parent.index===faces.currentIndex}
                        }
                    }
                    Scale {caption:prefs.weight?"Weight":"Publisher weight";key:"weight";low:0;high:900;increment:100}
                    Scale {caption:"Line space";key:"line";low:1;high:2.4;increment:.1;suffix:"×"}
                    Scale {caption:"Word space";key:"word"}
                    Scale {caption:"Paragraph space";key:"para"}
                    ReaderButton {text:"Custom CSS…";onClicked:{panel="css";noteField.text=prefs.css;noteField.forceActiveFocus()}}
                    LabelText {text:"Text alignment"}
                    Options {
                        labels:hints
                        hints:["Left","Center","Justify","Right"]
                        selected:hints.indexOf(prefs.align.charAt(0).toUpperCase()+prefs.align.slice(1))
                        onPick:i=>change({align:hints[i].toLowerCase()})
                    }
                }
                Column {
                    visible:panel==="layout";spacing:win.height<520?5:10;width:parent.width
                    Options {
                        labels:["Follow system","Use one theme"];hints:labels
                        selected:prefs.follow?0:1
                        onPick:i=>change({follow:i===0,theme:requestedTheme})
                    }
                    LabelText {text:prefs.follow?(darkOS?"Theme for dark mode":"Theme for light mode"):"Page theme"}
                    Grid {
                        columns:3;spacing:6;width:parent.width
                        Repeater {
                            model:themes
                            Button {
                                id:swatch
                                required property var modelData
                                required property int index
                                width:94;height:win.height<520?40:52
                                background:Rectangle {radius:7;color:swatch.modelData[1];border.width:currentTheme===swatch.index?2:1;border.color:currentTheme===swatch.index?accent:edge}
                                contentItem:LabelText {text:swatch.modelData[0];color:swatch.modelData[2];horizontalAlignment:Text.AlignHCenter;font.family:"Georgia"}
                                onClicked:change(prefs.follow?(darkOS?{dark:index}:{light:index}):{theme:index})
                            }
                        }
                        ReaderButton {width:94;height:win.height<520?40:52;text:"+  Add";hint:"Add theme";onClicked:{editor.visible=!editor.visible;if(editor.visible)Qt.callLater(()=>settingsBody.parent.contentY=Math.max(0,settingsBody.height-settingsBody.parent.height))}}
                    }
                    Column {
                        id:editor;visible:false;width:parent.width;spacing:5
                        TextField {id:customName;width:parent.width;placeholderText:"Theme name";maximumLength:18;placeholderTextColor:secondary}
                        Row {
                            spacing:6
                            TextField {id:ground;width:102;text:"#f7efdf";placeholderText:"Paper";maximumLength:7;placeholderTextColor:secondary}
                            TextField {id:typeInk;width:102;text:"#28231a";placeholderText:"Ink";maximumLength:7;placeholderTextColor:secondary}
                            ReaderButton {text:"Save";enabled:customName.text.trim().length>0 && /^#[a-f\d]{6}$/i.test(ground.text) && /^#[a-f\d]{6}$/i.test(typeInk.text) && Math.abs(brightness(preview.color)-brightness(sample.color))>.3
                                onClicked:{change({custom:prefs.custom.concat([[customName.text,ground.text,typeInk.text]]),theme:themes.length,follow:false});editor.visible=false;customName.clear()}}
                        }
                        Rectangle {id:preview;width:parent.width;height:30;color:/^#[a-f\d]{6}$/i.test(ground.text)?ground.text:"#ffffff"
                            Text {id:sample;anchors.centerIn:parent;text:"Paper  /  Ink";color:/^#[a-f\d]{6}$/i.test(typeInk.text)?typeInk.text:"#222222"}}
                    }
                    ReaderButton {text:"Invert images in dark themes";chosen:prefs.invert;onClicked:change({invert:!prefs.invert})}
                    ReaderButton {text:"Reading ruler";chosen:prefs.ruler;onClicked:change({ruler:!prefs.ruler})}
                    Scale {visible:prefs.ruler;caption:"Band height";key:"band";low:48;high:200}
                    Scale {visible:prefs.ruler;caption:"Band position";key:"bandY";low:0;high:100;suffix:"%"}
                    Scale {visible:prefs.ruler;caption:"Dim outside";key:"dim";low:0;high:100;suffix:"%"}
                    LabelText {text:"Page layout"}
                    Options {labels:["Scroll","Single","Spread"];hints:["Continuous scroll","Single page","Two-page spread"];selected:prefs.mode;onPick:i=>change({mode:i})}
                    LabelText {visible:prefs.mode===2 && columns===1;text:"Widen the window for two pages.";color:secondary}
                    Scale {caption:"Reading width";key:"measure";low:30;high:100;suffix:"%"}
                    ReaderButton {text:"Use as default for all books";onClicked:{
                        bookDefaults=Object.assign({},prefs);win.saveDefaults(bookDefaults);panel=""
                    }}
                    ReaderButton {text:"Restore book defaults";onClicked:{
                        change(Object.assign({custom:[],marker:0},defaults,layoutDefaults,bookDefaults));panel=""
                    }}
                }
            }
        }
    }
    Shortcut {sequences:["Right","PgDown","Space"];enabled:win.visible && !typing && !panel;onActivated:step(1)}
    Shortcut {sequences:["Left","PgUp"];enabled:win.visible && !typing && !panel;onActivated:step(-1)}
    Shortcut {sequences:["Ctrl++","Ctrl+="];enabled:win.visible && !typing;onActivated:change({size:Math.min(40,prefs.size+1)})}
    Shortcut {enabled:win.visible && !typing;sequence:"Ctrl+-";onActivated:change({size:Math.max(12,prefs.size-1)})}
    Shortcut {enabled:win.visible && !typing;sequence:"Ctrl+0";onActivated:change({size:defaults.size})}
    Shortcut {sequence:"Ctrl+F";enabled:win.visible && panel!=="note" && panel!=="css";onActivated:beginFind()}
    Shortcut {sequence:"Ctrl+D";enabled:win.visible && !typing;onActivated:bookmark()}
    Shortcut {sequence:"Ctrl+C";enabled:win.visible && !!term && !typing;onActivated:reader.copySelection(firstSelected,end)}
    Shortcut {sequence:"Alt+Left";enabled:win.visible && history.length>0 && !typing;onActivated:previousPassage()}
}
