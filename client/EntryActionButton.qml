import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Material

Button {
    id: action
    required property var colors
    property color fillColor: colors.accent
    property bool secondary: false
    topInset: 0
    bottomInset: 0
    Layout.fillWidth: true
    implicitHeight: Math.max(48, contentItem.implicitHeight + 20)
    leftPadding: 16
    rightPadding: 16
    font.pixelSize: 15
    font.weight: Font.Medium
    opacity: enabled ? 1 : 0.48
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    hoverEnabled: true
    background: ContinuousRectangle {
        radius: 8
        color: action.secondary ? "transparent" : action.fillColor
        opacity: action.down ? 0.8 : 1
        border.color: action.colors.text
        border.width: action.visualFocus && !action.secondary ? 2 : 0
    }
    contentItem: Text {
        text: action.text
        font.family: action.font.family
        font.pixelSize: action.font.pixelSize
        font.weight: action.font.weight
        font.underline: action.secondary && (action.hovered || action.visualFocus)
        color: action.secondary ? action.colors.accent : action.colors.background
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
    }
}
