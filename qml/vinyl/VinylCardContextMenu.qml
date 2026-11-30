import QtQuick
import QtQuick.Controls

// Same lazy Controls Menu/MenuItem popup as CataloguePosterCard. The card's
// KeyboardAction owns right-click, Menu and Shift+F10 for this popup.
Loader {
    id: root
    objectName: "vinylCardContext"
    active: false
    property var feedbackAction: null
    property var pinAction: null
    property var openAction: null
    property var playAction: null
    property string playLabel: ""
    property bool pinned: false
    readonly property bool hasActions: !!(feedbackAction || pinAction || openAction || playAction)

    function popup(keyboard) {
        if (!hasActions) return;
        active = true;
        if (keyboard) item.popup(parent, parent.width / 2, parent.height / 2);
        else item.popup();
    }
    function dismiss() { if (item) item.close(); }

    sourceComponent: Menu {
        id: menu
        objectName: "vinylCardContextMenu"
        Instantiator {
            model: (root.feedbackAction ? ["keep", "hide"] : [])
                .concat(root.pinAction ? ["pin"] : [], root.openAction ? ["open"] : [], root.playAction ? ["play"] : [])
            delegate: MenuItem {
                required property string modelData
                objectName: "vinylCardContext_" + modelData
                text: modelData === "keep" ? qsTr("Keep") : modelData === "hide" ? qsTr("Not for me")
                    : modelData === "pin" ? (root.pinned ? qsTr("Unpin") : qsTr("Pin"))
                    : modelData === "play" ? root.playLabel : qsTr("Open details")
                onTriggered: {
                    switch (modelData) {
                    case "keep": if (root.feedbackAction) root.feedbackAction("like"); break;
                    case "hide": if (root.feedbackAction) root.feedbackAction("hide"); break;
                    case "pin": if (root.pinAction) root.pinAction(!root.pinned); break;
                    case "open": if (root.openAction) root.openAction(); break;
                    case "play": if (root.playAction) root.playAction(); break;
                    }
                }
            }
            onObjectAdded: (index, entry) => menu.insertItem(index, entry)
            onObjectRemoved: (index, entry) => menu.removeItem(entry)
        }
    }
}
