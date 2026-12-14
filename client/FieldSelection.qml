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
    signal showKeyboard()

    readonly property bool masked: editor instanceof TextInput && editor.echoMode !== TextInput.Normal
    readonly property bool writable: !editor.readOnly
    readonly property bool canCopy: selected && !masked

    function copySelection(cut) {
        if (!canCopy || (cut && !writable)) return
        if (clipboardAdapter) clipboardAdapter.copySelection(cut)
        else if (cut) editor.cut()
        else editor.copy()
        dismiss()
    }

    Component.onCompleted: {
        if (Qt.platform.os === "android")
            editor.inputMethodHints |= Qt.ImhNoTextHandles
    }

    HoverHandler {
        parent: root.editor
        enabled: !!root.host?.desktopEditMenu
        cursorShape: Qt.IBeamCursor
    }
    // Text controls can report the caret instead of the click as the
    // context position. Keep that fallback for keyboard requests only.
    TapHandler {
        parent: root.editor
        enabled: !!root.host?.desktopEditMenu
        acceptedButtons: Qt.RightButton
        onTapped: point => root.host.desktopEditMenu.openFor(root, point.pressPosition)
    }
    Connections {
        target: root.editor.ContextMenu
        function onRequested(position) {
            // Let the triggering press finish before outside-click handling starts.
            const menu = root.host?.desktopEditMenu
            if (menu) Qt.callLater(menu.openFor, root, position)
        }
    }

    onShowKeyboard: {
        if (writable && editor.activeFocus && Qt.platform.os === "android") {
            // A tap in the active field only moves the cursor. Reopening the
            // Android input connection makes SwiftKey recompose the word.
            if (host.lastKeyboardTarget === editor && AndroidSystemUi.keyboardHeight > 0)
                return
            host.lastKeyboardTarget = editor
            if (masked || (editor.inputMethodHints & Qt.ImhDigitsOnly))
                InputMethod.show()
            else
                AndroidSystemUi.showKeyboardWithHints(editor.inputMethodHints)
        }
    }
    onTrackingChanged: {
        if (Qt.platform.os === "android")
            AndroidSystemUi.setSelectionGesture(editor, tracking)
    }

    readonly property bool selected: editor.selectionStart !== editor.selectionEnd
    readonly property bool tracking: touch.pressed || first.pressed || last.pressed
    readonly property bool editing: visible && editor.activeFocus && editor.enabled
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
        if (canCopy || editor.selectionEnd - editor.selectionStart < editor.length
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
            root.editor.forceActiveFocus(Qt.MouseFocusReason)
            const pos = root.editor.positionAt(mouse.x, mouse.y)
            if (root.selected || pos !== root.editor.cursorPosition)
                root.editor.select(pos, pos)
        }
        function selectWord(mouse) {
            holding = true
            place(mouse)
            // Beyond the end of a line offer paste at the caret.
            const rect = root.editor.cursorRectangle
            if (root.masked) root.editor.selectAll()
            else if (Math.abs(mouse.x - rect.x) < rect.height)
                root.editor.selectWord()
            wordStart = root.editor.selectionStart
            wordEnd = root.editor.selectionEnd
            root.showActions()
        }
        onPressed: {
            holding = false
            menu.close()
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
            place(mouse)
            root.showCaret = root.editor.length > 0 || root.editor.preeditText.length > 0
            if (root.writable) root.showKeyboard()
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
            menu.close()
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
            color: root.editor.selectionColor
            border.width: 1
            border.color: root.host?.theme?.background ?? root.editor.selectedTextColor
        }
    }
    Handle { id: first; start: true }
    Handle { id: last; start: false }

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
        width: Math.min(actions.implicitWidth + 2 * padding, (root.Overlay.overlay?.width ?? root.width) - 12)
        height: 48
        enter: null
        exit: null
        background: Loader {
            active: menu.visible
            sourceComponent: MediaBubble {
                host: root.host
                glass: root.host.selectionGlass
                backdrop: root.backdrop
                radius: 16
            }
        }
        onAboutToShow: contentItem.contentX = 0
        contentItem: Flickable {
            id: actionStrip
            clip: true
            contentWidth: actions.implicitWidth
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.horizontal: ScrollIndicator { active: actionStrip.contentWidth > actionStrip.width }
            Row {
                id: actions
                component EditAction: AbstractButton {
                    id: button
                    objectName: text
                    focusPolicy: Qt.NoFocus
                    height: 40
                    width: label.implicitWidth + 24
                    contentItem: Text {
                        id: label
                        text: button.text
                        color: root.editor.selectionColor
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    background: Rectangle {
                        radius: 12
                        color: root.editor.selectionColor
                        opacity: button.down ? 0.18 : 0
                    }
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
                    visible: root.writable && root.editor.canPaste
                    onClicked: {
                        root.editor.paste()
                        root.dismiss()
                        if (root.writable) root.showKeyboard()
                    }
                }
                EditAction {
                    text: qsTranslate("Main", "Select All")
                    visible: root.editor.selectionEnd - root.editor.selectionStart < root.editor.length
                    onClicked: {
                        root.editor.selectAll()
                        root.showActions()
                    }
                }
                EditAction {
                    text: qsTranslate("Main", "Undo")
                    visible: root.writable && root.editor.canUndo
                    onClicked: root.editor.undo()
                }
                EditAction {
                    text: qsTranslate("Main", "Redo")
                    visible: root.writable && root.editor.canRedo
                    onClicked: root.editor.redo()
                }
            }
        }
    }
}
