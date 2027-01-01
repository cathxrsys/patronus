pragma ComponentBehavior: Bound
import QtQuick

Loader {
    id: rim
    anchors.fill: parent
    property real cornerRadius: (parent as ContinuousRectangle)?.radius ?? (parent as Rectangle)?.radius ?? 0
    property color edgeColor: Qt.rgba(1, 1, 1, 0.08)
    // The offscreen table renderer waits for its software canvas to finish.
    signal painted()

    sourceComponent: GraphicsInfo.api === GraphicsInfo.Software ? canvas : continuous
    Component {
        id: continuous
        ContinuousRectangle {
            radius: rim.cornerRadius
            color: "transparent"
            border.color: rim.edgeColor
            taperedBorder: true
        }
    }
    Component {
        id: canvas
        CanvasPanelBorder {
            cornerRadius: rim.cornerRadius
            edgeColor: rim.edgeColor
            onPainted: rim.painted()
        }
    }
}
