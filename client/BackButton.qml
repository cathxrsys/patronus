import QtQuick
import QtQuick.Controls.Material

AbstractButton {
    id: root
    property color accentColor: theme.accent
    // Settings can intercept navigation to handle unsaved changes.
    property var backAction: null

    text: qsTr("Back")
    font.family: geologicaFont.name
    font.pixelSize: Platform.isMobile ? 17 : 15
    font.weight: Font.Medium
    implicitWidth: implicitContentWidth + leftPadding + rightPadding
    implicitHeight: Platform.isMobile ? 44 : 34
    horizontalPadding: 8
    hoverEnabled: !Platform.isMobile
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    onClicked: backAction ? backAction() : stack.pop()

    background: ContinuousRectangle {
        radius: height / 2
        color: Qt.alpha(root.accentColor, root.down ? 0.12 : root.hovered ? 0.065 : 0)
        border.color: root.visualFocus ? Qt.alpha(root.accentColor, 0.65) : "transparent"
        Behavior on color { ColorAnimation { duration: 110 } }
    }

    contentItem: Item {
        implicitWidth: row.implicitWidth
        implicitHeight: row.implicitHeight
        opacity: root.down ? 0.62 : 1
        Behavior on opacity { NumberAnimation { duration: 100 } }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 10
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: Platform.isMobile ? 8 : 7
                height: Platform.isMobile ? 14 : 12
                Chevron {
                    anchors.centerIn: parent
                    width: parent.height
                    height: parent.width
                    rotation: root.mirrored ? -90 : 90
                    strokeWidth: Platform.isMobile ? 2 : 1.8
                    color: root.accentColor
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.display !== AbstractButton.IconOnly
                text: root.text
                font: root.font
                color: root.accentColor
            }
        }
    }
}
