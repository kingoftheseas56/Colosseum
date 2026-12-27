import QtQuick
import QtCore

// One owner for every retained view, including windows without the main
// toolbar. Only the original regular map belongs to QSettings.
QtObject {
    id: state
    readonly property Settings preferences: Settings {
        category: "FeriaBrowser"
        property string appsJson: "{}"
    }
    readonly property var regular: {
        try {
            const data = JSON.parse(preferences.appsJson)
            if (data && typeof data === "object" && !Array.isArray(data)) return data
        } catch (ignored) {}
        return ({})
    }
    property var temporary: ({})

    function options(provider, privateMode) {
        return (privateMode ? temporary : regular)[provider] || ({})
    }
    function setOption(provider, privateMode, key, value) {
        if (!provider || provider === "browser") return
        const next = Object.assign({}, privateMode ? temporary : regular)
        const option = Object.assign({}, next[provider] || {})
        option[key] = value
        next[provider] = option
        if (privateMode) temporary = next
        else preferences.appsJson = JSON.stringify(next)
    }
}
