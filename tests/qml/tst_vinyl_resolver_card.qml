import QtQuick
import QtTest
import "../../qml"
import "../../qml/ExtensionsStoreApi.js" as StoreApi

Item {
    id: surface
    width: 900
    height: 500

    ExtensionsSeeAllPage {
        id: essentials
        anchors.fill: parent
        row: { return { title: "Essentials", items: [StoreApi.vinylResolver("https://resolver.invalid/manifest.json"),
                                                    StoreApi.turntable()] } }
        installedFn: addon => addon.required === true
    }

    SourceExtensionPrompt {
        id: prompt
        width: 330
        message: "Install yt-dlp to play music"
        actionLabel: "Open yt-dlp in Extensions"
        namePrefix: "vinylResolver"
        onOpenExtensionsRequested: essentials.row = { title: "Essentials", items: [essentials.row.items[0]] }
    }

    Component {
        id: installedCard
        ExtensionsInstalledCard {
            width: 290
            entry: { return { id: "colosseum.vinyl.ytdlp", enabled: true, manifest: { name: "yt-dlp" } } }
        }
    }

    TestCase {
        name: "VinylResolverCard"
        when: windowShown

        function findLogoImage(item) {
            if (!item) return null
            if (typeof item.sourceSize !== "undefined" && String(item.source).endsWith("/yt-dlp.svg"))
                return item
            for (const child of item.children || []) {
                const logo = findLogoImage(child)
                if (logo) return logo
            }
            return null
        }

        function test_essentials_and_installed_show_logo() {
            const storeCard = findChild(essentials, "extensionsCard_yt-dlp")
            const installed = createTemporaryObject(installedCard, surface)
            verify(storeCard && installed)
            for (const card of [storeCard, installed]) {
                const logo = findLogoImage(card)
                verify(logo, "yt-dlp must use a bundled image, not the letter fallback")
                tryCompare(logo, "status", Image.Ready)
                verify(logo.visible)
            }
        }

        function test_fresh_profile_and_prompt_route() {
            const action = findChild(essentials, "essentialsAction_yt-dlp")
            verify(action && action.visible)
            compare(action.text, "Install")
            const builtIn = findChild(essentials, "essentialsAction_turntable")
            verify(builtIn && !builtIn.visible)
            const enable = findChild(essentials, "essentialsEnable_turntable")
            verify(enable && !enable.visible)

            const promptAction = findChild(prompt, "vinylResolverExtensionsRoute")
            verify(promptAction && promptAction.visible)
            mouseClick(promptAction)
            compare(essentials.items.length, 1)
            compare(essentials.items[0].id, "colosseum.vinyl.ytdlp")
        }
    }
}
