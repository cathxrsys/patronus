pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtMultimedia

Item {
    id: surface
    required property var streams
    required property real sideInset
    required property real topInset
    required property real bottomInset
    readonly property bool local: !!streams?.localVisible
    readonly property bool remote: !!streams?.remoteVisible
    readonly property bool inset: local && remote
    readonly property bool active: local || remote
    property real horizontal: 1
    property real vertical: 0.14
    signal tapped()
    signal windowDragRequested()

    function bindOutputs() {
        if (streams) streams.attach(selfView.videoSink, peerView.videoSink)
    }
    onStreamsChanged: Qt.callLater(bindOutputs)
    Component.onCompleted: bindOutputs()

    VideoOutput {
        id: peerView
        objectName: "remoteVideo"
        anchors.fill: parent
        visible: surface.remote
        fillMode: VideoOutput.PreserveAspectCrop
    }
    Item {
        id: box
        objectName: "localVideo"
        readonly property real margin: surface.sideInset + 14
        readonly property real travelX: Math.max(0, surface.width - width - 2 * margin)
        readonly property real travelY: Math.max(0, surface.height - height - surface.topInset - surface.bottomInset)
        visible: surface.local
        width: surface.inset ? Math.min(180, surface.width * 0.29, surface.height * 0.29) : surface.width
        height: surface.inset ? Math.min(width * 1.42, surface.height * 0.39) : surface.height
        x: surface.inset ? margin + surface.horizontal * travelX : 0
        y: surface.inset ? surface.topInset + surface.vertical * travelY : 0
        clip: true
        VideoOutput {
            id: selfView
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectCrop
            layer.enabled: surface.inset
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: previewMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
        ContinuousRectangle {
            id: previewMask
            anchors.fill: parent
            radius: Math.min(18, width * 0.14)
            antialiasing: true
            visible: false
            layer.enabled: surface.inset
        }
    }
    // Keep the grab on the stationary surface, even when the pointer moves
    // faster than the preview or a stream temporarily loses its picture.
    MouseArea {
        anchors.fill: parent
        enabled: surface.active
        preventStealing: true
        property bool movingPreview: false
        property bool dragging: false
        property point start
        property point offset
        onPressed: mouse => {
            start = Qt.point(mouse.x, mouse.y)
            offset = Qt.point(mouse.x - box.x, mouse.y - box.y)
            movingPreview = surface.inset && box.contains(offset)
            dragging = false
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            if (!dragging) {
                if (Math.hypot(mouse.x - start.x, mouse.y - start.y) < Qt.styleHints.startDragDistance) return
                dragging = true
                if (!movingPreview) surface.windowDragRequested()
            }
            if (!movingPreview || !surface.inset) return
            if (box.travelX > 0)
                surface.horizontal = Math.max(0, Math.min(1, (mouse.x - offset.x - box.margin) / box.travelX))
            if (box.travelY > 0)
                surface.vertical = Math.max(0, Math.min(1, (mouse.y - offset.y - surface.topInset) / box.travelY))
        }
        onClicked: {
            if (!dragging) surface.tapped()
        }
    }
}
