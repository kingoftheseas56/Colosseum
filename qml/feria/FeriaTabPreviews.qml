pragma ComponentBehavior: Bound
import QtQuick
import QtWebEngine

// A small in-memory cache. Never load a hidden tab to get a picture, and
// never keep the native capture ticket after pixels have arrived.
QtObject {
    id: store
    objectName: "feriaTabPreviews"
    required property var deck
    required property bool presented
    property var windowHost: null
    readonly property bool enabled: !!(presented && deck && deck.ready && (windowHost ? windowHost.visible : deck.displayed)
        && deck.accountStore?.browserPreferences?.tabImages === true)
    readonly property var page: enabled ? (windowHost ? windowHost.page : deck.activeBrowser) : null
    readonly property bool eligible: !!(page && page.thumbnailAllowed && page.visible
        && !page.activitySuspended && !page.secondaryPane && !page.pageTools.suspended)
    property int serial: 0
    property int attempts: 0
    property var frames: []
    readonly property int count: frames.length
    onEnabledChanged: if (!enabled) clear()
    onPageChanged: schedule()
    onEligibleChanged: schedule()
    function preview(view) {
        if (!enabled || !view) return ""
        const frame = frames.find(item => item.valid && item.view === view)
        return frame?.job ? String(frame.job.preview) : ""
    }
    function clear() {
        const previous = frames
        frames = []
        for (const frame of previous) frame.release()
    }
    function forget(frame) {
        if (!frames.includes(frame)) return
        frames = frames.filter(item => item !== frame)
        frame.release()
    }
    function schedule() {
        ++serial
        attempts = 0
        if (!delay) return
        if (eligible) delay.restart()
        else delay.stop()
    }
    function request() {
        if (!eligible) return
        // A one-off page check can share the initial timer tick with media
        // sampling. Yield to it without starting another polling loop.
        if (page.pendingJavaScript) {
            if (++attempts <= 2) delay.restart()
            return
        }
        const target = page
        const token = serial
        // No field values cross the process boundary. Omit password forms,
        // payment and upload controls, active editors and embedded frames.
        target.evaluateJavaScript(`(() => {
            if (document.visibilityState !== 'visible'
                    || document.querySelector('iframe,frame,object,embed,input[type=password],input[type=file],'
                        + '[autocomplete*="cc-" i],[autocomplete*="one-time-code" i],[contenteditable]:not([contenteditable=false])'))
                return false
            return !document.activeElement?.matches('input,textarea,[role=textbox]') && !document.activeElement?.isContentEditable
        })()`, safe => {
            if (!store || token !== store.serial || !store.eligible || store.page !== target) return
            for (const previous of store.frames) if (previous.view === target) store.forget(previous)
            if (safe !== true) return
            const job = store.deck.policy.capturePage(target, true)
            if (!job) return
            if (job.failed) { job.discard(); return }
            const frame = frameFactory.createObject(store, {view: target, job: job,
                generation: target.navigationGeneration, address: String(target.url)})
            if (!frame) { job.discard(); return }
            if (!frame.valid) { frame.release(); return }
            if (store.frames.length >= 12) store.forget(store.frames[0])
            store.frames = store.frames.concat([frame])
        }, WebEngineScript.ApplicationWorld)
    }
    property Connections observe: Connections {
        target: store.page
        function onScrollPositionChanged() { store.schedule() }
        function onUrlChanged() { store.schedule() }
    }
    property Timer delay: Timer {
        interval: 1000
        onTriggered: store.request()
    }
    property Component frameFactory: Component {
        QtObject {
            id: frame
            required property var view
            required property var job
            required property int generation
            required property string address
            readonly property bool valid: !!(view && job && view.thumbnailAllowed
                && view.navigationGeneration === generation && String(view.url) === address)
            onValidChanged: if (!valid) Qt.callLater(store.forget, frame)
            property Timer deadline: Timer {
                interval: 5000
                running: !!frame.job && !String(frame.job.preview)
                onTriggered: store.forget(frame)
            }
            function release() {
                if (job) job.discard()
                job = null
                destroy()
            }
        }
    }
    Component.onDestruction: clear()
}
