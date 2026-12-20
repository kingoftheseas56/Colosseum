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
        if(reader.pageCount<1){console.warn("Reader 4 EPUB layout returned no pages");loaded=false;return false}
        forceActiveFocus()
        return true
    }
    function handleEscape() {
        if(turning)book.item.finish(false)
        else if(panel) panel=""
        else if(term) clearSelection()
        else leave()
    }
    readonly property bool mobile: Qt.platform.os === "android"
    font.family: mobile ? "Roboto" : "Segoe UI"
    font.pixelSize: 14

    property var presets: [
        ["White","#ffffff","#24262a"], ["Silver","#e4e6e8","#232931"],
        ["Sepia","#f6ecd7","#493523"], ["Night","#191c22","#d5d8df"],
        ["Solarized","#002b36","#a9bdbc"]]
    property var defaults: ({size:20,css:"",weight:0,face:"Book Default",line:1.5,word:0,para:0,align:"left"})
    property var layoutDefaults: ({curl:true,invert:false,ruler:false,band:92,dim:42,bandY:40,mode:1,measure:mobile?91:80,follow:false,theme:"parchment",light:"parchment",dark:"midnight"})
    property var prefs: Object.assign({custom:[],marker:0},defaults,layoutDefaults)
    // Keep numeric preset and custom indices stable in existing libraries.
    // [label, paper, ink, key, accent, tint, control ink, photographed paper]
    readonly property var stocks: [
        ["Parchment","#f4e6ca","#4b301d","parchment","#903820","#ebd3b0","#241206",""],
        ["Glossy","#f5f6fa","#233049","glossy","#255da3","#d8e4f4","#101a2d",""],
        ["Papyrus","#b2875b","#2a1608","papyrus","#6b2a10","#e2c49a","#1e0e04","papyrus"],
        ["Vellum","#ebe4d3","#2e2418","vellum","#7a3b1c","#e6d6b6","#1d150c","vellum"],
        ["Washi","#d1c7bb","#2b2622","washi","#8b2f2a","#e4d6c8","#1c1815","washi"],
        ["Laid","#dcd1c0","#33281e","laid","#7c3a1e","#e6d4b8","#211912","laid"],
        ["Wove","#d7d6d4","#22252a","wove","#2f4f7a","#d9e0ea","#14171b","wove"],
        ["Cream","#d6cdb8","#2d261c","cream-book","#7a4a1e","#e8d9b8","#1c170f","cream-book"],
        ["Bible","#f4f3f1","#1b1b1d","bible","#8c1c1c","#f0d9d9","#101012","bible"],
        ["Newsprint","#b1a7a2","#1a1817","newsprint","#5a2020","#d2c6c0","#0e0d0c","newsprint"],
        ["Pulp","#d9caba","#3a2a1a","pulp","#8a4a14","#ead4b4","#241708","pulp"],
        ["Midnight","#353537","#e9e2d0","midnight","#e0b45c","#55504a","#f4eedf","midnight"],
        ["Obsidian","#161417","#d4d6dc","obsidian","#b8c2d4","#34363c","#eceef2","obsidian"]]
    readonly property var stock: stocks.find(t=>t[3]===currentTheme) ?? null
    readonly property url papers: mobile ? "assets:/reader2/papers/" : Qt.resolvedUrl("../../../resources/reader2/papers/")
    readonly property url paperPhoto: material && stock && stock[7] ? papers+stock[7]+".jpg" : ""
    readonly property var themes: presets.concat(prefs.custom)
    function paletteFor(key) {
        return stocks.find(t=>t[3]===key) || themes[key] || presets[0]
    }
    function chooseTheme(key) {
        change(prefs.follow?(darkOS?{dark:key}:{light:key}):{theme:key})
    }
    readonly property bool glossy: currentTheme==="glossy"
    readonly property bool material: stock!==null && GraphicsInfo.api!==GraphicsInfo.Software
    readonly property bool turning: book.item?.turning ?? false
    readonly property var pageView:view
    readonly property int headSpace:height<560?48:60
    readonly property real leaf:book.width/columns
    readonly property real pitch:material?leaf:reader.pageWidth+42
    readonly property real panelY:material?book.y+headSpace+4:56
    readonly property real panelX:material?book.x+16:10
    readonly property bool darkOS: Application.styleHints.colorScheme === Qt.Dark
    readonly property var requestedTheme: prefs.follow ? (darkOS ? prefs.dark : prefs.light) : prefs.theme
    // Publish the palette only after synchronous page images have been replaced.
    property var currentTheme: 0
    readonly property color paper: paletteFor(currentTheme)[1]
    readonly property color ink: paletteFor(currentTheme)[2]
    readonly property bool night: brightness(paper)<0.5
    readonly property color surface: material?paper:night ? "#25292f" : "#fffefa"
    readonly property color primary: material?ink:night ? "#f4f3ee" : "#242527"
    readonly property color secondary: night ? "#b3b7bf" : "#62676c"
    readonly property color edge: night ? "#424750" : "#deded8"
    readonly property color accent: material?stock[4]:night ? "#82dcca" : "#116c61"
    readonly property color tint: material?stock[5]:night ? "#304d4b" : "#e2f2ee"
    readonly property var markers: night ? ["#ffcb39","#50c790","#63adfa","#fa77ab"] : ["#fbc636","#52d397","#62b2ff","#ff83a4"]
    background: Rectangle {color: win.material?"#171718":win.paper}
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
    property real resumeFraction: 0
    property var entries: []
    property var target: ({})
    property int matchStart: -1
    property int matchEnd: -1
    readonly property bool bookmarked: entries.some(e=>e.kind==="bookmarks" && e.chapter===chapterIndex && e.a===anchor)
    readonly property bool typing: query.activeFocus || noteField.activeFocus || (editor.visible && panel==="theme")
    function publish() {
        if(!loaded || reader.pageCount<1 || resumeFraction>0) return
        if(indexed) fraction=reader.progress(anchor,visiblePage)
        win.updated(Object.assign({},reader.state,{fraction:fraction}),fraction,reader.chapterLabel)
    }
    function bookmark() {
        if(turning)return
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
        if(turning)book.item.finish(false)
        if(entry.chapter===undefined || entry.chapter<0)return
        const prior={chapter:chapterIndex,a:anchor}
        syncing=true
        const point=reader.jump(entry)
        if(book.item)book.item.refresh()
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
        if(turning)return
        if(panel!=="find")toggle("find")
        query.forceActiveFocus()
        query.selectAll()
    }
    function refreshResults() {
        results.model=panel==="find" ? (indexed ? reader.findText(query.text) : []) : entries
    }
    onPanelChanged: {
        themePrefs=false
        if(panel==="find" || panel==="entries") refreshResults()
        if(!panel) win.forceActiveFocus()
    }
    onEntriesChanged: if(panel==="entries") refreshResults()

    property bool themePrefs:false
    property string panel: ""
    property int firstSelected: -1
    property int end: -1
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
        if(turning)return
        clearSelection(); panel=panel===name ? "" : name
    }
    function change(values) {
        prefs=Object.assign({},prefs,values)
        reader.saveSettings(JSON.stringify(prefs))
        if(!reflow.running) reflow.start()
    }
    function apply() {
        if(!loaded) return
        if(turning)book.item.finish(false)
        syncing=true
        scrolling=prefs.mode===0
        columns=prefs.mode===2 && width>=820 ? 2 : 1
        let maxWidth=width-72-(columns-1)*42
        let w=Math.floor(Math.min(maxWidth/columns,Math.max(245,maxWidth*prefs.measure/(100*columns))))
        let h=Math.max(240,Math.floor(height-52))
        const next = requestedTheme
        const stocked=stocks.some(t=>t[3]===next) && GraphicsInfo.api!==GraphicsInfo.Software
        const colors=stocked?[null,"#ffffff","#141414"]:paletteFor(next)
        if(stocked) {
            // The stock fills the window. Limit line length independently.
            const lineLimit=columns===1?prefs.size*54:width/columns
            w=Math.max(1,Math.floor(Math.min(width/columns,lineLimit)*Math.min(.9,prefs.measure/100+.05)))
            h=Math.max(1,height-headSpace-30)
        }
        reader.configure(w,h,Screen.devicePixelRatio,Object.assign({},prefs,{paper:colors[1],ink:colors[2],scroll:scrolling}),anchor)
        currentTheme = next
        if(book.item)book.item.refresh()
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
        if(book.item)book.item.refresh()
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
        if(coverMoving || contentsOpen)return
        if(material && !scrolling && prefs.curl && book.item && !book.item.failed) {
            if(!reflow.running)book.item.step(d)
            return
        }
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
            win.clearSelection()
            matchStart=-1;matchEnd=-1
            generation++; saved=reader.marks()
            if(book.item && !turning && !syncing)book.item.refresh()
        }
        function onIndexReady() {
            if(resumeFraction>0) {
                const destination=reader.destination(Math.min(1,resumeFraction))
                resumeFraction=0
                jumpTo(destination,false)
            }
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
    onWidthChanged:reflow.restart()
    onHeightChanged:reflow.restart()
    Timer {id:reflow;interval:65;onTriggered:win.apply()}
    Timer {id:wheelDelay;interval:220}
    onDarkOSChanged: if(prefs.follow) reflow.restart()
    component LabelText: Text {
        color: win.primary; font.pixelSize:14; font.family:"Segoe UI"
        verticalAlignment:Text.AlignVCenter; elide:Text.ElideRight
    }
    component ReaderButton: Button {
        id: act
        property color textInk:chosen?win.accent:win.primary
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
            color:act.textInk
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

    property url assets: mobile ? "assets:/colosseum-runtime/assets/" : Qt.resolvedUrl("../../../assets/")
    readonly property url leatherSource: (mobile || Qt.platform.os === "osx" || Qt.platform.os === "linux") ? "qrc:/Reader4/leather.webp"
                                                : assets+"universes/hall/sherlock-holmes/leather.webp"
    readonly property bool narrow: width<680
    readonly property bool tiny: width<485
    readonly property color gold:"#f4cb7d"
    component Tool: Button {
        id:tool
        property string glyph:""
        property string hint
        property bool chosen:false
        width:win.tiny?24:win.narrow?30:40;height:38
        hoverEnabled:true
        Accessible.name:hint
        ToolTip.visible:hovered && !!hint && !win.contentsOpen && !win.coverMoving
        ToolTip.text:hint
        ToolTip.delay:430
        background:Rectangle {
            radius:6;color:tool.chosen?"#38eeb855":tool.hovered||tool.visualFocus?"#26ffffff":"transparent"
            border.color:tool.visualFocus?gold:"transparent"
        }
        contentItem:Item {
            Image {
                visible:!!tool.glyph
                anchors.centerIn:parent
                source:tool.glyph?win.assets+"icons/reader2/"+tool.glyph+".svg":""
                sourceSize:Qt.size(44,44);width:win.narrow?19:22;height:width
                opacity:tool.enabled?1:.36
            }
            Text {anchors.centerIn:parent;text:tool.text;color:"#fff5df";font.pixelSize:18}
        }
    }
    component Divider:Rectangle {
        width:1;height:20;anchors.verticalCenter:parent.verticalCenter;color:"#4affebcb"
        visible:!win.narrow
    }
    Item {
        id:readingSurface
        anchors.fill:parent
        clip:true
        Rectangle {anchors.fill:parent;color:win.paper;visible:!material}
    }
    Rectangle {
        parent:readingSurface
        id:top;visible:!material && !adjusting;width:parent.width;height:52;color:"#201d1b";z:5
        Image {
            anchors.fill:parent
            source:material?"":win.leatherSource
            sourceClipRect:Qt.rect(292,38,624,154)
            fillMode:Image.Tile
            opacity:.82
        }
        Rectangle {anchors.bottom:parent.bottom;width:parent.width;height:1;color:"#99795733"}
        Row {
            id:leftTools;x:win.narrow?4:14;anchors.verticalCenter:parent.verticalCenter;spacing:win.narrow?0:5
            Tool {glyph:"back";hint:"Back";objectName:"reader4Back";onClicked:win.leave()}
            Divider {}
            Tool {glyph:"contents";hint:"Contents";objectName:"reader4Contents";chosen:panel==="toc";onClicked:win.toggle("toc")}
            Tool {glyph:"passages";hint:"Bookmarks, notes and highlights";chosen:panel==="entries";onClicked:win.toggle("entries")}
            Tool {glyph:"bookmark";hint:bookmarked?"Remove bookmark":"Bookmark page   Ctrl+D";chosen:bookmarked;onClicked:bookmark()}
            Tool {glyph:"return";visible:history.length>0 && !win.narrow;hint:"Previous passage   Alt+Left";onClicked:previousPassage()}
        }
        Tool {
            id:location;objectName:"reader4Location"
            anchors.horizontalCenter:parent.horizontalCenter
            anchors.horizontalCenterOffset:Math.min(0,(leftTools.width-rightTools.width)/2)
            anchors.verticalCenter:parent.verticalCenter
            width:Math.min(460,Math.max(42,top.width-leftTools.width-rightTools.width-(win.narrow?12:48)))
            chosen:panel==="position";hint:"Go to a page   Ctrl+G"
            onClicked:win.toggle("position")
            contentItem:Item {
                Row {
                    anchors.centerIn:parent;spacing:10
                    LabelText {
                        visible:location.width>138
                        width:Math.max(0,Math.min(implicitWidth,location.width-84))
                        text:reader.title;textFormat:Text.PlainText
                        color:"#fff5dc";font.family:"Georgia";font.pixelSize:17
                    }
                    LabelText {
                        text:(indexed?Math.floor(fraction*100)+"%":"â€¦")+" â–¾"
                        font.pixelSize:13;color:gold;font.weight:Font.DemiBold;height:22
                    }
                }
            }
        }
    }
    Row {
        id:rightTools
        parent:readingSurface
        anchors.right:parent.right;anchors.rightMargin:win.width<680?4:14
        y:((material?headSpace:52)-height)/2;z:6
        visible:!turning
        spacing:win.width<680?0:10
        opacity:!material || imprint.awake?1:0
        enabled:opacity>.1
        Behavior on opacity {NumberAnimation {duration:180}}
        ReadingTools {visible:!adjusting}
        ActionDivider {visible:windowButtons.visible && !adjusting && win.width>=620}
        WindowTools {id:windowButtons;visible:!win.mobile}
    }
    component Stripes:Repeater {
                    id:strip
                    required property var pageItem
                    property int a
                    property int b
                    property color shade
                    model:pageItem.visible && generation>0 && a>=0 && b>=0 ? reader.bars(pageItem.num,a,b) : []
                    Rectangle {
                        required property var modelData
                        x:modelData.x-1;y:modelData.y;width:modelData.w+2;height:modelData.h
                        radius:2;color:strip.shade
                        opacity:night?.36:.44
                    }
                }
    Loader {
        parent:readingSurface
        id:book
        objectName:"reader4Paper"
        anchors.fill:parent
        active:material
        source:"PaperBook.qml"
        onLoaded:{item.host=win;hideInk.restart()}
    }
    // The text keeps its selection and link gestures. Only the outer
    // margins start a curl, including when the last spread has a blank leaf.
    MouseArea {
        parent:readingSurface
        anchors.fill:book
        visible:material && !scrolling
        cursorShape:pressed?Qt.ClosedHandCursor:Qt.PointingHandCursor
        property real origin
        property int direction
        onPressed:m=>{
            origin=m.x
            direction=m.x>width/2?1:-1
            if(turning || reflow.running || !book.item){m.accepted=false;return}
            if(prefs.curl && !book.item.failed)
                book.item.dragging=book.item.begin(direction,m.y>height/2?1:-1)
        }
        onPositionChanged:m=>{
            if(book.item?.dragging)
                book.item.progress=Math.max(.001,Math.min(.999,direction*(origin-m.x)/width))
        }
        onReleased:m=>{
            if(book.item?.dragging)book.item.settle(Math.abs(m.x-origin)<6 || book.item.progress>.32)
            else if(!prefs.curl || book.item?.failed)win.step(direction)
        }
        onCanceled:if(book.item?.dragging)book.item.settle(false)
        onWheel:e=>{if(!wheelDelay.running){win.step(e.angleDelta.y<0?1:-1);wheelDelay.restart()}}
    }
    HoverHandler {
        enabled:material
        property point previous:Qt.point(-1,-1)
        onPointChanged:{
            if(point.position.x===previous.x && point.position.y===previous.y)return
            previous=point.position
            hideInk.restart()
        }
    }
    Timer {id:hideInk;interval:3900}
    onMaterialChanged:if(material)hideInk.restart()
    component InkTool:Button {
        id:button
        required property string glyph
        required property string hint
        property bool chosen:false
        width:win.mobile?Math.min(42,Math.floor(win.width*.88/10)):Math.max(19,Math.min(34,Math.floor((win.width*.90-84)/15)))
        height:win.mobile?42:34
        padding:2
        hoverEnabled:true
        Accessible.name:hint
        ToolTip.visible:hovered && !win.contentsOpen && !win.coverMoving
        ToolTip.text:hint
        ToolTip.delay:450
        icon.source:win.assets+"icons/reader2/"+glyph+".svg"
        icon.width:20;icon.height:20
        icon.color:(win.material || win.adjusting)?(chosen || hovered?win.accent:win.ink):(chosen || hovered?win.gold:"#fff5df")
        background:Rectangle {
            radius:4;color:win.material?win.accent:win.gold
            opacity:button.chosen?.17:button.hovered || button.visualFocus?.09:0
        }
    }
    Item {
        parent:readingSurface
        id:imprint
        anchors.fill:book;z:5
        visible:material && !turning
        readonly property bool awake:hideInk.running || headerHover.hovered || !!panel
        Item {
            width:parent.width;height:headSpace
            HoverHandler {id:headerHover}
            MouseArea {anchors.fill:parent;enabled:!adjusting;onClicked:hideInk.restart()}
            Row {
                id:leftInk;visible:!adjusting || wideHead;x:win.mobile?4:leaf*.067;anchors.verticalCenter:parent.verticalCenter
                opacity:imprint.awake?1:0;enabled:opacity>.1
                Behavior on opacity {NumberAnimation {duration:180}}
                InkTool {glyph:"back";hint:"Back";onClicked:win.leave()}
                InkTool {objectName:"paperContents";glyph:"contents";hint:"Contents";chosen:panel==="toc";onClicked:win.toggle("toc")}
                InkTool {glyph:"passages";hint:"Bookmarks, notes and highlights";chosen:panel==="entries";onClicked:win.toggle("entries")}
                InkTool {glyph:"return";visible:history.length>0 && !win.narrow;hint:"Previous passage   Alt+Left";onClicked:win.previousPassage()}
                InkTool {glyph:"bookmark";hint:bookmarked?"Remove bookmark":"Bookmark this page";chosen:bookmarked;onClicked:win.bookmark()}
            }
        }
        Repeater {
            model:material?columns:0
            Item {
                required property int index
                x:index*leaf;width:leaf;height:book.height
                Rectangle {x:leaf*.074;width:leaf*.852;y:headSpace-5;height:1;color:ink;opacity:.39}
                Rectangle {anchors.horizontalCenter:parent.horizontalCenter;y:headSpace-7;width:5;height:5;rotation:45;color:ink;opacity:.65}
                LabelText {
                    visible:!adjusting || (index===0 && wideHead)
                    x:index===0?leftInk.x+leftInk.width+4:leaf*.075
                    width:Math.max(0,(index===columns-1?rightTools.x-index*leaf-4:leaf*.925)-x)
                    height:headSpace
                    horizontalAlignment:columns===1?Text.AlignHCenter:index?Text.AlignLeft:Text.AlignRight
                    font.family:glossy?"Segoe UI":"Georgia";font.pixelSize:columns===1 && width<120?12:13;font.letterSpacing:columns===1?.6:1.3
                    color:titleMouse.containsMouse?accent:ink
                    textFormat:Text.PlainText;text:(index===0?reader.title:reader.chapterLabel).toUpperCase()
                    MouseArea {
                        id:titleMouse;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked:win.toggle("position")
                    }
                }
                ReaderButton {
                    objectName:"reader4PageButton"+index
                    anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom
                    visible:visiblePage+index<reader.pageCount
                    width:Math.min(leaf,Math.max(112,implicitWidth));height:44
                    topPadding:14;bottomPadding:0
                    text:"Page "+(visiblePage+index+1)+"  â–¾"
                    textInk:hovered || chosen?win.accent:win.ink
                    font.family:glossy?"Segoe UI":"Georgia";font.pixelSize:15;font.weight:Font.DemiBold
                    hint:"Page slider   Ctrl+G";Accessible.name:"Open page slider, page "+(visiblePage+index+1)
                    chosen:panel==="position";onClicked:win.toggle("position")
                }
            }
        }
        Canvas {
            visible:bookmarked;x:leaf*.029;width:12;height:headSpace+8
            onPaint:{
                const c=getContext("2d")
                c.clearRect(0,0,width,height);c.fillStyle="#92372c"
                c.beginPath();c.moveTo(0,0);c.lineTo(width,0);c.lineTo(width,height)
                c.lineTo(width/2,height-7);c.lineTo(0,height);c.closePath();c.fill()
            }
        }
    }
    Flickable {
        parent:readingSurface
        id:view;z:1
        x:material?book.x:0;y:material?book.y+headSpace:52
        width:material?book.width:win.width
        height:material?Math.max(1,book.height-headSpace-30):Math.max(1,win.height-52)
        opacity:turning?0:1
        enabled:!turning
        clip:true
        flickableDirection:Flickable.VerticalFlick
        boundsBehavior:Flickable.DragAndOvershootBounds
        boundsMovement:Flickable.StopAtBounds
        // Wait for release so a reversed drag can cancel and a fling crosses only once.
        property int edgeDirection:0
        onVerticalOvershootChanged:{
            if(!scrolling || syncing || reflow.running || win.panel || selecting) return
            if(dragging || flicking) {
                if(Math.abs(verticalOvershoot)>=16) edgeDirection=verticalOvershoot>0?1:-1
                else if(dragging && Math.abs(verticalOvershoot)<4) edgeDirection=0
            }
        }
        onMovementEnded:{
            const d=edgeDirection
            edgeDirection=0
            if(d && scrolling && !syncing && !reflow.running && !win.panel && !selecting
                    && (d>0?atYEnd:atYBeginning)) win.go(reader.chapterIndex+d,d>0?0:-1)
        }
        contentWidth:width;contentHeight:scrolling?reader.pageCount*reader.pageHeight:height
        interactive:scrolling
        onContentYChanged: {if(!syncing) {track();if(term)clearSelection()}}
        ScrollBar.vertical:ScrollBar {visible:scrolling}
        Repeater {
            model:scrolling?Math.min(5,reader.pageCount):columns
            delegate:Item {
                id:sheet
                required property int index
                readonly property int num:scrolling?base+((index-base%5+5)%5):reader.pageIndex+index
                readonly property int base:Math.max(0,Math.min(reader.pageCount-5,visiblePage-2))
                width:reader.pageWidth;height:reader.pageHeight
                x:Math.round((view.width-width)/2+(index-(columns-1)/2)*(scrolling?0:win.pitch))
                y:scrolling?num*height:0
                visible:num>=0 && num<reader.pageCount && (!scrolling || Math.abs(num-visiblePage)<=2)
                clip:true
                Image {
                    anchors.fill:parent;cache:false;asynchronous:false
                    source:(!material || scrolling || book.item?.failed) && sheet.visible && sheet.num<reader.pageCount && generation>0?"image://"+reader.provider+"/"+generation+"/"+sheet.num:""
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
                MouseArea {
                    anchors.fill:parent
                    property bool holding:false
                    property point start
                    preventStealing:!win.mobile || holding
                    onCanceled:{holding=false;clearSelection()}
                    onPressAndHold:m=>{
                        if(!win.mobile)return
                        holding=true
                        firstSelected=reader.wordAt(sheet.num,m.x,m.y)
                        end=firstSelected;selecting=firstSelected>=0
                    }
                    cursorShape:Qt.IBeamCursor
                    onPressed:m=>{
                        clearSelection();matchStart=-1
                        start=Qt.point(m.x,m.y);holding=false
                        if(win.mobile)return
                        let w=reader.wordAt(sheet.num,m.x,m.y)
                        firstSelected=w;end=w;selecting=w>=0
                    }
                    onPositionChanged:m=>{
                        if(!selecting)return
                        let pos=mapToItem(view.contentItem,m.x,m.y)
                        let n=scrolling?Math.floor(pos.y/sheet.height):sheet.num

                        if(!scrolling && columns===2) {
                            let i=pos.x<view.width/2?0:1
                            n=reader.pageIndex+i
                        }
                        let w=reader.wordAt(n,m.x-(scrolling?0:(n-sheet.num)*win.pitch),m.y-(scrolling?(n-sheet.num)*sheet.height:0))
                        if(w>=0) end=w
                    }
                    onReleased:m=>{
                        if(win.mobile && !holding) {
                            const dx=m.x-start.x
                            if(!scrolling && Math.abs(dx)>32 && Math.abs(dx)>Math.abs(m.y-start.y)) {
                                step(dx<0?1:-1);return
                            }
                            if(Math.abs(dx)>10 || Math.abs(m.y-start.y)>10)return
                            const w=reader.wordAt(sheet.num,m.x,m.y)
                            if(w>=0 && followLink(reader.linkAt(w)))return
                            if(!scrolling && (m.x<width*.22 || m.x>width*.78)) step(m.x<width/2?-1:1)
                            else hideInk.restart()
                            return
                        }
                        holding=false
                        if(firstSelected===end && firstSelected>=0) {
                            for(let v of saved) if(firstSelected>=v.a && firstSelected<=v.b) {
                                firstSelected=v.a;end=v.b;editing=true;break
                            }
                        }
                        if(!editing && firstSelected===end && followLink(reader.linkAt(firstSelected)))return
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
    Rectangle {parent:readingSurface;visible:!material && columns===2;anchors.centerIn:view;width:1;height:view.height*.91;color:ink;opacity:.15}
    Repeater {
        parent:readingSurface
        model:2
        ReaderButton {
            required property int index
            z:2;visible:!material;x:index?win.width-35:1;y:view.y+view.height/2-30
            width:34;height:60;text:index?"â€º":"â€¹";font.pixelSize:28
            hint:index?"Next page":"Previous page";onClicked:win.step(index?1:-1)
            contentItem:Text {text:parent.text;color:ink;opacity:.62;font:parent.font;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
            background:Rectangle {radius:8;color:ink;opacity:parent.hovered?.1:0}
        }
    }
    Loader {
        parent:readingSurface
        z:2;objectName:"reader4Ruler"
        anchors.fill:view
        active:!turning && !!rulerComponent && !!prefs.ruler && generation>0 && reader.hasWords(visiblePage)
        sourceComponent:rulerComponent
        onLoaded:{
            item.on=true
            item.heightPx=Qt.binding(()=>prefs.band)
            item.yPct=Qt.binding(()=>prefs.bandY)
            item.dimPct=Qt.binding(()=>prefs.dim)
        }
    }
    Card {
        id:positionCard;visible:panel==="position";z:3
        y:material?Math.max(panelY,book.y+book.height-height-46):60
        width:Math.min(600,material?book.width-32:win.width-24);height:138
        x:material?(win.width-width)/2:Math.max(12,Math.min(win.width-width-12,location.x+(location.width-width)/2))
        readonly property real preview:seek.pressed?seek.position:win.fraction
        LabelText {
            x:20;y:13;width:parent.width-110;height:26;font.family:"Georgia";font.pixelSize:18
            text:seek.pressed?reader.sectionName(reader.destination(seek.position).chapter??0):reader.chapterLabel||reader.sectionName(reader.chapterIndex)
        }
        LabelText {anchors.right:parent.right;anchors.rightMargin:20;y:16;color:accent;text:Math.floor(positionCard.preview*100)+"%"}
        Slider {
            id:seek;objectName:"reader4Seek"
            x:16;y:37;width:parent.width-32;height:44;enabled:indexed
            from:0;to:1;live:false
            value:win.fraction
            onMoved:if(!pressed)jumpTo(reader.destination(value))
            onPressedChanged:if(!pressed && indexed && positionCard.visible)jumpTo(reader.destination(position))
            background:Rectangle {
                x:seek.leftPadding;y:seek.height/2-2;height:4;radius:2;width:seek.availableWidth;color:win.edge
                Rectangle {width:seek.visualPosition*parent.width;height:4;radius:2;color:accent}
            }
            handle:Rectangle {
                x:seek.leftPadding+seek.visualPosition*(seek.availableWidth-width)
                y:(seek.height-height)/2;width:22;height:22;radius:11;color:accent;border.width:2;border.color:surface
            }
        }
        Repeater {
            model:2
            InkTool {
                required property int index
                objectName:index?"reader4PageNext":"reader4PagePrevious"
                x:index?positionCard.width-width-8:8;y:81;width:54;height:50
                hint:index?"Next page":"Previous page"
                glyph:index?"chevron-right":"chevron-left"
                icon.width:36;icon.height:36;icon.color:win.ink
                onClicked:win.step(index?1:-1)
            }
        }
        LabelText {
            anchors.horizontalCenter:parent.horizontalCenter;y:81;height:50;width:parent.width-128
            horizontalAlignment:Text.AlignHCenter;color:ink;font.pixelSize:14
            text:seek.pressed?"Release to jump":"Page "+(visiblePage+1)+" of "+reader.pageCount
        }
    }
    MouseArea {
        y:material?panelY-4:52;height:win.height-y;width:parent.width
        visible:(panel!=="" && !contentsOpen) || term!==""
        onPressed:m=>{
            if(!panel && term && m.x>=(win.leaf-reader.pageWidth)/2 && m.x<=win.width-(win.leaf-reader.pageWidth)/2) {
                clearSelection()
                m.accepted=false
            }
        }
        onClicked:{panel="";clearSelection()}
        onWheel:e=>{panel="";clearSelection();e.accepted=false}
    }
    // WordNet entries are emitted by wordnet.py as escaped definitions
    // separated by double breaks, prefixed by the resolved headword.
    function senses(html) {
        const parts=html.replace(/^<b>.*?<\/b><br>/,"").split("<br><br>")
        const names={noun:"Noun",verb:"Verb",adj:"Adjective",adv:"Adverb"}
        let rows=[],last="",number=0
        for(const part of parts) {
            const match=/^<i>(noun|verb|adj|adv)<\/i>\s*(.*)$/.exec(part)
            if(!match)continue
            const label=names[match[1]]
            if(last!==label)number=0
            const split=match[2].indexOf("; &quot;")
            rows.push({heading:label===last?"":label,number:++number,
                meaning:split<0?match[2]:match[2].slice(0,split),
                example:split<0?"":match[2].slice(split+2)})
            last=label
        }
        return rows
    }
    Card {
        id:pop;objectName:"reader4Selection"
        readonly property bool dictionary:!editing && firstSelected===end && !!term
        readonly property var meanings:dictionary?win.senses(result):[]
        readonly property string lemma:(/^<b>(.*?)<\/b>/.exec(result)||[])[1]||""
        visible:term!==""
        width:Math.min(win.width-16,dictionary?394:350)
        radius:5;border.color:Qt.alpha(primary,.24)
        height:body.height+24
        x:Math.min(win.width-width-8,Math.max(8,popX-width/2))
        y:Math.max(54,Math.min(win.height-height-6,popY>height+75?popY-height-18:popY+20))
        Image {anchors.fill:parent;source:material && pop.visible?"grain.png":"";fillMode:Image.Tile;opacity:glossy?.02:.055}
        Column {
            id:body;x:12;y:12;width:parent.width-24;spacing:9
            Item {
                width:parent.width;height:34;visible:pop.dictionary
                LabelText {
                    x:4;width:parent.width-145;height:34;text:term;textFormat:Text.PlainText
                    font.family:"Georgia";font.pixelSize:23
                }
                LabelText {
                    anchors.right:closeWord.left;height:34;text:"WORDNET  3.0"
                    font.pixelSize:11;font.letterSpacing:1.4;color:accent
                }
                ReaderButton {id:closeWord;anchors.right:parent.right;width:32;text:"Ã—";font.pixelSize:19;hint:"Close";onClicked:win.clearSelection()}
            }
            Rectangle {visible:pop.dictionary;width:parent.width;height:1;color:Qt.alpha(primary,.26)}
            LabelText {
                visible:pop.dictionary && pop.lemma!=="" && pop.lemma!==term.toLowerCase()
                text:"From  "+pop.lemma;textFormat:Text.StyledText;color:secondary;font.italic:true
                width:parent.width
            }
            LabelText {
                objectName:"reader4LookupStatus"
                visible:pop.dictionary && !pop.meanings.length
                width:parent.width;leftPadding:4;height:28
                text:waiting?"Looking upâ€¦":result||"No entry in the offline dictionary."
                textFormat:Text.PlainText
            }
            ListView {
                id:definitions;objectName:"reader4Meanings"
                visible:pop.dictionary && count>0
                width:parent.width;height:Math.max(1,Math.min(contentHeight,win.height*.34,260))
                boundsBehavior:Flickable.StopAtBounds;clip:true;spacing:10
                model:pop.meanings
                onModelChanged:positionViewAtBeginning()
                ScrollBar.vertical:ScrollBar {}
                delegate:Column {
                    id:sense
                    required property var modelData
                    x:4;width:definitions.width-16;spacing:4
                    LabelText {
                        text:sense.modelData.heading.toUpperCase();visible:!!text;color:accent
                        font.letterSpacing:1.3;font.weight:Font.DemiBold;font.pixelSize:11
                    }
                    Row {
                        width:parent.width
                        LabelText {width:24;text:sense.modelData.number+".";color:accent;font.family:"Georgia"}
                        Column {
                            width:parent.width-24;spacing:4
                            Text {
                                width:parent.width;wrapMode:Text.Wrap;textFormat:Text.StyledText
                                text:sense.modelData.meaning;color:primary;font.family:"Georgia";font.pixelSize:16
                            }
                            Text {
                                visible:!!text;width:parent.width;wrapMode:Text.Wrap;textFormat:Text.StyledText
                                text:sense.modelData.example;color:secondary;font.family:"Georgia";font.italic:true;font.pixelSize:14
                            }
                        }
                    }
                }
            }
            Rectangle {visible:pop.dictionary;width:parent.width;height:1;color:Qt.alpha(primary,.2)}
            Row {
                spacing:pop.dictionary?4:1
                Repeater {
                    model:markers
                    ReaderButton {
                        required property int index
                        required property string modelData
                        width:28;hint:editing?"Change color":"Highlight"
                        id:colorButton
                        contentItem:Item {Rectangle {width:19;height:19;anchors.centerIn:parent;radius:10;color:colorButton.modelData}}
                        onClicked:win.paint(index)
                    }
                }
                ReaderButton {visible:editing;text:"Delete";onClicked:win.paint(-1)}
                ReaderButton {visible:!editing;text:pop.dictionary?"Look up â†—":"Web â†—";hint:"Search web";onClicked:if(reader.search(term,pop.dictionary)) clearSelection()}
                ReaderButton {text:"Copy";onClicked:{reader.copySelection(firstSelected,end);clearSelection()}}
                ReaderButton {text:editing?"Edit note":"Add note";onClicked:{
                    const a=Math.min(firstSelected,end),b=Math.max(firstSelected,end)
                    openNote(entries.find(e=>e.kind==="marks" && e.chapter===chapterIndex && e.a===a && e.b===b)
                             || {kind:"marks",chapter:chapterIndex,a:a,b:b,color:prefs.marker,text:reader.quote(a,b)})
                }}
            }
        }
    }
    Card {
        id:passageSlip
        readonly property var headings:reader.toc
        function heading(chapter) {
            let heading=""
            for(const row of headings) {
                if(row.chapter>=0 && row.chapter<=chapter)heading=row.label
            }
            return heading || reader.sectionName(chapter)
        }
        objectName:"reader4PassageSlip"
        readonly property bool searching:panel==="find"
        visible:panel==="entries" || searching
        x:searching?win.width-width-panelX:panelX
        y:panelY;width:Math.min(420,win.width-2*panelX)
        height:Math.min(win.height-y-14,results.y+Math.max(0,results.contentHeight)+30)
        radius:3;border.color:Qt.alpha(primary,.24)
        Image {
            anchors.fill:parent;source:material && passageSlip.visible?"grain.png":""
            fillMode:Image.Tile;opacity:glossy?.02:.065
        }
        Column {
            x:16;y:12;width:parent.width-32;spacing:7
            Item {
                width:parent.width;height:36
                LabelText {
                    visible:!passageSlip.searching
                    width:parent.width-40;height:36;font.family:"Georgia";font.pixelSize:21
                    text:"Saved passages"
                }
                TextField {
                    id:query;objectName:"reader4Find";width:parent.width-40;height:36
                    visible:passageSlip.searching;placeholderText:"Search this book"
                    font.family:"Georgia";font.pixelSize:17;color:primary;placeholderTextColor:secondary
                    background:Item {}
                    onTextChanged:lookupDelay.restart()
                    onAccepted:{lookupDelay.stop();refreshResults();if(results.count)jumpTo(results.model[0])}
                    Timer {id:lookupDelay;interval:150;onTriggered:if(panel==="find")refreshResults()}
                }
                ReaderButton {anchors.right:parent.right;text:"Ã—";font.pixelSize:19;hint:"Close";onClicked:panel=""}
            }
            Rectangle {width:parent.width;height:1;color:primary;opacity:.28}
            LabelText {
                visible:passageSlip.searching || !results.count
                width:parent.width;color:secondary
                text:!passageSlip.searching?"Bookmark a page or highlight a passage to save it here."
                    :!indexed?"Indexing bookâ€¦":!query.text.trim()?"Enter a word or phrase"
                    :results.count>500?"Showing the first 500 matches":results.count+" matches"
                wrapMode:Text.Wrap
            }
            ListView {
                id:results;objectName:"reader4Results";width:parent.width;clip:true
                height:Math.max(1,passageSlip.height-y-28);spacing:4
                boundsBehavior:Flickable.StopAtBounds
                ScrollBar.vertical:ScrollBar {}
                delegate:Rectangle {
                    required property var modelData
                    required property int index
                    id:resultRow
                    visible:index<500 || panel!=="find"
                    width:results.width-8;height:visible?description.height+43:0
                    color:rowMouse.containsMouse?tint:"transparent";radius:3
                    MouseArea {id:rowMouse;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:jumpTo(resultRow.modelData)}
                    Rectangle {visible:resultRow.index>0;width:parent.width;height:1;color:Qt.alpha(primary,.15)}
                    Rectangle {
                        visible:!!resultRow.modelData.kind
                        x:2;y:9;height:parent.height-16;width:3
                        color:resultRow.modelData.kind==="marks"?markers[resultRow.modelData.color]||accent:accent
                    }
                    LabelText {
                        x:13;y:4;height:28;width:parent.width-(modelData.kind?107:20)
                        color:accent;font.pixelSize:12;font.letterSpacing:.6;textFormat:Text.PlainText
                        text:((modelData.kind==="bookmarks"?"Bookmark  Â·  ":modelData.note?"Note  Â·  ":modelData.kind?"Highlight  Â·  ":"")+
                            passageSlip.heading(modelData.chapter)).toUpperCase()
                    }
                    LabelText {
                        id:description;x:13;y:33;width:parent.width-22
                        font.family:"Georgia";font.pixelSize:15
                        textFormat:Text.PlainText;wrapMode:Text.Wrap;maximumLineCount:4
                        text:(modelData.note?modelData.note+"\n":"")+modelData.text
                    }
                    Row {
                        visible:!!resultRow.modelData.kind
                        anchors.right:parent.right
                        ReaderButton {text:"Edit";hint:"Edit note";onClicked:openNote(resultRow.modelData)}
                        ReaderButton {text:"Ã—";hint:"Remove";onClicked:reader.editEntry(resultRow.modelData,true)}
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
                    placeholderText:readOnly?"":panel==="css"?"p { text-indent: 1em }":"Write a noteâ€¦"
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
    // Launch only the local publication already opened by the EPUB engine.
    function defaultBookUrl(path) {
        if(!/[.]epub$/i.test(path))return ""
        if(/^file:\/\//i.test(path))return path
        const local=path.replace(/\\/g,"/")
        if(!/^([A-Za-z]:\/|\/)/.test(local))return ""
        return (local.startsWith("//")?"file:":local.startsWith("/")?"file://":"file:///")
            +encodeURI(local).replace(/#/g,"%23").replace(/\?/g,"%3F")
    }
    function openDefault() {
        const file=defaultBookUrl(bookPath)
        if(!file || !Qt.openUrlExternally(file))openError.restart()
    }
    Timer {id:openError;interval:3500}
    LabelText {
        visible:openError.running;z:9
        anchors.right:parent.right;anchors.rightMargin:16;y:panelY
        text:"Couldnâ€™t open the EPUB in the default app."
        padding:10
        Rectangle {anchors.fill:parent;color:surface;z:-1;radius:4}
    }
    component ActionDivider:Rectangle {
        width:1;height:17;anchors.verticalCenter:parent.verticalCenter
        color:win.material?win.ink:"#fff5df";opacity:.35
        visible:!win.mobile && win.width>=620
    }
    component WindowTools:Row {
        spacing:win.width<680?0:3
        readonly property bool expanded:win.Window.window?.visibility===Window.FullScreen
        InkTool {objectName:"reader4Minimize";glyph:"minimize";hint:"Minimize reader";onClicked:win.minimize()}
        InkTool {objectName:"reader4Fullscreen";glyph:parent.expanded?"fullscreen-exit":"fullscreen"
            hint:parent.expanded?"Exit fullscreen":"Fullscreen";onClicked:win.fullScreen()}
        InkTool {objectName:"reader4Close";glyph:"close";hint:"Close reader";onClicked:win.leave()}
    }
    component ReadingTools:Row {
        spacing:win.width>=940?4:0
        InkTool {glyph:"search";hint:"Search book   Ctrl+F";chosen:panel==="find";onClicked:panel==="find"?win.toggle("find"):win.beginFind()}
        InkTool {objectName:material?"paperType":"reader4Typography";glyph:"appearance";hint:"Font and size";chosen:panel==="text";onClicked:win.toggle("text")}
        InkTool {objectName:"reader4Spacing";glyph:"line-spacing";hint:"Line spacing and alignment";chosen:panel==="spacing";onClicked:win.toggle("spacing")}
        InkTool {objectName:material?"paperThemes":"reader4Themes";glyph:"page-theme";hint:"Page theme";chosen:panel==="theme";onClicked:win.toggle("theme")}
        InkTool {objectName:material?"paperLayout":"reader4Layout";glyph:"page-layout";hint:"Page layout";chosen:panel==="layout";onClicked:win.toggle("layout")}
        ActionDivider {}
        InkTool {objectName:"reader4Listen";glyph:"headphones";hint:"Switch to Read Along";visible:win.paired;onClicked:win.listen()}
        InkTool {objectName:"reader4OpenDefault";glyph:"open-default";visible:!win.mobile;hint:"Open in default app";onClicked:win.openDefault()}
    }
    // The contents cover occupies exactly one leaf. Freeze only that part of
    // the reading surface for the reveal, without navigating the EPUB.
    readonly property bool contentsOpen: panel==="toc"
    readonly property bool coverMoving: coverMotion.running
    property real reveal: contentsOpen?1:0
    Behavior on reveal {
        enabled: GraphicsInfo.api!==GraphicsInfo.Software
        NumberAnimation {
            id:coverMotion
            duration:scrolling?430:glossy?490:610
            easing.type:Easing.InOutSine
        }
    }
    MouseArea {
        anchors.fill:parent;z:6
        visible:drawer.visible
        onClicked:if(!coverMoving)win.panel=""
        onWheel:e=>e.accepted=true
    }
    Rectangle {
        id:drawer
        objectName:"reader4Leather"
        visible:contentsOpen || coverMoving || reveal>0
        width:win.width/columns;height:win.height;z:7
        color:"#24130e";clip:true
        readonly property color foil:"#ebcd91"
        readonly property real inset:Math.min(32,Math.round(width*.046))
        readonly property real measure:Math.min(width-2*inset-30,680)
        readonly property int titleY:Math.min(76,Math.round(height*.088))
        MouseArea {anchors.fill:parent;onWheel:e=>e.accepted=true}
        Image {
            id:leather
            anchors.fill:parent
            visible:GraphicsInfo.api===GraphicsInfo.Software
            source:drawer.visible?win.leatherSource:""
            sourceClipRect:Qt.rect(292,38,624,154)
            fillMode:visible?Image.Tile:Image.Stretch
            opacity:visible?.74:1
        }
        ShaderEffect {
            anchors.fill:parent;opacity:.74
            visible:!leather.visible
            property variant source:leather
            property vector2d repeatCount:Qt.vector2d(width/(624*.90),height/(154*.78))
            fragmentShader:"leather.frag.qsb"
        }
        Rectangle {
            anchors.fill:parent
            gradient:Gradient {
                GradientStop {position:0;color:"#4c713319"}
                GradientStop {position:.36;color:"#5934110b"}
                GradientStop {position:1;color:"#8a170905"}
            }
        }
        Rectangle {
            anchors.fill:parent
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop {position:0;color:"#aa090200"}
                GradientStop {position:.023;color:"#10e6bf80"}
                GradientStop {position:.085;color:"transparent"}
                GradientStop {position:.92;color:"transparent"}
                GradientStop {position:.982;color:"#49000000"}
                GradientStop {position:1;color:"#c8080200"}
            }
        }
        Repeater {
            model:2
            Rectangle {
                required property int index
                anchors.fill:parent;anchors.margins:drawer.inset+index*5
                color:"transparent";border.color:index?"#60dbb273":"#b7dcae68"
                radius:3
            }
        }
        LabelText {
            anchors.horizontalCenter:parent.horizontalCenter;y:drawer.titleY
            width:drawer.measure-82;horizontalAlignment:Text.AlignHCenter
            text:reader.title.toUpperCase();textFormat:Text.PlainText
            font.family:"Georgia";font.pixelSize:13;font.letterSpacing:2.3;color:drawer.foil
        }
        LabelText {
            anchors.horizontalCenter:parent.horizontalCenter;y:drawer.titleY+27
            text:"Contents";font.family:"Georgia";font.pixelSize:win.height<500?28:34
            color:"#ffdf9f";style:Text.Raised;styleColor:"#130602"
        }
        ReaderButton {
            objectName:"reader4CloseContents"
            x:parent.width-drawer.inset-width-10;y:drawer.inset+10
            width:38;height:38;hint:"Return to reading";Accessible.name:hint
            contentItem:LabelText {text:"Ã—";font.pixelSize:25;color:drawer.foil;horizontalAlignment:Text.AlignHCenter}
            background:Rectangle {color:parent.hovered || parent.visualFocus?"#24f0cf91":"transparent";radius:19}
            onClicked:win.panel=""
        }
        Row {
            id:rule;anchors.horizontalCenter:parent.horizontalCenter;y:drawer.titleY+86;spacing:12
            Rectangle {width:drawer.measure*.29;height:1;color:"#90dec18e"}
            Rectangle {y:-3;width:7;height:7;rotation:45;color:drawer.foil}
            Rectangle {width:drawer.measure*.29;height:1;color:"#90dec18e"}
        }
        ListView {
            id:tocView;objectName:"reader4ContentsList"
            anchors.horizontalCenter:parent.horizontalCenter;y:rule.y+22
            width:drawer.measure;height:Math.max(1,parent.height-y-drawer.inset-20);clip:true
            boundsBehavior:Flickable.StopAtBounds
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
                width:tocView.width-8;height:Math.max(42,Math.min(57,Math.floor(tocView.height/Math.max(1,tocView.count))))
                ReaderButton {
                    anchors.fill:parent;chosen:tocRow.index===tocView.active
                    background:Rectangle {
                        radius:3;color:parent.chosen?"#28d9a55b":parent.hovered||parent.visualFocus?"#18f9d590":"transparent"
                        Rectangle {visible:tocRow.index===tocView.active;x:13;width:7;height:7;rotation:45;anchors.verticalCenter:parent.verticalCenter;color:drawer.foil}
                    }
                    contentItem:LabelText {
                        leftPadding:28+tocRow.modelData.depth*16+(tocRow.modelData.parentRow?24:0)
                        text:tocRow.modelData.label;textFormat:Text.PlainText
                        font.family:"Georgia";font.pixelSize:drawer.width>500?19:16;font.bold:parent.chosen
                        color:parent.chosen?"#ffe4a6":drawer.foil;style:Text.Raised;styleColor:"#130602"
                    }
                    onClicked:{
                        const dest=reader.resolveLink(tocRow.modelData.href)
                        jumpTo(dest.chapter>=0?dest:tocRow.modelData)
                    }
                }
                ReaderButton {visible:tocRow.modelData.parentRow;x:25+tocRow.modelData.depth*16;anchors.verticalCenter:parent.verticalCenter
                    background:Rectangle {color:parent.hovered?"#24f0cf91":"transparent"}
                    contentItem:LabelText {color:drawer.foil;horizontalAlignment:Text.AlignHCenter;text:tocView.collapsed[tocRow.modelData.key]?"â€º":"âŒ„"}
                    onClicked:{let k=tocRow.modelData.key;tocView.collapsed[k]=!tocView.collapsed[k];tocView.refresh()}}
            }
        }
    }
    Loader {
        // Allocate a single offscreen leaf only during the transition.
        active:coverMoving;z:8;width:drawer.width;height:drawer.height
        sourceComponent:Component {
            ShaderEffect {
                property variant source:ShaderEffectSource {
                    sourceItem:readingSurface
                    sourceRect:Qt.rect(0,0,drawer.width,drawer.height)
                    visible:false
                }
                property real amount:win.reveal
                property real aspect:height/Math.max(1,width)
                property real gloss:win.glossy?1:0
                property real scrollMode:win.scrolling?1:0
                fragmentShader:"contents.frag.qsb"
                onStatusChanged:if(status===ShaderEffect.Error)console.warn(log)
            }
        }
    }
    MouseArea {anchors.fill:parent;visible:coverMoving;z:9;onWheel:e=>e.accepted=true}
    // A single editing line takes the place of the running head. Keep the
    // body visible while changing the type, measure or reading ruler.
    readonly property bool adjusting:["text","spacing","layout","ruler","defaults"].includes(panel)
    readonly property bool wideHead:material && columns===2 && leaf>=625
    // Printed controls have their own ink so stronger contrast never changes the prose.
    function stockInk(key,fallback) {
        return stocks.find(t=>t[3]===key)?.[6] ?? fallback
    }
    readonly property color controlInk:material?stockInk(currentTheme,primary):primary
    readonly property color controlAccent:material?(glossy?"#103f7b":currentTheme==="parchment"?"#682208":stock[4]):accent
    component PrintButton:ReaderButton {
        font.weight:Font.Bold
        textInk:chosen?win.controlAccent:win.controlInk
    }
    component Picker:ComboBox {
        id:pick
        height:36
        font.family:"Georgia";font.pixelSize:14;font.bold:true
        background:Rectangle {color:pick.hovered || pick.down?tint:"transparent";radius:4}
        indicator:Item {
            x:pick.width-15;y:(pick.height-height)/2;width:12;height:8
            Repeater {
                model:2
                Rectangle {x:index*5;y:3;width:8;height:2.5;radius:1;rotation:index?-45:45;color:controlInk}
            }
        }
        contentItem:LabelText {
            text:pick.displayText;font:pick.font;rightPadding:14
            color:controlInk;textFormat:Text.PlainText
        }
        popup.height:Math.min(300,win.height*.5,count*36+2)
        popup.background:Rectangle {color:surface;border.color:edge;radius:4}
        delegate:ItemDelegate {
            required property int index
            required property string modelData
            width:pick.width;height:36
            contentItem:LabelText {text:parent.modelData;font.family:pick.font.family;font.weight:Font.DemiBold}
            highlighted:index===pick.highlightedIndex
            background:Rectangle {color:parent.highlighted?tint:surface}
        }
    }
    component Adjust:Row {
        id:adjust
        required property string key
        required property real low
        required property real high
        property real increment:1
        property string suffix:""
        height:36
        Slider {
            id:scaleSlider
            width:parent.width-60;height:36
            from:adjust.low;to:adjust.high;stepSize:adjust.increment
            value:prefs[adjust.key];snapMode:Slider.SnapAlways
            Accessible.name:adjust.key
            onMoved:win.change({[adjust.key]:Math.round(value*10)/10})
            background:Rectangle {
                x:scaleSlider.leftPadding;y:16;width:scaleSlider.availableWidth;height:4;radius:2
                color:Qt.alpha(controlInk,.55)
                Rectangle {width:parent.width*scaleSlider.position;height:4;radius:2;color:controlAccent}
            }
            handle:Rectangle {
                x:scaleSlider.leftPadding+(scaleSlider.availableWidth-width)*scaleSlider.position;y:9
                width:18;height:18;radius:9;color:controlAccent;border.width:2;border.color:surface
            }
        }
        LabelText {
            width:60;height:36;font.bold:true;color:controlInk;horizontalAlignment:Text.AlignHCenter
            text:adjust.key==="weight" && !prefs.weight?"Auto":String(prefs[adjust.key])+adjust.suffix
        }
    }
    Item {
        id:lineTools;objectName:"reader4InlineTools"
        visible:adjusting;z:5
        height:material?headSpace-4:52
        // Keep the slider clear of the spine when the right leaf is too
        // narrow to share with the window buttons.
        readonly property bool useLeft:material && columns===2 && !wideHead && leaf>=420
        readonly property real available:useLeft || !windowButtons.visible ? 0 : windowButtons.width+22
        width:Math.min(620,((wideHead || useLeft)?leaf:win.width)-available-24)
        x:useLeft?(leaf-width)/2:win.width-available-((wideHead?leaf:win.width)-available+width)/2
        property int setting:0
        Connections {target:win;function onPanelChanged(){lineTools.setting=0}}
        readonly property var choices:panel==="text"?["Font & size","Weight","Custom CSS"]:
            panel==="spacing"?["Line spacing","Word spacing","Paragraphs","Alignment"]:
            panel==="layout"?["Layout","Page width","Page turn"].slice(0,material && !scrolling?3:2).concat(["Reading ruler","Defaults"]):
            panel==="ruler"?["Ruler","Height","Position","Dimming"]:["Defaults"]
        readonly property string option:choices[setting] || choices[0]
        readonly property var limits:({
            "Weight":["weight",0,900,100,""],"Line spacing":["line",1,2.4,.1,"Ã—"],
            "Word spacing":["word",0,10,1,""],"Paragraphs":["para",0,10,1,""],
            "Page width":["measure",30,100,1,"%"],"Height":["band",48,200,1," px"],
            "Position":["bandY",0,100,1,"%"],"Dimming":["dim",0,100,1,"%"]
        })
        readonly property var range:limits[option] || limits.Weight
        Picker {
            id:section;objectName:"reader4Setting"
            width:Math.min(136,parent.width*.26);anchors.verticalCenter:parent.verticalCenter
            model:lineTools.choices
            currentIndex:lineTools.setting
            onActivated:i=>{
                if(model[i]==="Reading ruler")panel="ruler"
                else if(model[i]==="Defaults")panel="defaults"
                else if(model[i]==="Custom CSS"){panel="css";noteField.text=prefs.css;noteField.forceActiveFocus()}
                else lineTools.setting=i
            }
        }
        Rectangle {x:section.width+3;anchors.verticalCenter:parent.verticalCenter;width:2;height:22;color:controlInk;opacity:.6}
        Item {
            id:command
            anchors.left:section.right;anchors.leftMargin:12;anchors.right:resetOne.left;anchors.rightMargin:5
            height:36;anchors.verticalCenter:parent.verticalCenter
            Row {
                visible:lineTools.option==="Font & size";width:parent.width
                Picker {
                    id:faces;objectName:"reader4Face";width:Math.max(60,parent.width-115)
                    model:reader.fonts().filter(name=>!/MDL2|Icons|Wingdings|Webdings|Marlett|Dingbats|Symbol|Emoji|Assets/i.test(name))
                    currentIndex:Math.max(0,model.indexOf(prefs.face))
                    onActivated:win.change({face:currentText})
                    font.family:prefs.face==="Book Default"?"Georgia":prefs.face
                    delegate:ItemDelegate {
                        required property int index
                        required property string modelData
                        width:faces.width;height:36
                        contentItem:LabelText {text:parent.modelData;font.family:parent.index===0?"Georgia":parent.modelData}
                        background:Rectangle {color:parent.index===faces.highlightedIndex?tint:surface}
                    }
                }
                PrintButton {width:37;text:"Aâˆ’";hint:"Smaller text";onClicked:change({size:Math.max(12,prefs.size-1)})}
                LabelText {width:41;height:36;font.bold:true;color:controlInk;text:prefs.size+" px";horizontalAlignment:Text.AlignHCenter}
                PrintButton {width:37;text:"A+";objectName:"reader4Larger";hint:"Larger text";onClicked:change({size:Math.min(40,prefs.size+1)})}
            }
            Adjust {
                visible:!!lineTools.limits[lineTools.option];width:parent.width
                key:lineTools.range[0];low:lineTools.range[1];high:lineTools.range[2]
                increment:lineTools.range[3];suffix:lineTools.range[4]
            }
            Options {
                visible:lineTools.option==="Alignment"
                labels:hints;hints:["Left","Center","Justify","Right"]
                selected:hints.indexOf(prefs.align.charAt(0).toUpperCase()+prefs.align.slice(1))
                onPick:i=>change({align:hints[i].toLowerCase()})
            }
            Row {
                visible:lineTools.option==="Layout";width:parent.width
                Repeater {
                    model:["Scroll","Single","Spread"]
                    PrintButton {
                        id:modeChoice
                        required property int index
                        required property string modelData
                        objectName:"reader4Mode"+index
                        width:command.width/3;height:36
                        hint:index===2 && win.width<820?"Widen the window for two pages":modelData
                        Accessible.name:modelData
                        chosen:prefs.mode===index
                        onClicked:win.change({mode:index})
                        background:Rectangle {
                            color:modeChoice.hovered?tint:"transparent";radius:4
                            Rectangle {visible:modeChoice.chosen || modeChoice.visualFocus;anchors.bottom:parent.bottom;anchors.horizontalCenter:parent.horizontalCenter;width:parent.width*.76;height:2;color:accent}
                        }
                        contentItem:Row {
                            spacing:5
                            Item {
                                width:modeChoice.width>82?22:0;height:30;visible:width>0
                                Row {
                                    anchors.centerIn:parent;spacing:1
                                    Repeater {
                                        model:modeChoice.index===2?2:1
                                        Rectangle {
                                            width:modeChoice.index===2?9:13;height:17
                                            border.color:modeChoice.chosen?accent:primary;color:"transparent";radius:1
                                            Column {
                                                anchors.centerIn:parent;spacing:3
                                                Repeater {model:modeChoice.index===0?5:3
                                                    Rectangle {width:parent.parent.width-5;height:1;color:parent.parent.border.color}
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            LabelText {text:modeChoice.modelData;color:modeChoice.chosen?controlAccent:controlInk;font.bold:true;height:30;font.family:"Georgia";font.pixelSize:13}
                        }
                    }
                }
            }
            Options {visible:lineTools.option==="Page turn";labels:["Page curl","Instant"];hints:labels;selected:prefs.curl?0:1;onPick:i=>change({curl:i===0})}
            Options {visible:lineTools.option==="Ruler";labels:["Off","On"];hints:labels;selected:prefs.ruler?1:0;onPick:i=>change({ruler:i===1})}
            Row {
                visible:panel==="defaults";width:parent.width
                PrintButton {width:parent.width/2;text:"Save for all books";onClicked:{
                    bookDefaults=Object.assign({},prefs);win.saveDefaults(bookDefaults);panel=""
                }}
                PrintButton {width:parent.width/2;text:"Restore defaults";onClicked:{
                    change(Object.assign({custom:[],marker:0},defaults,layoutDefaults,bookDefaults));panel=""
                }}
            }
        }
        InkTool {
            glyph:"";id:resetOne;visible:panel!=="defaults";width:visible?34:0;anchors.right:done.left;anchors.verticalCenter:parent.verticalCenter
            icon.source:win.assets+"icons/lucide/rotate-ccw.svg"
            icon.color:controlInk;icon.width:21;icon.height:21
            hint:"Reset "+lineTools.option.toLowerCase()
            onClicked:{
                const keys=({"Font & size":["size","face"],"Layout":["mode"],"Page turn":["curl"],"Alignment":["align"],"Ruler":["ruler"]})[lineTools.option] || [lineTools.range[0]]
                let reset={}
                for(const k of keys)reset[k]=defaults[k]??layoutDefaults[k]
                win.change(reset)
            }
        }
        PrintButton {id:done;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;text:"âœ“";hint:"Done";width:34;font.pixelSize:21;onClicked:panel=""}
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
            PrintButton {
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
                            height:2;width:index%2===0 || choice.index===2?20:13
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
        visible:panel==="theme"
        x:Math.max(4,win.width-width-panelX);y:panelY;width:330
        height:Math.min(win.height-y-8,settingsBody.height+28)
        Flickable {
            anchors.fill:parent;anchors.margins:14
            clip:true;contentWidth:width;contentHeight:settingsBody.height
            boundsBehavior:Flickable.StopAtBounds
            ScrollBar.vertical:ScrollBar{}
            Connections {target:win;function onPanelChanged(){settingsBody.parent.contentY=0;editor.visible=false}}
            Column {
                id:settingsBody;width:parent.width-6;spacing:10
                Row {
                    width:parent.width
                    PrintButton {id:paperBack;visible:themePrefs || editor.visible;text:"â€¹";hint:"Back";onClicked:{themePrefs=false;editor.visible=false}}
                    LabelText {
                        width:parent.width-paperClose.width-(paperBack.visible?paperBack.width:paperSettings.width)
                        height:34;font.bold:true;color:controlInk;font.family:"Georgia";font.pixelSize:19;text:themePrefs?"Paper settings":editor.visible?"Custom paper":"Paper"}
                    PrintButton {id:paperSettings;visible:!themePrefs && !editor.visible;text:"Settings";onClicked:themePrefs=true}
                    PrintButton {id:paperClose;text:"Ã—";font.pixelSize:19;hint:"Close";onClicked:panel=""}
                }
                Column {
                    visible:themePrefs;width:parent.width;spacing:8
                    Options {
                        labels:["Follow system","Use one theme"];hints:labels
                        selected:prefs.follow?0:1
                        onPick:i=>change({follow:i===0,theme:requestedTheme})
                    }
                    PrintButton {text:"Invert images in dark themes";chosen:prefs.invert;onClicked:change({invert:!prefs.invert})}
                    PrintButton {text:"Reset paper";onClicked:change({theme:"parchment",light:"parchment",dark:"midnight",follow:false,invert:false})}
                }
                Column {
                    visible:!themePrefs && !editor.visible;width:parent.width;spacing:8
                    LabelText {visible:prefs.follow;text:darkOS?"For dark mode":"For light mode"}
                    Grid {
                        columns:3;spacing:6;width:parent.width
                        Repeater {
                            model:win.prefs.custom.concat(win.stocks)
                            Button {
                                id:swatch
                                readonly property var key:modelData[3]??(win.presets.length+index)
                                objectName:"reader4Theme"+key
                                required property var modelData
                                required property int index
                                width:(settingsBody.width-12)/3;height:win.height<520?40:52
                                background:Rectangle {
                                    radius:7;color:swatch.modelData[1];border.width:currentTheme===swatch.key?3:1;border.color:currentTheme===swatch.key?controlAccent:Qt.alpha(controlInk,.44)
                                    // Photographed papers show a sample of the sheet itself.
                                    Image {anchors.fill:parent;anchors.margins:parent.border.width+1;visible:!!swatch.modelData[7];source:visible?win.papers+swatch.modelData[7]+".jpg":"";sourceSize.width:192;fillMode:Image.PreserveAspectCrop;asynchronous:true}
                                }
                                contentItem:LabelText {text:swatch.modelData[0];font.bold:true;font.pixelSize:13;color:stockInk(swatch.key,swatch.modelData[2]);horizontalAlignment:Text.AlignHCenter;font.family:"Georgia"}
                                onClicked:win.chooseTheme(swatch.key)
                            }
                        }
                        PrintButton {width:(settingsBody.width-12)/3;height:win.height<520?40:52;text:"+  Add";hint:"Add theme";onClicked:{editor.visible=!editor.visible;if(editor.visible)Qt.callLater(()=>settingsBody.parent.contentY=Math.max(0,settingsBody.height-settingsBody.parent.height))}}
                    }
                }
                    Column {
                        id:editor;visible:false;width:parent.width;spacing:5
                        TextField {id:customName;width:parent.width;placeholderText:"Theme name";maximumLength:18;placeholderTextColor:secondary}
                        Row {
                            spacing:6
                            TextField {id:ground;width:102;text:"#f7efdf";placeholderText:"Paper";maximumLength:7;placeholderTextColor:secondary}
                            TextField {id:typeInk;width:102;text:"#28231a";placeholderText:"Ink";maximumLength:7;placeholderTextColor:secondary}
                            PrintButton {text:"Save";enabled:customName.text.trim().length>0 && /^#[a-f\d]{6}$/i.test(ground.text) && /^#[a-f\d]{6}$/i.test(typeInk.text) && Math.abs(brightness(preview.color)-brightness(sample.color))>.3
                                onClicked:{change({custom:prefs.custom.concat([[customName.text,ground.text,typeInk.text]]),theme:themes.length,follow:false});editor.visible=false;customName.clear()}}
                        }
                        Rectangle {id:preview;width:parent.width;height:30;color:/^#[a-f\d]{6}$/i.test(ground.text)?ground.text:"#ffffff"
                            Text {id:sample;anchors.centerIn:parent;text:"Paper  /  Ink";color:/^#[a-f\d]{6}$/i.test(typeInk.text)?typeInk.text:"#222222"}}
                    }
            }
        }
    }
    Shortcut {sequence:"P";enabled:win.visible && material && !typing && !panel && !turning;onActivated:chooseTheme(glossy?"parchment":"glossy")}
    Shortcut {sequences:["Right","PgDown","Space"];enabled:win.visible && !typing && !panel;onActivated:step(1)}
    Shortcut {sequences:["Left","PgUp"];enabled:win.visible && !typing && !panel;onActivated:step(-1)}
    Shortcut {sequences:["Ctrl++","Ctrl+="];enabled:win.visible && !typing;onActivated:change({size:Math.min(40,prefs.size+1)})}
    Shortcut {enabled:win.visible && !typing;sequence:"Ctrl+-";onActivated:change({size:Math.max(12,prefs.size-1)})}
    Shortcut {enabled:win.visible && !typing;sequence:"Ctrl+0";onActivated:change({size:defaults.size})}
    Shortcut {sequence:"Ctrl+G";enabled:win.visible && !typing;onActivated:win.toggle("position")}
    Shortcut {sequence:"Ctrl+F";enabled:win.visible && panel!=="note" && panel!=="css";onActivated:beginFind()}
    Shortcut {sequence:"Ctrl+D";enabled:win.visible && !typing;onActivated:bookmark()}
    Shortcut {sequence:"Ctrl+C";enabled:win.visible && !!term && !typing;onActivated:reader.copySelection(firstSelected,end)}
    Shortcut {sequence:"Alt+Left";enabled:win.visible && history.length>0 && !typing;onActivated:previousPassage()}
}
