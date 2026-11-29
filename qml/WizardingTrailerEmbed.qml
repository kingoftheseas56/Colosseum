import QtQuick
import QtWebEngine

WebEngineView {
    id: root

    required property string videoId
    readonly property string site: "https://getcolosseum.world/"

    backgroundColor: "#06070b"
    settings.playbackRequiresUserGesture: false
    settings.javascriptCanOpenWindows: false

    Component.onCompleted: {
        if (!/^[A-Za-z0-9_-]{11}$/.test(videoId)) return
        loadHtml('<!doctype html><meta charset="utf-8">'
            + '<meta name="referrer" content="strict-origin-when-cross-origin">'
            + '<style>html,body,iframe{width:100%;height:100%;margin:0;border:0;background:#06070b}</style>'
            + '<iframe title="HBO trailer" allow="autoplay; encrypted-media; picture-in-picture"'
            + ' src="https://www.youtube.com/embed/' + videoId + '?autoplay=1&amp;rel=0"></iframe>', site)
    }
    onNavigationRequested: request => {
        if (request.isMainFrame && String(request.url) !== site && request.navigationType !== WebEngineNavigationRequest.TypedNavigation)
            request.action = WebEngineNavigationRequest.IgnoreRequest
    }
}
