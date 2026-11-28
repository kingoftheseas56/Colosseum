import QtQuick
import QtTest
import "../../qml"
import "../../qml/ExtensionsStoreApi.js" as StoreApi

Item {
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

    TestCase {
        name: "VinylResolverCard"
        when: windowShown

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
