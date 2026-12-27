// Qt 6.11.1 can report LoadFailedStatus with no error for a history
// restoration. Only a trusted persisted pageshow in this document's
// isolated application world can confirm one. Consume each return once.
.pragma library

function watch(form, response) {
    const details = JSON.stringify({form: !!form, response: response || {}})
    return `(() => {
        if (typeof globalThis.__feriaPageReturn === "function") return true;
        let restored = false;
        addEventListener("pagehide", event => {
            if (event.isTrusted) restored = false;
        });
        addEventListener("pageshow", event => {
            if (event.isTrusted) restored = event.persisted;
        });
        Object.defineProperty(globalThis, "__feriaPageReturn", {
            value: () => {
                if (!restored) return null;
                restored = false;
                return {url: location.href, ...${details}};
            }
        });
        return true;
    })()`
}

var consume = 'typeof globalThis.__feriaPageReturn === "function" ? globalThis.__feriaPageReturn() : null'
