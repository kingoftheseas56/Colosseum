import QtQuick

Loader {
    id: scene

    required property list<Component> sceneComponents
    required property int sceneIndex

    asynchronous: true
    sourceComponent: scene.sceneComponents[scene.sceneIndex] ?? null
}
