// AccountCenter.qml
// Composed Account Centre candidate against the current live Colosseum shell.
// All six locked page packages coexist here so transplantation does not depend
// on stacking mutually-overlapping AccountCenter patches.

import QtQuick
import QtQuick.Controls
import ".."
import "../SystemFocusContainment.js" as SystemFocusContainment

Rectangle {
    id: root
    objectName: "accountCenter"

    property var controller: null
    property var feriaController: null
    property bool feriaOnly: false
    property var ownedFeriaView: null
    signal feriaActivityRequested(string section)
    signal minimizeRequested()
    signal fullscreenRequested()
    signal quitRequested()
    function configureFeriaContent() {
        if (!feriaController || !feriaContent.item) return
        ownedFeriaView = feriaContent.item
        feriaController.sharedAccountView = ownedFeriaView
        feriaController.sharedAccountActive = true
        feriaController.accountTab = "apps"
    }
    function releaseFeriaContent() {
        const owner = ownedFeriaView ? ownedFeriaView.controller : null
        if (owner && owner.sharedAccountView === ownedFeriaView) {
            owner.sharedAccountActive = false
            owner.sharedAccountView = null
        }
        ownedFeriaView = null
    }
    Connections {
        target: root.feriaController
        function onAccountTabChanged() {
            if (root.visible && root.ownedFeriaView && root.feriaController.accountTab !== "apps")
                root.feriaActivityRequested(root.feriaController.accountTab)
        }
    }
    Connections {
        target: typeof FeriaAccount !== "undefined" ? FeriaAccount : null
        function onProfileChanged() { if (root.feriaOnly) root.close() }
    }
    property var recoveryPresenter: null
    readonly property bool accountPresent: controller
        && (controller.mode === "signedIn" || controller.mode === "offline")
    readonly property bool onlineAccount: controller
        && controller.mode === "signedIn"
    property string activeSection: "profile"
    property Item focusReturnItem: null
    property var layerFocusOwner: null
    // No Feria section on Android: qml/feria/ is not shipped there, so neither the rail
    // entry nor the feriaContent Loader may reference it (feriaOnly itself is unreachable).
    property bool feriaEnabled: false
    readonly property bool feriaSectionAvailable: Qt.platform.os !== "android" && feriaEnabled
    readonly property bool devicePrivacyOnly: controller && controller.mode === "localOnly" && !feriaOnly
    readonly property var railSections: feriaOnly
        ? [{ id: "feria", label: qsTr("Apps and services") }]
        : devicePrivacyOnly ? [{ id: "privacy", label: qsTr("Data & privacy") }] : [
            { id: "profile", label: qsTr("Profile") },
            { id: "security", label: qsTr("Security") },
            { id: "devices", label: qsTr("Devices") },
            { id: "recovery", label: qsTr("Recovery") },
            { id: "privacy", label: qsTr("Data & privacy") }
        ]
    readonly property int contentInset: width < 680 ? 16 : 34

    Theme { id: theme }

    readonly property int activeRailIndex: {
        for (let i = 0; i < railSections.length; ++i) {
            if (railSections[i].id === activeSection)
                return i
        }
        return 0
    }

    property var preferencesStore:
        typeof ProfilePreferences !== "undefined" ? ProfilePreferences : null
    property var historyCoordinator:
        typeof ProfileConsumptionHistory !== "undefined" ? ProfileConsumptionHistory : null
    // F0010: the Remember-searches switch reads the search-history store's own durable
    // rememberEnabled policy (the enforced authority); the preferences lane feeds the
    // runtime retention projection and owns the activity switches.
    readonly property bool privacyRememberSearchHistory:
        searchHistoryStore ? searchHistoryStore.rememberEnabled : true
    readonly property bool privacyKeepActivityHistory:
        preferencesStore ? preferencesStore.keepActivityHistory : true
    readonly property bool privacySyncActivityHistory:
        preferencesStore ? preferencesStore.syncActivityHistory : true
    property bool privacyRememberSearchHistoryBusy: false
    property bool privacyKeepActivityHistoryBusy: false
    property bool privacySyncActivityHistoryBusy: false
    property bool privacyClearSearchHistoryBusy: false
    property bool privacyClearActivityHistoryBusy: false
    property bool privacyDataExportBusy: false
    property bool privacyAccountDeletionFlowBusy: false
    property string privacyErrorMessage: ""
    property string privacyStatusMessage: ""

    signal privacyRememberSearchHistoryChangeRequested(bool enabled)
    signal privacyKeepActivityHistoryChangeRequested(bool enabled)
    signal privacySyncActivityHistoryChangeRequested(bool enabled)
    signal privacyClearSearchHistoryRequested()
    signal privacyClearActivityHistoryRequested()
    signal privacyDataExportRequested()
    signal privacyDataExportCancelRequested()
    signal privacyAccountDeletionFlowRequested(string currentPassword)

    onPrivacyRememberSearchHistoryChangeRequested: function(enabled) {
        if (searchHistoryStore) searchHistoryStore.rememberEnabled = enabled
        if (preferencesStore) preferencesStore.setRememberSearchHistory(enabled)
    }
    onPrivacyKeepActivityHistoryChangeRequested: function(enabled) {
        if (preferencesStore) preferencesStore.setKeepActivityHistory(enabled)
    }
    onPrivacySyncActivityHistoryChangeRequested: function(enabled) {
        if (preferencesStore) preferencesStore.setSyncActivityHistory(enabled)
    }

    // E2/E3 backend wiring (roadmap §9, CPP-PORT-CONTRACT.md §16 "Deletion and user-control
    // rules"): the two clears that have real existing local owners. Exposed as PROPERTIES
    // (not a bare-global reference inside the handler) so a host/test can inject a fake —
    // the same injection shape `controller`/`recoveryPresenter` already use above — while
    // the real app picks up the native SearchHistoryStore/ActivityStore context properties
    // automatically via the typeof-guarded default, same pattern as colosseumEarliestMonthKey.
    property var searchHistoryStore: typeof SearchHistory !== "undefined" ? SearchHistory : null

    // The three real remembered search scopes, verified 2026-08-19 by grepping every
    // SearchHistoryStore record()/list() call site in qml/ rather than trusting a guess:
    // BiblioSearch.qml hardcodes "biblio"; SearchSurface.qml (shared by the Tankoban and
    // Theatre worlds) derives its scope from searchMode.toLowerCase(), and Main.qml only
    // ever sets searchMode to "Tankoban" or "Theatre". No "all"/"home"/"world" scope exists
    // in production use — E2 clears exactly these three, nothing else.
    readonly property var privacySearchHistoryScopes: ["biblio", "tankoban", "theatre", "vinyl"]

    // E2: aggregate local search-history clear via the real SearchHistoryStore owner.
    onPrivacyClearSearchHistoryRequested: {
        if (searchHistoryStore)
            searchHistoryStore.clearAllScopes(privacySearchHistoryScopes)
    }

    // E3: activity-history clear via the real ActivityStore owner (QML name
    // ProfileActivity). Continue (ProgressStore) and Collection (CollectionStore) are
    // separate stores this handler never touches — CPP-PORT-CONTRACT.md §16 forbids
    // ProgressStore::forget/HistoryStore::remove from secretly deleting activity, and the
    // inverse holds here: clearing activity never reaches into Progress or Collection.
    onPrivacyClearActivityHistoryRequested: {
        privacyErrorMessage = ""
        if (!historyCoordinator || !historyCoordinator.clearAll()) {
            privacyErrorMessage = qsTr("Could not clear all stored watch and reading activity.")
            return
        }
        privacyPage.acknowledgeActivityHistoryCleared()
    }

    visible: false
    anchors.fill: parent
    // Same z as the Taskbar (900) and the AccountOnboardingHost (900): ties resolve by later
    // sibling/document order in Main.qml, and AccountCenter is instantiated after the Taskbar
    // (so it draws above the Taskbar dock and no longer loses clicks to it) and before the
    // onboarding host (so onboarding still draws on top of the Centre).
    z: 900
    color: "#121318"
    opacity: 0

    Behavior on opacity { NumberAnimation { duration: 160 } }
    onVisibleChanged: {
        opacity = visible ? 1 : 0
        if (!visible) releaseFeriaContent()
    }

    function rememberInvoker(invoker) {
        if (invoker) {
            focusReturnItem = invoker
            return
        }
        const active = root.Window.window ? root.Window.window.activeFocusItem : null
        if (active && !SystemFocusContainment.isWithin(active, root))
            focusReturnItem = active
    }

    readonly property Item activeSettingsPage: ({ profile: profilePage, security: securityPage,
        devices: devicesPage, recovery: recoveryPage, privacy: privacyPage })[activeSection] || null
    readonly property bool tvSettings: settingsNav.titleTvMode && !root.feriaOnly
    readonly property string automationFocusedObject: settingsNav.automationActiveFocusIdentity
    function focusTvTitleEntry() { return tvSettings && settingsNav.focusTitleEntry() }
    KeyboardSpatialNavigator {
        id: settingsNav
        root: root
        // The existing fade starts at opacity zero (not a focusable surface).
        titleReady: root.visible && root.opacity > 0.01
        titlePrimary: root.activeSection === "privacy" ? privacyPage.firstSetting : null
        titleEntrySection: root.activeSettingsPage
        titleSections: [windowControls, backAction, railColumn, root.activeSettingsPage]
        editableVerticalExit: true
    }

    function focusRail() {
        Qt.callLater(function() {
            if (root.visible) {
                if (root.devicePrivacyOnly)
                    backAction.forceActiveFocus()
                else
                    railColumn.forceActiveFocus()
            }
        })
    }

    function restoreInvoker() {
        const target = focusReturnItem
        focusReturnItem = null
        Qt.callLater(function() {
            if (target && target.visible && target.enabled)
                target.forceActiveFocus()
        })
    }

    function runSessionAction() {
        if (root.accountPresent)
            root.controller.logoutCurrent()
        root.close()
    }

    function open(section, invoker, context) {
        if (!root.visible) {
            if (layerFocusOwner) focusReturnItem = layerFocusOwner.remember(root, invoker || undefined)
            else rememberInvoker(invoker)
        }
        feriaOnly = context === "feria" && feriaSectionAvailable
        activeSection = railSections.some(function(row) { return row.id === section })
            ? section : railSections[0].id
        root.visible = true
        if (!root.tvSettings) focusRail()
        if (layerFocusOwner) Qt.callLater(function() { layerFocusOwner.enter(root) })
        else if (root.tvSettings) Qt.callLater(root.focusTvTitleEntry)
    }

    function close(restoreFocus = true) {
        if (!root.visible)
            return
        root.visible = false
        if (layerFocusOwner) {
            focusReturnItem = null
            if (restoreFocus) layerFocusOwner.restore(root)
            else layerFocusOwner.discard(root)
        } else if (restoreFocus) restoreInvoker()
        else focusReturnItem = null
    }

    Keys.priority: Keys.AfterItem
    Keys.onReleased: event => { if (root.tvSettings) settingsNav.handleRelease(event) }
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
            root.close()
            event.accepted = true
        } else if (event.key === Qt.Key_Tab) {
            const forward = !(event.modifiers & Qt.ShiftModifier)
            if (SystemFocusContainment.move(root.Window.window, root, forward))
                event.accepted = true
        } else if (root.tvSettings && settingsNav.handleTitleArrow(event)) {
            event.accepted = true
        }
    }

    Shortcut {
        sequence: "Tab"
        enabled: root.visible
        onActivated: SystemFocusContainment.move(root.Window.window, root, true)
    }
    Shortcut {
        sequence: "Shift+Tab"
        enabled: root.visible
        onActivated: SystemFocusContainment.move(root.Window.window, root, false)
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.45
        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    HouseWindowControls {
        id: windowControls
        objectPrefix: "accountCenterWindow"
        anchors.right: parent.right; anchors.rightMargin: 32
        y: 30
        z: 10
        onMinimizeRequested: root.minimizeRequested()
        onFullscreenRequested: root.fullscreenRequested()
        onQuitRequested: root.quitRequested()
    }

    Row {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            id: rail
            width: Math.min(216, Math.round(root.width * 0.32))
            height: parent.height
            visible: !root.devicePrivacyOnly
            color: "#18191f"

            Column {
                id: railColumn
                objectName: "accountCenterRailRegion"
                x: root.width < 680 ? 8 : 16
                y: 74
                width: parent.width - 2 * x
                spacing: 4
                activeFocusOnTab: true
                Accessible.role: Accessible.List
                Accessible.name: root.feriaOnly ? qsTr("Feria settings sections") : qsTr("Account settings sections")

                function keyboardFocusEntry(reason) {
                    if (!root.tvSettings) return false
                    forceActiveFocus(reason)
                    return activeFocus
                }
                Keys.onPressed: function(event) {
                    if (root.tvSettings && railSessionAction.activeFocus && event.key === Qt.Key_Up) {
                        event.accepted = railColumn.keyboardFocusEntry(Qt.BacktabFocusReason)
                        return
                    }
                    if (root.tvSettings && (event.key === Qt.Key_Right || event.key === Qt.Key_Select
                            || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                        event.accepted = settingsNav.focusInSection(root.activeSettingsPage, Qt.Key_Down, Qt.TabFocusReason)
                        return
                    }
                    let next = root.activeRailIndex
                    if (event.key === Qt.Key_Up)
                        next -= 1
                    else if (event.key === Qt.Key_Down)
                        next += 1
                    else if (event.key === Qt.Key_Home)
                        next = 0
                    else if (event.key === Qt.Key_End)
                        next = root.railSections.length - 1
                    else if (event.key === Qt.Key_Return
                             || event.key === Qt.Key_Enter
                             || event.key === Qt.Key_Space) {
                        event.accepted = true
                        return
                    } else {
                        return
                    }

                    if (next >= 0 && next < root.railSections.length) {
                        root.activeSection = root.railSections[next].id
                        event.accepted = true
                    } else if (root.tvSettings && railColumn.activeFocus && !railSessionAction.activeFocus
                            && event.key === Qt.Key_Down && railSessionAction.visible) {
                        railSessionAction.forceActiveFocus(Qt.TabFocusReason)
                        event.accepted = true
                    } else {
                        event.accepted = false
                    }
                }

                Column {
                    width: parent.width
                    spacing: 3
                    bottomPadding: 18

                    Text {
                        width: parent.width
                        text: root.feriaOnly ? qsTr("Feria settings") : qsTr("Account settings")
                        color: theme.ink
                        font.family: theme.ui
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                    }

                    Row {
                        width: parent.width
                        visible: root.accountPresent && !root.feriaOnly
                        spacing: 5
                        readonly property string username: root.controller && root.controller.username || ""

                        AccountAvatarGlyph {
                            id: profileGlyph
                            width: 14
                            height: width
                            visible: parent.username.length === 0
                            initial: ""
                            strokeColor: theme.inkDimmer
                        }

                        Text {
                            objectName: "accountCenterUsername"
                            width: parent.width - (profileGlyph.visible ? profileGlyph.width + parent.spacing : 0)
                            text: parent.username || qsTr("Your account")
                            color: theme.inkDimmer
                            font.family: theme.ui
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                }

                Repeater {
                    model: root.railSections

                    Rectangle {
                        objectName: "accountCenterRail_" + modelData.id
                        width: parent ? parent.width : 0
                        height: 38
                        radius: 9
                        color: root.activeSection === modelData.id
                            ? Qt.rgba(0.94, 0.77, 0.29, 0.12)
                            : (railMa.containsMouse
                                ? Qt.rgba(1, 1, 1, 0.05)
                                : "transparent")
                        border.width: railColumn.activeFocus
                            && root.activeSection === modelData.id ? 2 : 0
                        border.color: "#f0df9a"

                        Text {
                            x: 10
                            width: parent.width - 20
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            color: root.activeSection === modelData.id ? theme.ink : theme.inkDim
                            font.family: theme.ui
                            font.pixelSize: 13
                            font.weight: root.activeSection === modelData.id ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            id: railMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.activeSection = modelData.id
                        }
                    }
                }

                Item { width: 1; height: 14 }

                Text {
                    id: railSessionAction
                    visible: root.accountPresent && !root.feriaOnly
                    width: parent.width
                    text: qsTr("Sign out")
                    color: railSessionAction.activeFocus || railOutMa.containsMouse
                        ? "#d8d4c8" : "#8f8b80"
                    font.family: "Inter"
                    font.pixelSize: 12
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    Keys.onSelectPressed: event => {
                        event.accepted = root.tvSettings
                        if (event.accepted && !event.isAutoRepeat) root.runSessionAction()
                    }
                    Keys.onReturnPressed: root.runSessionAction()
                    Keys.onEnterPressed: root.runSessionAction()
                    Keys.onSpacePressed: root.runSessionAction()

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: -5
                        height: 1
                        visible: railSessionAction.activeFocus
                        color: "#f0df9a"
                    }

                    MouseArea {
                        id: railOutMa
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.runSessionAction()
                    }
                }
            }

            Rectangle {
                width: 1
                height: parent.height
                anchors.right: parent.right
                color: theme.edge
            }
        }

        Item {
            width: parent.width - (rail.visible ? rail.width : 0)
            height: parent.height

            Text {
                id: backAction
                x: root.contentInset
                y: 30
                text: qsTr("‹ Back")
                color: backAction.activeFocus || backMa.containsMouse
                    ? "#b7b3a6" : "#8f8b80"
                font.family: "Inter"
                font.pixelSize: 12
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Back from Account Centre")
                Keys.onSelectPressed: event => {
                    event.accepted = root.tvSettings
                    if (event.accepted && !event.isAutoRepeat) root.close()
                }
                Keys.onReturnPressed: root.close()
                Keys.onEnterPressed: root.close()
                Keys.onSpacePressed: root.close()

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: -5
                    height: 1
                    visible: backAction.activeFocus
                    color: "#f0df9a"
                }

                MouseArea {
                    id: backMa
                    anchors.fill: parent
                    anchors.margins: -8
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.close()
                }
            }

            AccountProfilePage {
                id: profilePage
                x: root.contentInset
                y: 64
                width: parent.width - 2 * root.contentInset
                height: parent.height - 96
                active: root.visible && !root.feriaOnly && root.activeSection === "profile"
                visible: active
                controller: root.controller
            }

            Loader {
                id: feriaContent
                objectName: "accountFeriaContent"
                x: 20; y: 64
                width: parent.width - 40; height: parent.height - y - 24
                readonly property var owner: root.visible && root.feriaOnly ? root.feriaController : null
                active: false
                visible: active
                // The page requires its controller at construction. A Binding
                // on the loaded item is too late. Keep the desktop-only URL
                // lazy so Android never instantiates the omitted Feria tree.
                onOwnerChanged: {
                    root.releaseFeriaContent()
                    active = false
                    source = ""
                    if (!owner) return
                    setSource(Qt.resolvedUrl("../feria/PorticoCombinedParityAccountView.qml"),
                              { controller: owner, embedded: true, servicesOnly: true })
                    active = true
                }
                onLoaded: root.configureFeriaContent()
            }

            Text {
                visible: root.feriaOnly && !feriaContent.item
                x: root.contentInset
                y: 80
                width: parent.width - 2 * x
                text: qsTr("Feria settings aren’t available yet.")
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: 14
                wrapMode: Text.WordWrap
            }

            AccountSecurityPage {
                id: securityPage
                x: root.contentInset
                y: 64
                width: parent.width - 2 * root.contentInset
                height: parent.height - 96
                active: root.visible && root.activeSection === "security"
                visible: active
                controller: root.controller
            }

            AccountDevicesPage {
                id: devicesPage
                x: root.contentInset
                y: 64
                width: parent.width - 2 * root.contentInset
                height: parent.height - 96
                active: root.visible && root.activeSection === "devices"
                visible: active
                controller: root.controller
            }

            AccountRecoveryPage {
                id: recoveryPage
                x: root.contentInset
                y: 64
                width: parent.width - 2 * root.contentInset
                height: parent.height - 96
                active: root.visible && root.activeSection === "recovery"
                visible: active
                controller: root.controller
                presenter: root.recoveryPresenter
            }

            AccountDataPrivacyPage {
                id: privacyPage
                x: root.contentInset
                y: 64
                width: parent.width - 2 * root.contentInset
                height: parent.height - 96
                active: root.visible && root.activeSection === "privacy"
                visible: active

                showAccountControls: !root.devicePrivacyOnly
                rememberSearchHistory: root.privacyRememberSearchHistory
                keepActivityHistory: root.privacyKeepActivityHistory
                syncActivityHistory: root.privacySyncActivityHistory
                rememberSearchHistoryBusy: root.privacyRememberSearchHistoryBusy
                keepActivityHistoryBusy: root.privacyKeepActivityHistoryBusy
                syncActivityHistoryBusy: root.privacySyncActivityHistoryBusy
                clearSearchHistoryBusy: root.privacyClearSearchHistoryBusy
                clearActivityHistoryBusy: root.privacyClearActivityHistoryBusy
                dataExportBusy: root.privacyDataExportBusy
                accountDeletionFlowBusy: root.privacyAccountDeletionFlowBusy
                errorMessage: root.privacyErrorMessage
                statusMessage: root.privacyStatusMessage

                onRememberSearchHistoryChangeRequested: function(enabled) {
                    root.privacyRememberSearchHistoryChangeRequested(enabled)
                }
                onKeepActivityHistoryChangeRequested: function(enabled) {
                    root.privacyKeepActivityHistoryChangeRequested(enabled)
                }
                onSyncActivityHistoryChangeRequested: function(enabled) {
                    root.privacySyncActivityHistoryChangeRequested(enabled)
                }
                onClearSearchHistoryRequested:
                    root.privacyClearSearchHistoryRequested()
                onClearActivityHistoryRequested:
                    root.privacyClearActivityHistoryRequested()
                onDataExportRequested:
                    root.privacyDataExportRequested()
                onDataExportCancelRequested:
                    root.privacyDataExportCancelRequested()
                onAccountDeletionFlowRequested:
                    function(currentPassword) {
                        root.privacyAccountDeletionFlowRequested(currentPassword)
                    }
            }
        }
    }
}
