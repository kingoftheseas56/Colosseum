pragma ComponentBehavior: Bound
import QtQuick
import QtWebEngine

// The prototype reserves its storage on completion and owns the engine it
// returns. Destroy this owner after all views, downloads and cache work drain.
WebEngineProfilePrototype {
    id: owner
    required property var deck
    required property string accountRoot
    required property bool privateMode
    storageName: privateMode ? "" : "feria"
    persistentStoragePath: privateMode ? "" : accountRoot + "/qtwebengine"
    cachePath: privateMode ? "" : accountRoot + "/qtwebengine-cache"
    persistentCookiesPolicy: privateMode ? WebEngineProfile.NoPersistentCookies : WebEngineProfile.ForcePersistentCookies

    property var engine: null
    // The engine settles pending requests of a given origin and type together.
    signal permissionAnswered(string origin, int type)
    // Temporary, shared by this browsing mode only. No audio rule is
    // persisted, and a newly created tab can be quiet before it loads.
    property string soundOwner: ""
    property var privateSites: ({})
    onPrivateSitesChanged: if (privateMode && engine) configureFilter()
    property bool filterActive: false
    property bool securePages: false
    property bool cookieFilterActive: false
    property string activeDictionary: ""
    property var initialLanguages: null
    property string initialDownloadPath: ""
    property string chosenDownloadPath: ""
    property double cacheTicket: 0
    readonly property bool clearingCache: cacheTicket > 0
    readonly property Connections events: Connections {
        target: owner.engine
        function onClearHttpCacheCompleted() {
            if (!owner.cacheTicket) return
            owner.deck.runtime.releaseWork(owner.cacheTicket)
            owner.cacheTicket = 0
            if (owner.deck.quiescing) Qt.callLater(owner.deck.advanceQuiescence)
        }
        function onPresentNotification(notification) { notification.close() }
    }

    function initialize() {
        const profile = instance()
        if (!profile || profile.offTheRecord !== privateMode) return false
        engine = profile
        deck.policy.registerRuntimeProfile(engine)
        if (!current()) return false
        configure()
        return true
    }
    function current() {
        return deck.ready && engine && deck.runtime.hasProfile(engine)
            && accountRoot === deck.policy.storageRoot
    }
    function configureFilter() {
        if (!current()) return
        const prefs = deck.accountStore.browserPreferences || {}
        const enabled = prefs.blockTrackers === true
        const secure = prefs.securePages === true
        const extra = (prefs.blockedHosts || "").split(" ").filter(host => host.length)
        const sites = privateMode ? privateSites : deck.accountStore.browserSites || {}
        if (deck.policy.configureRequestFilter(engine, enabled, extra, sites, secure,
                                               prefs.noImages === true, prefs.noScripts === true)) {
            filterActive = enabled
            securePages = secure
        } else deck.message("", "Could not apply the network settings for this profile.")
        const block = prefs.blockThirdPartyCookies === true
        if (deck.policy.setThirdPartyCookieBlocking(engine, block, sites))
            cookieFilterActive = block
        else deck.message("", "Could not apply the cookie settings for this profile.")
    }
    function configure() {
        if (!current()) return
        configureFilter()
        const prefs = deck.accountStore.browserPreferences || {}
        const language = prefs.spellLanguage || ""
        if (initialLanguages === null) initialLanguages = engine.httpAcceptLanguage
        const preferred = prefs.siteLanguages || initialLanguages
        if (engine.httpAcceptLanguage !== preferred) engine.httpAcceptLanguage = preferred
        if (language !== activeDictionary) {
            const available = language.length && deck.policy.spellDictionaries().includes(language)
            engine.spellCheckLanguages = available ? [language] : []
            engine.spellCheckEnabled = !!available
            activeDictionary = language
        }
        // Remember Qt's own default for a reset. An unchanged preference never
        // interferes with a host-selected destination, including isolated tests.
        if (!initialDownloadPath) initialDownloadPath = engine.downloadPath
        const folder = prefs.downloadFolder || ""
        if (folder !== chosenDownloadPath) {
            engine.downloadPath = folder || initialDownloadPath
            chosenDownloadPath = folder
        }
    }
}
