pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import App.Ui 1.0

Row {
    id: reactions
    required property string own
    required property string peer
    required property string ownAvatar
    required property string peerAvatar
    required property string peerName
    required property color accent
    required property color base
    required property bool animate
    readonly property int avatarSize: Platform.isMobile ? 22 : 20
    readonly property int emojiSize: avatarSize - 2
    readonly property int avatarOverlap: 8
    required property bool playEntrance
    readonly property bool motion: animate && Application.state === Qt.ApplicationActive
    property bool ready: false
    signal picked(string code)
    signal emptied()

    component ReactionAvatar: Rectangle {
        required property bool mine
        required property bool present
        anchors.verticalCenter: parent.verticalCenter
        scale: present ? 1 : 0
        opacity: Math.min(1, scale * 1.5)
        Behavior on scale {
            enabled: reactions.motion
            NumberAnimation {
                duration: present ? 230 : 125
                easing.type: present ? Easing.OutBack : Easing.InQuad
            }
        }
        width: reactions.avatarSize
        height: width
        radius: width / 2
        color: reactions.base
        Text {
            visible: !photo.source.toString().length
            anchors.centerIn: parent
            text: ((parent.mine ? Settings.getTextSetting("firstName", "") : reactions.peerName) || "?").charAt(0)
            font.pixelSize: Platform.isMobile ? 12 : 11
            font.weight: Font.Medium
            color: reactions.accent
        }
        Image {
            id: photo
            anchors.fill: parent
            readonly property string url: parent.mine ? reactions.ownAvatar : reactions.peerAvatar
            readonly property int diameter: Math.round(width * Screen.devicePixelRatio)
            source: url && diameter > 0 ? url + (url.includes("?") ? "&" : "?") + "circle=" + diameter : ""
            smooth: true
        }
        Rectangle {
            visible: !parent.mine && reactions.own === reactions.peer
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.color: Qt.alpha(reactions.accent, 0.14)
        }
    }

    // Keep each chip keyed by emoji so merging two identical reactions
    // doesn't recreate the existing avatar or restart an animated emote.
    ListModel { id: chips }

    function indexOf(code) {
        for (let i = 0; i < chips.count; ++i)
            if (chips.get(i).code === code) return i
        return -1
    }

    function updateChips(enter) {
        for (let i = 0; i < chips.count; ++i) {
            const code = chips.get(i).code
            const mine = code === own
            const theirs = code === peer
            if (mine || theirs)
                chips.set(i, { mine, theirs, leaving: false })
            else
                chips.setProperty(i, "leaving", true)
        }
        for (const code of [own, peer]) {
            if (!code || indexOf(code) >= 0) continue
            chips.insert(code === own ? 0 : chips.count, {
                code, mine: code === own, theirs: code === peer,
                leaving: false, pop: enter && motion
            })
        }
    }

    function retire(code) {
        const i = indexOf(code)
        if (i < 0 || !chips.get(i).leaving) return
        chips.remove(i)
        if (chips.count === 0) emptied()
    }

    Component.onCompleted: {
        updateChips(playEntrance)
        ready = true
    }
    onOwnChanged: if (ready) updateChips(true)
    onPeerChanged: if (ready) updateChips(true)

    Repeater {
        model: chips
        delegate: Item {
            id: slot
            required property string code
            required property bool mine
            required property bool theirs
            required property bool leaving
            required property bool pop
            required property int index
            property real progress: 1
            readonly property real gap: index > 0 ? 4 : 0
            width: (chip.width + gap) * progress
            height: chip.height * progress
            anchors.verticalCenter: parent.verticalCenter

            function transition() {
                reveal.stop()
                dismiss.stop()
                if (!reactions.motion) {
                    progress = leaving ? 0 : 1
                    if (leaving) Qt.callLater(reactions.retire, code)
                    return
                }
                if (leaving) {
                    dismiss.start()
                } else {
                    reveal.start()
                    bounce.restart()
                }
            }
            Component.onCompleted: {
                if (pop) {
                    progress = 0
                    transition()
                }
            }
            onLeavingChanged: transition()
            NumberAnimation {
                id: reveal
                target: slot
                property: "progress"
                to: 1
                duration: 190
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                id: dismiss
                target: slot
                property: "progress"
                to: 0
                duration: 150
                easing.type: Easing.InOutQuad
                onFinished: if (slot.leaving) Qt.callLater(reactions.retire, slot.code)
            }

            AbstractButton {
                id: chip
                readonly property string emote: Emotes.lookup(slot.code).source || ""
                hoverEnabled: false
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                focusPolicy: Qt.NoFocus
                Accessible.name: slot.code
                leftPadding: Platform.isMobile ? 8 : 7
                rightPadding: Platform.isMobile ? 6 : 5
                width: leftPadding + reactions.emojiSize + 4 + reactions.avatarSize + rightPadding
                       + (slot.mine && slot.theirs ? reactions.avatarSize - reactions.avatarOverlap : 0)
                height: Platform.isMobile ? 30 : 26
                x: slot.gap * slot.progress
                anchors.verticalCenter: parent.verticalCenter
                transformOrigin: Item.Left
                scale: slot.progress
                opacity: slot.progress
                Behavior on width {
                    enabled: reactions.motion
                    NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
                }
                onClicked: reactions.picked(slot.code)
                background: ContinuousRectangle {
                    radius: height / 2
                    color: Qt.alpha(Qt.darker(reactions.accent, 1.8), chip.down ? 0.24 : slot.mine ? 0.14 : 0.09)
                    border.color: Qt.alpha(reactions.accent, slot.mine ? 0.06 : 0.04)
                }
                contentItem: Item {
                    Item {
                        id: icon
                        // Leave room for color glyphs that extend past their em
                        // square when the bounce is rendered into a texture.
                        readonly property int bleed: Math.ceil(reactions.emojiSize / 3)
                        x: -bleed
                        width: reactions.emojiSize + 2 * bleed
                        height: width
                        anchors.verticalCenter: parent.verticalCenter
                        layer.enabled: bounce.running || dismiss.running
                        layer.smooth: true
                        SequentialAnimation {
                            id: bounce
                            ParallelAnimation {
                                NumberAnimation { target: icon; property: "scale"; to: 1.35; duration: 115; easing.type: Easing.OutQuad }
                                NumberAnimation { target: icon; property: "rotation"; to: -12; duration: 110; easing.type: Easing.OutQuad }
                            }
                            ParallelAnimation {
                                NumberAnimation { target: icon; property: "scale"; to: 1; duration: 240; easing.type: Easing.OutBack }
                                NumberAnimation { target: icon; property: "rotation"; to: 0; duration: 240; easing.type: Easing.OutBack }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: chip.emote ? "" : slot.code
                            textFormat: Text.PlainText
                            font.family: Fonts.emojiFamily
                            font.pixelSize: reactions.emojiSize
                        }
                        PickerEmote {
                            anchors.centerIn: parent
                            width: reactions.emojiSize
                            height: width
                            source: chip.emote
                            playing: reactions.motion
                        }
                    }
                    ReactionAvatar {
                        mine: true
                        present: slot.mine
                        x: reactions.emojiSize + 4
                    }
                    ReactionAvatar {
                        mine: false
                        present: slot.theirs
                        anchors.right: parent.right
                    }
                }
            }
        }
    }
}
