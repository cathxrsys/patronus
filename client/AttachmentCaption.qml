pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import App.Ui 1.0

Item {
    id: bar
    required property var host
    required property var glass
    required property Item backdrop
    property Item emojiBackdrop: backdrop
    required property int count
    property bool allowSecret: false
    property Item hintPreview
    signal send(string caption, int seconds)

    readonly property bool emojiOpen: picker.visible
    readonly property real keyboard: AndroidSystemUi.animatedKeyboardInsets ? AndroidSystemUi.keyboardHeight : 0
    readonly property real inset: Platform.isDesktop ? 0 : Math.max(keyboard, emojiOpen
        ? picker.height + host.emojiPanelBottom + host.emojiPanelGap - host.bottomInsetTrim : 0)
    implicitHeight: Math.max(46, Math.min(120, captionInput.implicitHeight + 8))

    function setDraft(text) {
        captionInput.text = text
        captionInput.cursorPosition = captionInput.length
    }

    function hideInput() {
        if (picker.visible) picker.close()
        captionInput.focus = false
        if (Platform.isMobile) Qt.inputMethod.hide()
    }
    function clear() {
        hideInput()
        captionInput.clear()
    }
    function submit(seconds = -1) {
        // Preserve the text still under composition (including a mid-line edit).
        const pos = captionInput.cursorPosition
        const caption = captionInput.preeditText.length
                ? emotes.expandedText(0, pos) + captionInput.preeditText + emotes.expandedText(pos, captionInput.length)
                : emotes.plainText
        Qt.inputMethod.commit()
        hideInput()
        send(caption.trim(), seconds)
    }
    function focusEditor() {
        if (Platform.isMobile && picker.visible) return
        captionInput.forceActiveFocus()
        if (Platform.isDesktop) return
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
    MouseArea { anchors.fill: parent; onClicked: bar.focusEditor() }
    Item {
        anchors.fill: parent
        clip: true
        BottomButton {
            id: smile
            x: 2
            width: 42
            height: 46
            anchors.bottom: parent.bottom
            icon.source: Platform.isMobile && bar.emojiOpen ? "resources/keyboard.svg" : "resources/smile.svg"
            icon.width: 26
            icon.height: 26
            icon.color: bar.host.theme.accent
            focusPolicy: Qt.NoFocus
            onClicked: {
                if (Platform.isDesktop) {
                    bar.focusEditor()
                    picker.visible ? picker.close() : picker.open()
                } else if (picker.visible) {
                    picker.switchToKeyboard(captionInput)
                } else {
                    Qt.inputMethod.commit()
                    captionInput.focus = false
                    Qt.inputMethod.hide()
                    picker.open()
                }
            }
        }
        BottomButton {
            id: secretButton
            visible: bar.allowSecret
            width: 38
            height: 46
            anchors.right: parent.right
            anchors.rightMargin: 46
            anchors.bottom: parent.bottom
            icon.source: "resources/lock.svg"
            icon.width: 21
            icon.height: 21
            icon.color: bar.host.theme.accent
            focusPolicy: Qt.NoFocus
            Accessible.name: qsTr("Send secretly")
            ToolTip {
                id: secretHint
                parent: bar.hintPreview || secretButton
                popupType: Popup.Item
                visible: Platform.isDesktop && secretButton.visible && secretButton.hovered
                         && !secretButton.down && bar.enabled
                delay: 350
                text: secretButton.Accessible.name
                x: bar.hintPreview ? parent.width - width - 8 : (parent.width - width) / 2
                y: bar.hintPreview ? parent.height - height - 8 : -height - 6
                horizontalPadding: 14
                verticalPadding: 9
                contentItem: Text {
                    text: secretHint.text
                    font.family: secretButton.font.family
                    font.pixelSize: 14
                    color: bar.host.theme.accent
                }
                background: MediaBubble {
                    host: bar.host
                    glass: bar.glass
                    backdrop: bar.hintPreview || bar.backdrop
                    glassEnabled: bar.glass.glassBubbles && GraphicsInfo.api !== GraphicsInfo.Software
                }
            }
            onClicked: {
                secretHint.close()
                bar.hideInput()
                bar.host.confirmSecretSend(bar)
            }
        }
        ScrollView {
            id: scroll
            anchors.fill: parent
            anchors.leftMargin: 44
            anchors.rightMargin: secretButton.visible ? 86 : 50
            anchors.topMargin: 4
            anchors.bottomMargin: 4
            contentWidth: width
            clip: true
            ScrollBar.vertical: PatronusScrollBar {
                parent: scroll
                x: scroll.mirrored ? 0 : scroll.width - width
                y: scroll.topPadding
                height: scroll.availableHeight
                thumbColor: bar.host.theme.accent
            }
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            TextArea {
                id: captionInput
                ContextMenu.menu: null
                width: scroll.width
                padding: 0
                leftPadding: 0
                rightPadding: Platform.isDesktop ? 8 : 0
                topPadding: 9
                bottomPadding: 9
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                inputMethodHints: Qt.ImhMultiLine
                persistentSelection: Platform.isMobile
                selectionColor: bar.host.theme.accent
                selectedTextColor: bar.host.theme.background
                font: Fonts.emoji("Roboto", 15, Font.Normal)
                color: bar.host.theme.accent
                cursorDelegate: captionCaret.cursorDelegate
                background: null
                Binding {
                    when: Platform.isDesktop
                    captionInput.selectByMouse: true
                }
                Keys.onPressed: event => {
                    if (Platform.isDesktop && !inputMethodComposing
                            && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                            && !(event.modifiers & Qt.ShiftModifier)) {
                        event.accepted = true
                        bar.submit()
                    }
                }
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
            emojiPanelOpen: Platform.isMobile && bar.emojiOpen
            editor: captionInput
            viewport: scroll.contentItem
            backdrop: bar.backdrop
            clipboardAdapter: emotes
        }
        AbstractButton {
            anchors.right: parent.right
            anchors.rightMargin: 3
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            width: 40
            height: width
            focusPolicy: Platform.isDesktop ? Qt.TabFocus : Qt.NoFocus
            Accessible.name: qsTranslate("DesktopAttachments", "Send")
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 20
                color: bar.host.theme.accent
            }
            contentItem: Item {
                ColorImage {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    accentColor: bar.host.theme.background
                    source: "resources/send.svg"
                }
            }
            onClicked: bar.submit()
        }
    }
    Rectangle {
        visible: bar.count > 1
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
        backdrop: bar.emojiBackdrop
        keyboardInMotion: AndroidSystemUi.keyboardAnimating
        parent: Platform.isDesktop ? smile : bar.host.contentItem
        x: Platform.isDesktop ? (bar.width - width) / 2 - smile.x : 8
        y: Platform.isDesktop ? -height - smile.y - 6
                              : parent.height - height - bar.host.safeBottomInset - bar.host.emojiPanelBottom
        // Desktop uses the picker's native size. Mobile replaces the on-screen keyboard.
        Binding on width {
            when: Platform.isMobile
            value: bar.host.contentItem.width - 16
        }
        Binding on height {
            when: Platform.isMobile
            value: Math.min(bar.host.contentItem.height * 0.55, Math.max(220, bar.host.lastKnownKeyboardHeight || 280))
        }
        onBackspace: emotes.pickerBackspace()
        onPicked: emoji => {
            const pos = captionInput.selectionStart
            if (captionInput.selectionEnd > pos) captionInput.remove(pos, captionInput.selectionEnd)
            captionInput.insert(pos, emoji)
            captionInput.cursorPosition = pos + emoji.length
            if (Platform.isDesktop) bar.focusEditor()
            else captionInput.cursorVisible = true
        }
    }
}
