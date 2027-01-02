pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material

// Place inside a plain field, or alongside a ScrollView to keep the
// handles outside its clip. The gesture area always follows the editor.
// Declare ContextMenu.menu: null on the editor itself so Qt doesn't
// instantiate a second, deferred menu on the first right-click.
Item {
    id: root
    anchors.fill: parent
    z: 2
    visible: Platform.isMobile
    property var editor: parent
    property Flickable viewport
    property var host: Window.window
    property Item backdrop: host?.selectionBackdrop ?? null
    property var clipboardAdapter: null
    property var formatter: null
    property bool message: false
    // The picker edits the document without returning focus to Android's IME.
    property bool emojiPanelOpen: false
    signal messageTapped(point position)
    readonly property bool canFormat: !!formatter && writable && canCopy
    // Flags correspond to textformat::Style in src/textformat.h.
    readonly property var formatActions: !formatter ? [] : [
        {label: qsTranslate("Main", "Bold"), style: 1, shortcut: "Ctrl+B"},
        {label: qsTranslate("Main", "Italic"), style: 2, shortcut: "Ctrl+I"},
        {label: qsTranslate("Main", "Code"), style: 32, shortcut: "Ctrl+E"},
        {label: qsTranslate("Main", "Mono"), style: 16, shortcut: "Ctrl+M"},
        {label: qsTranslate("Main", "Underline"), style: 4, shortcut: "Ctrl+U"},
        {label: qsTranslate("Main", "Strikethrough"), style: 8},
        {label: qsTranslate("Main", "Clear Formatting"), style: 0}
    ]
    signal showKeyboard()

    // Keep copy and cut unavailable while the password reveal button is held.
    readonly property bool masked: editor instanceof TextInput
        && (editor.echoMode !== TextInput.Normal || !!(editor.inputMethodHints & Qt.ImhHiddenText))
    readonly property bool writable: !editor.readOnly
    readonly property bool canCopy: selected && !masked

    function copySelection(cut) {
        if (!canCopy || (cut && !writable)) return
        if (clipboardAdapter) clipboardAdapter.copySelection(cut)
        else if (cut) editor.cut()
        else if (Qt.platform.os === "android") clipboardHelper.setText(editor.selectedText)
        else editor.copy()
        dismiss()
    }

    Component.onCompleted: {
        if (Qt.platform.os === "android")
            editor.inputMethodHints |= Qt.ImhNoTextHandles
    }

    HoverHandler {
        parent: root.editor
        enabled: !root.message && !!root.host?.desktopEditMenu
        cursorShape: Qt.IBeamCursor
    }
    // Text controls can report the caret instead of the click as the
    // context position. Keep that fallback for keyboard requests only.
    TapHandler {
        parent: root.editor
        enabled: !root.message && !!root.host?.desktopEditMenu
        acceptedButtons: Qt.RightButton
        onTapped: point => root.host.desktopEditMenu.openFor(root, point.pressPosition)
    }
    Connections {
        target: root.editor.ContextMenu
        function onRequested(position) {
            // Let the triggering press finish before outside-click handling starts.
            const menu = root.host?.desktopEditMenu
            if (!root.message && menu) Qt.callLater(menu.openFor, root, position)
        }
    }

    onShowKeyboard: {
        if (writable && editor.activeFocus && Qt.platform.os === "android") {
            // A tap in the active field only moves the cursor. Reopening the
            // Android input connection makes SwiftKey recompose the word.
            if (host.lastKeyboardTarget === editor && AndroidSystemUi.keyboardHeight > 0)
                return
            host.lastKeyboardTarget = editor
            AndroidSystemUi.showKeyboardWithHints(editor.inputMethodHints)
        }
    }
    onTrackingChanged: {
        if (Qt.platform.os === "android")
            AndroidSystemUi.setSelectionGesture(editor, tracking)
    }

    readonly property int selectionLength: editor.selectionEnd - editor.selectionStart
    readonly property bool selected: selectionLength > 0
    readonly property bool canSelectAll: selected && selectionLength < editor.length
    readonly property bool draggingSelection: touch.holding || first.pressed || last.pressed
    readonly property bool tracking: touch.pressed || first.pressed || last.pressed
    readonly property bool editing: visible && (editor.activeFocus || emojiPanelOpen) && editor.enabled
    property bool showCaret: false
    readonly property rect startRect: caretRect(editor.selectionStart)
    readonly property rect endRect: caretRect(editor.selectionEnd)

    function caretRect(pos) {
        if (!editing || (!selected && !showCaret)) return Qt.rect(0, 0, 0, 0)
        // TextInput.positionToRectangle omits the field's padding. Use the
        // live cursor as origin so both handles follow alignment and scrolling.
        const cursor = editor.cursorRectangle
        const origin = editor.positionToRectangle(editor.cursorPosition)
        const rect = editor.positionToRectangle(pos)
        return Qt.rect(cursor.x + rect.x - origin.x - (viewport?.contentX ?? 0),
                       cursor.y + rect.y - origin.y - (viewport?.contentY ?? 0),
                       rect.width, rect.height)
    }

    function dismiss() {
        const wasOpen = menu.visible || (editing && selected)
        menu.close()
        showCaret = false
        if (editing && selected) editor.deselect()
        return wasOpen
    }

    function showActions() {
        if (!editing) return
        showCaret = !selected
        if (canCopy || canSelectAll
                || (writable && (editor.canPaste || editor.canUndo || editor.canRedo)))
            menu.open()
    }

    onEditingChanged: {
        if (editing && host) host.activeSelection = root
        else if (host?.activeSelection === root) host.activeSelection = null
        if (!editing) {
            menu.close()
            showCaret = false
        }
    }
    // SwiftKey can take the word under the cursor back into composition.
    // Qt then reports it as preedit instead of committed text, in separate
    // notifications. Compare the visible text after the input event.
    readonly property string documentText: {
        if (message) return ""
        if (editor instanceof TextInput) return editor.displayText
        const text = editor.text
        const preedit = editor.preeditText
        if (!preedit.length) return text
        const pos = editor.cursorPosition
        return text.slice(0, pos) + preedit + text.slice(pos)
    }
    readonly property bool actionsVisible: showCaret || menu.visible
    property string textAtGesture: ""
    onActionsVisibleChanged: textAtGesture = actionsVisible ? documentText : ""
    onDocumentTextChanged: if (actionsVisible) Qt.callLater(checkForEdit)
    function checkForEdit() {
        if (!actionsVisible || documentText === textAtGesture) return
        menu.close()
        showCaret = false
    }
    // A caret-only menu must survive IME notifications with an empty range.
    onSelectedChanged: if (!selected && !tracking && !showCaret) menu.close()

    MouseArea {
        id: touch
        parent: root.editor
        z: 1
        anchors.fill: parent
        visible: root.visible
        enabled: root.enabled
        pressAndHoldInterval: 450
        preventStealing: holding
        property bool holding: false
        property int wordStart
        property int wordEnd

        function place(mouse) {
            if (root.editor.activeFocus && root.editor.inputMethodComposing) InputMethod.commit()
            if (!root.emojiPanelOpen) root.editor.forceActiveFocus(Qt.MouseFocusReason)
            const pos = root.editor.positionAt(mouse.x, mouse.y)
            if (root.selected || pos !== root.editor.cursorPosition)
                root.editor.select(pos, pos)
        }
        function selectWord(mouse) {
            holding = true
            place(mouse)
            // Beyond the end of a line offer paste at the caret.
            const rect = root.editor.cursorRectangle
            const emoji = root.emojiPanelOpen && root.clipboardAdapter
                ? root.clipboardAdapter.emojiRangeAt(mouse.x - root.editor.leftPadding,
                                                    mouse.y - root.editor.topPadding) : []
            if (root.masked) root.editor.selectAll()
            else if (emoji.length) root.editor.select(emoji[0], emoji[1])
            else if (Math.abs(mouse.x - rect.x) < rect.height)
                root.editor.selectWord()
            wordStart = root.editor.selectionStart
            wordEnd = root.editor.selectionEnd
            root.showActions()
        }
        onPressed: {
            holding = false
            menu.closeForPress()
        }
        onPressAndHold: mouse => selectWord(mouse)
        onDoubleClicked: mouse => selectWord(mouse)
        onPositionChanged: mouse => {
            if (!holding) return
            const pos = root.editor.positionAt(mouse.x, mouse.y)
            if (pos < wordStart) root.editor.select(wordEnd, pos)
            else root.editor.select(wordStart, Math.max(wordEnd, pos))
        }
        onReleased: mouse => {
            if (holding) {
                holding = false
                return
            }
            if (!contains(Qt.point(mouse.x, mouse.y))) return
            if (root.message) {
                if (!root.dismiss()) root.messageTapped(Qt.point(mouse.x, mouse.y))
                return
            }
            place(mouse)
            root.showCaret = root.editor.length > 0 || root.editor.preeditText.length > 0
            if (root.writable && !root.emojiPanelOpen) root.showKeyboard()
        }
        onCanceled: holding = false
    }

    Timer {
        interval: 4000
        running: root.showCaret && !menu.visible && !root.tracking
        onTriggered: root.showCaret = false
    }

    component Handle: MouseArea {
        id: handle
        required property bool start
        readonly property rect caret: start ? root.startRect : root.endRect
        readonly property int side: !root.selected ? 0 : start ? -1 : 1
        property point offset
        property int anchorPosition
        readonly property real diameter: 20
        readonly property real overlap: 5
        width: 44
        height: 40
        x: caret.x - width / 2 + side * diameter / 2
        y: caret.y + caret.height - overlap
        visible: root.editing && (pressed || ((root.selected || (!start && root.showCaret))
                 && caret.y + caret.height > 0 && caret.y < root.height))
        preventStealing: true
        onPressed: mouse => {
            menu.closeForPress()
            if (root.editor.inputMethodComposing) InputMethod.commit()
            anchorPosition = start ? root.editor.selectionEnd : root.editor.selectionStart
            offset = Qt.point(mouse.x + x - caret.x, mouse.y + y - caret.y - caret.height / 2)
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            // Keep targeting this visual line until the finger deliberately
            // crosses into the next one. Recenter after each line change.
            const center = caret.y + caret.height / 2
            const finger = y + mouse.y - offset.y
            const stay = root.editor instanceof TextInput
                      || Math.abs(finger - center) < Math.max(20, caret.height * 0.9)
            const point = root.mapToItem(root.editor, x + mouse.x - offset.x, stay ? center : finger)
            // Outside the document positionAt returns a fixed endpoint.
            // Keep the horizontal coordinate live even over the keyboard.
            if (!stay) {
                const edge = root.editor.positionToRectangle(finger < center ? 0 : root.editor.length)
                const lineY = edge.y + edge.height / 2
                point.y = finger < center ? Math.max(point.y, lineY) : Math.min(point.y, lineY)
            }
            const pos = root.editor.positionAt(point.x, point.y)
            if (!root.selected) root.editor.cursorPosition = pos
            else if (start ? pos < anchorPosition : pos > anchorPosition)
                root.editor.select(anchorPosition, pos)
        }
        onReleased: root.showActions()
        onCanceled: root.showActions()

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: handle.diameter
            height: width
            radius: width / 2
            // Point the square corner up for the caret, inward for a range.
            rotation: handle.side === 0 ? 45 : 0
            y: handle.overlap + (handle.side === 0 ? radius * (Math.SQRT2 - 1) : 0)
            antialiasing: true
            topRightRadius: handle.side < 0 ? 0 : radius
            topLeftRadius: handle.side >= 0 ? 0 : radius
            color: root.message ? root.host.theme.accent : root.editor.selectionColor
            border.width: 1
            border.color: root.host?.theme?.background ?? root.editor.selectedTextColor
        }
    }
    // Message handles can extend onto a status row or the next bubble.
    // Keep their hit areas above the list and outside its swipe handlers.
    Item {
        id: handleLayer
        readonly property bool floating: root.editing && ((root.message && root.selected)
            || (root.emojiPanelOpen && (root.selected || root.showCaret)))
        parent: !floating ? root : root.emojiPanelOpen ? root.Overlay.overlay : root.Window.contentItem
        z: floating ? 1000 : 0
        function positionHandles() {
            if (!parent) return
            const origin = root.mapToItem(parent, 0, 0)
            x = origin.x
            y = origin.y
        }
        onParentChanged: positionHandles()
        // Follow actual scrolling without requesting frames while idle.
        Connections {
            target: handleLayer.floating ? root.Window.window : null
            function onAfterAnimating() { handleLayer.positionHandles() }
        }
        Handle { id: first; start: true }
        Handle { id: last; start: false }
    }

    Popup {
        id: menu
        objectName: "selectionMenu"
        // Android can dispatch a secondary press inside the editor during
        // a hold. Only a press outside the field should auto-dismiss.
        closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape
        focus: false
        padding: 4
        margins: 6
        x: (root.startRect.x + root.endRect.x - width) / 2
        y: Math.max(0, root.startRect.y) - height - 8
        width: Math.min(Math.max(root.canFormat ? 184 : 0, actions.implicitWidth + 2 * padding), (root.Overlay.overlay?.width ?? root.width) - 12)
        readonly property real availableAbove: root.mapToItem(root.Overlay.overlay, 0,
            Math.max(0, root.startRect.y)).y - 70
        property bool formatting: false
        onClosed: formatting = false
        property real reveal: root.canFormat && formatting ? 1 : 0
        Behavior on reveal {
            enabled: menu.visible
            NumberAnimation { duration: 185; easing.type: Easing.OutCubic }
        }
        // Keep the action strip still while the options unfold above it.
        readonly property real formatHeight: Math.round(reveal *
            Math.min(8 + root.formatActions.length * 40, Math.max(48, availableAbove)))
        height: 48 + formatHeight + Math.round(6 * reveal)
        topPadding: height - 44
        transformOrigin: Item.BottomLeft
        enter: MenuTransition {}
        // A press in the editor moves the caret on release. Hide the popup
        // first so it can't shrink to the caret actions during the fade-out.
        exit: MenuTransition { closing: true }
        function closeForPress() {
            if (!visible) return
            const fadeOut = exit
            exit = null
            close()
            exit = fadeOut
        }
        background: Loader {
            active: menu.visible
            sourceComponent: Item {
                component Panel: MediaBubble {
                    host: root.host
                    glass: root.host.selectionGlass
                    backdrop: root.backdrop
                    radius: 16
                }
                Panel {
                    width: parent.width
                    height: 48
                    anchors.bottom: parent.bottom
                }
                Panel {
                    objectName: "formatMenu"
                    visible: menu.formatHeight > 8
                    enabled: menu.formatting
                    opacity: menu.reveal
                    anchors.left: parent.left
                    width: Math.min(184, parent.width)
                    height: menu.formatHeight
                    Flickable {
                        id: formatList
                        anchors.fill: parent
                        anchors.margins: 4
                        clip: true
                        contentHeight: formatColumn.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollIndicator.vertical: ScrollIndicator {}
                        Column {
                            id: formatColumn
                            width: formatList.width
                            Repeater {
                                model: root.formatActions
                                delegate: AbstractButton {
                                    id: option
                                    required property var modelData
                                    objectName: text
                                    text: modelData.label
                                    width: formatColumn.width
                                    height: 40
                                    focusPolicy: Qt.NoFocus
                                    leftPadding: 14
                                    rightPadding: 12
                                    contentItem: Text {
                                        text: option.text
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                        color: root.message ? root.host.theme.accent : root.editor.selectionColor
                                        font.pixelSize: 14
                                        font.bold: option.modelData.style === 1
                                        font.italic: option.modelData.style === 2
                                        font.underline: option.modelData.style === 4
                                        font.strikeout: option.modelData.style === 8
                                        font.family: option.modelData.style === 16 ? "JetBrains Mono" : "Roboto"
                                    }
                                    background: ContinuousRectangle {
                                        radius: 12
                                        color: root.message ? root.host.theme.accent : root.editor.selectionColor
                                        opacity: option.down ? 0.18 : 0
                                    }
                                    onClicked: {
                                        if (root.canFormat) root.formatter.toggleFormat(modelData.style)
                                        menu.close()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        onAboutToShow: contentItem.contentX = 0
        contentItem: Flickable {
            id: actionStrip
            clip: true
            contentWidth: actions.implicitWidth
            boundsBehavior: Flickable.StopAtBounds
            Row {
                id: actions
                component EditAction: AbstractButton {
                    id: button
                    objectName: text
                    focusPolicy: Qt.NoFocus
                    height: 40
                    property bool expandable: false
                    width: label.implicitWidth + 24
                    contentItem: Text {
                        id: label
                        text: button.text
                        rightPadding: button.expandable ? 18 : 0
                        color: root.message ? root.host.theme.accent : root.editor.selectionColor
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    background: ContinuousRectangle {
                        radius: 12
                        color: root.message ? root.host.theme.accent : root.editor.selectionColor
                        opacity: button.down ? 0.18 : 0
                    }
                }
                EditAction {
                    objectName: "formatting"
                    text: qsTranslate("Main", "Format")
                    expandable: true
                    visible: root.canFormat
                    ColorImage {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 16
                        height: 16
                        source: "resources/chevron-down.svg"
                        rotation: 180 * (1 - menu.reveal)
                        accentColor: root.editor.selectionColor
                    }
                    onClicked: menu.formatting = !menu.formatting
                }
                EditAction {
                    text: qsTranslate("Main", "Cut")
                    visible: root.canCopy && root.writable
                    onClicked: root.copySelection(true)
                }
                EditAction {
                    text: qsTranslate("Main", "Copy")
                    visible: root.canCopy
                    onClicked: root.copySelection(false)
                }
                EditAction {
                    text: qsTranslate("Main", "Paste")
                    visible: menu.visible && root.writable && root.editor.canPaste
                    onClicked: {
                        root.editor.paste()
                        root.dismiss()
                        if (root.writable && !root.emojiPanelOpen) root.showKeyboard()
                    }
                }
                EditAction {
                    text: qsTranslate("Main", "Select All")
                    visible: root.canSelectAll
                    onClicked: {
                        root.editor.selectAll()
                        root.showActions()
                    }
                }
                EditAction {
                    text: qsTranslate("Main", "Undo")
                    visible: root.writable && root.editor.canUndo
                    onClicked: { menu.close(); root.editor.undo() }
                }
                EditAction {
                    text: qsTranslate("Main", "Redo")
                    visible: root.writable && root.editor.canRedo
                    onClicked: { menu.close(); root.editor.redo() }
                }
            }
        }
    }
}
