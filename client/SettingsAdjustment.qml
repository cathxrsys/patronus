import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts

GridLayout {
    id: adjustment
    required property string label
    required property string key
    required property var preferences
    required property var range
    required property color accentColor
    required property string settingsFontFamily
    readonly property bool compact: Platform.isMobile
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.alignment: Qt.AlignBottom
    columns: adjustment.compact ? 2 : 1
    columnSpacing: adjustment.compact ? 10 : 0
    rowSpacing: 0

    Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: adjustment.compact ? adjustment.width * 0.4 : -1
        text: adjustment.label
        font.family: adjustment.settingsFontFamily
        font.pixelSize: 14
        font.weight: Font.Normal
        color: adjustment.accentColor
        wrapMode: Text.Wrap
    }

    Slider {
        id: slider
        Layout.preferredWidth: adjustment.compact ? adjustment.width * 0.6 - 10 : -1
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredHeight: 44
        leftPadding: 0
        rightPadding: 0
        from: adjustment.range[0]
        to: adjustment.range[1]
        stepSize: 1
        value: adjustment.preferences[adjustment.key]
        Accessible.name: adjustment.label
        background: Rectangle {
            x: slider.leftPadding + slider.handle.width / 2
            y: (slider.height - height) / 2
            width: slider.availableWidth - slider.handle.width
            height: 4
            radius: 2
            color: Qt.alpha(adjustment.accentColor, 0.11)
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: slider.mirrored ? parent.width - width : 0
                width: parent.width * slider.position
                height: parent.height
                radius: parent.radius
                color: Qt.alpha(adjustment.accentColor, 0.42)
            }
        }

        handle: Rectangle {
            x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
            y: (slider.height - height) / 2
            implicitWidth: 18
            implicitHeight: 18
            radius: width / 2
            color: slider.pressed ? adjustment.accentColor : "#17191c"
            border.width: 2
            border.color: adjustment.accentColor
            Rectangle {
                anchors.fill: parent
                anchors.margins: -3
                radius: width / 2
                color: "transparent"
                border.color: adjustment.accentColor
                visible: slider.visualFocus
            }
        }
        onMoved: {
            adjustment.preferences[adjustment.key] = Math.round(value)
            if (!pressed)
                adjustment.preferences.save()
        }
        onPressedChanged: if (!pressed) adjustment.preferences.save()
    }
}
