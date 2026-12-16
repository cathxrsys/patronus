pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Shapes

AbstractButton {
    id: control
    required property var host
    required property var glass
    required property Item backdrop
    property Item positionRoot: control
    property bool glassEnabled: glass.active
    property color surfaceTint: host.theme.background
    property real glassTint: glass.tint / 100
    property real diameter: Math.min(width, height)
    padding: 0
    hoverEnabled: false
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Item {
        MediaBubble {
            anchors.centerIn: parent
            width: control.diameter
            height: width
            host: control.host
            glass: control.glass
            backdrop: control.backdrop
            positionRoot: control.positionRoot
            glassEnabled: control.glassEnabled
            surfaceTint: control.surfaceTint
            glassTint: control.glassTint
            roundButton: true
        }
    }
    contentItem: Item {
        Shape {
            anchors.centerIn: parent
            width: 18
            height: 10
            scale: Math.min(1, control.diameter / 40)
            ShapePath {
                fillColor: "transparent"
                strokeColor: control.host.theme.accent
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: 1
                startY: 1
                PathLine { x: 9; y: 9 }
                PathLine { x: 17; y: 1 }
            }
        }
    }
}
