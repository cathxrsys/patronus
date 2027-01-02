pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts

Item {
    id: bar
    required property var host
    required property var player
    required property var preferences
    required property Item backdrop
    required property string family
    required property string author
    required property string sentAt
    readonly property color secondary: Qt.alpha(host.theme.text, 0.56)
    readonly property bool active: player.playing || player.playbackPaused
    property real seekPreview: -1
    readonly property real progress: seekPreview >= 0 ? seekPreview
        : player.playbackDurationMs > 0 ? player.playbackPositionMs / player.playbackDurationMs : 0
    onActiveChanged: if (!active) speeds.close()
    onVisibleChanged: if (!visible) speeds.close()

    function speedLabel(speed) {
        return String(Math.round(speed * 10) / 10) + "X"
    }

    // Keep touches on the caption from reaching messages under the glass.
    MouseArea { anchors.fill: parent }
    RowLayout {
        anchors.fill: parent
        spacing: 0

        MouseArea {
            Layout.preferredWidth: 34
            Layout.fillHeight: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bar.player.toggleCurrentPlayback()
            Accessible.role: Accessible.Button
            Accessible.name: bar.player.playbackPaused ? qsTr("Play") : qsTr("Pause")
            Accessible.onPressAction: bar.player.toggleCurrentPlayback()
            ColorImage {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: 2
                width: 17
                height: 17
                source: bar.player.playbackPaused ? "resources/play.svg" : "resources/pause.svg"
                accentColor: bar.host.theme.accent
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            Text {
                id: authorLabel
                objectName: "voiceAuthor"
                anchors.verticalCenter: parent.verticalCenter
                // Fractional font metrics can round the assigned width down
                // and elide even a short name such as "You".
                width: Math.max(0, Math.min(Math.ceil(implicitWidth) + 1,
                                             parent.width - timeLabel.width - 4))
                text: bar.author
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: bar.family
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: bar.host.theme.text
            }
            Text {
                id: timeLabel
                anchors.left: authorLabel.right
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(Math.ceil(implicitWidth), Math.max(0, parent.width - 4))
                text: bar.sentAt
                elide: Text.ElideRight
                font.family: bar.family
                font.pixelSize: 14
                color: bar.secondary
            }
        }

        MouseArea {
            Layout.preferredWidth: 36
            Layout.fillHeight: true
            cursorShape: Qt.PointingHandCursor
            pressAndHoldInterval: 350
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    speeds.open()
                    return
                }
                const speed = bar.preferences.speed
                bar.preferences.choose(speed === 1 ? 1.5 : speed === 1.5 ? 2 : 1)
            }
            onPressAndHold: speeds.open()
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Playback speed") + " " + badge.text
            Accessible.onPressAction: speeds.open()
            Rectangle {
                anchors.centerIn: parent
                height: 15
                width: badge.implicitWidth + 7
                radius: 4
                color: "transparent"
                border.width: 1.5
                border.color: badge.color
                Text {
                    id: badge
                    anchors.centerIn: parent
                    text: bar.speedLabel(bar.preferences.speed)
                    font.family: bar.family
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: "white"
                }
            }
        }
        MouseArea {
            Layout.preferredWidth: 34
            Layout.fillHeight: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bar.player.stopPlayback()
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Close")
            Accessible.onPressAction: bar.player.stopPlayback()
            CloseGlyph {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -3
            }
        }
    }

    Rectangle {
        anchors.bottom: parent.bottom
        x: 10
        height: 2
        radius: 1
        color: bar.host.theme.accent
        width: Math.max(0, bar.width - 2 * x) * bar.progress
        Behavior on width {
            enabled: bar.player.playing && bar.seekPreview < 0
            NumberAnimation { duration: 80 }
        }
    }

    Popup {
        id: speeds
        x: bar.width - width
        y: bar.height + 6
        width: Math.min(264, bar.width)
        padding: 12
        focus: true
        transformOrigin: Item.TopRight
        enter: MenuTransition {}
        exit: MenuTransition { closing: true }
        background: MediaBubble {
            host: bar.host
            glass: bar.host.selectionGlass
            glassEnabled: glass.active
            backdrop: bar.backdrop
        }
        contentItem: ColumnLayout {
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: qsTr("Playback speed")
                    color: bar.host.theme.text
                    font.family: bar.family
                    font.pixelSize: 14
                }
                Text {
                    text: bar.speedLabel(speedSlider.value)
                    font.family: bar.family
                    font.pixelSize: 14
                    color: bar.host.theme.accent
                }
            }
            Slider {
                id: speedSlider
                Layout.fillWidth: true
                from: 0.5
                to: 2
                stepSize: 0.1
                snapMode: Slider.SnapAlways
                value: bar.preferences.speed
                Material.accent: bar.host.theme.accent
                Accessible.name: qsTr("Playback speed")
                onMoved: bar.preferences.choose(Math.round(value * 10) / 10)
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 2
                Repeater {
                    model: [0.5, 1, 1.2, 1.5, 2]
                    delegate: ItemDelegate {
                        required property real modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 36
                        padding: 0
                        onClicked: {
                            bar.preferences.choose(modelData)
                            speeds.close()
                        }
                        background: ContinuousRectangle {
                            radius: 10
                            color: Qt.alpha(bar.host.theme.accent, parent.modelData === bar.preferences.speed ? 0.16 : 0.04)
                        }
                        contentItem: Text {
                            text: bar.speedLabel(parent.modelData)
                            font.family: bar.family
                            font.pixelSize: 12
                            color: parent.modelData === bar.preferences.speed ? bar.host.theme.accent : bar.host.theme.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }
        }
    }
}
