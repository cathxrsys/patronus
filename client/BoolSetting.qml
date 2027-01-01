import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls.Material
import QtQuick.Effects
import QtQuick.Shapes

RowLayout {
    id: setting
    signal toggled(bool checked)
    property color accentColor: "white"
    property string settingText: "Setting Text"
    property string settingName: "settingName"
    property bool defaultValue: true
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.preferredHeight: Math.max(30, settingLabel.implicitHeight)

    Text {
        id: settingLabel
        Layout.minimumWidth: 0
        wrapMode: Text.Wrap
        text: settingText
        font.pixelSize: 14
        color: accentColor
        Layout.alignment: Qt.AlignLeft
        Layout.fillWidth: true
        Layout.fillHeight: true
        verticalAlignment: Text.AlignVCenter
        font.family: geologicaFont.name
        font.weight: Font.Normal
        rightPadding: 10

        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: toggle.click() }
    }

    Switch {
        id: toggle
        Layout.preferredWidth: 44
        Layout.preferredHeight: 34
        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
        padding: 0
        Accessible.name: settingText
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        checked: Settings.getBoolSetting(settingName, defaultValue)
        onToggled: setting.toggled(checked)
        onCheckedChanged: Settings.setBoolSetting(settingName, checked)

        // Blend once so the track and thumb rim stay the same shade where they overlap.
        readonly property color strokeColor: checked ? setting.accentColor
            : Qt.tint(thumb.color, Qt.alpha(setting.accentColor, 0.32))

        background: ContinuousRectangle {
            visible: toggle.visualFocus
            radius: 8
            color: "transparent"
            border.color: toggle.strokeColor
        }

        indicator: Item {
            anchors.centerIn: parent
            width: 38
            height: 20

            Rectangle {
                anchors.centerIn: parent
                width: parent.width
                height: thumb.height - 2 * thumb.border.width
                radius: height / 2
                color: toggle.strokeColor
            }

            Rectangle {
                id: thumb
                width: parent.height
                height: width
                x: toggle.visualPosition * (parent.width - width)
                radius: width / 2
                color: "#17191c"
                border.width: 2
                border.color: toggle.strokeColor

                Behavior on x {
                    enabled: !toggle.pressed
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}
