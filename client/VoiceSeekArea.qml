import QtQuick

// A long press is still a seek. Keep the grab until release, even if the
// finger pauses before moving or crosses the edge of the waveform.
MouseArea {
    preventStealing: true
    cursorShape: Qt.PointingHandCursor
    readonly property real ratio: ratioAt(mouseX)
    signal seekRequested(real position)

    function ratioAt(x) {
        return width > 0 ? Math.max(0, Math.min(1, x / width)) : 0
    }

    onReleased: mouse => {
        if (width > 0)
            seekRequested(ratioAt(mouse.x))
    }
}
