pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtMultimedia

Item {
    id: view
    required property var player
    required property url inputUrl
    required property bool canPlay
    required property color accent
    required property int holdInterval
    signal holdRequested(var area, var mouse)
    signal playbackStarted()
    signal activated()

    readonly property bool selected: player.active && player.clipUrl === inputUrl.toString()
    readonly property bool seeking: selected && rim.pressed
    readonly property int remaining: player.playbackDurationMs - player.playbackPositionMs
    readonly property bool paused: player.playbackPaused
    property bool marked: false

    function toggle() {
        if (!canPlay) return
        if (selected) {
            player.toggleCurrentPlayback()
        } else {
            activated()
            player.startClip(inputUrl)
        }
    }

    function attach() {
        if (selected) player.videoOutput = output
    }
    onSelectedChanged: attach()
    Component.onCompleted: attach()
    Component.onDestruction: {
        if (player && player.videoOutput === output) {
            player.videoOutput = null
            if (player.seekPreview >= 0) {
                player.seekPreview = -1
                player.sync()
            }
        }
    }
    Connections {
        target: view.player
        function onPositionChanged() {
            if (!view.marked && view.selected && !view.seeking && view.player.position > 0
                    && view.player.playbackState === MediaPlayer.PlayingState) {
                view.marked = true
                view.playbackStarted()
            }
        }
    }
    VideoOutput {
        id: output
        anchors.fill: parent
        anchors.margins: -2
        visible: view.selected
        fillMode: VideoOutput.PreserveAspectCrop
    }

    Rectangle {
        visible: view.selected && view.paused
        anchors.centerIn: parent
        width: 52
        height: width
        radius: width / 2
        color: "#77000000"
        ColorImage {
            anchors.centerIn: parent
            width: 22
            height: width
            source: "resources/play.svg"
        }
    }

    MouseArea {
        id: center
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        pressAndHoldInterval: view.holdInterval
        onPressAndHold: mouse => view.holdRequested(center, mouse)
        onClicked: mouse => { if (!mouse.wasHeld) view.toggle() }
    }

    Item {
        id: ring
        anchors.fill: parent
        visible: view.selected
        readonly property real radius: Math.max(0, width / 2 - 8)
        readonly property real progress: view.seeking ? rim.fraction
            : view.player.duration > 0 ? view.player.position / view.player.duration : 0
        Rectangle {
            anchors.fill: parent
            anchors.margins: parent.width / 2 - ring.radius - border.width / 2
            color: "transparent"
            radius: width / 2
            border.width: 4
            border.color: "#44000000"
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: view.accent
                strokeWidth: 4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: ring.width / 2
                    centerY: centerX
                    radiusX: ring.radius
                    radiusY: radiusX
                    startAngle: -90
                    sweepAngle: 360 * ring.progress
                }
            }
        }
        Rectangle {
            readonly property real angle: ring.progress * 2 * Math.PI
            width: view.seeking ? 15 : 10
            height: width
            radius: width / 2
            color: view.accent
            x: (parent.width - width) / 2 + Math.sin(angle) * ring.radius
            y: (parent.height - height) / 2 - Math.cos(angle) * ring.radius
        }
        MouseArea {
            id: rim
            anchors.fill: parent
            enabled: view.selected && view.player.seekable && view.player.duration > 0
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real fraction: 0
            containmentMask: QtObject {
                function contains(point: point): bool {
                    const d = Math.hypot(point.x - ring.width / 2, point.y - ring.height / 2)
                    return d >= ring.width / 2 - 24 && d <= ring.width / 2
                }
            }
            function updatePoint(mouse) {
                const dx = mouse.x - width / 2, dy = mouse.y - height / 2
                if (Math.hypot(dx, dy) < width / 5) return
                const next = (Math.atan2(dx, -dy) / (2 * Math.PI) + 1) % 1
                // Keep the handle at the endpoint when crossing twelve o'clock.
                fraction = fraction > 0.9 && next < 0.1 ? 1
                         : fraction < 0.1 && next > 0.9 ? 0 : next
            }
            onFractionChanged: if (view.seeking) view.player.seekPreview = fraction
            function endSeek() {
                if (!view.selected) return
                view.player.seekPreview = -1
                view.player.sync()
            }
            function seek() {
                if (view.selected) view.player.position = Math.min(view.player.duration - 1, Math.round(fraction * view.player.duration))
            }
            onPressed: mouse => {
                fraction = view.player.position / view.player.duration
                view.player.seekPreview = fraction
                view.player.sync()
                updatePoint(mouse)
                seek()
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                updatePoint(mouse)
                if (!throttle.running) {
                    seek()
                    throttle.start()
                }
            }
            onReleased: mouse => {
                updatePoint(mouse)
                seek()
                endSeek()
            }
            onCanceled: endSeek()
            Timer { id: throttle; interval: 65 }
        }
    }
}
