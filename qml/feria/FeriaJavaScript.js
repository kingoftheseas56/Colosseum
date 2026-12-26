.pragma library

// Qt may finish generating a PDF after a navigation or teardown. Dropping
// the owner detaches this callback from the retired QML context.
function printResult(token) {
    return function(bytes) {
        var owner = token.owner
        token.owner = null
        if (owner) owner.receivePreview(token, bytes)
    }
}

// Engine callbacks outlive document epochs. Keep their entry point outside a
// disposable QML context and sever all view/application references on terminal.
// `work` is the native ticket FeriaBrowserRuntime admitted for this script: it
// decides whether the result may still act. This object only keeps the QML
// callback reachable and severable.
function ticket(owner, id, work, callback) {
    return {owner:owner, id:id, work:work, callback:callback, valid:true}
}
function invalidate(ticket) {
    ticket.valid = false
    ticket.owner = null
    ticket.callback = null
}
function resultCallback(ticket) {
    return function(result) {
        // This must precede every access to a view or its QML callback.
        if (!ticket.valid) return
        var owner = ticket.owner, callback = ticket.callback
        invalidate(ticket)
        owner.finishJavaScript(ticket, result, callback)
    }
}
