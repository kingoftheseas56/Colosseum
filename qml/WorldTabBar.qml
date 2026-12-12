// World section tabs, also used by the pinned copy on WorldPage.
import QtQuick
import QtQuick.Effects
import QtQuick.Window

pragma ComponentBehavior: Bound

Item {
    id: tabs
    AdaptiveLayout {
        id: touchMetrics
        androidHost: Qt.platform.os === "android" || !!(tabs.Window.window && tabs.Window.window.androidHost === true)
        viewportWidth: tabs.width
    }

    required property Item backdrop
    // The world's scroll offset. The glass re-samples the wallpaper behind the bar as the page
    // scrolls; without it the sample stayed at the bar's first position (Glass "track").
    property real track: 0
    // Docked only: the scrolling content under the bar and its scroll offset (Glass contentBackdrop).
    property Item contentBackdrop: null
    property real contentTrack: 0
    // The docked copy WorldPage pins under the TopBar is the mock's smaller bar.
    property bool compact: false
    property bool portraitLabels: false
    property real leadingSpace: 0
    property var tabModel: []            // [{ key, label }, …]
    property string currentTab: ""
    property bool focusOnPointer: true
    // Stem for each pill's objectName: "<tabPrefix>_<key>". Defaults to the historical
    // "worldTab" so existing consumers (Tankoban) are unchanged; a world with a tab key
    // another world also uses (e.g. both Tankoban and Biblio have a "library" tab) MUST
    // set its own prefix so resolveTarget's DFS objectName lookup can't hit the wrong
    // world's hidden, pre-warmed pill first (colosseum pre-builds other worlds on a
    // warming timer, and findItem walks them all regardless of visibility).
    property string tabPrefix: "worldTab"
    signal tabRequested(string tab)

    property int keyboardIndex: 0
    readonly property bool televisionMode: {
        const w = tabs.Window.window
        return !!(w && w["televisionMode"] === true)
    }
    focusPolicy: Qt.TabFocus
    readonly property bool compactLayout: width < 600
    readonly property int pillSpacing: narrowPortrait ? 4 : (compactLayout ? 3 : 6)
    readonly property int pillInset: narrowPortrait || compactLayout ? 4 : 6
    readonly property bool narrowPortrait: !!(tabs.Window.window && tabs.Window.window.narrowPortrait === true)
    readonly property bool labeledPortrait: narrowPortrait && portraitLabels
    readonly property bool compactIcons: compact || compactLayout || (tabs.Window.window?.height < 600
        && (touchMetrics.androidHost || tabs.Window.window?.phonePreviewActive === true))
    readonly property real pillTouchHeight: narrowPortrait ? (leadingSpace > 0 ? 44 : Math.max(48, touchMetrics.touchTargetSize))
        : touchMetrics.touchTargetSize
    readonly property real stripHeight: bar.height + 4
    property real indexSpace: 0

    function syncKeyboardIndex() {
        for (var i = 0; i < tabs.tabModel.length; ++i) {
            if (tabs.tabModel[i].key === tabs.currentTab) {
                tabs.keyboardIndex = i
                return
            }
        }
        tabs.keyboardIndex = 0
    }

    function requestIndex(index, reason) {
        if (tabs.tabModel.length <= 0) return
        tabs.keyboardIndex = Math.max(0, Math.min(tabs.tabModel.length - 1, index))
        if (reason !== undefined && (reason !== Qt.MouseFocusReason || tabs.focusOnPointer)) tabs.forceActiveFocus(reason)
        tabs.tabRequested(tabs.tabModel[tabs.keyboardIndex].key)
    }

    onCurrentTabChanged: tabs.syncKeyboardIndex()
    onTabModelChanged: tabs.syncKeyboardIndex()
    Component.onCompleted: tabs.syncKeyboardIndex()

    Keys.onPressed: (event) => {
        var next = tabs.keyboardIndex
        if (event.key === Qt.Key_Left) next--
        else if (event.key === Qt.Key_Right) next++
        else if (event.key === Qt.Key_Home) next = 0
        else if (event.key === Qt.Key_End) next = tabs.tabModel.length - 1
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Select || event.key === Qt.Key_Space) {
            tabs.requestIndex(tabs.keyboardIndex, Qt.ShortcutFocusReason)
            event.accepted = true
            return
        } else {
            event.accepted = false
            return
        }
        if (next >= 0 && next < tabs.tabModel.length && next !== tabs.keyboardIndex) {
            tabs.requestIndex(next, next < tabs.keyboardIndex ? Qt.BacktabFocusReason : Qt.TabFocusReason)
            event.accepted = true
        } else event.accepted = false
    }

    width: parent ? parent.width : 900
    implicitHeight: leadingSpace > 0 ? 70 : stripHeight + indexSpace

    Theme { id: theme }
    Loader {
        anchors.fill: parent
        active: tabs.visible && tabs.leadingSpace > 0
        sourceComponent: Glass {
            backdrop: tabs.backdrop
            track: tabs.track
            contentBackdrop: tabs.contentBackdrop
            contentTrack: tabs.contentTrack
            blurMax: 14
            radius: theme.vaultControlRadius
            tint: theme.glassTint.a
            scrim: theme.vaultScrim.a
            edge: theme.glassSubtle
        }
    }

    // The docked bar lifts off the content like the mock's dock (0 14px 30px rgba(0,0,0,.35)).
    RectangularShadow {
        visible: tabs.compact
        anchors.fill: bar
        radius: bar.radius
        offset.y: 14
        blur: 30
        color: Qt.rgba(0, 0, 0, 0.35)
    }

    Glass {
        id: bar
        objectName: "worldTabGlass"
        anchors.horizontalCenter: tabs.leadingSpace > 0 ? undefined : parent.horizontalCenter
        anchors.left: tabs.leadingSpace > 0 ? parent.left : undefined
        anchors.leftMargin: tabs.leadingSpace
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -tabs.indexSpace / 2
        // Home is centered in a narrow content column; let the named tray use the
        // surrounding portrait gutters when it needs them for the full labels.
        width: Math.max(0, tabs.labeledPortrait
            ? Math.min(tabs.Window.window.width - 2 * tabs.pillInset, pillsFlow.labeledTrayWidth)
            : Math.min(parent.width - tabs.leadingSpace, tabs.narrowPortrait
                ? (tabs.leadingSpace > 0 ? 52 : 66) * tabs.tabModel.length + 2 * tabs.pillInset
                : Math.max((tabs.compact ? 130 : 160) * Math.max(1, tabs.tabModel.length), pillsFlow.labeledTrayWidth)))
        height: tabs.labeledPortrait ? 44 + 2 * tabs.pillInset
            : Math.max(tabs.compact ? 46 : 54,
                       tabs.narrowPortrait ? tabs.pillTouchHeight + 2 * tabs.pillInset : 0)
        backdrop: tabs.backdrop
        track: tabs.track
        radius: tabs.leadingSpace > 0 ? 20 : tabs.compact ? 15 : 18
        tint: theme.glassTint.a
        edge: theme.edge
        scrim: 0
        // Docked, the bar floats over the scrolling page: frost the posters passing under it
        // too, like the mock's backdrop-filter (the wallpaper-only blur let them show sharp).
        contentBackdrop: tabs.contentBackdrop
        contentTrack: tabs.contentTrack

        NavigationPillStrip {
            id: pillsFlow
            x: tabs.pillInset
            y: tabs.pillInset
            // Leave the flow extra room so fractional equal widths always stay on one line.
            width: bar.width
            spacing: tabs.pillSpacing
            availableWidth: bar.width - 2 * tabs.pillInset
            // Keep equal-size faces, but size the tray for the largest label + icon.
            readonly property real labeledTrayWidth: {
                let largest = 0
                for (const child of children) largest = Math.max(largest, child.implicitWidth)
                const count = tabs.tabModel.length
                return largest * count + Math.max(0, count - 1) * spacing + 2 * tabs.pillInset
            }

            Repeater {
                model: tabs.tabModel
                delegate: NavigationPill {
                    id: pill
                    required property var modelData
                    required property int index
                    objectName: tabs.tabPrefix + "_" + (modelData.automationKey || modelData.key)
                    label: modelData.label
                    iconKey: modelData.key
                    iconsOnly: tabs.narrowPortrait && !tabs.portraitLabels
                    iconSize: iconsOnly ? (tabs.leadingSpace > 0 ? 20 : 22)
                        : (tabs.compactIcons && !tabs.labeledPortrait ? 16 : 18)
                    iconSpacing: tabs.compactIcons && !tabs.labeledPortrait ? 6 : 8
                    active: modelData.key === tabs.currentTab
                    managedFocus: true
                    keyboardFocused: tabs.activeFocus && index === tabs.keyboardIndex
                    shellStyle: false
                    minimumWidth: tabs.leadingSpace > 0 ? 40 : 48
                    // NavigationPill takes the sum of the left and right padding.
                    horizontalPadding: tabs.labeledPortrait ? 36 : tabs.narrowPortrait ? 4 : 8
                    minimumTouchHeight: tabs.pillTouchHeight
                    labelSize: !tabs.labeledPortrait && (tabs.compact || tabs.narrowPortrait) ? 13 : 14
                    faceRadius: !tabs.labeledPortrait && tabs.leadingSpace > 0 ? 13
                        : (tabs.compact || tabs.labeledPortrait ? 11 : 14)
                    width: (pillsFlow.availableWidth - tabs.pillSpacing * (tabs.tabModel.length - 1))
                        / Math.max(1, tabs.tabModel.length)
                    height: bar.height - 2 * tabs.pillInset
                    onTriggered: tabs.requestIndex(pill.index, Qt.MouseFocusReason)
                }
            }
        }
    }
}
