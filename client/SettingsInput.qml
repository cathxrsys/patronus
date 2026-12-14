import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Controls.Material

Basic.TextField {
    id: input
    ContextMenu.menu: null
    FieldSelection {}
    required property color accentColor
    required property color baseColor
    property color edgeColor: Qt.alpha(accentColor, 0.10)

    implicitHeight: 44
    leftPadding: surface.textInset
    rightPadding: 12
    topPadding: 0
    bottomPadding: 0
    verticalAlignment: TextInput.AlignVCenter
    horizontalAlignment: TextInput.AlignLeft
    font.family: "Roboto"
    font.pixelSize: 14
    color: accentColor
    selectionColor: accentColor
    selectedTextColor: baseColor
    Material.foreground: accentColor
    Material.accent: accentColor

    background: GlassFieldSurface {
        id: surface
        baseColor: input.baseColor
        edgeColor: input.edgeColor
        inputFocused: input.activeFocus
    }
}
