.pragma library

// Typed paths keep literal #, % and ? characters. The native owner also
// validates the decoded URL, location and allowed file type before use.
function fromInput(value) {
    const text = String(value || "").trim().replace(/^"([^"]+)"$/, "$1").replace(/\\/g, "/")
    if (/^file:\/\/\/[^/]/i.test(text)) return text
    if (!/^[A-Za-z]:\//.test(text) && !/^\/[^/]/.test(text)) return ""
    const path = text.split("/").map(encodeURIComponent).join("/").replace(/^([a-z])%3A\//i, "$1:/")
    return (text.startsWith("/") ? "file://" : "file:///") + path
}
