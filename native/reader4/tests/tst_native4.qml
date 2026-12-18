import QtQuick
import QtTest
import Reader4 1.0

Item {
    width: 940
    height: 610
    Component { id: reader; NativeReader { anchors.fill: parent } }
    TestCase {
        name: "NativeEpub"
        when: windowShown
        function test_controls() {
            const v=createTemporaryObject(reader,parent,{bookPath:Qt.resolvedUrl("passages.epub").toString()})
            verify(v.openBook())
            tryCompare(v,"indexed",true)
            v.change({theme:3})
            tryCompare(v,"currentTheme",3)
            wait(100)
            let before=grabImage(v)
            v.change({invert:true})
            wait(250)
            let after=grabImage(v)
            let inverted=false
            for(let y=55;y<450 && !inverted;y+=5) {
                for(let x=40;x<850;x+=5) {
                    if(before.red(x,y)>240 && before.green(x,y)<10 &&
                       after.red(x,y)<10 && after.green(x,y)>240 && after.blue(x,y)>240) {
                        inverted=true
                        break
                    }
                }
            }
            verify(inverted,"red illustration becomes cyan on Night")
            mouseClick(findChild(v,"reader4Location"))
            compare(v.panel,"position")
            const seek=findChild(v,"reader4Seek")
            verify(seek.visible)
            mouseClick(seek,seek.width*0.5,seek.height/2)
            tryCompare(v,"chapterIndex",1)
            verify(Math.abs(v.fraction-.5)<.03)
            v.previousPassage()
            compare(v.chapterIndex,0)
            v.beginFind()
            findChild(v,"reader4Find").text="lantern"
            const list=findChild(v,"reader4Results")
            tryCompare(list,"count",2)
            tryVerify(()=>list.itemAtIndex(1)!==null && list.height>list.itemAtIndex(1).y+12)
            mouseClick(list.itemAtIndex(1),40,12)
            tryCompare(v,"chapterIndex",1)
            compare(v.engine.quote(v.matchStart,v.matchEnd),"lantern")
        }
        function test_passages() {
            const path=Qt.resolvedUrl("passages.epub").toString()
            let v=createTemporaryObject(reader,parent,{bookPath:path})
            verify(v.openBook())
            tryCompare(v,"indexed",true,10000)
            const r=v.engine
            const hits=r.findText("SCARLET   lantern")
            compare(hits.length,2)
            compare(hits[1].chapter,1)
            compare(r.selectedText(3,5),"scarlet lantern. A")
            compare(r.linkAt(1).text,"A useful footnote.")
            verify(v.followLink(r.linkAt(1)))
            compare(v.panel,"footnote")
            v.handleEscape()
            const dest=r.linkAt(2)
            compare(dest.chapter,1)
            v.bookmark()
            verify(v.bookmarked)
            v.jumpTo(hits[1])
            compare(v.chapterIndex,1)
            verify(v.pageIndex>0)
            compare(r.quote(v.matchStart,v.matchEnd).toLowerCase(),"scarlet lantern")
            verify(v.fraction>0.8)
            compare(r.destination(0.2).chapter,1)
            const first=v.matchStart
            const last=v.matchEnd
            r.mark(first,last,1)
            v.openNote(v.entries[1])
            findChild(v,"reader4Note").text="Remember this"
            v.saveNote()
            r.mark(first,last,2)
            compare(v.entries[1].note,"Remember this")
            v.change({size:29,weight:700})
            wait(250)
            v.jumpTo(v.entries[1])
            compare(r.quote(v.matchStart,v.matchEnd).toLowerCase(),"scarlet lantern")
            v.jumpTo(v.history[0],false)
            compare(v.chapterIndex,0)
            verify(v.bookmarked)
            verify(v.followLink(dest))
            compare(v.anchor,first)
            const again=createTemporaryObject(reader,parent,{bookPath:path,initialState:r.state})
            verify(again.openBook())
            tryCompare(again,"indexed",true)
            compare(again.entries.length,2)
            compare(again.entries[1].note,"Remember this")
            compare(again.anchor,first)
            again.engine.editEntry(again.entries[1],true)
            compare(again.entries.length,1)
            again.jumpTo(again.entries[0])
            again.bookmark()
            compare(again.entries.length,0)
        }
        function test_selectProse() {
            const v=createTemporaryObject(reader,parent,{bookPath:Qt.resolvedUrl("passages.epub").toString()})
            verify(v.openBook())
            tryCompare(v,"indexed",true)
            const r=v.engine
            for(const mode of [2,1,0]) {
                v.change({theme:mode===1?"glossy":"parchment",mode:mode})
                tryCompare(v,"currentTheme",mode===1?"glossy":"parchment")
                waitForRendering(v)
                const centre=i=>{
                    const box=r.bars(v.pageIndex,i,i)[0]
                    return Qt.point((v.width/v.columns-r.pageWidth)/2+box.x+box.w/2,
                                    v.pageView.y+box.y+box.h/2-v.pageView.contentY)
                }
                const a=centre(mode===1?5:3),b=centre(mode===1?3:5)
                mouseMove(v,a.x,a.y)
                compare(v.firstSelected,-1)
                compare(v.term,"")
                mousePress(v,a.x,a.y)
                verify(v.selecting)
                mouseMove(v,b.x,b.y,35,Qt.LeftButton)
                mouseRelease(v,b.x,b.y)
                compare(v.term,"scarlet lantern. A")
                verify(!v.turning)
                verify(findChild(v,"reader4Selection").visible)
                v.clearSelection()
            }
        }
        function test_directControls() {
            const v=createTemporaryObject(reader,parent,{bookPath:Qt.resolvedUrl("passages.epub").toString()})
            verify(v.openBook())
            compare(v.defaultBookUrl("C:/Books/Slow Horses #1.epub"),"file:///C:/Books/Slow%20Horses%20%231.epub")
            compare(v.defaultBookUrl("https://example.org/title.epub"),"")
            const rows=v.senses("<b>test</b><br><i>noun</i> one; &quot;example&quot;<br><br><i>noun</i> two<br><br><i>verb</i> three")
            compare(rows.length,3)
            compare(rows[0].example,"&quot;example&quot;")
            compare(rows[1].number,2)
            compare(rows[1].heading,"")
            compare(rows[2].heading,"Verb")
            compare(rows[2].number,1)
            compare(v.senses("").length,0)
            verify(!findChild(v,"reader4More"))
            verify(!findChild(v,"reader4Foliate"))
            const listen=findChild(v,"reader4Listen")
            verify(!listen.visible)
            v.paired=true
            let actions=[]
            v.listen.connect(()=>actions.push("listen"))
            v.minimize.connect(()=>actions.push("min"))
            v.fullScreen.connect(()=>actions.push("full"))
            v.leave.connect(()=>actions.push("leave"))
            waitForRendering(v)
            verify(listen.visible)
            mouseClick(listen)
            mouseClick(findChild(v,"reader4Spacing"))
            const header=findChild(v,"reader4InlineTools")
            compare(header.option,"Line spacing")
            verify(!header.choices.includes("Font & size"))
            waitForRendering(v)
            for(const name of ["Minimize","Fullscreen","Close"])
                mouseClick(findChild(v,"reader4"+name))
            compare(actions.join(","),"listen,min,full,leave")
        }
        function test_inlineTools() {
            const v=createTemporaryObject(reader,parent,{bookPath:Qt.resolvedUrl("passages.epub").toString()})
            verify(v.openBook())
            v.change({theme:"parchment"})
            tryCompare(v,"currentTheme","parchment")
            const header=findChild(v,"reader4InlineTools")
            waitForRendering(v)
            mouseClick(v,3,12)
            compare(v.panel,"")
            v.toggle("text")
            verify(header.visible)
            compare(header.option,"Font & size")
            verify(!header.choices.includes("Line spacing"))
            verify(header.height<=v.pageView.y)
            const before=v.prefs.size
            waitForRendering(v)
            mouseClick(findChild(v,"reader4Larger"))
            compare(v.prefs.size,before+1)
            v.toggle("layout")
            waitForRendering(v)
            mouseClick(findChild(v,"reader4Mode2"))
            tryCompare(v,"columns",2)
            v.handleEscape()
            verify(!header.visible)
            v.bookmark()
            v.toggle("entries")
            waitForRendering(v)
            const slip=findChild(v,"reader4PassageSlip")
            verify(slip.visible && slip.height<v.height/2)
            verify(!findChild(v,"reader4Find").visible)
        }
        function test_contentsCover() {
            const v=createTemporaryObject(reader,parent,{bookPath:Qt.resolvedUrl("passages.epub").toString()})
            verify(v.openBook())
            tryCompare(v,"indexed",true)
            const book=findChild(v,"reader4Paper")
            const cover=findChild(v,"reader4Leather")
            for(const mode of [2,1,0]) {
                v.change({mode:mode,theme:mode===1?"glossy":"parchment"})
                tryCompare(v,"currentTheme",mode===1?"glossy":"parchment")
                waitForRendering(v)
                compare(book.width,v.width)
                compare(book.height,v.height)
                const anchor=v.anchor, y=v.pageView.contentY
                const contents=findChild(v,"paperContents")
                mouseMove(contents,10,10)
                tryCompare(contents,"enabled",true)
                mouseClick(contents)
                compare(v.panel,"toc")
                verify(v.coverMoving)
                compare(cover.width,mode===2?v.width/2:v.width)
                compare(cover.height,v.height)
                tryCompare(v,"coverMoving",false)
                compare(v.reveal,1)
                if(mode===2)mouseClick(v,v.width-40,v.height/2)
                else if(mode===1)mouseClick(findChild(v,"reader4CloseContents"))
                else v.handleEscape()
                verify(v.coverMoving)
                tryCompare(v,"coverMoving",false)
                compare(v.reveal,0)
                verify(!cover.visible)
                compare(v.anchor,anchor)
                compare(v.pageView.contentY,y)
            }
        }
        function test_paper() {
            const path=Qt.resolvedUrl("passages.epub").toString()
            const v=createTemporaryObject(reader,parent,{bookPath:path})
            verify(v.openBook())
            tryCompare(v,"indexed",true)
            v.change({custom:[["Custom","#abcabc","#141414"]],theme:5})
            tryCompare(v,"currentTheme",5)
            mouseClick(findChild(v,"reader4Themes"))
            compare(v.panel,"theme")
            waitForRendering(v)
            mouseClick(findChild(v,"reader4Themeparchment"))
            tryCompare(v,"currentTheme","parchment")
            v.handleEscape()
            wait(180)
            const book=findChild(v,"reader4Paper")
            verify(!!book.item)
            verify(!book.item.failed)
            const anchor=v.anchor
            mousePress(book,book.width-4,book.height-50)
            mouseMove(book,book.width-45,book.height-50)
            verify(book.item.dragging)
            mouseRelease(book,book.width-45,book.height-50)
            tryCompare(v,"turning",false)
            compare(v.anchor,anchor)
            compare(v.chapterIndex,0)
            mouseClick(book,book.width-4,book.height-50)
            verify(v.turning)
            tryCompare(v,"turning",false)
            compare(v.chapterIndex,1)
            keyClick(Qt.Key_P)
            tryCompare(v,"currentTheme","glossy")
            v.step(-1)
            tryCompare(v,"turning",false)
            compare(v.chapterIndex,0)
            v.change({mode:2})
            tryCompare(v,"columns",2)
            v.step(1)
            tryCompare(v,"turning",false)
            compare(v.chapterIndex,1)
            const restored=createTemporaryObject(reader,parent,{bookPath:path,initialState:v.engine.state})
            verify(restored.openBook())
            compare(restored.currentTheme,"glossy")
            compare(restored.columns,2)
            compare(restored.chapterIndex,v.chapterIndex)
            compare(restored.anchor,v.anchor)
            restored.visible=false
            v.change({mode:0})
            tryCompare(v,"scrolling",true)
            verify(!v.turning)
            v.change({theme:5,mode:1})
            tryCompare(v,"currentTheme",5)
            compare(v.paper,Qt.color("#abcabc"))
            verify(!book.active)
        }
        function test_themeAndResume() {
            const path = Qt.resolvedUrl("../../../tests/lanista-seeds/biblio-long-epub-v1/books/long-book.epub").toString()
            let view = createTemporaryObject(reader, parent, {bookPath:path})
            verify(view.openBook())
            let state
            view.updated.connect(function(data) { state = data })
            view.step(1)
            verify(view.pageIndex > 0 || view.chapterIndex > 0)
            const anchor = view.anchor
            for (const theme of [2,4,3,2]) {
                const oldPaper = view.paper
                view.change({theme:theme})
                compare(view.paper, oldPaper)
                tryCompare(view, "currentTheme", theme)
                compare(view.paper, Qt.color(view.themes[theme][1]))
                compare(view.anchor, anchor)
            }
            verify(!!state)
            const restored = createTemporaryObject(reader, parent, {bookPath:path, initialState:state})
            verify(restored.openBook())
            compare(restored.currentTheme, 2)
            compare(restored.chapterIndex, view.chapterIndex)
            compare(restored.pageIndex, view.pageIndex)
            compare(restored.anchor, anchor)
        }
    }
}
