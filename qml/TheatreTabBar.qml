// TheatreTabBar - Harbor's left sidebar, translated into Colosseum's horizontal glass control.

import QtQuick
import QtQuick.Window

pragma ComponentBehavior: Bound

Item {
    id: tabs
    AdaptiveLayout {
        id: touchMetrics
        androidHost: Qt.platform.os === "android" || !!(tabs.Window.window && tabs.Window.window.androidHost === true)
    }
    objectName: "theatreTabBar"

    required property Item backdrop
    // The world's scroll offset. The glass re-samples the wallpaper behind the bar as the page
    // scrolls; without it the sample stayed at the bar's first position (Glass "track").
    property real track: 0
    property string currentTab: "discover"
    signal tabRequested(string tab)

    width: parent ? parent.width : 900
    readonly property real stripHeight: glass.height + 4
    property real indexSpace: 0
    implicitHeight: stripHeight + indexSpace
    readonly property bool televisionMode: {
        const w = tabs.Window.window
        return !!(w && w["televisionMode"] === true)
    }

    Theme { id: theme }

    property string tabPrefix: "theatreTab"
    property var tabModel: [
        { key: "discover", label: "Discover" },
        { key: "movies", label: "Movies" },
        { key: "shows", label: "Shows" },
        { key: "anime", label: "Anime" },
        { key: "library", label: "Library" }
    ]

    property int keyboardIndex: 0
    focusPolicy: Qt.TabFocus
    readonly property bool compactLayout: width < 600
    readonly property bool narrowPortrait: !!(tabs.Window.window && tabs.Window.window.narrowPortrait === true)
    readonly property int pillSpacing: narrowPortrait ? 4 : (compactLayout ? 3 : 6)
    readonly property int pillInset: compactLayout ? 4 : 6
    readonly property real portraitPillHeight: Math.max(touchMetrics.touchTargetSize, 42)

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
        if (reason !== undefined) tabs.forceActiveFocus(reason)
        tabs.tabRequested(tabs.tabModel[tabs.keyboardIndex].key)
    }

    onTabModelChanged: tabs.syncKeyboardIndex()
    onCurrentTabChanged: tabs.syncKeyboardIndex()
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
            return
        }
        if (next >= 0 && next < tabs.tabModel.length && next !== tabs.keyboardIndex) {
            tabs.requestIndex(next, next < tabs.keyboardIndex ? Qt.BacktabFocusReason : Qt.TabFocusReason)
            event.accepted = true
        }
    }

    Glass {
        id: glass
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -tabs.indexSpace / 2
        width: Math.min(parent.width, tabs.televisionMode ? 880 : 760)
        height: tabs.narrowPortrait ? pillsFlow.implicitHeight + 2 * tabs.pillInset
            : (tabs.televisionMode ? 64 : (tabs.compactLayout ? 50 : 54))
        backdrop: tabs.backdrop
        track: tabs.track
        radius: tabs.narrowPortrait ? height / 2 : 18
        tint: theme.glassTint.a
        edge: theme.edge
        scrim: 0

        NavigationPillStrip {
            id: pillsFlow
            x: tabs.pillInset
            y: tabs.pillInset
            width: tabs.narrowPortrait ? availableWidth : glass.width
            spacing: tabs.pillSpacing
            pillCount: tabs.tabModel.length
            availableWidth: glass.width - 2 * tabs.pillInset

            Repeater {
                id: renderedPills
                model: tabs.tabModel
                delegate: NavigationPill {
                    id: pill
                    required property var modelData
                    required property int index
                    label: modelData.label
                    active: modelData.key === tabs.currentTab
                    managedFocus: true
                    keyboardFocused: tabs.activeFocus && index === tabs.keyboardIndex
                    shellStyle: tabs.narrowPortrait
                    minimumWidth: 48
                    horizontalPadding: 8
                    roundLabelWidth: true
                    minimumTouchHeight: touchMetrics.touchTargetSize
                    labelSize: tabs.televisionMode ? 16 : (tabs.compactLayout ? 12 : 14)
                    faceHeight: tabs.narrowPortrait ? 32 : height
                    faceRadius: tabs.narrowPortrait ? faceHeight / 2 : (14)
                    width: tabs.narrowPortrait ? implicitWidth + pillsFlow.sparePerPill
                        : (pillsFlow.availableWidth - tabs.pillSpacing * (tabs.tabModel.length - 1)
                           - (tabs.compactLayout ? 0 : 12)) / tabs.tabModel.length
                    height: tabs.narrowPortrait ? tabs.portraitPillHeight : glass.height - 2 * tabs.pillInset
                    onTriggered: tabs.requestIndex(pill.index, Qt.MouseFocusReason)
                }
            }

        }

        // Lanista automation layer: the rendered Repeater above remains the production
        // visual tree. These transparent, same-geometry hit targets keep each tab
        // addressable when Repeater delegates are not exposed consistently by the
        // structural walker, and forward to the same signal as the visible pills.
        Item {
            anchors.fill: parent
            z: 100

            component AutomationPill: Item {
                id: target
                required property int tabIndex
                readonly property var entry: tabs.tabModel[tabIndex]
                readonly property Item pill: {
                    pillsFlow.children // Re-evaluate as the Repeater replaces its delegates.
                    return renderedPills.itemAt(tabIndex)
                }
                objectName: entry ? tabs.tabPrefix + "_" + entry.key : ""
                visible: !!entry && !!pill
                x: pillsFlow.x + (pill ? pill.x : 0)
                y: pillsFlow.y + (pill ? pill.y : 0)
                width: pill ? pill.width : 0
                height: pill ? pill.height : 0
                readonly property bool activeState: !!entry && tabs.currentTab === entry.key
                MouseArea { anchors.fill: parent;
                    anchors.topMargin: -touchMetrics.targetInset(parent.height)
                    anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
                    onClicked: tabs.requestIndex(target.tabIndex, Qt.MouseFocusReason) }
            }

            AutomationPill { tabIndex: 0 }
            AutomationPill { tabIndex: 1 }
            AutomationPill { tabIndex: 2 }
            AutomationPill { tabIndex: 3 }
            AutomationPill { tabIndex: 4 }
            AutomationPill { tabIndex: 5 }
        }
    }

}
