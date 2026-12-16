pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.impl as ControlsImpl

Item {
    id: icon
    required property url recordSource
    required property bool showSend
    required property color tint
    required property real iconSize

    // Both glyphs share one timeline so reversing the transition stays smooth.
    property real sendProgress: showSend ? 1 : 0
    Behavior on sendProgress {
        NumberAnimation { duration: 190; easing.type: Easing.InOutCubic }
    }

    component Glyph: ControlsImpl.IconImage {
        anchors.centerIn: parent
        width: icon.iconSize
        height: width
        sourceSize: Qt.size(96, 96)
        color: icon.tint
        scale: 0.55 + 0.45 * opacity
        visible: opacity > 0
    }
    Glyph {
        source: icon.recordSource
        opacity: 1 - icon.sendProgress
    }
    Glyph {
        source: "resources/send.svg"
        opacity: icon.sendProgress
    }
}
