import QtQuick

ContinuousRectangle {
    id: surface
    required property color baseColor
    required property color edgeColor
    property bool inputFocused: false
    readonly property int textInset: 16

    radius: 13
    color: Qt.tint(baseColor, Qt.rgba(0, 0, 0, 0.12))

    PanelBorder {
        property real edgeStrength: surface.inputFocused ? 1.12 : 0.75
        Behavior on edgeStrength { NumberAnimation { duration: 130 } }
        edgeColor: Qt.alpha(surface.edgeColor, Math.min(1, surface.edgeColor.a * edgeStrength))
    }
}
