pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Controls.Material

Popup {
    id: dialog
    required property var host
    required property var account
    required property var glass
    property bool mobile: Platform.isMobile
    property real titleBarHeight: 0
    readonly property var colors: host.theme
    signal saved()
    parent: Overlay.overlay
    y: mobile ? 0 : titleBarHeight
    width: parent.width
    height: parent.height - y
    padding: 0
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    enter: null
    exit: null
    background: null
    Overlay.modal: Rectangle { color: "transparent" }

    // The encoder takes the crop center in source fractions and the ratio
    // of the photo's short side to the length of one side of the crop.
    property real centerX: 0.5
    property real centerY: 0.5
    property real zoom: 1
    property bool saveFailed: false

    function edit(url) {
        centerX = centerY = 0.5
        zoom = mobile ? 1 : 1.7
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

    function setZoom(value) {
        zoom = Math.max(1, Math.min(4, value))
        moveCenter(centerX, centerY)
    }

    function save() {
        if (photo.status !== Image.Ready) return
        if (account.saveAvatarCrop(centerX, centerY, zoom, 0)) {
            saved()
            close()
        } else {
            saveFailed = true
        }
    }

    onClosed: {
        photo.source = ""
        account.discardAvatarSelection()
    }

    contentItem: Item {
        Rectangle {
            id: stage
            anchors.fill: parent
            color: dialog.colors.background
            clip: true
            readonly property real photoHeight: dialog.mobile ? height : height - 122
            readonly property real focusY: dialog.mobile ? height / 2 - 22 : 24 + photoHeight / 2
            readonly property real diameter: dialog.mobile
                ? Math.max(1, Math.min(width * 0.92, height - 140 - dialog.host.safeBottomInset))
                : Math.min(photo.width, photo.height) / dialog.zoom
            readonly property real cropX: dialog.mobile ? width / 2 : photo.x + dialog.centerX * photo.width
            readonly property real cropY: dialog.mobile ? focusY : photo.y + dialog.centerY * photo.height

            // Transparent images are composited onto white by saveAvatarCrop.
            Rectangle {
                anchors.fill: photo
                color: "white"
                visible: photo.status === Image.Ready
            }
            Image {
                id: photo
                objectName: "cropPhoto"
                readonly property real factor: dialog.mobile
                    ? stage.diameter * dialog.zoom / Math.max(1, Math.min(implicitWidth, implicitHeight))
                    : Math.min((stage.width - 48) / Math.max(1, implicitWidth),
                               stage.photoHeight / Math.max(1, implicitHeight))
                width: implicitWidth * factor
                height: implicitHeight * factor
                x: stage.width / 2 - (dialog.mobile ? dialog.centerX : 0.5) * width
                y: stage.focusY - (dialog.mobile ? dialog.centerY : 0.5) * height
                sourceSize: Qt.size(1536, 1536)
                fillMode: Image.PreserveAspectFit
                autoTransform: true
                asynchronous: true
                cache: false
                mipmap: !dialog.mobile
            }

            Canvas {
                anchors.fill: parent
                visible: photo.status === Image.Ready
                readonly property color shade: Qt.alpha(dialog.colors.background, 0.62)
                readonly property color line: dialog.colors.text
                readonly property point center: Qt.point(stage.cropX, stage.cropY)
                readonly property real radius: stage.diameter / 2
                onCenterChanged: requestPaint()
                onRadiusChanged: requestPaint()
                onShadeChanged: requestPaint()
                onLineChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onVisibleChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.fillStyle = shade
                    ctx.beginPath()
                    ctx.rect(0, 0, width, height)
                    ctx.arc(center.x, center.y, radius, 0, 2 * Math.PI, true)
                    ctx.fill()
                    if (!dialog.mobile) {
                        ctx.beginPath()
                        ctx.arc(center.x, center.y, radius, 0, 2 * Math.PI)
                        ctx.strokeStyle = Qt.alpha(line, 0.65)
                        ctx.lineWidth = 1.5
                        ctx.stroke()
                    }
                }
            }

            PinchHandler {
                id: pinch
                target: null
                property real initialZoom: 1
                onActiveChanged: if (active) initialZoom = dialog.zoom
                onActiveScaleChanged: if (active) dialog.setZoom(initialZoom * activeScale)
            }
            WheelHandler {
                target: null
                onWheel: event => dialog.setZoom(dialog.zoom * Math.pow(1.15, event.angleDelta.y / 120))
            }
            MouseArea {
                anchors.fill: parent
                enabled: photo.status === Image.Ready && !pinch.active
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point previous
                onPressed: mouse => previous = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    if (!pressed) return
                    // The phone moves the photo, the desktop moves the frame.
                    const sign = dialog.mobile ? -1 : 1
                    dialog.moveCenter(dialog.centerX + sign * (mouse.x - previous.x) / photo.width,
                                      dialog.centerY + sign * (mouse.y - previous.y) / photo.height)
                    previous = Qt.point(mouse.x, mouse.y)
                }
            }
            Repeater {
                model: !dialog.mobile && photo.status === Image.Ready ? 4 : 0
                delegate: MouseArea {
                    id: corner
                    required property int index
                    readonly property int dx: index % 2 ? 1 : -1
                    readonly property int dy: index >= 2 ? 1 : -1
                    property point fixedCorner
                    width: 36
                    height: 36
                    x: stage.cropX + dx * stage.diameter / 2 - width / 2
                    y: stage.cropY + dy * stage.diameter / 2 - height / 2
                    cursorShape: dx === dy ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                    onPressed: fixedCorner = Qt.point(stage.cropX - dx * stage.diameter / 2,
                                                      stage.cropY - dy * stage.diameter / 2)
                    onPositionChanged: mouse => {
                        if (!pressed) return
                        const point = mapToItem(stage, mouse.x, mouse.y)
                        const size = ((point.x - fixedCorner.x) * dx + (point.y - fixedCorner.y) * dy) / 2
                        const limitX = dx > 0 ? photo.x + photo.width - fixedCorner.x : fixedCorner.x - photo.x
                        const limitY = dy > 0 ? photo.y + photo.height - fixedCorner.y : fixedCorner.y - photo.y
                        const shortSide = Math.min(photo.width, photo.height)
                        dialog.zoom = shortSide / Math.max(shortSide / 4, Math.min(size, limitX, limitY))
                        dialog.moveCenter((fixedCorner.x + dx * stage.diameter / 2 - photo.x) / photo.width,
                                          (fixedCorner.y + dy * stage.diameter / 2 - photo.y) / photo.height)
                    }
                    Item {
                        anchors.centerIn: parent
                        width: 4
                        height: 4
                        rotation: (corner.dy > 0 ? 180 : 0) + (corner.dx === corner.dy ? 0 : 90)
                        Rectangle { width: 24; height: 4; color: dialog.colors.text }
                        Rectangle { width: 4; height: 24; color: dialog.colors.text }
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: controls.top
            anchors.bottomMargin: 8
            text: photo.status === Image.Error ? qsTr("Could not open this image.") :
                  dialog.saveFailed ? qsTr("Could not save this image.") : ""
            color: dialog.colors.redAccent
            font.pixelSize: 14
        }

        Item {
            id: controls
            height: dialog.mobile ? 52 : 48
            width: dialog.mobile ? height : buttons.implicitWidth + 18
            x: dialog.mobile ? parent.width - width - 18 : (parent.width - width) / 2
            anchors.bottom: parent.bottom
            anchors.bottomMargin: dialog.mobile ? dialog.host.safeBottomInset + 16 : 18
            MediaBubble {
                anchors.fill: parent
                radius: height / 2
                host: dialog.host
                glass: dialog.glass
                backdrop: stage
                roundButton: dialog.mobile
            }
            Row {
                id: buttons
                anchors.centerIn: parent
                component CropButton: AbstractButton {
                    id: action
                    height: controls.height
                    width: dialog.mobile ? height : label.implicitWidth + 36
                    opacity: !enabled ? 0.4 : down ? 0.65 : 1
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: ContinuousRectangle {
                        radius: height / 2
                        color: action.visualFocus ? dialog.colors.lowestAccent : "transparent"
                    }
                    contentItem: Text {
                        id: label
                        text: action.text
                        visible: !dialog.mobile
                        font.family: dialog.font.family
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        color: action === confirm ? dialog.colors.accent : dialog.colors.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                CropButton {
                    visible: !dialog.mobile
                    text: qsTranslate("Main", "Cancel")
                    onClicked: dialog.close()
                }
                CropButton {
                    id: confirm
                    enabled: photo.status === Image.Ready
                    text: qsTr("Set photo")
                    onClicked: dialog.save()
                    Shape {
                        anchors.centerIn: parent
                        visible: dialog.mobile
                        width: 24
                        height: 24
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: dialog.colors.accent
                            strokeWidth: 2.2
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            startX: 3
                            startY: 12
                            PathLine { x: 21; y: 12 }
                            PathMove { x: 13; y: 4 }
                            PathLine { x: 21; y: 12 }
                            PathLine { x: 13; y: 20 }
                        }
                    }
                }
            }
        }
    }
}
