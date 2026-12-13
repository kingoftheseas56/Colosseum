.pragma library

var countries = {
    en: "GB", it: "IT", pt: "PT", es: "ES", zh: "CN", fr: "FR", de: "DE",
    ar: "SA", ja: "JP", ko: "KR", ru: "RU", nl: "NL", pl: "PL", tr: "TR", hi: "IN",
    eng: "GB", ita: "IT", por: "PT", spa: "ES", chi: "CN", zho: "CN", fra: "FR", fre: "FR",
    deu: "DE", ger: "DE", ara: "SA", jpn: "JP", kor: "KR", rus: "RU", nld: "NL", dut: "NL",
    pol: "PL", tur: "TR", hin: "IN"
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
