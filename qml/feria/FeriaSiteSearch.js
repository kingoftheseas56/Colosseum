.pragma library

// Only inspect the top-level field under an explicit context request. Never
// serialize the form, read any value or submit a request.
function probe(x, y) {
    if (!Number.isFinite(x) || !Number.isFinite(y)) return "null"
    return `((x, y) => {
        const field = document.elementFromPoint(x, y);
        if (!(field instanceof HTMLInputElement) || field.readOnly
             || field.matches(':disabled') || !field.form) return null;
        const form = field.form, name = field.getAttribute('name') || '';
        // Controls named 'action' or 'getAttribute' can mask form properties.
        const attr = key => Element.prototype.getAttribute.call(form, key) || '';
        if (!/^[a-z][a-z0-9_.-]{0,47}$/i.test(name)
            || /pass|token|secret|session|auth|csrf|login|email/i.test(name)
            || !/^(?:get)?$/i.test(attr('method'))
            || !/^(?:on|off)?$/i.test(field.getAttribute('autocomplete') || '')) return null;
        if (field.type !== 'search' && !(field.type === 'text' && (
            field.getAttribute('role') === 'searchbox' || attr('role') === 'search'
            || /^(?:q|s|search|search_query|query|keywords?|term)$/i.test(name)))) return null;
        for (const other of document.querySelectorAll('input[type=password i]'))
            if (other.form === form) return null;
        try {
            const url = new URL(attr('action') || location.href, document.baseURI);
            if (url.protocol !== 'https:' || url.username || url.password
                || url.hostname !== location.hostname || url.host.length > 60
                || (location.protocol === 'https:' ? url.origin !== location.origin
                    : location.protocol !== 'http:' || url.port)) return null;
            const pattern = url.origin + url.pathname + '?' + name + '=%s';
            if (pattern.length > 2048 || url.pathname.includes('%s')) return null;
            return {host: url.host, pattern, source: location.origin};
        } catch (_) { return null; }
    })(${x}, ${y})`
}
