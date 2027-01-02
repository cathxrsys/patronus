pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import QtMultimedia

Item {
    id: view
    required property var bridge
    required property bool foreground
    required property real inset
    required property real topInset
    property bool photosOnly: false
    signal captured(string path)
    signal failed(string message)
    property bool video: false
    property bool savingPhoto: false
    property bool savingVideo: false
    property bool finalizing: false
    readonly property bool recording: recorder.recorderState === MediaRecorder.RecordingState
    readonly property bool busy: savingPhoto || savingVideo
    readonly property bool sound: microphone.status === Qt.PermissionStatus.Granted
    readonly property int seconds: Math.floor(recorder.duration / 1000)

    // Both dimensions of 720p are whole 16-pixel codec blocks. In portrait
    // playback any untrimmed bottom padding would appear at the left edge.
    // Use a native camera stream, with no scaling or change to still photos.
    readonly property var recordingFormat: {
        if (video) {
            for (const format of camera.cameraDevice.videoFormats) {
                if (format.resolution.width === 1280 && format.resolution.height === 720
                        && format.maxFrameRate >= 24)
                    return format
            }
        }
        return null
    }
    Binding {
        when: !!view.recordingFormat
        camera.cameraFormat: view.recordingFormat
    }

    function finishVideo() {
        if (!savingVideo) return
        savingVideo = false
        const path = bridge.recordedPath(recorder.actualLocation)
        if (path && recorder.error === MediaRecorder.NoError) captured(path)
        else failed(qsTr("Could not save video"))
    }

    function shutter() {
        if (recording && !finalizing) {
            finalizing = true
            recorder.stop()
        } else if (!busy && video) {
            savingVideo = true
            if (!bridge.recordVideo(recorder)) {
                savingVideo = false
                failed(qsTr("Could not save video"))
            }
        } else if (!busy && capture.readyForCapture) {
            const path = bridge.cameraPath()
            savingPhoto = true
            if (!path || capture.captureToFile(path) < 0)
                failed(qsTr("Could not save photo"))
        }
    }

    onForegroundChanged: if (!foreground && recording) shutter()
    MediaDevices { id: devices }
    MicrophonePermission { id: microphone }
    AudioInput { id: audio }
    CaptureSession {
        videoOutput: live
        audioInput: view.video && view.sound ? audio : null
        camera: Camera {
            id: camera
            active: view.foreground || view.busy
            onErrorOccurred: view.failed(qsTr("Camera unavailable"))
        }
        imageCapture: ImageCapture {
            id: capture
            onImageSaved: (id, path) => view.captured(path)
            onErrorOccurred: view.failed(qsTr("Could not save photo"))
        }
        recorder: MediaRecorder {
            id: recorder
            onRecorderStateChanged: state => {
                // StoppedState is emitted after the container has been finalized.
                if (state === MediaRecorder.StoppedState && view.savingVideo)
                    Qt.callLater(view.finishVideo)
            }
            onErrorOccurred: {
                view.savingVideo = false
                view.failed(qsTr("Could not save video"))
            }
        }
    }
    VideoOutput {
        id: live
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
    }

    ContinuousRectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: view.topInset + 14
        visible: view.video && (view.recording || view.finalizing || !view.sound)
        color: view.recording && !view.finalizing ? "#c72a38" : "#99000000"
        width: statusText.implicitWidth + 26
        height: 36
        radius: 18
        Text {
            id: statusText
            anchors.centerIn: parent
            color: "white"
            font.family: "Roboto"
            font.bold: true
            text: view.finalizing ? qsTr("Saving video…")
                                 : view.recording ? String(Math.floor(view.seconds / 60)).padStart(2, "0")
                                   + ":" + String(view.seconds % 60).padStart(2, "0")
                                 : qsTr("Video without sound")
        }
    }

    component CameraButton: Rectangle {
        id: button
        required property url icon
        required property string title
        Accessible.name: title
        Accessible.role: Accessible.Button
        signal tapped()
        anchors.verticalCenter: parent.verticalCenter
        width: 68
        height: 68
        radius: 34
        color: touch.pressed ? "#cc000000" : "#80000000"
        opacity: enabled ? 1 : 0.4
        ColorImage {
            anchors.centerIn: parent
            width: 30
            height: 30
            source: button.icon
        }
        MouseArea { id: touch; anchors.fill: parent; onClicked: button.tapped() }
    }

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: view.inset + 18
        width: Math.min(360, parent.width - 32)
        height: 80
        CameraButton {
            anchors.left: parent.left
            title: qsTr("Flip")
            icon: "resources/flip-camera.svg"
            enabled: !view.busy && devices.videoInputs.length > 1
            onTapped: {
                const inputs = devices.videoInputs
                // Prefer the opposite facing direction over another lens on the same side.
                const current = camera.cameraDevice
                for (const device of inputs) {
                    if (device.position !== current.position) {
                        camera.cameraDevice = device
                        return
                    }
                }
                for (let i = 0; i < inputs.length; ++i) {
                    if (String(inputs[i].id) === String(current.id)) {
                        camera.cameraDevice = inputs[(i + 1) % inputs.length]
                        return
                    }
                }
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 76
            height: width
            radius: width / 2
            color: "#55000000"
            border.width: 4
            border.color: "white"
            enabled: (view.recording && !view.finalizing) || (!view.busy && camera.active && (view.video || capture.readyForCapture))
            opacity: enabled ? 1 : 0.5
            Rectangle {
                anchors.centerIn: parent
                width: view.recording ? 30 : 60
                height: width
                radius: view.recording ? 6 : 30
                color: view.video ? "#ff3847" : "white"
            }
            MouseArea { anchors.fill: parent; onClicked: view.shutter() }
        }
        CameraButton {
            anchors.right: parent.right
            visible: !view.photosOnly
            title: view.video ? qsTr("Photo") : qsTr("Video")
            icon: view.video ? "resources/camera.svg" : "resources/video-camera.svg"
            enabled: !view.busy
            onTapped: {
                view.video = !view.video
                if (view.video && microphone.status === Qt.PermissionStatus.Undetermined)
                    microphone.request()
            }
        }
    }
}
