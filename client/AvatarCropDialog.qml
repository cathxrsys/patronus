import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts

Popup {
    id: dialog
    required property var colors
    required property color rimColor
    signal saved()
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(420, parent.width - 24)
    padding: 18
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    Material.accent: colors.accent
    Overlay.modal: Rectangle { color: "#99000000" }
    background: Rectangle {
        color: dialog.colors.background
        radius: 16
        PanelBorder { edgeColor: dialog.rimColor }
    }

    property real centerX: 0.5
    property real centerY: 0.5
    property int turns: 0
    property bool saveFailed: false

    function edit(url) {
        centerX = centerY = 0.5
        turns = 0
        zoom.value = 1
        saveFailed = false
        photo.source = url
        open()
    }

    function constrain(value, extent) {
        const margin = Math.min(0.5, stage.diameter / (2 * Math.max(1, extent)))
        return Math.max(margin, Math.min(1 - margin, value))
    }

    function moveCenter(x, y) {
        centerX = constrain(x, photo.width)
        centerY = constrain(y, photo.height)
    }

    onClosed: {
        photo.source = ""
        Account.discardAvatarSelection()
    }

    component SaveButton: Button {
        implicitHeight: 42
        font.family: dialog.font.family
        font.pixelSize: 14
        padding: 10
        topInset: 0
        bottomInset: 0
        opacity: enabled ? 1 : 0.45
        contentItem: Text {
            text: parent.text
            font: parent.font
            color: dialog.colors.background
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 8
            color: dialog.colors.accent
            border.color: parent.visualFocus ? dialog.colors.text : dialog.colors.lowAccent
        }
    }

    contentItem: ColumnLayout {
        spacing: 8
        Text {
            text: qsTr("Crop avatar")
            font.family: dialog.font.family
            font.pixelSize: 18
            font.weight: Font.Medium
            color: dialog.colors.accent
        }

        Rectangle {
            id: stage
            readonly property real diameter: Math.min(width, height) * 0.88
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(dialog.availableWidth, Math.max(40, dialog.parent.height - 230))
            color: dialog.colors.background
            clip: true

            Item {
                anchors.fill: parent
                rotation: dialog.turns * 90
                Rectangle {
                    x: stage.width / 2 - dialog.centerX * width
                    y: stage.height / 2 - dialog.centerY * height
                    width: photo.width
                    height: photo.height
                    color: "white"
                    visible: photo.status === Image.Ready
                }
                Image {
                    id: photo
                    x: stage.width / 2 - dialog.centerX * width
                    y: stage.height / 2 - dialog.centerY * height
                    readonly property real factor: stage.diameter * zoom.value /
                                                   Math.max(1, Math.min(implicitWidth, implicitHeight))
                    width: implicitWidth * factor
                    height: implicitHeight * factor
                    sourceSize: Qt.size(1536, 1536)
                    autoTransform: true
                    asynchronous: true
                    cache: false
                    mipmap: !Platform.isAndroid
                }
            }

            Canvas {
                anchors.fill: parent
                readonly property color shade: Qt.alpha(dialog.colors.background, 0.58)
                onShadeChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.fillStyle = shade
                    ctx.beginPath()
                    ctx.rect(0, 0, width, height)
                    ctx.arc(width / 2, height / 2, stage.diameter / 2, 0, 2 * Math.PI, true)
                    ctx.fill()
                    ctx.beginPath()
                    ctx.arc(width / 2, height / 2, stage.diameter / 2, 0, 2 * Math.PI)
                    ctx.strokeStyle = "rgba(255,255,255,0.85)"
                    ctx.lineWidth = 1.5
                    ctx.stroke()
                }
            }

            PinchHandler {
                id: pinch
                target: null
                property real initialZoom: 1
                onActiveChanged: if (active) initialZoom = zoom.value
                onActiveScaleChanged: if (active) zoom.value = Math.max(zoom.from, Math.min(zoom.to, initialZoom * activeScale))
            }

            WheelHandler {
                target: null
                onWheel: event => {
                    zoom.value = Math.max(zoom.from, Math.min(zoom.to, zoom.value * Math.pow(1.15, event.angleDelta.y / 120)))
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: photo.status === Image.Ready && !pinch.active
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point previous
                onPressed: mouse => previous = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    if (!pressed) return
                    const dx = mouse.x - previous.x
                    const dy = mouse.y - previous.y
                    previous = Qt.point(mouse.x, mouse.y)
                    const angle = dialog.turns * Math.PI / 2
                    dialog.moveCenter(dialog.centerX - (dx * Math.cos(angle) + dy * Math.sin(angle)) / photo.width,
                                      dialog.centerY - (dy * Math.cos(angle) - dx * Math.sin(angle)) / photo.height)
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: photo.status === Image.Error ? qsTr("Could not open this image.") :
                  dialog.saveFailed ? qsTr("Could not save this image.") : qsTr("Drag the photo to reposition it.")
            color: dialog.colors.halfAccent
            font.family: dialog.font.family
            font.pixelSize: 13
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: qsTr("Zoom")
                color: dialog.colors.accent
                font.family: dialog.font.family
                font.pixelSize: 14
            }
            Slider {
                id: zoom
                from: 1
                to: 4
                Layout.fillWidth: true
                Accessible.name: qsTr("Zoom")
                onValueChanged: if (photo.status === Image.Ready)
                                    dialog.moveCenter(dialog.centerX, dialog.centerY)
            }
            EntryActionButton {
                colors: dialog.colors
                Layout.fillWidth: false
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                fillColor: "white"
                contentItem: Item {
                    Image {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        sourceSize: Qt.size(36, 36)
                        source: "resources/rotate-clockwise.svg"
                    }
                }
                Accessible.name: qsTr("Rotate clockwise")
                onClicked: dialog.turns = (dialog.turns + 1) % 4
            }
        }

        RowLayout {
            Layout.fillWidth: true
            EntryActionButton {
                colors: dialog.colors
                secondary: true
                Layout.preferredHeight: 44
                font.family: dialog.font.family
                font.pixelSize: 14
                text: qsTranslate("Main", "Cancel")
                onClicked: dialog.close()
            }
            SaveButton {
                Layout.fillWidth: true
                enabled: photo.status === Image.Ready
                text: qsTranslate("Main", "Save")
                onClicked: {
                    if (Account.saveAvatarCrop(dialog.centerX, dialog.centerY, zoom.value, dialog.turns)) {
                        dialog.saved()
                        dialog.close()
                    } else {
                        dialog.saveFailed = true
                    }
                }
            }
        }
    }
}
