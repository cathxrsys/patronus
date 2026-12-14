import QtQuick

Item {
    id: glyph
    property color color: "white"
    implicitWidth: 13
    implicitHeight: width

    Repeater {
        model: [-45, 45]
        Rectangle {
            required property int modelData
            anchors.centerIn: parent
            width: glyph.width
            height: 1.6
            radius: height / 2
            rotation: modelData
            color: glyph.color
        }
    }
}
