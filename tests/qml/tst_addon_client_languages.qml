import QtTest
import "../../qml/AddonClient.js" as AddonClient
import "../../qml/LanguageFlags.js" as LanguageFlags

TestCase {
    name: "AddonClientLanguages"

    function torrentio(title, filename) {
        return AddonClient.parseStream({
            name: "Torrentio\n1080p",
            infoHash: "a".repeat(40),
            title,
            behaviorHints: { filename }
        }, "Torrentio", 0)
    }

    function test_feibanyamaPack() {
        const release = "[Feibanyama] One Piece EP1156-1170 & Heroines [IQIYI WebRip 2160p HEVC AAC Multi-Subs]"
        const file = "[Feibanyama] One Piece EP1168 [IQIYI WebRip 2160p HEVC AAC Multi-Subs].mkv"
        const row = torrentio(release + "\n" + file + "\n👤 9 💾 1.11 GB ⚙️ NyaaSi\n"
                            + "Multi Subs / 🇬🇧 / 🇮🇹 / 🇵🇹 / 🇪🇸 / 🇨🇳 / 🇫🇷 / 🇩🇪 / 🇸🇦", file)
        compare(row.languages, ["GB", "IT", "PT", "ES", "CN", "FR", "DE", "SA"])
        compare(row.multiSubs, true)
        compare(row.multiAudio, false)
        compare(row.release, release)
        compare(row.filename, file)
    }

    function test_filmEnglish() {
        const release = "You.Can.See.Everything.2026.1080p.WEBRip.10Bit.DDP5.1.x265-NeoNoir"
        const row = torrentio(release + "\n👤 9711 💾 2.16 GB ⚙️ 1337x\nEnglish")
        compare(row.languages, ["GB"])
        compare(row.multiSubs, false)
        compare(row.multiAudio, false)
        compare(row.release, release)
        compare(row.filename, "")
        compare(row.seeders, 9711)
        compare(row.size, "2.16 GB")
    }

    function test_lateTrackLabelsAndOrderedDeduplication() {
        const release = "One.Piece.EP1168.2160p"
        const row = torrentio(release + "\r\nMulti Audio / Italian / 🇬🇧🇸🇦 / English\r\nMulti-Subs / 🇮🇹 / 🇫🇷 / 🇸🇦")
        compare(row.multiSubs, true)
        compare(row.multiAudio, true)
        compare(row.languages, ["IT", "GB", "SA", "FR"])
        compare(row.release, release)
        compare(row.sourceName, "Torrentio\n1080p")
    }

    function test_noLanguages() {
        const release = "The.English.Patient.1996.1080p.BluRay"
        const row = torrentio(release + "\n👤 7 💾 1.23 GB ⚙️ 1337x")
        compare(row.languages, [])
        compare(row.multiSubs, false)
        compare(row.multiAudio, false)
        compare(row.release, release)
        // A standalone name is still a release when it occupies line one.
        compare(torrentio("English\n👤 7 💾 1.23 GB ⚙️ 1337x").languages, [])
    }

    function test_countryCodesAndLanguageAliases() {
        for (const [code, country] of [["GB", "GB"], ["IT", "IT"], ["SA", "SA"], ["AR", "AR"],
                                       ["en", "GB"], ["it", "IT"], ["ar", "SA"], ["pt-BR", "BR"]]) {
            compare(LanguageFlags.countryForLanguage(code), country, code)
        }
    }
}
