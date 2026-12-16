pragma ComponentBehavior: Bound
import QtQuick

MouseArea {
    id: gesture
    required property bool legacy
    required property bool recording
    signal toggleMode()
    signal activate()
    signal startRecording()
    signal finishRecording(bool send)

    enum Phase { Idle, Classic, Pending, Holding, Locked, Consumed }
    property int phase: RecordingGesture.Idle
    property point origin
    property point buttonCenter
    property real distance: 0
    readonly property real lockDistance: 76
    readonly property bool holding: phase === RecordingGesture.Holding
    readonly property bool locked: phase === RecordingGesture.Locked
    readonly property real progress: locked ? 1 : Math.min(1, distance / lockDistance)
    readonly property bool showGuide: holding || locked || (phase === RecordingGesture.Pending && distance > 8)
    preventStealing: true

    Timer {
        id: hold
        interval: 230
        onTriggered: if (gesture.pressed) gesture.begin(false)
    }

    function begin(lock) {
        if (phase !== RecordingGesture.Pending) return
        hold.stop()
        phase = lock ? RecordingGesture.Locked : RecordingGesture.Holding
        startRecording()
    }

    function track(mouse) {
        if (phase !== RecordingGesture.Classic && phase !== RecordingGesture.Pending && !holding) return
        // Resizing the record button and hiding the keyboard change local coordinates.
        const point = mapToItem(null, mouse.x, mouse.y)
        const up = origin.y - point.y
        distance = up > Math.abs(point.x - origin.x) ? up : 0
        if (phase === RecordingGesture.Classic) {
            if (!recording && distance >= 26) {
                phase = RecordingGesture.Consumed
                toggleMode()
            }
        } else if (distance >= lockDistance) {
            if (holding) phase = RecordingGesture.Locked
            else begin(true)
        }
    }

    function abort() {
        hold.stop()
        const cancel = holding
        phase = RecordingGesture.Idle
        if (cancel) finishRecording(false)
    }

    onPressed: mouse => {
        origin = mapToItem(null, mouse.x, mouse.y)
        buttonCenter = mapToItem(null, width / 2, height / 2)
        distance = 0
        phase = legacy && !recording ? RecordingGesture.Pending : RecordingGesture.Classic
        if (phase === RecordingGesture.Pending) hold.restart()
    }
    onPositionChanged: mouse => { if (pressed) track(mouse) }
    onReleased: mouse => {
        hold.stop()
        track(mouse)
        const previous = phase
        phase = RecordingGesture.Idle
        if (previous === RecordingGesture.Holding) finishRecording(true)
        else if (contains(Qt.point(mouse.x, mouse.y))) {
            if (previous === RecordingGesture.Pending) toggleMode()
            else if (previous === RecordingGesture.Classic) activate()
        }
    }
    onCanceled: abort()
    onVisibleChanged: if (!visible) abort()
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive) gesture.abort()
        }
    }
}
