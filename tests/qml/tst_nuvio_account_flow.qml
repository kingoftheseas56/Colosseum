import QtQuick
import QtTest
import "../../qml" as Colosseum
import "../../qml/account" as Account

TestCase {
    id: testCase
    name: "NuvioAccountFlow"
    when: windowShown
    visible: true

    QtObject {
        id: accountFixture
        property bool available: true
        property bool connected: false
        property bool busy: false
        property bool needsReconnect: false
        property string phase: "idle"
        property string message: ""
        property string primaryProvider: ""
        property string selectedProfileName: ""
        property string connectedProfileName: ""
        property var profiles: [{index: 0, name: "<b>Family</b>", locked: true,
                                 current: connectedProfileName === "<b>Family</b>"},
                                {index: 3, name: "Main", locked: false,
                                 current: connectedProfileName === "Main"}]
        property var preview: [{category: "library", matched: 1, unresolved: 2, existing: 3, skipped: 4}]
        property string signedInEmail: ""
        property int previewedProfile: -1
        property bool previewAsPrimary: false
        property bool applyAsPrimary: false
        property int cancels: 0
        property string submittedPin: ""
        property int pinSubmissions: 0
        property int pinCancels: 0
        property string deviceUserCode: ""
        property int deviceStarts: 0
        property int deviceCancels: 0

        function signIn(email, password) {
            signedInEmail = email
            phase = "profiles"
        }

        function startDeviceSignIn() {
            deviceStarts++
            deviceUserCode = ""
            phase = "deviceCode"
            busy = true
        }

        function cancelDeviceSignIn() {
            deviceCancels++
            deviceUserCode = ""
            phase = "signIn"
            busy = false
        }

        function previewProfile(index, firstRun) {
            previewedProfile = index
            previewAsPrimary = firstRun
            selectedProfileName = profiles.find(profile => profile.index === index).name
            phase = index === 0 ? "pin" : "preview"
        }

        function unlockProfile(pin) {
            submittedPin = pin
            pinSubmissions++
            busy = true
        }

        function cancelPin() {
            pinCancels++
            busy = false
            phase = "profiles"
        }

        function apply(firstRun) {
            applyAsPrimary = firstRun
            busy = true
        }

        function cancel() {
            cancels++
            phase = "idle"
        }
    }

    QtObject {
        id: stremioFixture
        property string status: "synced"
        property bool linkedAccount: true
    }

    QtObject {
        id: stremioActionsFixture
        property string stremioImportPhase: "idle"
        property var stremioImportPreview: accountFixture.preview
        property int syncCalls: 0
        property int applyCalls: 0
        property bool appliedAsFirstRun: false
        property bool stremioImportBecomesPrimary: false

        function beginStremioFirstRun() { stremioImportPhase = "loading" }
        function syncStremioNow() { syncCalls++ }
        function previewStremioImport() { stremioImportPhase = "preview" }
        function cancelStremioImport() {
            stremioImportPhase = "idle"
            stremioImportBecomesPrimary = false
        }
        function applyStremioImport(firstRun) {
            applyCalls++
            appliedAsFirstRun = firstRun === true
            if (stremioImportBecomesPrimary)
                accountFixture.primaryProvider = "stremio"
            stremioImportBecomesPrimary = false
            stremioImportPhase = appliedAsFirstRun ? "applying" : "idle"
        }
        function makeStremioPrimary() {
            stremioImportBecomesPrimary = true
            stremioImportPhase = "preview"
        }
    }

    Colosseum.StremioSyncPanel {
        id: syncPanel
        width: 480
        height: 400
        shown: false
        nuvioAccount: accountFixture
        syncState: stremioFixture
        actions: stremioActionsFixture
    }

    Colosseum.TrackerSyncCenterPage {
        id: trackerPage
        width: 540
        height: 500
        nuvioAccount: accountFixture
        stremioState: stremioFixture
    }

    QtObject {
        id: onboardingController
        property string mode: "signedOut"
        property bool onboardingRequired: true
        property bool accountFeaturesAvailable: true
        property bool googleContinueAvailable: true
        property string googleAvailabilityState: "ready"
        property int availabilityChecks: 0
        function refreshGoogleAvailability() {
            ++availabilityChecks
            googleAvailabilityState = "checking"
        }
        property bool busy: false
        property int googleContinues: 0
        property int continued: 0
        property int prepareCalls: 0
        property string lastErrorMessage: ""
        signal accountCreatedForOnboarding()
        function continueWithGoogle() { googleContinues++ }

        function prepareTheatreFirstRun() {
            prepareCalls++
            accountFixture.available = true
            return true
        }

        function returnToSignIn() { mode = "signedOut" }

        function continueWithoutAccount() {
            continued++
            if (!onboardingRequired)
                mode = "localOnly"
        }
    }

    Account.AccountOnboarding {
        id: onboarding
        width: 1000
        height: 620
        controller: onboardingController
        nuvioAccount: accountFixture
        stremioActions: stremioActionsFixture
    }

    SignalSpy { id: trackerSyncSpy; target: trackerPage; signalName: "mainSyncRequested" }
    SignalSpy { id: providerSpy; target: onboarding; signalName: "theatreProviderRequested" }

    Colosseum.NuvioAccountFlow {
        id: flow
        width: 300
        height: 200
        account: accountFixture
        firstRun: true
    }

    SignalSpy { id: completedSpy; target: flow; signalName: "completed" }
    SignalSpy { id: canceledSpy; target: flow; signalName: "cancelRequested" }

    Shortcut {
        sequences: ["Escape", "Back"]
        enabled: accountFixture.phase === "deviceCode" || accountFixture.phase === "deviceCodeExpired"
        onActivated: accountFixture.cancels++
    }

    function init() {
        accountFixture.phase = "idle"
        accountFixture.available = true
        accountFixture.busy = false
        accountFixture.signedInEmail = ""
        accountFixture.previewedProfile = -1
        accountFixture.previewAsPrimary = false
        accountFixture.applyAsPrimary = false
        accountFixture.cancels = 0
        accountFixture.submittedPin = ""
        accountFixture.pinSubmissions = 0
        accountFixture.pinCancels = 0
        accountFixture.deviceUserCode = ""
        accountFixture.deviceStarts = 0
        accountFixture.deviceCancels = 0
        accountFixture.connected = false
        accountFixture.selectedProfileName = ""
        accountFixture.connectedProfileName = ""
        accountFixture.primaryProvider = ""
        stremioActionsFixture.stremioImportPhase = "idle"
        stremioActionsFixture.applyCalls = 0
        stremioActionsFixture.appliedAsFirstRun = false
        stremioActionsFixture.stremioImportBecomesPrimary = false
        onboardingController.continued = 0
        onboardingController.prepareCalls = 0
        onboardingController.mode = "signedOut"
        onboardingController.onboardingRequired = true
        onboardingController.accountFeaturesAvailable = true
        onboardingController.googleContinues = 0
        providerSpy.clear()
        onboarding.width = 1280
        onboarding.routeName = "signIn"
        stremioActionsFixture.syncCalls = 0
        syncPanel.shown = false
        trackerSyncSpy.clear()
        flow.visible = true
        flow.clearSecrets()
        completedSpy.clear()
        canceledSpy.clear()
    }

    function verifyAuthFace(textItem, family, weight) {
        verify(textItem)
        compare(textItem.fontInfo.family, family)
        compare(textItem.fontInfo.weight, weight)
        compare(textItem.font.letterSpacing, 0)
        verify(textItem.paintedWidth <= textItem.width + 1)
    }

    function test_first_run_unlocked_profile_requires_explicit_apply() {
        const email = findChild(flow, "nuvioEmail")
        const password = findChild(flow, "nuvioPassword")
        email.text = " reader@example.invalid "
        password.text = "fixture-password"
        findChild(flow, "nuvioSignIn").clicked()
        compare(accountFixture.signedInEmail, "reader@example.invalid")
        compare(password.text, "")
        compare(email.text, "")

        findChild(flow, "nuvioProfile_3").clicked()
        compare(accountFixture.previewedProfile, 3)
        compare(accountFixture.previewAsPrimary, true)
        const description = findChild(flow, "nuvioFlowDescription")
        verify(description && description.visible)
        compare(description.text, "Review import from Main")
        compare(completedSpy.count, 0)
        findChild(flow, "nuvioApplyImport").clicked()
        compare(accountFixture.applyAsPrimary, true)
        accountFixture.connected = true
        accountFixture.connectedProfileName = "Main"
        accountFixture.primaryProvider = "nuvio"
        accountFixture.phase = "done"
        compare(completedSpy.count, 0)
        accountFixture.busy = false
        compare(completedSpy.count, 1)
        compare(description.text, "Connected to Main · Primary sync service")
    }

    function test_locked_profile_requires_explicit_valid_pin_submission() {
        accountFixture.connected = true
        accountFixture.connectedProfileName = "Main"
        accountFixture.phase = "profiles"
        const lockedProfile = findChild(flow, "nuvioProfile_0")
        const currentProfile = findChild(flow, "nuvioProfile_3")
        compare(lockedProfile.text, "<b>Family</b> · Locked")
        compare(lockedProfile.contentItem.textFormat, Text.PlainText)
        compare(currentProfile.text, "Main · Current profile")
        verify(lockedProfile.enabled)
        lockedProfile.clicked()
        compare(accountFixture.previewedProfile, 0)
        verify(accountFixture.previewAsPrimary)
        compare(accountFixture.phase, "pin")
        const description = findChild(flow, "nuvioFlowDescription")
        verify(description && description.visible)
        compare(description.text, "Enter the four-digit PIN for <b>Family</b>.")
        compare(description.textFormat, Text.PlainText)

        const pin = findChild(flow, "nuvioPin")
        const unlock = findChild(flow, "nuvioUnlockProfile")
        verify(pin.visible)
        tryCompare(pin, "activeFocus", true)
        compare(pin.echoMode, TextInput.Password)
        verify((pin.inputMethodHints & Qt.ImhSensitiveData) !== 0)
        pin.text = "１２３４"
        verify(!unlock.enabled)
        unlock.clicked()
        compare(accountFixture.pinSubmissions, 0)

        pin.text = "0123"
        verify(unlock.enabled)
        compare(accountFixture.pinSubmissions, 0)
        keyClick(Qt.Key_Return)
        compare(accountFixture.pinSubmissions, 1)
        compare(accountFixture.submittedPin, "0123")
        compare(pin.text, "")
        pin.text = "4321"
        verify(!unlock.enabled)
        unlock.clicked()
        compare(accountFixture.pinSubmissions, 1)
        compare(completedSpy.count, 0)

        accountFixture.phase = "preview"
        accountFixture.busy = false
        compare(description.text, "Review import from <b>Family</b>")
        verify(findChild(flow, "nuvioApplyImport").visible)
        verify(!pin.visible)
        compare(pin.text, "")
        compare(completedSpy.count, 0)
    }

    function test_pin_back_cancels_pending_check_and_hiding_clears_input() {
        accountFixture.phase = "profiles"
        findChild(flow, "nuvioProfile_0").clicked()
        const pin = findChild(flow, "nuvioPin")
        pin.text = "0123"
        findChild(flow, "nuvioUnlockProfile").clicked()
        verify(accountFixture.busy)

        const back = findChild(flow, "nuvioPinBack")
        verify(back.enabled)
        back.clicked()
        compare(accountFixture.pinCancels, 1)
        compare(accountFixture.phase, "profiles")
        compare(canceledSpy.count, 0)
        compare(pin.text, "")

        findChild(flow, "nuvioProfile_0").clicked()
        pin.text = "0123"
        flow.visible = false
        compare(pin.text, "")
        flow.visible = true
        findChild(flow, "nuvioCancelImport").clicked()
        compare(accountFixture.cancels, 1)
        compare(canceledSpy.count, 1)
    }

    function test_device_sign_in_displays_code_and_continues_to_existing_import() {
        const email = findChild(flow, "nuvioEmail")
        const password = findChild(flow, "nuvioPassword")
        const start = findChild(flow, "nuvioStartDeviceSignIn")
        verify(email.visible && start && start.visible && start.enabled)
        email.text = "reader@example.invalid"
        password.text = "fixture-password"
        start.clicked()
        compare(accountFixture.deviceStarts, 1)
        compare(accountFixture.signedInEmail, "")
        verify(!email.visible)
        compare(email.text, "")
        compare(password.text, "")

        const code = findChild(flow, "nuvioDeviceUserCode")
        const link = findChild(flow, "nuvioDeviceLink")
        verify(!code.visible && !link.visible)
        accountFixture.deviceUserCode = "AB12CD"
        accountFixture.busy = false
        verify(code.visible && link.visible)
        compare(code.text, "AB12CD")
        compare(link.text, "nuvio.tv/link")
        tryVerify(() => code.width > 0 && link.width > 0)
        verify(code.width <= flow.availableWidth)
        verify(link.width <= flow.availableWidth)

        accountFixture.phase = "profiles"
        verify(!code.visible && !link.visible)
        findChild(flow, "nuvioProfile_3").clicked()
        compare(accountFixture.previewedProfile, 3)
        verify(accountFixture.previewAsPrimary)
        compare(completedSpy.count, 0)
        findChild(flow, "nuvioApplyImport").clicked()
        verify(accountFixture.applyAsPrimary)
        accountFixture.phase = "done"
        accountFixture.busy = false
        compare(completedSpy.count, 1)
    }

    function test_device_sign_in_retries_expired_code_and_returns_to_email() {
        findChild(flow, "nuvioStartDeviceSignIn").clicked()
        accountFixture.deviceUserCode = "AB12CD"
        accountFixture.busy = false
        accountFixture.phase = "deviceCodeExpired"
        verify(!findChild(flow, "nuvioDeviceUserCode").visible)
        verify(!findChild(flow, "nuvioDeviceLink").visible)

        const retry = findChild(flow, "nuvioRetryDeviceCode")
        verify(retry.visible && retry.enabled)
        retry.clicked()
        compare(accountFixture.deviceStarts, 2)
        compare(accountFixture.phase, "deviceCode")
        verify(!retry.visible)

        const back = findChild(flow, "nuvioDeviceSignInBack")
        verify(back.enabled)
        tryCompare(back, "activeFocus", true)
        keyClick(Qt.Key_Escape)
        compare(accountFixture.deviceCancels, 1)
        verify(findChild(flow, "nuvioEmail").visible)
        compare(accountFixture.cancels, 0)
        compare(canceledSpy.count, 0)

        findChild(flow, "nuvioStartDeviceSignIn").clicked()
        back.clicked()
        compare(accountFixture.deviceCancels, 2)
        compare(accountFixture.phase, "signIn")
        verify(findChild(flow, "nuvioEmail").visible)
        compare(canceledSpy.count, 0)

        findChild(flow, "nuvioStartDeviceSignIn").clicked()
        tryCompare(back, "activeFocus", true)
        keyClick(Qt.Key_Back)
        compare(accountFixture.deviceCancels, 3)
        compare(accountFixture.phase, "signIn")
        compare(canceledSpy.count, 0)
    }

    function test_cancel_clears_credentials_and_signals_route() {
        const email = findChild(flow, "nuvioEmail")
        const password = findChild(flow, "nuvioPassword")
        email.text = "reader@example.invalid"
        password.text = "fixture-password"
        findChild(flow, "nuvioCancelImport").clicked()
        compare(accountFixture.cancels, 1)
        compare(canceledSpy.count, 1)
        compare(email.text, "")
        compare(password.text, "")
    }

    function test_inactive_stremio_requires_import_confirmation() {
        accountFixture.primaryProvider = "nuvio"
        syncPanel.shown = true
        const stremioAction = findChild(syncPanel, "stremioSyncPrimaryAction")
        compare(stremioAction.visible, true)
        compare(stremioAction.label, "Preview import")
        stremioAction.triggered()
        compare(stremioActionsFixture.stremioImportPhase, "preview")
        compare(stremioActionsFixture.syncCalls, 0)
        compare(stremioActionsFixture.applyCalls, 0)
        compare(stremioAction.visible, false)
        findChild(syncPanel, "stremioCancelImport").triggered()
        compare(stremioActionsFixture.stremioImportPhase, "idle")
        stremioAction.triggered()
        findChild(syncPanel, "stremioApplyImport").triggered()
        compare(stremioActionsFixture.applyCalls, 1)
        findChild(syncPanel, "stremioMakePrimary").triggered()
        const apply = findChild(syncPanel, "stremioApplyImport")
        compare(apply.label, "Import and use Stremio as primary")
        compare(accountFixture.primaryProvider, "nuvio")
        apply.triggered()
        compare(stremioAction.label, "Sync now")
    }

    function test_tracker_shows_primary_service_and_opens_shared_settings() {
        accountFixture.connected = true
        accountFixture.primaryProvider = "nuvio"
        compare(trackerPage.nuvioStatusLabel(), "Primary sync service")
        compare(trackerPage.stremioStatusLabel(), "Connected")
        findChild(trackerPage, "trackerNuvioSettingsButton").clicked()
        compare(trackerSyncSpy.count, 1)
    }

    function test_onboarding_starts_on_sign_in_with_independent_google_action() {
        compare(onboarding.routeName, "signIn")
        compare(findChild(onboarding, "accountSignInUsername").text, "")
        compare(findChild(onboarding, "accountTheatreChooseStremio"), null)

        const signInPage = findChild(onboarding, "accountSignIn")
        const signInActionFont = findChild(signInPage, "accountCredentialActionFont")
        const signInWordmarkFont = findChild(signInPage, "accountCredentialWordmarkFont")
        tryCompare(signInActionFont, "status", FontLoader.Ready)
        tryCompare(signInWordmarkFont, "status", FontLoader.Ready)
        compare(signInActionFont.name, "Alegreya Sans")
        compare(signInWordmarkFont.name, "Alegreya")
        verifyAuthFace(findChild(signInPage, "accountCredentialWordmark"),
                       signInWordmarkFont.name, Font.DemiBold)
        verifyAuthFace(findChild(signInPage, "accountSignInCreate").contentItem,
                       signInActionFont.name, Font.Medium)
        verifyAuthFace(findChild(signInPage, "accountSignInSubmit").contentItem,
                       signInActionFont.name, Font.Medium)
        compare(findChild(signInPage, "accountSignInUsername").font.family,
                signInPage.credentialUiFont)
        compare(findChild(signInPage, "accountSignInUsernameLabel").font.family,
                signInPage.credentialUiFont)
        compare(findChild(signInPage, "accountSignInForgot").contentItem.fontInfo.family,
                signInPage.credentialUiFont)

        const signInGoogle = findChild(onboarding, "accountSignInGoogle")
        verify(signInGoogle && signInGoogle.visible)
        compare(signInGoogle.title, "Sign in with Google")
        verify(signInGoogle.enabled)
        verifyAuthFace(findChild(signInPage, "accountSignInGoogleTitle"),
                       signInActionFont.name, Font.Medium)
        verifyAuthFace(findChild(signInPage, "accountSignInContinueLocal").contentItem,
                       signInActionFont.name, Font.Medium)
        verify(findChild(onboarding, "accountSignInForgot").visible)
        verify(findChild(onboarding, "accountSignInContinueLocal").visible)
        compare(findChild(onboarding, "accountProviderOptions"), null)
        compare(findChild(onboarding, "accountSignInMicrosoft"), null)

        onboardingController.googleContinueAvailable = false
        onboardingController.googleAvailabilityState = "retry"
        verify(signInGoogle.visible)
        verify(signInGoogle.detail.length > 0)
        tryCompare(onboardingController, "availabilityChecks", 1, 5000)
        verify(signInGoogle.visible)
        verify(!signInGoogle.enabled)
        compare(onboardingController.googleContinues, 0)
        onboardingController.googleAvailabilityState = "retry"
        signInGoogle.chosen()
        compare(onboardingController.availabilityChecks, 2)
        compare(onboardingController.googleContinues, 0)
        onboardingController.googleAvailabilityState = "disabled"
        verify(signInGoogle.visible)
        verify(!signInGoogle.enabled)
        onboardingController.googleAvailabilityState = "ready"
        onboardingController.googleContinueAvailable = true
        verify(signInGoogle.visible)
        signInGoogle.chosen()
        compare(onboardingController.googleContinues, 1)

        onboarding.width = 360
        wait(50)
        verifyAuthFace(findChild(signInPage, "accountCredentialWordmark"),
                       signInWordmarkFont.name, Font.DemiBold)
        verifyAuthFace(findChild(signInPage, "accountSignInCreate").contentItem,
                       signInActionFont.name, Font.Medium)
        verifyAuthFace(findChild(signInPage, "accountSignInSubmit").contentItem,
                       signInActionFont.name, Font.Medium)
        verifyAuthFace(findChild(signInPage, "accountSignInGoogleTitle"),
                       signInActionFont.name, Font.Medium)
        verifyAuthFace(findChild(signInPage, "accountSignInContinueLocal").contentItem,
                       signInActionFont.name, Font.Medium)

        findChild(onboarding, "accountSignInCreate").clicked()
        compare(onboarding.routeName, "create")
        onboarding.width = 1280
        wait(50)
        compare(findChild(onboarding, "accountCreateSubmit").text, "Sign up")
        const createPage = findChild(onboarding, "accountCreate")
        const createActionFont = findChild(createPage, "accountCredentialActionFont")
        const createWordmarkFont = findChild(createPage, "accountCredentialWordmarkFont")
        tryCompare(createActionFont, "status", FontLoader.Ready)
        tryCompare(createWordmarkFont, "status", FontLoader.Ready)
        compare(createActionFont.name, "Alegreya Sans")
        compare(createWordmarkFont.name, "Alegreya")
        verifyAuthFace(findChild(createPage, "accountCredentialWordmark"),
                       createWordmarkFont.name, Font.DemiBold)
        verifyAuthFace(findChild(createPage, "accountCreateSignIn").contentItem,
                       createActionFont.name, Font.Medium)
        verifyAuthFace(findChild(createPage, "accountCreateSubmit").contentItem,
                       createActionFont.name, Font.Medium)
        const createGoogle = findChild(onboarding, "accountCreateGoogle")
        verify(createGoogle && createGoogle.visible)
        compare(createGoogle.title, "Sign up with Google")
        verifyAuthFace(findChild(createPage, "accountCreateGoogleTitle"),
                       createActionFont.name, Font.Medium)
        verify(findChild(onboarding, "accountCreateContinueLocal").visible)
        verifyAuthFace(findChild(createPage, "accountCreateContinueLocal").contentItem,
                       createActionFont.name, Font.Medium)
        compare(findChild(onboarding, "accountCreateMicrosoft"), null)

        onboarding.width = 360
        wait(50)
        compare(createPage.width, 360)
        verifyAuthFace(findChild(createPage, "accountCredentialWordmark"),
                       createWordmarkFont.name, Font.DemiBold)
        verifyAuthFace(findChild(createPage, "accountCreateSignIn").contentItem,
                       createActionFont.name, Font.Medium)
        verifyAuthFace(findChild(createPage, "accountCreateSubmit").contentItem,
                       createActionFont.name, Font.Medium)
        verifyAuthFace(findChild(createPage, "accountCreateGoogleTitle"),
                       createActionFont.name, Font.Medium)
        verifyAuthFace(findChild(createPage, "accountCreateContinueLocal").contentItem,
                       createActionFont.name, Font.Medium)

        onboardingController.googleContinueAvailable = false
        onboardingController.googleAvailabilityState = "retry"
        verify(createGoogle.visible)
        tryCompare(onboardingController, "availabilityChecks", 3, 5000)
        compare(onboardingController.googleContinues, 1)
        onboardingController.googleAvailabilityState = "ready"
        onboardingController.googleContinueAvailable = true
        createGoogle.chosen()
        compare(onboardingController.googleContinues, 2)
        findChild(onboarding, "accountCreateSignIn").clicked()
        compare(onboarding.routeName, "signIn")
    }

    function test_first_account_offers_theatre_and_skips_into_colosseum() {
        onboardingController.mode = "signedIn"
        compare(onboarding.postSignupTheatrePending, false)
        onboardingController.accountCreatedForOnboarding()
        compare(onboarding.routeName, "postSignupTheatre")
        const theatrePage = findChild(onboarding, "accountTheatreSync")
        const theatreActionFont = findChild(theatrePage, "accountCredentialActionFont")
        tryCompare(theatreActionFont, "status", FontLoader.Ready)
        verifyAuthFace(findChild(theatrePage, "accountTheatreChooseStremioTitle"),
                       theatreActionFont.name, Font.Medium)
        verifyAuthFace(findChild(theatrePage, "accountTheatreChooseNuvioTitle"),
                       theatreActionFont.name, Font.Medium)
        verifyAuthFace(findChild(theatrePage, "accountTheatreSkip").contentItem,
                       theatreActionFont.name, Font.Medium)
        verify(findChild(onboarding, "accountTheatreChooseStremio").visible)
        verify(findChild(onboarding, "accountTheatreChooseNuvio").visible)
        findChild(onboarding, "accountTheatreSkip").clicked()
        compare(onboarding.postSignupTheatrePending, false)
        compare(onboardingController.mode, "signedIn")
        compare(providerSpy.count, 0)
    }

    function test_first_account_opens_regular_theatre_connection() {
        onboardingController.mode = "signedIn"
        onboardingController.accountCreatedForOnboarding()
        findChild(onboarding, "accountTheatreChooseNuvio").chosen()
        compare(onboarding.postSignupTheatrePending, false)
        compare(onboardingController.mode, "signedIn")
        compare(providerSpy.count, 1)
        compare(providerSpy.signalArguments[0][0], "nuvio")
    }

    function test_onboarding_hides_theatre_sync_for_local_only_edition() {
        onboardingController.accountFeaturesAvailable = false
        compare(findChild(onboarding, "accountTheatreChooseStremio"), null)
    }
}
