import QtQuick
import QtTest
import "../../../qml" as App
import "../../../qml/VaultLibraryData.js" as VaultData

TestCase {
    id: testCase
    name: "VaultLibraryViews"
    width: 944; height: 616; visible: true
    when: windowShown
    FontLoader { source: "../../../assets/fonts/Fraunces-Regular.ttf" }
    readonly property url backdrop: Qt.resolvedUrl("artwork/backdrop.png")
    readonly property url portrait: Qt.resolvedUrl("artwork/portrait.png")
    readonly property url square: Qt.resolvedUrl("artwork/square.png")
    readonly property url thumbnail: Qt.resolvedUrl("artwork/thumbnail.png")
    property var rows: [
        {id: "title-a", title: "A title", kind: "book", cover: portrait, progressFraction: 0.4, progressText: "Chapter 4 · 40%", year: 2020},
        {id: "title-b", title: "B title", kind: "book", cover: portrait, completed: true, year: 2023}
    ]
    Component { id: homeComponent; App.VaultHomeView { width: 944; height: 616 } }
    Component { id: billboardComponent; App.VaultBillboard {} }
    Component { id: carouselComponent; App.FeaturedCarousel {} }
    Component { id: kindComponent; App.VaultKindView { width: 944; height: 616 } }
    Component { id: serverComponent; App.VaultServerView { width: 944; height: 616 } }
    Component { id: cardComponent; App.VaultContinueCard {} }
    Component { id: posterComponent; App.VaultLibraryPosterCard {} }
    Component { id: storageComponent; App.VaultStorageSheet { width: 944; height: 616 } }
    Component {
        id: storageAdapterComponent
        QtObject {
            property var roots: []
            property bool busy: false
            property var savedPatterns: ["existing"]
            property int saveCount: 0
            function scanIgnore() { return savedPatterns }
            function setScanIgnore(patterns) { savedPatterns = patterns; saveCount++ }
        }
    }
    SignalSpy { id: spy; signalName: "activated" }
    function cleanup() { spy.target=null; spy.signalName="activated"; spy.clear() }
    function test_homeEmptyAndPopulated() {
        const home = createTemporaryObject(homeComponent, testCase)
        verify(home !== null)
        compare(home.heroRows.length, 0)
        home.heroRows = rows
        home.continueRows = [rows[0]]
        home.kindRows = {book: rows}
        wait(100)
        verify(home.contentHeight > home.height)
        home.focusShelf(-1)
        spy.target = home
        spy.signalName = "resumeRequested"
        keyClick(Qt.Key_Return)
        compare(spy.count, 1)
        compare(spy.signalArguments[0][0].title, "A title")
        spy.clear()
        spy.signalName = "activated"
        // Down skips absent movie/show shelves, and horizontal navigation stays on books.
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Return)
        compare(spy.count, 1)
        compare(spy.signalArguments[0][0].title, "B title")
        spy.clear()
    }
    function test_billboardResumeAndDetailsStayDistinct() {
        const home=createTemporaryObject(homeComponent,testCase,{heroRows:rows})
        const billboard=findChild(home,"vaultHomeBillboard")
        spy.target=home; spy.signalName="playRequested"
        billboard.activated(rows[0]); compare(spy.count,1); spy.clear()
        billboard.activated(rows[1]); compare(spy.count,1); spy.clear()
        spy.signalName="detailsRequested"
        billboard.detailsRequested(rows[0]); compare(spy.count,1); spy.clear()
    }
    function test_billboardWaitsForQualifiedArtworkAndShowsCompleteBookCover() {
        const home = createTemporaryObject(homeComponent, testCase, {width: 560, heroRows: [
            {id: "thumbnail", title: "Small EPUB image", kind: "book", cover: thumbnail},
            {id: "poster-only", title: "Poster-only film", kind: "movie", cover: portrait},
            {id: "mislabeled", title: "Mislabeled portrait", kind: "movie", backdrop: portrait},
            {id: "broken", title: "Unreadable backdrop", kind: "show", backdrop: Qt.resolvedUrl("artwork/missing.png")}
        ]})
        const billboard = findChild(home, "vaultHomeBillboard")
        verify(!billboard.visible)
        tryVerify(() => billboard.decodedSizes.size === 3)
        compare(billboard.height, 0)
        compare(billboard.rows.length, 0)

        home.heroRows = home.heroRows.concat([{id: "good", title: "A book", kind: "book",
            cover: thumbnail, catalogueCover: portrait}])
        tryVerify(() => billboard.rows.length === 1 && billboard.visible)
        compare(billboard.row.id, "good")
        const inset = findChild(billboard, "featuredInsetArt_0")
        const art = findChild(billboard, "featuredBleedArt_0")
        const copy = findChild(billboard, "featuredCopy_0")
        tryCompare(inset, "status", Image.Ready)
        verify(inset.visible)
        compare(String(inset.source), String(portrait))
        compare(inset.fillMode, Image.PreserveAspectFit)
        compare(art.status, Image.Null)
        verify(copy.x + copy.width < inset.x)
        wait(50)
        const capture = grabImage(billboard)
        const x = Math.round(inset.x + inset.width / 2)
        const top = capture.pixel(x, Math.round(inset.y + (inset.height - inset.paintedHeight) / 2 + 8))
        const bottom = capture.pixel(x, Math.round(inset.y + (inset.height + inset.paintedHeight) / 2 - 8))
        verify(top.r > 0.7 && top.g < 0.4, "The cover's top edge should be painted intact")
        verify(bottom.r > 0.7 && bottom.g > 0.6, "The cover's bottom edge should be painted intact")
    }
    function test_billboardBalancesDistinctWorksAndKeepsSelectionAcrossUpdates() {
        const book = {id: "paper", title: "A Game Of Thrones - George R R Martin", author: "George R. R. Martin", kind: "book", cover: portrait}
        const copy = {id: "epub-copy", title: "A Game of Thrones", author: "Martin, George RR", kind: "book", cover: portrait}
        const audioCopy = {id: "audio-copy", title: "A Game of Thrones (Unabridged)", author: "George RR Martin",
            kind: "audio", audiobook: true, cover: square}
        const audio = {id: "audio", title: "The Remains of the Day", author: "Kazuo Ishiguro", kind: "audio", audiobook: true, cover: square}
        const otherAuthor = {id: "other-author", title: "A Game of Thrones", author: "Another Author", kind: "book", cover: portrait}
        const movie = {id: "movie", title: "Solaris", kind: "movie", year: 1972, backdrop: backdrop,
            identity: {identityId: "tt0069293"}}
        const movieCopy = Object.assign({}, movie, {id: "movie-copy", identity: {identityId: "imdb:tt0069293"}})
        const remake = Object.assign({}, movie, {id: "remake", year: 2002, identity: {identityId: "tt0307479"}})
        const show = {id: "show", title: "Station Eleven", kind: "show", backdrop: backdrop}
        const billboard = createTemporaryObject(billboardComponent, testCase, {width: 944, height: 308,
            autoAdvance: false, candidates: [book, copy, otherAuthor, audioCopy, audio]})
        compare(VaultData.heroBookIdentity(book).key, VaultData.heroBookIdentity(copy).key)
        compare(VaultData.heroBookIdentity(book).author, VaultData.heroBookIdentity(copy).author)
        tryVerify(() => billboard.rows.length === 3)
        compare(billboard.rows.filter(row => ["paper", "epub-copy", "audio-copy"].includes(row.id)).length, 1,
                JSON.stringify(billboard.rows.map(row => [row.id, VaultData.heroBookIdentity(row)])))
        verify(billboard.rows.some(row => row.id === "other-author"))
        verify(billboard.rows.some(row => row.id === "audio"))
        billboard.currentIndex = billboard.rows.findIndex(row => row.id === "audio")

        billboard.candidates = [movie, movieCopy, remake, show, book, copy, otherAuthor, audio, audioCopy]
        tryVerify(() => billboard.rows.length === 5)
        compare(billboard.row.id, "audio")
        compare(new Set(billboard.rows.map(row => row.kind)).size, 4)
        compare(billboard.rows.filter(row => ["movie", "movie-copy"].includes(row.id)).length, 1)
        const carousel = findChild(billboard, "vaultFeaturedCarousel")
        compare(carousel.slides[billboard.currentIndex].artKind, "square")
        compare(carousel.slides.find(slide => slide.raw.kind === "movie").artKind, "backdrop")

        billboard.candidates = [movie, movieCopy, remake]
        tryVerify(() => billboard.rows.length === 2)
        verify(billboard.rows.some(row => row.id === "remake"))
    }
    function test_billboardCopyStaysInsetWithoutDuplicateFallback_data() {
        return [{tag:"actual-desktop",width:942,height:308},
                {tag:"desktop-wide",width:1414,height:336},
                {tag:"narrow-desktop",width:560,height:308},
                {tag:"long-title",width:942,height:308,title:"A much longer library title that wraps onto two lines"}]
    }
    function test_billboardCopyStaysInsetWithoutDuplicateFallback(data) {
        const billboard=createTemporaryObject(billboardComponent,testCase,
            {width:data.width,height:data.height,candidates:[{title:data.title || "Barry Lyndon",kind:"movie",year:1975,backdrop:backdrop,
                runtimeText:"3h 5m",blurb:"A real synopsis.",genres:["Drama","Adventure"],imdbRating:8.1,
                progressFraction:0.4,progressText:"50 min left"}]})
        verify(billboard !== null)
        tryVerify(() => billboard.rows.length === 1)
        wait(50)
        const carousel=findChild(billboard,"vaultFeaturedCarousel")
        verify(carousel !== null)
        const copy=findChild(billboard,"featuredCopy_0")
        verify(copy !== null)
        verify(copy.x >= 20 && copy.x + copy.width <= billboard.width - 20)
        verify(copy.y >= 20 && copy.y + copy.height <= billboard.height - 20,
               "Copy must fit inside the shared hero: y=" + copy.y + ", height=" + copy.height)
        const title=findChild(billboard,"featuredTitle_0")
        verify(title !== null && title.visible)
        compare(title.text,data.title || "Barry Lyndon")
        compare(findChild(billboard,"featuredMetadata_0").text,"1975  ·  3h 5m  ·  Drama, Adventure  ·  IMDb 8.1")
        const actions=findChild(billboard,"featuredActions_0")
        const point=actions.mapToItem(billboard,0,0)
        verify(point.x >= 20 && point.x + actions.width <= billboard.width - 20)
        verify(point.y > title.mapToItem(billboard,0,0).y + title.height)
        verify(point.y + actions.height < billboard.height - 20)
        compare(visibleTextCount(billboard,data.title || "Barry Lyndon"),1)
    }
    function visibleTextCount(item, text) {
        let count=item.visible && item.text === text ? 1 : 0
        for (const child of item.children || []) count += visibleTextCount(child,text)
        return count
    }
    function test_billboardLogoAndMissingFallback() {
        const billboard=createTemporaryObject(billboardComponent,testCase,
            {width:944,height:308,candidates:[{title:"Barry Lyndon",kind:"movie",backdrop:backdrop,
                logo:Qt.resolvedUrl("../../../assets/icons/colosseum-wordmark.svg")} ]})
        tryVerify(() => billboard.rows.length === 1)
        const logo=findChild(billboard,"featuredLogo_0")
        const title=findChild(billboard,"featuredTitle_0")
        tryCompare(logo,"status",Image.Ready)
        const slide = findChild(billboard, "featuredSlide_0")
        compare(logo.visible, !slide.softwareArtwork)
        compare(title.visible, slide.softwareArtwork)
        compare(visibleTextCount(billboard,"Barry Lyndon"), slide.softwareArtwork ? 1 : 0)
        billboard.candidates=[{title:"Barry Lyndon",kind:"movie",backdrop:backdrop,logo:"file:///missing-vault-logo.png"}]
        tryCompare(findChild(billboard,"featuredLogo_0"),"status",Image.Error)
        verify(findChild(billboard,"featuredTitle_0").visible)
        compare(visibleTextCount(billboard,"Barry Lyndon"),1)
    }
    function test_billboardSharedNavigationAndRowActions() {
        const mediaRows=[{id:"movie",title:"A film",kind:"movie",backdrop:backdrop},
            {id:"book",title:"A book",kind:"book",cover:portrait},
            {id:"audio",title:"An audiobook",kind:"audio",cover:square,audiobook:true,imdbRating:9.1}]
        const billboard=createTemporaryObject(billboardComponent,testCase,{width:944,height:308,candidates:mediaRows})
        const carousel=findChild(billboard,"vaultFeaturedCarousel")
        const view=findChild(billboard,"vaultFeaturedCarouselView")
        tryVerify(() => billboard.rows.length === 3)
        const movieIndex = billboard.rows.findIndex(row => row.id === "movie")
        const bookIndex = billboard.rows.findIndex(row => row.id === "book")
        const audioIndex = billboard.rows.findIndex(row => row.id === "audio")
        compare(findChild(billboard,"featuredPrimaryLabel_" + movieIndex).text,"Watch")
        compare(findChild(billboard,"featuredPrimaryLabel_" + bookIndex).text,"Read")
        compare(findChild(billboard,"featuredPrimaryLabel_" + audioIndex).text,"Listen")
        verify(!findChild(billboard,"featuredMetadata_" + audioIndex).text.includes("IMDb"))
        carousel.index = bookIndex === 0 ? 1 : bookIndex - 1
        billboard.forceActiveFocus()
        tryCompare(view,"activeFocus",true)
        compare(findChild(billboard,"vaultBillboardAdvance").running,false)
        keyClick(bookIndex === 0 ? Qt.Key_Left : Qt.Key_Right)
        compare(billboard.currentIndex,bookIndex); compare(carousel.index,bookIndex)
        spy.target=billboard; spy.signalName="activated"; spy.clear()
        keyClick(Qt.Key_Return)
        compare(spy.count,1); compare(spy.signalArguments[0][0].id,"book")
        spy.signalName="detailsRequested"; spy.clear()
        wait(350) // SwipeView's slide transition must finish before pointer hit-testing.
        mouseClick(findChild(billboard,"featuredSecondaryAction_" + bookIndex))
        compare(spy.count,1); compare(spy.signalArguments[0][0].id,"book")
        spy.signalName="moveDown"; spy.clear()
        // Down first enters the slide's actions (remote plan slice 2), then leaves the billboard.
        keyClick(Qt.Key_Down)
        compare(spy.count,0)
        keyClick(Qt.Key_Down)
        compare(spy.count,1)
        carousel.index=audioIndex; compare(billboard.currentIndex,audioIndex)
        wait(350)
        spy.signalName="activated"; spy.clear()
        mouseClick(findChild(billboard,"featuredPrimaryAction_" + audioIndex))
        compare(spy.count,1); compare(spy.signalArguments[0][0].id,"audio")
        carousel.index=movieIndex
        wait(350)
        spy.clear()
        mouseClick(findChild(billboard,"featuredPrimaryAction_" + movieIndex))
        compare(spy.count,1); compare(spy.signalArguments[0][0].id,"movie")
        billboard.candidates=[mediaRows[0]]
        tryCompare(billboard,"currentIndex",0)
        spy.target=null; spy.clear()
    }
    function test_sharedCarouselDefaultsStayUnchanged() {
        const carousel=createTemporaryObject(carouselComponent,testCase,
            {width:944,height:308,slides:[{title:"Existing world title",blurb:"A description."}]})
        wait(30)
        compare(findChild(carousel,"featuredCopy_0").x,42)
        compare(findChild(carousel,"featuredLogo_0").visible,false)
        compare(findChild(carousel,"featuredMetadata_0").visible,false)
        compare(findChild(carousel,"featuredProgress_0").visible,false)
        compare(findChild(carousel,"featuredTitle_0").visible,true)
        compare(findChild(carousel,"featuredTitle_0").font.pixelSize,42)
        compare(findChild(carousel,"featuredPrimaryLabel_0").text,"Read")
        compare(findChild(carousel,"featuredSecondaryAction_0").accessibleName,"Details")
    }
    function test_billboardAdvancesAndPausesForHover() {
        const billboard=createTemporaryObject(billboardComponent,testCase,{width:944,height:308,candidates:rows})
        const timer=findChild(billboard,"vaultBillboardAdvance")
        compare(timer.interval,9000)
        testCase.forceActiveFocus()
        mouseMove(testCase,900,580)
        tryCompare(timer,"running",true)
        timer.interval=60
        tryCompare(billboard,"currentIndex",1)
        mouseMove(billboard,500,150)
        tryCompare(timer,"running",false)
        const index=billboard.currentIndex
        wait(150)
        compare(billboard.currentIndex,index)
    }
    function test_kindFiltersAndSort() {
        const view = createTemporaryObject(kindComponent, testCase, {rows: rows, kind: "book", title: "Books"})
        compare(view.displayedRows.length, 2)
        view.filterMode = "In progress"
        compare(view.displayedRows.length, 1)
        compare(view.displayedRows[0].title, "A title")
        view.filterMode = "Completed"
        compare(view.displayedRows[0].title, "B title")
        view.filterMode = "All"
        view.sortMode = "Year"
        compare(view.displayedRows[0].year, 2023)
    }
    function test_kindGenres() {
        const owned = [{title:"Zulu",genres:"Drama · Science Fiction",year:2020,progressFraction:0.3},
            {title:"Alpha",genres:["Drama"],year:2024,completed:true},
            {title:"Comedy",genres:"Comedy",year:2022}]
        const view=createTemporaryObject(kindComponent,testCase,{rows:owned,kind:"movie"})
        const picker=findChild(view,"vaultKindGenrePicker")
        verify(picker !== null)
        verify(picker.visible)
        compare(picker.label,"Genre")
        compare(view.genreOptions.map(x=>x.key).join(","),"All,Comedy,Drama,Sci-Fi")
        picker.picked("Drama")
        compare(view.displayedRows.length,2)
        compare(findChild(view,"vaultKindGrid").count,2)
        view.sortMode="Year"
        compare(view.displayedRows[0].title,"Alpha")
        view.filterMode="In progress"
        compare(view.displayedRows.length,1)
        compare(view.displayedRows[0],owned[0])
        view.filterMode="Completed"
        compare(view.displayedRows[0],owned[1])
        picker.picked("All")
        compare(view.displayedRows.length,1)
        view.filterMode="All"
        view.rows=[{title:"TV",genres:"Reality TV · Talk Show · Game Show"}]
        view.kind="show"
        compare(view.genreOptions.map(x=>x.key).join(","),"All,Reality-TV,Talk-Show,Game-Show")
        for (const kind of ["book","comic"]) {
            view.kind=kind
            verify(!picker.visible)
            compare(view.displayedRows.length,1)
        }
        view.kind="movie"; view.rows=[{title:"No genre"}]
        verify(!picker.visible)
    }
    function test_kindHouseGridKeyboardAndOriginalRows() {
        const view=createTemporaryObject(kindComponent,testCase,{rows:rows,kind:"book"})
        view.rows=rows
        const grid=findChild(view,"vaultKindGrid")
        verify(grid !== null)
        compare(grid.visualProfile,"gallery")
        compare(grid.items[0],rows[0])
        grid.forceActiveFocus()
        grid.currentIndex=0
        spy.target=view
        let activatedRow=null, hiddenRow=null
        view.activated.connect(row => activatedRow=row)
        view.hideRequested.connect(row => hiddenRow=row)
        keyClick(Qt.Key_Space)
        compare(spy.count,1); verify(activatedRow === rows[0])
        keyClick(Qt.Key_Right)
        compare(grid.currentIndex,1)
        keyClick(Qt.Key_Return)
        compare(spy.count,2); verify(activatedRow === rows[1])
        const card=findChild(view,"vaultKindPoster_1")
        verify(card !== null)
        compare(card.accessibleName,"B title")
        compare(card.showAuthorAtRest,true)
        compare(card.completed,true)
        spy.signalName="hideRequested"; spy.clear()
        keyClick(Qt.Key_F10,Qt.ShiftModifier)
        const menu=findChild(card,"catalogueContextMenu")
        tryCompare(menu,"opened",true)
        const action=findChild(card,"catalogueContextAction")
        compare(action.text,"Hide from Vault")
        action.triggered()
        compare(spy.count,1); verify(hiddenRow === rows[1])
        menu.close()
    }
    function test_kindHouseCardStatesAndMetadata() {
        const row={title:"Local book",kind:"book",author:"Writer",year:2020,isNew:true,
            identified:false,progressFraction:1.5,offline:true,serverId:"home"}
        const view=createTemporaryObject(kindComponent,testCase,{rows:[row],kind:"book"})
        const card=findChild(view,"vaultKindPoster_0")
        verify(card !== null)
        compare(card.visualProfile,"gallery"); compare(card.authorText,"Writer")
        compare(card.badgeText,"NEW"); compare(card.opacity,0.48)
        compare(card.subtitleText,"Server unavailable")
        const progress=findChild(card,"catalogueProgressFill")
        compare(progress.width,progress.parent.width)
        const subtitle=findChild(card,"catalogueSubtitle")
        verify(subtitle.y >= card.height - 38)
        view.rows=[{title:"Local film",kind:"movie",year:2021}]; view.kind="movie"
        wait(30)
        const film=findChild(view,"vaultKindPoster_0")
        compare(film.showAuthorAtRest,false); compare(film.subtitleText,"2021")
        compare(film.hoverSourceText, "")
        compare(film.opacity,1); compare(film.badgeText,"")
        spy.target=view; spy.signalName="hideRequested"
        let hiddenRow=null
        view.hideRequested.connect(row => hiddenRow=row)
        mouseClick(film,20,20,Qt.RightButton)
        const menu=findChild(film,"catalogueContextMenu")
        tryCompare(menu,"opened",true)
        findChild(film,"catalogueContextAction").triggered()
        compare(spy.count,1); verify(hiddenRow === view.rows[0])
        menu.close()
        view.rows=[]; view.kind="comic"
        compare(findChild(view,"vaultKindGrid").count,0)
    }
    function test_kindCardOnlyShowsValidVideoImdbRating() {
        const view = createTemporaryObject(kindComponent, testCase, {kind:"audiobooks",
            rows:[{title:"Audiobook",kind:"audio",imdbRating:9.1}]})
        const card = findChild(view, "vaultKindPoster_0")
        card.testHovered = true
        verify(!card.sourceVisible)
        verify(!card.ratingVisible)
        view.kind = "movie"
        view.rows = [{title:"Unrated movie",kind:"movie",imdbRating:99}]
        verify(!card.sourceVisible)
        verify(!card.ratingVisible)
        view.rows = [{title:"Rated movie",kind:"movie",imdbRating:8.2}]
        verify(card.sourceVisible)
        verify(card.ratingVisible)
        compare(card.hoverSourceText, "IMDb")
    }
    function test_serverPreservesGroups() {
        const view = createTemporaryObject(serverComponent, testCase, {rows: rows, groups: [{title: "Family books", items: rows}], server: {name: "Home", offline: true}})
        compare(view.libraries.length, 1)
        compare(view.libraries[0].title, "Family books")
        view.groups = []
        compare(view.libraries[0].title, "Library")
    }
    function test_serverEmptyGroupsKeepOrderedHeadingsAndDimState() {
        const groups = [{id:"empty-first",name:"Empty first",kind:"book",items:[]},
                        {id:"full",name:"Family books",kind:"book",items:rows},
                        {id:"empty-last",name:"Empty last",kind:"comic",items:[]}]
        const view = createTemporaryObject(serverComponent, testCase,
            {rows:rows, groups:groups, server:{name:"Home",enabled:true,state:"ready",dimmed:false}})
        wait(50)
        const first = findChild(view,"vaultServerLibrary_0")
        const second = findChild(view,"vaultServerLibrary_1")
        const last = findChild(view,"vaultServerLibrary_2")
        verify(first !== null && second !== null && last !== null)
        compare(first.title,"Empty first"); compare(second.title,"Family books"); compare(last.title,"Empty last")
        verify(first.height >= 40); verify(last.height >= 40)
        verify(second.y >= first.y + first.height)
        verify(last.y >= second.y + second.height)
        const action = findChild(second,"vaultPosterAction")
        verify(action !== null)
        compare(action.contextEnabled,false)
        spy.target = action; spy.signalName = "contextRequested"; spy.clear()
        action.requestContext(Qt.OtherFocusReason)
        compare(spy.count,0)
        const states = ["cached","pending","refreshing","ready","unavailable","needsReconnect","disabled"]
        const labels = ["Saved library · Refresh in Sync Center", "Updating library…", "Updating library…", "",
                        "Server unavailable · Reconnect in the Sync Center ›", "Sign-in required · Reconnect in the Sync Center ›", "Server disabled · Manage in the Sync Center ›"]
        for (let i = 0; i < states.length; ++i) {
            const dimmed = states[i] !== "ready"
            view.server = {name:"Home",enabled:states[i] !== "disabled",state:states[i],dimmed:dimmed}
            compare(view.dimmed,dimmed)
            compare(second.dimmed,dimmed)
            compare(action.parent.opacity,dimmed ? 0.48 : 1)
            compare(findChild(view,"vaultServerUnavailableBanner").visible,labels[i].length > 0)
            compare(findChild(view,"vaultServerStatusText").text,labels[i])
        }
        const localCard = createTemporaryObject(posterComponent,testCase,{row:rows[0]})
        const localAction = findChild(localCard,"vaultPosterAction")
        verify(localAction !== null); compare(localAction.contextEnabled,true)
        spy.target = localAction; spy.clear()
        localAction.requestContext(Qt.OtherFocusReason)
        compare(spy.count,1)
        spy.target = null; spy.signalName = "activated"; spy.clear()
        localCard.destroy()
    }
    function test_cancelIgnorePatternsReloadsSavedRulesBeforeNextSave() {
        const adapter = createTemporaryObject(storageAdapterComponent,testCase)
        const sheet = createTemporaryObject(storageComponent,testCase,{adapter:adapter})
        sheet.show(null); wait(260)
        const edit = findChild(sheet,"vaultEditIgnorePatterns")
        const cancel = findChild(sheet,"vaultCancelIgnorePatterns")
        const save = findChild(sheet,"vaultSaveIgnorePatterns")
        const input = findChild(sheet,"vaultIgnorePatterns")
        mouseClick(edit); compare(sheet.editingIgnore,true)
        compare(input.text,"existing")
        input.text="cancelled-rule"
        mouseClick(cancel); compare(sheet.editingIgnore,false)
        compare(adapter.saveCount,0)
        mouseClick(edit); compare(sheet.editingIgnore,true)
        compare(input.text,"existing")
        input.text += "\naccepted-rule"
        mouseClick(save)
        compare(adapter.saveCount,1)
        compare(adapter.savedPatterns.join("\n"),"existing\naccepted-rule")
        mouseClick(edit); compare(input.text,"existing\naccepted-rule")
        sheet.close()
    }
    function test_offlineCopyDistinguishesServerAndDrive() {
        const card=createTemporaryObject(posterComponent,testCase,{row:{title:"Offline title",kind:"movie",offline:true,serverId:"home"}})
        compare(findChild(card,"vaultPosterAction").contextEnabled,true)
        compare(card.opacity,0.48)
        const subtitle=findChild(card,"vaultPosterSubtitle")
        compare(subtitle.text,"Server unavailable")
        card.row={title:"Offline title",kind:"movie",offline:true}
        compare(subtitle.text,"Drive not connected")
        card.row={title:"Cached title",kind:"movie",dimmed:true,serverId:"home",state:"cached",subtitle:"Saved film"}
        compare(card.opacity,0.48)
        compare(subtitle.text,"Saved film")
    }
    function test_shelfHideNeverActsOnAReplacement_data() {
        return [{tag:"fileId",first:{title:"Fixture",fileId:"f1",kind:"movie"},second:{title:"Fixture",fileId:"f2",kind:"movie"}},
                {tag:"keyless",first:{title:"Fixture"},second:{title:"Fixture"}},
                {tag:"untitled",first:{kind:"movie"},second:{kind:"movie"}}]
    }
    function test_shelfHideNeverActsOnAReplacement(data) {
        const card=createTemporaryObject(posterComponent,testCase,{row:data.first})
        card.row=data.first
        spy.signalName="hideRequested"; spy.target=card
        mouseClick(card,30,30,Qt.RightButton)
        const menu=findChild(card,"vaultPosterMenu")
        tryCompare(menu,"opened",true)
        card.row=data.second
        menu.itemAt(0).triggered()
        compare(spy.count,0)
        tryCompare(menu,"visible",false)
    }
    function test_shelfRefreshedRowKeepsItsMenu() {
        const card=createTemporaryObject(posterComponent,testCase,{row:rows[0]})
        let hidden=null
        card.hideRequested.connect(row => hidden=row)
        mouseClick(card,30,30,Qt.RightButton)
        const menu=findChild(card,"vaultPosterMenu")
        tryCompare(menu,"opened",true)
        const refreshed=Object.assign({},rows[0])
        card.row=refreshed
        compare(menu.opened,true)
        menu.itemAt(0).triggered()
        verify(hidden === refreshed)
    }
    function test_continueReadingShape() {
        const card = createTemporaryObject(cardComponent, testCase, {row: rows[0]})
        compare(card.reading, true)
        compare(card.width, 244)
        compare(card.height, 188)
    }
}
