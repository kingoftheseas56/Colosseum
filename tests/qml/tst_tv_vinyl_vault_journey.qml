import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/SystemFocusContainment.js" as FocusContainment
import "../../qml/ScrollGlideRegistry.js" as Glides

TestCase {
    id: suite
    name: "TvVinylVaultJourney"
    when: windowShown
    Window {
        id: tv
        width: 1280; height: 720; visible: true
        property bool televisionMode: true
        property Item tvDockOccluder: null
        TvVinylVaultFixtures { id: fixtures }
    }
    Component {
        id: stopComponent
        App.KeyboardAction { width: 120; height: 48 }
    }
    function press(key) {
        keyClick(key, Qt.NoModifier, 0)
        wait(0)
        Glides.settleKeyboardGlides()
    }
    function focusName(name) { tryCompare(tv.activeFocusItem, "objectName", name, 1000) }
    function mount(component) {
        const page = createTemporaryObject(component, fixtures)
        verify(page)
        tv.requestActivate()
        wait(0)
        verify(page.focusTvTitleEntry())
        return page
    }

    function test_vault() {
        const dock = createTemporaryObject(stopComponent, fixtures, {objectName: "vaultDockIcon"})
        tv.requestActivate()
        dock.forceActiveFocus()
        tryCompare(tv, "activeFocusItem", dock)
        const dockOpener = FocusContainment.captureOpener(tv, null)
        compare(dockOpener.item, dock)
        const page = mount(fixtures.vaultComponent)
        page.backRequested.connect(() => {
            page.visible = false
            FocusContainment.restoreOpener(dockOpener, true)
        })
        focusName("vaultNav_home")
        press(Qt.Key_Down)
        focusName("vaultNav_movies")
        press(Qt.Key_Right)
        compare(tv.activeFocusItem.accessibleName, "See all Movies")
        press(Qt.Key_Down)
        focusName("vaultPosterAction")
        press(Qt.Key_Left)
        const matched = tv.activeFocusItem
        let opened = ""
        const destination = createTemporaryObject(stopComponent, fixtures, {visible: false})
        let opener = null
        function open(value) {
            opened = value
            opener = FocusContainment.captureOpener(tv, null)
            page.visible = false
            destination.visible = true
            destination.forceActiveFocus()
        }
        page.viewWorldRequested.connect(identity => open(identity.identityId))
        page.openMediaRequested.connect(path => open(path))
        const back = Qt.createQmlObject('import QtQuick; Shortcut { sequence: "Back" }', destination)
        back.enabled = Qt.binding(() => destination.visible)
        back.activated.connect(() => {
            destination.visible = false
            page.visible = true
            FocusContainment.restoreOpener(opener, true)
        })
        press(Qt.Key_Select)
        compare(opened, "tt1234567")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", matched)
        press(Qt.Key_Right)
        const unmatched = tv.activeFocusItem
        verify(unmatched !== matched)
        press(Qt.Key_Select)
        compare(opened, "C:/offline/local.mkv")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", unmatched)
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", dock)
    }

    function test_vinylAlbum() {
        const world = createTemporaryObject(fixtures.worldComponent, fixtures, {
            width: tv.width, height: tv.height, androidHost: true, lifecycleActive: true
        })
        verify(world)
        tv.requestActivate()
        wait(0)
        verify(world.focusEntry())
        const pills = tv.activeFocusItem
        verify(world.automationFocusedObject.startsWith("modePillFocus_"))
        press(Qt.Key_Down)
        verify(world.keyboardOnTabs)
        press(Qt.Key_Up)
        tryCompare(tv, "activeFocusItem", pills)
        press(Qt.Key_Down)
        press(Qt.Key_Down)
        verify(world.automationFocusedObject.startsWith("vinylHero"))
        press(Qt.Key_Up)
        verify(world.keyboardOnTabs)
        press(Qt.Key_Down)
        const visited = []
        for (let i = 0; i < 10 && !world.automationFocusedObject.startsWith("vinylCard_"); ++i) {
            visited.push(world.automationFocusedObject)
            press(Qt.Key_Down)
        }
        verify(world.automationFocusedObject.startsWith("vinylCard_"), visited.join(" → "))
        press(Qt.Key_Left)
        const previousCard = world.automationFocusedObject
        press(Qt.Key_Right)
        tryVerify(() => world.automationFocusedObject.startsWith("vinylCard_")
            && world.automationFocusedObject !== previousCard)
        const card = tv.activeFocusItem
        let dockVisits = 0
        world.dockFocusRequested.connect(() => ++dockVisits)
        press(Qt.Key_Down)
        compare(dockVisits, 1)
        const opener = FocusContainment.captureOpener(tv, null)
        let page
        const openAlbum = () => {
            world.visible = false
            page = mount(fixtures.albumComponent)
        }
        fixtures.albumRequested.connect(openAlbum)
        press(Qt.Key_Select)
        verify(page)
        focusName("vinylAlbumPlay")
        press(Qt.Key_Down)
        focusName("vinylTrackRow_0")
        press(Qt.Key_Down)
        focusName("vinylTrackRow_1")
        press(Qt.Key_Select)
        compare(fixtures.musicData.playingIndex, 1)
        const back = Qt.createQmlObject('import QtQuick; Shortcut { sequence: "Back" }', page)
        back.activated.connect(() => {
            page.visible = false
            world.visible = true
            // VinylRuntime restores after the retained WorldPage queues its reveal focus.
            Qt.callLater(() => FocusContainment.restoreOpener(opener, true))
        })
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", card)
        back.enabled = false
        fixtures.albumRequested.disconnect(openAlbum)
        press(Qt.Key_Back)
        verify(world.keyboardOnTabs)
        let homeVisits = 0
        world.homeRequested.connect(() => ++homeVisits)
        press(Qt.Key_Back)
        compare(homeVisits, 1)
    }

    function test_vinylArtist() {
        const opener = createTemporaryObject(stopComponent, fixtures)
        tv.requestActivate()
        opener.forceActiveFocus()
        const snapshot = FocusContainment.captureOpener(tv, null)
        const page = mount(fixtures.artistComponent)
        page.backRequested.connect(() => {
            page.visible = false
            FocusContainment.restoreOpener(snapshot, true)
        })
        let song = null
        page.playSongRequested.connect(value => { song = value })
        focusName("vinylArtistPlay")
        press(Qt.Key_Down)
        focusName("vinylArtistSong_0")
        press(Qt.Key_Down)
        focusName("vinylArtistSong_1")
        press(Qt.Key_Select)
        verify(song, "OK invokes the artist track card")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", opener)
    }

    function test_vinylSearch() {
        const page = mount(fixtures.searchComponent)
        verify(page.tvSearch)
        focusName(page.searchInputObjectName)
        page.fillAndSearch("Needle")
        tryCompare(page, "resultCount", 2)
        let activated = ""
        page.itemRequested.connect(data => { activated = data.id })
        press(Qt.Key_Down)
        verify(tv.activeFocusItem.objectName !== page.searchInputObjectName)
        for (let i = 0; i < 10 && !activated; ++i) {
            if (/^(unifiedTopAction|searchResult_)/.test(tv.activeFocusItem.objectName)) press(Qt.Key_Select)
            if (!activated) press(Qt.Key_Down)
        }
        verify(activated.startsWith("fixture-"))
    }

    function test_vinylSong() {
        const opener = createTemporaryObject(stopComponent, fixtures)
        tv.requestActivate()
        opener.forceActiveFocus()
        const snapshot = FocusContainment.captureOpener(tv, null)
        const page = mount(fixtures.songComponent)
        focusName("vinylSongPlay")
        let plays = 0
        page.playRequested.connect(() => ++plays)
        press(Qt.Key_Select)
        compare(plays, 1)
        const bar = createTemporaryObject(fixtures.playerComponent, fixtures)
        verify(bar)
        let fromSong = null
        page.tvPlaybackFocusRequested.connect(() => {
            fromSong = FocusContainment.captureOpener(tv, bar)
            verify(bar.focusTvTitleEntry())
        })
        bar.tvExitRequested.connect(() => FocusContainment.restoreOpener(fromSong, true))
        for (let i = 0; i < 8 && !bar.activeFocus && !fromSong; ++i) press(Qt.Key_Down)
        focusName("vinylBarPlay")
        const paused = fixtures.musicData.paused
        press(Qt.Key_Select)
        compare(fixtures.musicData.paused, !paused)
        for (let i = 0; i < 8 && tv.activeFocusItem !== fromSong.item; ++i) press(Qt.Key_Up)
        tryCompare(tv, "activeFocusItem", fromSong.item)
        const back = Qt.createQmlObject('import QtQuick; Shortcut { sequence: "Back" }', page)
        back.activated.connect(() => {
            page.visible = false
            bar.visible = false
            FocusContainment.restoreOpener(snapshot, true)
        })
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", opener)
    }
}
