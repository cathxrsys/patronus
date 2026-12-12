pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import App.Ui 1.0

Item {
    id: bar
    required property var host
    required property var glass
    required property Item backdrop
    required property bool immediate
    required property int count
    signal send(string caption)

    readonly property bool emojiOpen: picker.visible
    readonly property real keyboard: AndroidSystemUi.animatedKeyboardInsets ? AndroidSystemUi.keyboardHeight : 0
    readonly property real inset: Math.max(keyboard, emojiOpen
        ? picker.height + host.emojiPanelBottom + host.emojiPanelGap - host.bottomInsetTrim : 0)
    property real reveal: immediate || captionInput.activeFocus || emojiOpen || captionInput.length ? 1 : 0
    Behavior on reveal { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    height: Math.max(46, Math.min(120, captionInput.implicitHeight + 8))

    function hideInput() {
        if (picker.visible) picker.close()
        captionInput.focus = false
        Qt.inputMethod.hide()
    }
    function clear() {
        hideInput()
        captionInput.clear()
    }
    function submit() {
        // Preserve the text still under composition (including a mid-line edit).
        const pos = captionInput.cursorPosition
        const caption = captionInput.preeditText.length
                ? emotes.expandedText(0, pos) + captionInput.preeditText + emotes.expandedText(pos, captionInput.length)
                : emotes.plainText
        Qt.inputMethod.commit()
        hideInput()
        send(caption.trim())
    }
    function showKeyboard() {
        if (picker.visible) return
        captionInput.forceActiveFocus()
        Qt.callLater(() => {
            if (!captionInput.activeFocus || !bar.visible) return
            bar.host.lastKeyboardTarget = captionInput
            AndroidSystemUi.showKeyboardWithHints(captionInput.inputMethodHints)
        })
    }

    WallpaperGlass {
        anchors.fill: parent
        visible: bar.visible && bar.glass.active
        preferences: bar.glass
        backdropItem: bar.backdrop
        sampleOrigin: bar.parent.mapToItem(bar.backdrop, bar.x, bar.y)
        cornerRadius: 23
        backdrop: bar.host.theme.background
    }
    GlassFieldSurface {
        anchors.fill: parent
        radius: 23
        baseColor: bar.host.chatPanelSurface
        edgeColor: bar.host.glassBorderColor
        color: bar.glass.active ? "transparent" : baseColor
    }
    MouseArea { anchors.fill: parent; onClicked: bar.showKeyboard() }
    Item {
        anchors.fill: parent
        clip: true
        BottomButton {
            x: 2 - 46 * (1 - bar.reveal)
            opacity: bar.reveal
            width: 42
            height: 46
            anchors.bottom: parent.bottom
            icon.source: bar.emojiOpen ? "resources/keyboard.svg" : "resources/smile.svg"
            icon.width: 26
            icon.height: 26
            icon.color: bar.host.theme.accent
            focusPolicy: Qt.NoFocus
            onClicked: {
                if (picker.visible) {
                    picker.switchToKeyboard(captionInput)
                } else {
                    Qt.inputMethod.commit()
                    captionInput.focus = false
                    Qt.inputMethod.hide()
                    picker.open()
                    captionInput.cursorVisible = true
                }
            }
        }
        ScrollView {
            id: scroll
            anchors.fill: parent
            anchors.leftMargin: 16 + 28 * bar.reveal
            anchors.rightMargin: 16 + 34 * bar.reveal
            anchors.topMargin: 4
            anchors.bottomMargin: 4
            contentWidth: width
            clip: true
            TextArea {
                id: captionInput
                width: scroll.width
                padding: 0
                leftPadding: 0
                rightPadding: 0
                topPadding: 9
                bottomPadding: 9
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                inputMethodHints: Qt.ImhMultiLine
                font: Fonts.emoji("Roboto", 15, Font.Normal)
                color: bar.host.theme.accent
                cursorDelegate: captionCaret.cursorDelegate
                background: null
                // Material's floating placeholder is tied to its background.
                // Keep the hint inline like the chat composer, even on focus.
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    visible: !captionInput.length && !captionInput.preeditText.length
                    text: qsTr("Add a caption…")
                    color: bar.host.theme.lowAccent
                    font.family: "Roboto"
                    font.pixelSize: 14
                    elide: Text.ElideRight
                }
                onReleased: {
                    if (!bar.emojiOpen && selectionStart === selectionEnd && !inputMethodComposing) {
                        bar.showKeyboard()
                    }
                }
                EmoteEditor {
                    id: emotes
                    editor: captionInput
                    pixelSize: captionInput.font.pixelSize
                    playing: bar.visible && !AndroidSystemUi.keyboardAnimating
                }
                onInputMethodComposingChanged: if (!inputMethodComposing) Qt.callLater(emotes.refresh)
            }
        }
        EmojiCaret {
            id: captionCaret
            anchors.fill: scroll
            visible: bar.emojiOpen
            editor: captionInput
        }
        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 3 - 46 * (1 - bar.reveal)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            width: 40
            height: width
            radius: 20
            opacity: bar.reveal
            color: bar.host.theme.accent
            ColorImage {
                anchors.centerIn: parent
                width: 24
                height: 24
                accentColor: bar.host.theme.background
                source: "resources/send.svg"
            }
            MouseArea { anchors.fill: parent; onClicked: bar.submit() }
        }
    }
    Rectangle {
        visible: bar.count > 1 && bar.reveal > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: -5
        width: Math.max(20, counter.implicitWidth + 8)
        height: 20
        radius: 10
        color: bar.host.theme.background
        border.color: bar.host.theme.accent
        Text {
            id: counter
            anchors.centerIn: parent
            color: bar.host.theme.accent
            font.pixelSize: 11
            text: bar.count
        }
    }
    EmojiPicker {
        id: picker
        keyboardInMotion: AndroidSystemUi.keyboardAnimating
        parent: bar.host.contentItem
        x: 8
        width: parent.width - 16
        height: Math.min(parent.height * 0.55, Math.max(220, bar.host.lastKnownKeyboardHeight || 280))
        y: parent.height - height - bar.host.safeBottomInset - bar.host.emojiPanelBottom
        onPicked: emoji => {
            const pos = captionInput.selectionStart
            if (captionInput.selectionEnd > pos) captionInput.remove(pos, captionInput.selectionEnd)
            captionInput.insert(pos, emoji)
            captionInput.cursorPosition = pos + emoji.length
            captionInput.cursorVisible = true
        }
    }
}
