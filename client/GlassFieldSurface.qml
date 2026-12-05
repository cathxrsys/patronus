import QtQuick

Rectangle {
    id: surface
    required property color baseColor
    required property color edgeColor
    readonly property int textInset: 16

    radius: 13
    color: Qt.tint(baseColor, Qt.rgba(0, 0, 0, 0.12))

    PanelBorder {
        opacity: 0.75
        edgeColor: surface.edgeColor
    }
}
