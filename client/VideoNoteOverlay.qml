pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Controls as Controls
import QtQuick.Shapes
import QtCore
import QtMultimedia
import App.Ui 1.0

FocusScope {
    id: view
    required property var host
    required property Item backdrop
    required property var audioDevices
    required property var preferences
    required property int limitMs
    required property bool held
    readonly property point recordButtonCenter: Qt.point(bar.x + recordButton.x + recordButton.width / 2,
                                                        bar.y + recordButton.y + recordButton.height / 2)
    property bool releasedToSend: false
    property bool waitingForFrame: true
    readonly property var theme: host.theme
    property bool started: false
    property bool closing: false
    property bool sending: false
    property bool completedClip: false
    readonly property bool atLimit: capture.duration >= limitMs
    property string warning: ""
    signal done()
    signal captured(var recorder)
    focus: true

    function checkAccess() {
        if (closing || started || warning) return
        for (const permission of [cameraPermission, microphonePermission]) {
            if (permission.status === Qt.PermissionStatus.Denied) {
                warning = qsTr("Allow camera and microphone access in system settings")
                return
            }
            if (permission.status !== Qt.PermissionStatus.Granted) {
                permission.request()
                return
            }
        }
        if (Qt.application.state !== Qt.ApplicationActive) return
        started = true
        capture.start(preview.videoSink, audioDevices.selectedAudioInput(),
                      Platform.isAndroid ? preferences.getTextSetting("videoNoteCamera", "") : "")
    }
    function releaseRecording(send) {
        if (send && warning) return
        // A release during startup must not record or send a later frame.
        releasedToSend = send && started && capture.duration >= 400
        finish(releasedToSend)
    }
    function finish(send) {
        if (completedClip) {
            if (send) captured(capture)
            done()
            return
        }
        if (warning || !started) {
            closing = true
            done()
            return
        }
        if (closing && send) return
        closing = true
        sending = send
        capture.finish(send)
    }

    Component.onCompleted: {
        forceActiveFocus()
        Qt.callLater(checkAccess)
    }
    Keys.onEscapePressed: finish(false)
    Keys.onBackPressed: finish(false)
    CameraPermission {
        id: cameraPermission
        onStatusChanged: Qt.callLater(view.checkAccess)
    }
    MicrophonePermission {
        id: microphonePermission
        onStatusChanged: Qt.callLater(view.checkAccess)
    }
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state === Qt.ApplicationActive) view.checkAccess()
            else if (view.started && !view.closing) view.finish(false)
        }
    }
    VideoNoteCapture {
        id: capture
        onCameraReady: cameraId => {
            view.waitingForFrame = false
            if (Platform.isAndroid && cameraId && cameraId !== view.preferences.getTextSetting("videoNoteCamera", ""))
                view.preferences.setTextSetting("videoNoteCamera", cameraId)
        }
        onFinished: {
            if (view.atLimit && view.sending && !view.releasedToSend) {
                // At the time limit stop capturing, but wait for an explicit send.
                view.completedClip = true
                view.closing = false
                return
            }
            if (view.sending) view.captured(capture)
            view.done()
        }
        onFailed: reason => {
            view.closing = false
            view.warning = reason
        }
        onDurationChanged: if (duration >= view.limitMs && !view.closing) view.finish(true)
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(view.theme.background, 0.88)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }
    }
    Item {
        id: dial
        width: Math.max(0, Math.min(view.width - 16, controls.y - view.host.safeTopInset - 20, 520))
        height: width
        anchors.horizontalCenter: parent.horizontalCenter
        y: view.host.safeTopInset + (controls.y - view.host.safeTopInset - height) / 2
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 3
            border.color: Qt.alpha(view.theme.accent, 0.22)
        }
        VideoOutput {
            id: preview
            anchors.fill: parent
            anchors.margins: 8
            fillMode: VideoOutput.PreserveAspectCrop
            visible: !view.warning
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: mask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
        Rectangle {
            id: mask
            anchors.fill: preview
            radius: width / 2
            visible: false
            layer.enabled: true
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: view.theme.accent
                strokeWidth: 3
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: Math.max(0, centerX - 1.5)
                    radiusY: radiusX
                    startAngle: -90
                    sweepAngle: Math.min(360, capture.duration * 360 / view.limitMs)
                }
            }
        }
        Rectangle {
            id: skeleton
            anchors.fill: preview
            readonly property bool loading: view.waitingForFrame && !view.warning
            color: view.host.mixColors(view.theme.background, view.theme.accent, 0.075)
            visible: opacity > 0
            opacity: loading ? 1 : 0
            Behavior on opacity {
                enabled: !skeleton.loading
                NumberAnimation { duration: 160; easing.type: Easing.OutQuad }
            }
            layer.enabled: visible
            layer.effect: ShaderEffect {
                property variant source
                fragmentShader: "qrc:/shaders/videoCircle.frag.qsb"
            }
            Item {
                anchors.fill: parent
                // The local X axis runs from the upper left to the lower right.
                rotation: 45
                Rectangle {
                    id: shimmer
                    width: skeleton.width * 0.72
                    height: skeleton.height
                    x: -width
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Qt.alpha(view.theme.accent, 0) }
                        GradientStop { position: 0.22; color: Qt.alpha(view.theme.accent, 0.025) }
                        GradientStop { position: 0.5; color: Qt.alpha(view.theme.accent, 0.105) }
                        GradientStop { position: 0.78; color: Qt.alpha(view.theme.accent, 0.025) }
                        GradientStop { position: 1; color: Qt.alpha(view.theme.accent, 0) }
                    }
                    XAnimator on x {
                        running: skeleton.visible && skeleton.width > 0
                        from: -shimmer.width
                        to: skeleton.width
                        duration: 1250
                        loops: Animation.Infinite
                    }
                }
            }
        }
        Text {
            anchors.centerIn: parent
            width: parent.width * 0.78
            horizontalAlignment: Text.AlignHCenter
            color: view.theme.text
            text: view.warning
            wrapMode: Text.Wrap
        }
    }
    component Panel: MediaBubble {
        host: view.host
        glass: view.host.selectionGlass
        backdrop: view.backdrop
        positionRoot: view
        radius: height / 2
    }
    component Action: Controls.AbstractButton {
        required property string glyph
        property color tint: view.theme.accent
        width: 46
        height: width
        opacity: !enabled ? 0.35 : down ? 0.6 : 1
        padding: 12
        contentItem: ColorImage {
            source: parent.glyph
            accentColor: parent.tint
        }
    }
    Item {
        id: controls
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: bar.top
        anchors.bottomMargin: 16
        width: bar.width
        height: 46
        visible: capture.duration > 0 && !view.warning && !view.atLimit
        enabled: !view.closing
        Panel {
            height: parent.height
            width: buttons.width
            visible: capture.canFlip || capture.hasTorch
            Row {
                id: buttons
                Action {
                    visible: capture.canFlip
                    glyph: "resources/flip-camera.svg"
                    text: qsTr("Switch camera")
                    onClicked: { view.waitingForFrame = true; capture.flip() }
                }
                Action {
                    visible: capture.hasTorch
                    glyph: "resources/torch.svg"
                    text: qsTr("Flashlight")
                    tint: capture.torch ? view.theme.yellowAccent : view.theme.accent
                    onClicked: capture.toggleTorch()
                }
            }
        }
        Panel {
            anchors.right: parent.right
            visible: !view.held
            height: parent.height
            width: height
            Action {
                glyph: capture.paused ? "resources/play.svg" : "resources/pause.svg"
                text: capture.paused ? qsTr("Resume") : qsTr("Pause")
                onClicked: capture.togglePause()
            }
        }
    }
    Panel {
        id: bar
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: view.host.safeBottomInset + 18
        height: 48
        width: Math.min(view.width - 32, 500)
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 9
            visible: !view.warning
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: 10
                radius: 5
                color: view.theme.redAccent
                opacity: capture.paused ? 0.35 : 1
            }
            Text {
                readonly property int tenths: Math.floor(Math.min(view.limitMs, capture.duration) / 100)
                text: Math.floor(tenths / 600) + ":" + String(Math.floor(tenths / 10) % 60).padStart(2, "0")
                      + Qt.locale().decimalPoint + tenths % 10
                color: view.theme.text
                font.pixelSize: 16
                font.weight: Font.Medium
            }
        }
        Controls.AbstractButton {
            anchors.centerIn: parent
            height: parent.height
            width: Math.min(parent.width - 150, 140)
            enabled: !view.closing
            text: qsTr("Cancel")
            contentItem: Text {
                text: parent.text
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: view.theme.accent
                font.pixelSize: 16
                font.weight: Font.Medium
                fontSizeMode: Text.HorizontalFit
            }
            onClicked: view.finish(false)
        }
        Controls.AbstractButton {
            id: recordButton
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: -6
            width: 66
            height: width
            padding: 19
            text: qsTr("Send")
            contentItem: RecordingButtonIcon {
                recordSource: "resources/video-note.svg"
                showSend: !view.held
                tint: view.theme.background
                iconSize: 28
            }
            enabled: !view.held && !view.closing && capture.duration >= 400
            opacity: view.held ? 1 : enabled ? 1 : 0.35
            visible: !view.warning
            background: Rectangle { radius: width / 2; color: view.theme.accent }
            onClicked: view.finish(true)
        }
    }
}
