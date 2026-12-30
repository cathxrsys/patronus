pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: cover
    required property string mosaic
    required property bool animate
    required property color fallbackColor
    property real radius: 12

    // The source is always the 8 × 8 colour grid, even on the sender's device.
    Image {
        id: preview
        anchors.fill: parent
        source: cover.mosaic ? "image://vault/mosaic/" + cover.mosaic : ""
        smooth: true
        cache: false
        visible: !effect.visible
    }
    Rectangle {
        anchors.fill: parent
        visible: !effect.visible
        radius: cover.radius
        color: preview.status === Image.Ready ? Qt.rgba(0, 0, 0, 0.4) : cover.fallbackColor
    }
    ShaderEffect {
        id: effect
        anchors.fill: parent
        visible: GraphicsInfo.api !== GraphicsInfo.Software
        readonly property var source: preview
        readonly property vector2d panelSize: Qt.vector2d(width, height)
        readonly property real cornerRadius: cover.radius
        readonly property color fallbackColor: cover.fallbackColor
        readonly property real hasPreview: preview.status === Image.Ready ? 1 : 0
        property real seed: Math.random() * 4096
        fragmentShader: "qrc:/shaders/secretPreview.frag.qsb"
        Timer {
            interval: 60
            repeat: true
            running: effect.visible && cover.animate && cover.Window.visibility !== Window.Minimized
                     && Qt.application.state !== Qt.ApplicationHidden
                     && Qt.application.state !== Qt.ApplicationSuspended
            onTriggered: effect.seed = Math.random() * 4096
        }
    }
}
