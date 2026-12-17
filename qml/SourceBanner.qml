import QtQuick

Item {
    id: bannerStrip
    property alias back: sourcesBack
    property bool phoneLayout: false
    property bool compactHeight: false
    property real headerOuterMargin: 16
    property string backdropUrl: ""
    property string title: ""
    property string caption: ""
    property bool showTitle: true
    signal closed()
    Theme { id: theme }
    readonly property bool compact: bannerStrip.phoneLayout || height < 200
    Image {
        anchors.fill: parent
        source: bannerStrip.backdropUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: true; cache: true
        visible: bannerStrip.backdropUrl.length > 0
        opacity: status === Image.Ready ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.25) }
            GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.5) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.92) }
        }
    }
    // ---- back ----
    BackAction {
        id: sourcesBack
        objectName: "sourcesSheetBack"
        x: bannerStrip.phoneLayout ? 16 : bannerStrip.headerOuterMargin
        y: bannerStrip.compactHeight ? 12 : (bannerStrip.compact ? 20 : 30); z: 20
        onTriggered: bannerStrip.closed()
    }

    // ---- title block, pinned to the bottom of the banner ----
    Column {
        id: titleBlock
        visible: bannerStrip.showTitle
        objectName: "sourcesSheetTitleBlock"
        anchors.left: parent.left; anchors.right: parent.right
        // Short Android banners share the first line with Back instead of overlapping it.
        anchors.leftMargin: bannerStrip.phoneLayout ? 16 : sourcesBack.x + sourcesBack.width + 16
        anchors.rightMargin: bannerStrip.phoneLayout ? 16 : bannerStrip.headerOuterMargin
        anchors.top: parent.top
        anchors.topMargin: bannerStrip.phoneLayout ? bannerStrip.height - height - 14
            : bannerStrip.compactHeight ? Math.max(sourcesBack.y, bannerStrip.height - height - 12) : 84
        spacing: bannerStrip.phoneLayout ? 8 : bannerStrip.compactHeight ? 4 : 6
        Text {
            visible: bannerStrip.caption.length > 0
            width: parent.width
            text: bannerStrip.caption.toUpperCase()
            color: theme.gold; font.family: theme.ui
            font.pixelSize: bannerStrip.phoneLayout ? 11 : 12
            font.letterSpacing: bannerStrip.phoneLayout ? 1.5 : 4
            wrapMode: bannerStrip.phoneLayout ? Text.WordWrap : Text.NoWrap
            elide: bannerStrip.phoneLayout ? Text.ElideNone : Text.ElideRight
        }
        Text {
            width: parent.width
            textFormat: Text.PlainText
            text: bannerStrip.title.length ? bannerStrip.title : "Sources"
            color: theme.ink; font.family: theme.display
            font.pixelSize: bannerStrip.phoneLayout ? 30 : 34; font.weight: Font.DemiBold
            wrapMode: bannerStrip.phoneLayout ? Text.WordWrap : Text.NoWrap
            maximumLineCount: bannerStrip.phoneLayout ? 3 : 1; elide: Text.ElideRight
            style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.35)
        }
    }
}
