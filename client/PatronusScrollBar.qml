import QtQuick
import QtQuick.Templates as T

T.ScrollBar {
    id: bar

    required property color thumbColor

    policy: T.ScrollBar.AsNeeded
    visible: size < 1
    implicitWidth: 6
    padding: 0
    minimumSize: 0.1
    background: null

    contentItem: Rectangle {
        radius: width / 2
        color: bar.thumbColor
        opacity: bar.pressed ? 0.45 : bar.hovered ? 0.32 : 0.2
    }
}
