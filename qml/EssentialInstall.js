// Share the window's modal while keeping each action and its continuation at the call site.
function request(owner, window, id, resume) {
    return !!(window && window.requestEssentialInstall && window.requestEssentialInstall(id, owner, resume))
}

function torrentioTitle(id) {
    return /^(tt\d+|kitsu:\d+)(?::|$)/.test(id || "")
}
