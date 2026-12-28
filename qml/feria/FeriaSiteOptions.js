// Shared labels for the site panel, browser defaults and saved exceptions.
// Values live only in the existing account and private profile stores.
.pragma library

var partialCookieWarning = "Some earlier cookies may be missing. Counts and removal cover only the cookies shown."

var switches = [
    {key:"dark", label:"Use dark colors", on:"Dark colors", off:"Default colors"},
    {key:"pauseAutoplay", label:"Require a gesture for media playback", on:"Autoplay off", off:"Autoplay allowed"},
    {key:"blockPopups", label:"Block windows opened by scripts", on:"Script windows blocked", off:"Script windows enabled"},
    {key:"noImages", label:"Stop loading images", on:"Images off", off:"Images allowed"},
    {key:"noAnimation", label:"Stop animated images", on:"Still images", off:"Animated images allowed", preference:"stillImages"},
    {key:"noScripts", label:"Disable JavaScript", on:"JavaScript off", off:"JavaScript allowed"},
    {key:"hideLocalIPs", label:"Limit WebRTC to public interfaces", on:"Public WebRTC interfaces", off:"Local WebRTC interfaces allowed"},
    {key:"noCanvasRead", label:"Block sites from reading canvas pixels", on:"Canvas reading off", off:"Canvas reading allowed"},
    {key:"noPdf", label:"Download PDFs instead of viewing them", on:"Download PDFs", off:"View PDFs"},
    {key:"blockThirdPartyCookies", label:"Block third-party cookies and cross-site storage",
        on:"Third-party cookies blocked", off:"Third-party cookies allowed", privacy:true},
    {key:"allowMultipleDownloads", label:"Allow multiple automatic downloads", on:"Multiple downloads allowed", siteOnly:true},
    {key:"keepAwake", label:"Keep this site active in the background", on:"Always active", siteOnly:true}
]

var defaults = switches.filter(rule => !rule.siteOnly && !rule.privacy && rule.preference !== "stillImages")
var byKey = switches.reduce((table, rule) => { table[rule.key] = rule; return table }, {})

function defaultValue(key, prefs) {
    const rule = byKey[key]
    return !!rule && !rule.siteOnly && !!prefs && prefs[rule.preference || key] === true
}

function describe(key, value) {
    if (key === "zoom") return "Zoom " + Math.round(value * 100) + "%"
    if (key === "muteSite") return value ? "Sound muted" : "Sound allowed"
    if (key === "allowTrackers") return value ? "Resource blocking off" : ""
    if (key === "allowedHostRules") return "Imported rules allowed here · " + value.split(" ").length
    const rule = byKey[key]
    return rule ? (value ? rule.on : rule.off || "") : ""
}
