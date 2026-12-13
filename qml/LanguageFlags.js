.pragma library

var countries = {
    en: "GB", it: "IT", pt: "PT", es: "ES", zh: "CN", fr: "FR", de: "DE",
    ar: "SA", ja: "JP", ko: "KR", ru: "RU", nl: "NL", pl: "PL", tr: "TR", hi: "IN",
    eng: "GB", ita: "IT", por: "PT", spa: "ES", chi: "CN", zho: "CN", fra: "FR", fre: "FR",
    deu: "DE", ger: "DE", ara: "SA", jpn: "JP", kor: "KR", rus: "RU", nld: "NL", dut: "NL",
    pol: "PL", tur: "TR", hin: "IN"
}

// Book indexers may send a language name, an ISO code, or only a tagged title.
// Do not treat arbitrary words (or the application's locale) as release languages.
function bookLanguages(languages, language, title, fallback) {
    const names = {
        english: "en", japanese: "ja", french: "fr", spanish: "es", german: "de",
        italian: "it", portuguese: "pt", chinese: "zh", korean: "ko", russian: "ru",
        arabic: "ar", dutch: "nl", polish: "pl", turkish: "tr", hindi: "hi"
    }
    const explicit = []
    function add(value) {
        const code = String(value || "").trim()
        if (!code) return
        const key = code.toLowerCase()
        explicit.push(Object.prototype.hasOwnProperty.call(names, key) ? names[key] : code)
    }
    if (Array.isArray(languages)) languages.forEach(add)
    else add(languages)
    add(language)
    if (explicit.length) return explicit
    const tags = /[\[(]\s*([a-z]+)\s*[\])]/gi
    const tagged = []
    let match
    while ((match = tags.exec(String(title || "")))) {
        const key = match[1].toLowerCase()
        if (Object.prototype.hasOwnProperty.call(names, key)) tagged.push(names[key])
        else if ((key.length === 3 || /^[A-Z]{2}$/.test(match[1]))
                 && Object.prototype.hasOwnProperty.call(countries, key)) tagged.push(key)
    }
    return tagged.length ? tagged : fallback ? [fallback] : []
}

function countryForLanguage(code) {
    const value = String(code || "").trim()
    // Uppercase ISO countries are already normalized. Lowercase language
    // aliases still map to their display country (e.g. AR vs. ar).
    if (/^[A-Z]{2}$/.test(value)) return value
    const parts = value.split(/[-_]/)
    const region = parts.slice(1).find(part => /^[a-z]{2}$/i.test(part))
    const language = parts[0].toLowerCase()
    return region ? region.toUpperCase()
        : (Object.prototype.hasOwnProperty.call(countries, language) ? countries[language]
           : language.slice(0, 2).toUpperCase())
}
