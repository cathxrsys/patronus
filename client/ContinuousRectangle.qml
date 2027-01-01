pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: surface
    property alias color: plain.color
    property alias radius: plain.radius
    property alias border: plain.border
    // Expose the same corner metrics as Rectangle for menu backgrounds.
    readonly property real topLeftRadius: radius
    readonly property real topRightRadius: radius
    readonly property real bottomLeftRadius: radius
    readonly property real bottomRightRadius: radius
    property bool taperedBorder: false
    readonly property bool usePlain: radius <= 0 || GraphicsInfo.api === GraphicsInfo.Software

    // Native rendering for square edges and the Qt Quick software backend.
    Rectangle {
        id: plain
        anchors.fill: parent
        border.color: "transparent"
        visible: surface.usePlain
    }

    ShaderEffect {
        anchors.fill: parent
        visible: !surface.usePlain && (plain.color.a > 0 || (plain.border.width > 0 && plain.border.color.a > 0))
        readonly property real cornerRadius: plain.radius
        readonly property vector2d panelSize: Qt.vector2d(width, height)
        readonly property color fillColor: plain.color
        readonly property color strokeColor: plain.border.color
        readonly property real strokeWidth: plain.border.width
        readonly property real taper: surface.taperedBorder ? 1 : 0
        fragmentShader: "qrc:/shaders/continuousRectangle.frag.qsb"
    }
}
