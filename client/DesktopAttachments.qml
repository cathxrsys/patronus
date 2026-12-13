pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Material
import QtQuick.Effects
import QtMultimedia

Popup {
    id: popup
    required property var host
    required property var glass
    property string server
    property string contact
    property bool mediaMode: false
    property var entries: []
    property int playingIndex: -1
    readonly property bool compact: !mediaMode || asFiles.checked
    readonly property color ink: host.theme.text
    readonly property color accent: host.theme.accent
    readonly property color surface: host.theme.background
    readonly property color muted: Qt.alpha(ink, 0.6)
    readonly property int gutter: 26
    readonly property int mediaHeight: entries.length === 1 ? 224 : Math.round(availableWidth / 2)
    function previewSize(item) {
        return compact ? (item.isMedia ? 64 : 44) : mediaHeight
    }
    signal addRequested()
    signal sendRequested(var paths, bool asFiles, string caption)

    function present(serverId, peer, items, media, draft) {
        if (!items.length) return
        if (visible) {
            if (server !== serverId || contact !== peer || mediaMode !== media) return
            entries = entries.concat(Array.from(items))
            Qt.callLater(() => list.positionViewAtEnd())
            return
        }
        server = serverId
        contact = peer
        mediaMode = media
        asFiles.checked = false
        entries = Array.from(items)
        caption.setDraft(draft)
        open()
    }

    function removeAt(index) {
        playingIndex = -1
        warning.visible = false
        if (entries.length === 1) {
            close()
            return
        }
        entries = entries.filter((_, i) => i !== index)
    }

    function heading() {
        const n = entries.length
        if (mediaMode && entries.every(item => item.isImage))
            return n === 1 ? qsTr("1 image selected") : qsTr("%n images selected", "", n)
        if (mediaMode && entries.every(item => item.isVideo))
            return n === 1 ? qsTr("1 video selected") : qsTr("%n videos selected", "", n)
        return n === 1 ? qsTr("1 file selected") : qsTr("%n files selected", "", n)
    }

    function submit(text) {
        if (!visible || !entries.length) return
        playingIndex = -1
        sendRequested(entries.map(item => item.path), compact, text)
    }

    function showMissingFile() {
        warning.visible = true
        caption.focusEditor()
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    focus: true
    padding: 0
    leftPadding: gutter
    rightPadding: gutter
    topPadding: 16
    bottomPadding: 8
    width: Math.min(364, host.width - 32)
    height: Math.min(host.height - 32, body.implicitHeight + topPadding + bottomPadding)
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    onOpened: caption.focusEditor()
    onAboutToHide: {
        caption.hideInput()
        playingIndex = -1
    }
    onClosed: {
        entries = []
        caption.clear()
        warning.visible = false
        server = contact = ""
    }

    Overlay.modal: Rectangle { color: Qt.alpha(popup.surface, 0.65) }
    background: Rectangle {
        color: popup.surface
        radius: 16
        PanelBorder { edgeColor: popup.host.messageBubbleRim }
    }

    component Action: AbstractButton {
        id: action
        padding: 7
        implicitWidth: label.implicitWidth + 2 * padding
        implicitHeight: 34
        focusPolicy: Qt.TabFocus
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: null
        contentItem: Text {
            id: label
            text: action.text
            color: popup.accent
            font.family: popup.font.family
            font.pixelSize: 14
            font.weight: Font.Normal
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
        }
    }

    contentItem: ColumnLayout {
        id: body
        spacing: 0
        Text {
            text: popup.heading()
            Layout.fillWidth: true
            Layout.bottomMargin: 20
            elide: Text.ElideRight
            font.family: popup.font.family
            font.weight: Font.Medium
            font.pixelSize: 16
            color: popup.ink
        }

        ListView {
            id: list
            // Leave room inside the clip for the antialiased edge of each circle.
            readonly property int rowInset: popup.compact ? 2 : 0
            Layout.fillWidth: true
            Layout.preferredHeight: popup.entries.reduce((sum, item) => sum + popup.previewSize(item)
                                                         + 2 * rowInset, 0) + Math.max(0, count - 1) * spacing
            Layout.minimumHeight: 48
            Layout.fillHeight: true
            clip: true
            model: popup.entries
            spacing: popup.compact ? 6 : 3
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: PatronusScrollBar { thumbColor: popup.accent }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool playing: popup.playingIndex === index
                readonly property bool audio: modelData.isAudio
                readonly property bool visual: modelData.isMedia
                readonly property url fileUrl: popup.host.toLocalFileUrl(modelData.path)
                width: list.width
                height: art.height + 2 * list.rowInset
                function togglePlayback() {
                    popup.playingIndex = playing ? -1 : index
                }

                Rectangle {
                    id: art
                    anchors.verticalCenter: parent.verticalCenter
                    width: popup.compact ? height : parent.width
                    height: popup.previewSize(row.modelData)
                    radius: row.visual ? 5 : height / 2
                    antialiasing: true
                    color: row.visual ? popup.host.chatPanelSurface : popup.accent
                    layer.enabled: row.visual
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: mask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1
                    }
                    Rectangle {
                        id: mask
                        anchors.fill: parent
                        radius: art.radius
                        visible: false
                        layer.enabled: true
                    }

                    Image {
                        id: photo
                        anchors.fill: parent
                        asynchronous: true
                        autoTransform: true
                        sourceSize.width: 800
                        fillMode: !popup.compact && popup.entries.length === 1
                                  ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                        source: row.modelData.isImage ? row.fileUrl : ""
                    }
                    ColorImage {
                        anchors.centerIn: parent
                        visible: !row.audio && !row.modelData.isVideo
                                 && (!row.visual || photo.status === Image.Error)
                        width: 26
                        height: width
                        source: popup.host.fileTypeIcon(row.modelData.name)
                        accentColor: row.visual ? popup.ink : popup.surface
                    }
                    Loader {
                        anchors.fill: parent
                        active: popup.visible && (row.modelData.isVideo || (row.audio && row.playing))
                        sourceComponent: Item {
                            readonly property bool playing: row.playing
                            onPlayingChanged: playing ? media.play() : media.pause()
                            MediaPlayer {
                                id: media
                                source: row.fileUrl
                                videoOutput: video
                                audioOutput: AudioOutput { muted: !row.playing }
                                onMediaStatusChanged: {
                                    if (mediaStatus === MediaPlayer.LoadedMedia) {
                                        if (row.playing) play()
                                        else pause() // Decode the first frame without starting playback.
                                    } else if (mediaStatus === MediaPlayer.EndOfMedia && row.playing) {
                                        position = 0
                                        popup.playingIndex = -1
                                    }
                                }
                            }
                            VideoOutput {
                                id: video
                                anchors.fill: parent
                                fillMode: row.playing && !popup.compact ? VideoOutput.PreserveAspectFit
                                                                    : VideoOutput.PreserveAspectCrop
                            }
                        }
                    }
                    AbstractButton {
                        anchors.centerIn: parent
                        visible: row.audio || row.modelData.isVideo
                        width: Math.min(art.width, 44)
                        height: width
                        padding: 0
                        focusPolicy: Qt.NoFocus
                        Accessible.name: row.playing ? qsTr("Pause") : qsTr("Play")
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            visible: !row.audio
                            radius: width / 2
                            color: Qt.alpha(popup.surface, 0.8)
                        }
                        contentItem: Item {
                            ColorImage {
                                anchors.centerIn: parent
                                width: 21
                                height: width
                                source: row.playing ? "resources/pause.svg" : "resources/play.svg"
                                accentColor: row.audio ? popup.surface : popup.accent
                            }
                        }
                        onClicked: row.togglePlayback()
                    }
                }

                Column {
                    visible: popup.compact
                    anchors.left: art.right
                    anchors.leftMargin: 12
                    anchors.right: remove.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: row.visual ? 10 : 5
                    Text {
                        width: parent.width
                        text: row.modelData.name
                        textFormat: Text.PlainText
                        elide: Text.ElideMiddle
                        color: popup.ink
                        font.family: popup.font.family
                        font.pixelSize: 13
                        font.weight: Font.Normal
                    }
                    Text {
                        text: popup.host.formatFileSize(row.modelData.size)
                              .replace(".", Qt.locale(languageChanger.currentLocale).decimalPoint)
                        color: popup.muted
                        font.family: popup.font.family
                        font.pixelSize: 12
                    }
                }

                AbstractButton {
                    id: remove
                    anchors.right: parent.right
                    anchors.rightMargin: popup.compact ? 0 : 5
                    y: popup.compact ? (row.height - height) / 2 : 5
                    width: 28
                    height: width
                    hoverEnabled: true
                    Accessible.name: qsTr("Remove %1").arg(row.modelData.name)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: width / 2
                        readonly property bool highlighted: remove.hovered || remove.visualFocus
                        color: popup.compact ? (highlighted ? popup.host.theme.minimumAccent : "transparent")
                                             : Qt.alpha(popup.surface, highlighted ? 1 : 0.8)
                    }
                    contentItem: Item {
                        ColorImage {
                            anchors.centerIn: parent
                            width: 14
                            height: width
                            accentColor: popup.compact && !remove.hovered ? popup.muted : popup.accent
                            source: "resources/file-icons/close-thick.svg"
                        }
                    }
                    onClicked: popup.removeAt(row.index)
                }
            }
        }

        CheckBox {
            id: asFiles
            visible: popup.mediaMode
            Layout.topMargin: 12
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            padding: 0
            text: qsTr("Send as files")
            font.family: popup.font.family
            font.pixelSize: 14
            indicator: Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 22
                height: 22
                radius: 3
                color: asFiles.checked ? popup.accent : "transparent"
                border.width: asFiles.checked ? 0 : 2
                border.color: asFiles.hovered || asFiles.visualFocus ? popup.accent : popup.host.theme.lowAccent
                ColorImage {
                    anchors.centerIn: parent
                    visible: asFiles.checked
                    width: 16
                    height: width
                    source: "resources/checked.svg"
                    accentColor: popup.surface
                }
            }
            contentItem: Text {
                leftPadding: 34
                text: asFiles.text
                color: popup.ink
                font: asFiles.font
                verticalAlignment: Text.AlignVCenter
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onToggled: {
                popup.playingIndex = -1
                list.positionViewAtBeginning()
            }
        }
        Text {
            id: warning
            visible: false
            Layout.fillWidth: true
            Layout.topMargin: 8
            wrapMode: Text.Wrap
            text: qsTr("A selected file is no longer available.")
            color: popup.host.theme.redAccent
        }

        AttachmentCaption {
            id: caption
            Layout.fillWidth: true
            Layout.topMargin: popup.mediaMode ? 12 : 16
            host: popup.host
            glass: popup.glass
            backdrop: popup.background
            count: popup.entries.length
            onSend: text => popup.submit(text)
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            Layout.topMargin: 10
            spacing: 8
            Action {
                text: qsTr("Add")
                onClicked: {
                    popup.playingIndex = -1
                    caption.hideInput()
                    popup.addRequested()
                    // The native desktop dialog runs its own event loop.
                    Qt.callLater(() => { if (popup.visible) caption.focusEditor() })
                }
            }
            Item { Layout.fillWidth: true }
            Action { text: qsTr("Cancel"); onClicked: popup.close() }
        }
    }
}
