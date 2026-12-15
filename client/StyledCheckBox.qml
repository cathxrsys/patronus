pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material

CheckBox {
    id: control
    required property var theme
    padding: 0
    font.pixelSize: 14
    indicator: Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22
        radius: 3
        color: control.checked ? control.theme.accent : "transparent"
        border.width: control.checked ? 0 : 2
        border.color: control.hovered || control.visualFocus ? control.theme.accent : control.theme.lowAccent
        ColorImage {
            anchors.centerIn: parent
            visible: control.checked
            width: 16
            height: width
            source: "resources/checked.svg"
            accentColor: control.theme.background
        }
    }
    contentItem: Text {
        leftPadding: 34
        text: control.text
        color: control.theme.text
        font: control.font
        verticalAlignment: Text.AlignVCenter
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}
