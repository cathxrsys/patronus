pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: cover
    required property string mosaic
    required property real dotDensity
    required property int dotSmoothness
    required property bool animate
    required property color fallbackColor
    property real radius: 12

    // The provider blurs only the 8 × 8 colour grid, even on the sender's device.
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
        property real phase: Math.random() * 4096
        readonly property real smoothness: cover.dotSmoothness / 100
        readonly property bool animating: visible && density > 0 && cover.animate
                                          && cover.Window.visibility !== Window.Minimized
                                          && Qt.application.state !== Qt.ApplicationHidden
                                          && Qt.application.state !== Qt.ApplicationSuspended
        // Keep the sparse 2% midpoint at 0.0004. Ramp up to 25× the original 0.004.
        readonly property real density: {
            const boost = Math.max(0, (cover.dotDensity - 2) / 98)
            return 0.0002 * cover.dotDensity + 0.08 * boost * boost
        }
        fragmentShader: "qrc:/shaders/secretPreview.frag.qsb"
        Timer {
            interval: 30
            repeat: true
            running: effect.animating && effect.smoothness === 0
            onTriggered: effect.phase = Math.random() * 4096
        }
        FrameAnimation {
            running: effect.animating && effect.smoothness > 0
            readonly property real fadeSeconds: 0.03 + 0.47 * effect.smoothness * effect.smoothness
            onTriggered: effect.phase = (effect.phase + Math.min(frameTime, 0.05) / fadeSeconds) % 4096
        }
    }
}
