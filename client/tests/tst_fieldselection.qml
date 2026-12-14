import QtQuick
import QtQuick.Controls.Material
import QtTest
import ".."

Item {
    id: hostWindow
    property Item activeSelection
    readonly property var theme: ({accent: "white", background: "black"})
    readonly property var selectionGlass: ({glassBubbles: false, refraction: 0, blur: 0, tint: 0, highlightBrightness: 0})
    readonly property color messageBubbleFill: "black"
    readonly property color messageBubbleRim: "gray"
    readonly property Item selectionBackdrop: scroll
    width: 360
    height: 300
    ScrollView {
        id: scroll
        x: 20
        y: 120
        width: 320
        height: 80
        contentWidth: width
        clip: true
        TextArea {
            id: input
            width: scroll.width
            padding: 10
            font.pixelSize: 16
            textFormat: TextEdit.PlainText
            cursorDelegate: selection.cursorDelegate
            persistentSelection: true
            wrapMode: TextEdit.Wrap
            inputMethodHints: Qt.ImhMultiLine | Qt.ImhNoTextHandles
            ContextMenu.menu: null
        }
    }
    EmojiCaret {
        id: selection
        anchors.fill: scroll
        editor: input
        viewport: scroll.contentItem
        host: hostWindow
        visible: true
    }
    // A neighbouring row covers the handles' hit area in a chat delegate.
    MouseArea {
        id: nextRow
        visible: false
        z: 5
        anchors.fill: scroll
    }
    TextField {
        id: field
        ContextMenu.menu: null
        width: 300
        y: 230
        height: 44
        FieldSelection {
            id: single
            host: hostWindow
            visible: true
        }
    }
    SignalSpy {
        id: keyboard
        target: selection
        signalName: "showKeyboard"
    }
    SignalSpy {
        id: menuChanges
        target: testCase.findChild(selection, "selectionMenu")
        signalName: "visibleChanged"
    }
    SignalSpy {
        id: selectAllChanges
        target: testCase.findChild(menuChanges.target.contentItem, "Select All")
        signalName: "visibleChanged"
    }
    TestCase {
        id: testCase
        name: "FieldSelection"
        when: windowShown
        function init() {
            input.text = "привет hello world"
            input.forceActiveFocus()
            keyboard.clear()
            wait(10)
        }
        function cleanup() {
            selection.dismiss()
            tryCompare(menuChanges.target, "visible", false)
        }
        function hold(pos) {
            const r = input.positionToRectangle(pos)
            mousePress(input, r.x, r.y + r.height / 2)
            tryVerify(() => selection.selected, 750)
            mouseRelease(input, r.x, r.y + r.height / 2)
        }
        function action(name) {
            const menu = findChild(selection, "selectionMenu")
            verify(menu.visible)
            verify(waitForPolish(menu.contentItem.Window.window))
            const button = findChild(menu.contentItem, name)
            verify(button.visible)
            mouseClick(button)
        }
        function holdBlankSpace(secondaryPress = false) {
            mousePress(input, input.width - 50, input.height / 2)
            tryVerify(() => findChild(selection, "selectionMenu").visible, 750)
            if (secondaryPress)
                mouseClick(input, input.width - 50, input.height / 2, Qt.RightButton)
            mouseRelease(input, input.width - 50, input.height / 2)
            verify(!selection.selected)
        }
        function test_readOnlyMessage() {
            input.readOnly = true
            selection.message = true
            try {
                const r = input.positionToRectangle(2)
                mouseClick(input, r.x, r.y + r.height / 2)
                verify(!selection.showCaret)
                compare(keyboard.count, 0)
                hold(9)
                compare(input.selectedText, "hello")
                verify(!selection.canFormat)
                const menu = findChild(selection, "selectionMenu")
                verify(!findChild(menu.contentItem, "Cut").visible)
                action("Copy")
                compare(input.text, "привет hello world")
                compare(keyboard.count, 0)
            } finally {
                selection.message = false
                input.readOnly = false
            }
        }
        function test_messageHandlesAboveNeighbour() {
            input.readOnly = true
            selection.message = true
            const originalY = scroll.y
            try {
                hold(9)
                nextRow.visible = true
                // Simulate scrolling the selected message before dragging.
                scroll.y += 52
                verify(waitForRendering(selection))
                const right = selection.endRect
                const left = selection.startRect
                const y = right.y + right.height + 8
                const finger = touchEvent(selection)
                finger.press(0, selection, right.x + 10, y).commit()
                tryCompare(selection, "tracking", true)
                const x = selection.caretRect(input.length).x + 10
                finger.move(0, selection, x, y).commit()
                finger.release(0, selection, x, y).commit()
                compare(input.selectedText, "hello world")
                finger.press(0, selection, left.x - 10, y).commit()
                tryCompare(selection, "tracking", true)
                finger.move(0, selection, 0, y).commit()
                finger.release(0, selection, 0, y).commit()
                compare(input.selectedText, input.text)
            } finally {
                scroll.y = originalY
                nextRow.visible = false
                selection.message = false
                input.readOnly = false
            }
        }
        function test_formatSelection() {
            let style = -1
            selection.formatter = {toggleFormat: value => style = value}
            hold(9)
            const menu = findChild(selection, "selectionMenu")
            const vertical = findChild(menu.background, "formatMenu")
            verify(!vertical.visible)
            tryCompare(menu, "opened", true)
            compare(findChild(menu.contentItem, "formatting").text, "Format")
            verify(!menu.contentItem.ScrollIndicator.horizontal)
            const stripY = menu.y + menu.height
            action("formatting")
            tryCompare(menu, "reveal", 1)
            verify(vertical.visible)
            compare(vertical.x, 0)
            fuzzyCompare(menu.y + menu.height, stripY, 1)
            action("formatting")
            tryCompare(menu, "reveal", 0)
            verify(!vertical.visible)
            compare(menu.height, 48)
            action("formatting")
            tryCompare(menu, "reveal", 1)
            verify(findChild(menu.contentItem, "Copy").visible)
            verify(vertical.height + 48 <= menu.height)
            mouseClick(findChild(vertical, "Bold"))
            compare(style, 1)
            verify(input.activeFocus)
            compare(input.selectedText, "hello")
            tryCompare(menu, "visible", false)
            selection.formatter = null
        }
        function test_undoRedo() {
            const original = input.text
            input.insert(input.length, "!")
            holdBlankSpace()
            action("Undo")
            compare(input.text, original)
            holdBlankSpace()
            action("Redo")
            compare(input.text, original + "!")
        }
        function test_tapAfterSelection_data() {
            return [{tag: "opening", waitForMenu: false}, {tag: "open", waitForMenu: true}]
        }
        function test_tapAfterSelection(data) {
            input.selectAll()
            input.copy()
            input.deselect()
            input.insert(input.length, "!")
            hold(9)
            const menu = menuChanges.target
            if (data.waitForMenu) tryCompare(menu, "opened", true)
            verify(findChild(menu.contentItem, "Copy").visible)
            const x = input.width - 50
            const y = input.height / 2
            const finger = touchEvent(input)
            finger.press(0, input, x, y).commit()
            finger.release(0, input, x, y).commit()
            // The old popup must be gone before the new caret can change its actions.
            verify(!menu.visible)
            verify(!selection.selected)
            verify(selection.showCaret)
            compare(input.cursorPosition, input.length)
            holdBlankSpace()
            tryCompare(menu, "opened", true)
            compare(menu.opacity, 1)
            compare(menu.scale, 1)
            verify(findChild(menu.contentItem, "Paste").visible)
            verify(findChild(menu.contentItem, "Undo").visible)
            verify(!findChild(menu.contentItem, "Copy").visible)
        }
        function test_blankSpaceMenu() {
            input.selectAll()
            input.copy()
            input.deselect()
            input.insert(input.length, "!")
            selectAllChanges.clear()
            holdBlankSpace()
            const menu = menuChanges.target
            tryCompare(menu, "opened", true)
            verify(findChild(menu.contentItem, "Paste").visible)
            verify(findChild(menu.contentItem, "Undo").visible)
            mouseClick(input, input.width - 50, input.height / 2)
            tryCompare(menu, "visible", false)
            // Catch even brief appearances during the enter and exit transitions.
            compare(selectAllChanges.count, 0)
        }
        function test_caretWhileWaitingForPaste() {
            hold(9)
            action("Copy")
            const x = input.width - 50
            const y = input.height / 2
            mouseClick(input, x, y)
            verify(selection.showCaret)
            mousePress(input, x, y)
            wait(150)
            const stayedVisible = selection.showCaret
            tryVerify(() => menuChanges.target.visible, 750)
            mouseRelease(input, x, y)
            verify(stayedVisible)
            verify(selection.showCaret)
            compare(input.cursorPosition, input.length)
        }
        function test_singleTapThenImeRewrite() {
            const end = input.positionToRectangle(input.length)
            const finger = touchEvent(input)
            finger.press(0, input, end.x + 10, end.y + end.height / 2).commit()
            finger.release(0, input, end.x + 10, end.y + end.height / 2).commit()
            tryCompare(selection, "showCaret", true)
            compare(input.cursorPosition, input.length)
            // A keyboard may remove and restore the word in one input event.
            const word = input.text.slice(-5)
            input.remove(input.length - word.length, input.length)
            input.insert(input.length, word)
            wait(300)
            verify(selection.showCaret)
            fuzzyCompare(selection.endRect.x, end.x, 1)
            input.insert(input.length, "!")
            tryCompare(selection, "showCaret", false)
        }
        function test_emojiPanelWithoutKeyboard() {
            input.text = "😀😎🙂"
            input.focus = false
            selection.emojiPanelOpen = true
            try {
                verify(!input.activeFocus)
                const r = input.positionToRectangle(2)
                mouseClick(input, r.x, r.y + r.height / 2)
                verify(selection.showCaret)
                compare(input.cursorPosition, 2)
                verify(waitForRendering(selection))
                const y = r.y + r.height + 8
                const end = input.positionToRectangle(input.length)
                const finger = touchEvent(selection)
                finger.press(0, selection, r.x, y).commit()
                tryCompare(selection, "tracking", true)
                finger.move(0, selection, end.x, y).commit()
                finger.release(0, selection, end.x, y).commit()
                compare(input.cursorPosition, input.length)
                verify(!selectAllChanges.target.visible)
                input.select(0, 2)
                selection.showActions()
                action("Select All")
                compare(input.selectedText, "😀😎🙂")
                verify(!selectAllChanges.target.visible)
                action("Copy")
                tryCompare(menuChanges.target, "visible", false)
                compare(keyboard.count, 0)
                verify(!input.activeFocus)
                input.clear()
                input.paste()
                compare(input.text, "😀😎🙂")
            } finally {
                selection.emojiPanelOpen = false
            }
        }
        function test_dragBelowLastLine() {
            input.text = "first line\nlast line here"
            verify(waitForPolish(input.Window.window))
            const end = input.positionToRectangle(input.length)
            mouseClick(input, end.x, end.y + end.height / 2)
            const y = end.y + end.height + 10
            mousePress(selection, end.x, y)
            const below = selection.height + 55
            const middle = input.text.indexOf("line here")
            mouseMove(selection, input.positionToRectangle(middle).x, below)
            const firstMove = input.cursorPosition
            mouseMove(selection, input.positionToRectangle(middle + 3).x, below + 12)
            mouseRelease(selection, input.positionToRectangle(middle + 3).x, below + 12)
            compare(firstMove, middle)
            compare(input.cursorPosition, middle + 3)
        }
        function test_touchRangeBelowField() {
            input.text = "first line\nlast line here"
            verify(waitForPolish(input.Window.window))
            input.select(0, input.length)
            const end = selection.endRect
            const middle = input.text.indexOf("line here")
            // Start in the extra touch area, outside the visible handle.
            const dx = 27
            const x = input.positionToRectangle(middle).x + dx
            const y = selection.height + 55
            const finger = touchEvent(selection)
            finger.press(0, selection, end.x + dx, end.y + end.height + 26).commit()
            tryVerify(() => selection.tracking)
            finger.move(0, selection, x, y).commit()
            tryCompare(input, "selectionEnd", middle)
            finger.release(0, selection, x, y).commit()
            compare(input.selectionStart, 0)
            compare(input.selectionEnd, middle)
        }
        function test_copyThenHoldEnd() {
            hold(9)
            action("Copy")
            tryCompare(menuChanges.target, "visible", false)
            menuChanges.clear()
            holdBlankSpace(true)
            input.selectedTextChanged()
            wait(300)
            compare(menuChanges.count, 1)
            action("Paste")
            compare(input.text, "привет hello worldhello")
        }
        function test_menuActions() {
            hold(9)
            // The Android input context can notify even for an unchanged draft.
            input.textChanged()
            wait(50)
            action("Copy")
            hold(2)
            action("Paste")
            compare(input.text, "hello hello world")
            hold(8)
            action("Select All")
            compare(input.selectedText, input.text)
            action("Cut")
            compare(input.text, "")
            holdBlankSpace()
            action("Paste")
            compare(input.text, "hello hello world")
        }
        function test_singleLine() {
            field.echoMode = TextInput.Normal
            field.text = "hello world"
            const r = field.positionToRectangle(2)
            mousePress(field, r.x, r.y + r.height / 2)
            tryVerify(() => single.selected, 750)
            mouseRelease(field, r.x, r.y + r.height / 2)
            compare(field.selectedText, "hello")
            const right = single.endRect
            mouseDrag(single, right.x + 8, right.y + right.height + 8,
                      single.caretRect(field.length).x - right.x, 8)
            compare(field.selectedText, field.text)
            single.dismiss()
        }
        function test_protectedFields() {
            field.forceActiveFocus()
            field.text = "private"
            field.echoMode = TextInput.Password
            field.selectAll()
            verify(!single.canCopy)
            field.echoMode = TextInput.Normal
            field.readOnly = true
            field.selectAll()
            single.showActions()
            verify(single.canCopy)
            verify(!single.writable)
            single.dismiss()
            field.readOnly = false
        }
        function test_verticalTolerance() {
            input.text = "aaa bbb ccc\nddd eee fff\nggg hhh iii"
            hold(5)
            const right = selection.endRect
            const x = right.x + 8
            const y = right.y + right.height + 8
            mousePress(selection, x, y)
            mouseMove(selection, x, y + right.height * 0.7)
            compare(input.selectedText, "bbb")
            mouseMove(selection, x, y + right.height * 1.2)
            verify(input.selectedText.includes("\n"))
            mouseRelease(selection, x, y + right.height * 1.2)
        }
        function test_dragHandles() {
            hold(9)
            const right = selection.endRect
            const left = selection.startRect
            mouseDrag(selection, right.x + 8, right.y + right.height + 8,
                      input.positionToRectangle(input.length).x - right.x, 0)
            compare(input.selectedText, "hello world")
            mouseDrag(selection, left.x - 8, left.y + left.height + 8,
                      input.positionToRectangle(0).x - left.x, 0)
            compare(input.selectedText, input.text)
        }
        function test_longPressDrag() {
            const r = input.positionToRectangle(9)
            mousePress(input, r.x, r.y + r.height / 2)
            tryVerify(() => selection.selected, 750)
            const end = input.positionToRectangle(input.length)
            mouseMove(input, end.x, end.y + end.height / 2)
            mouseRelease(input, end.x, end.y + end.height / 2)
            compare(input.selectedText, "hello world")
        }
        function test_doubleTap() {
            const r = input.positionToRectangle(3)
            mouseDoubleClickSequence(input, r.x, r.y + r.height / 2)
            compare(input.selectedText, "привет")
        }
        function test_releaseThenTap() {
            hold(9)
            compare(input.selectedText, "hello")
            compare(keyboard.count, 0)
            const r = input.positionToRectangle(2)
            mouseClick(input, r.x, r.y + r.height / 2)
            compare(keyboard.count, 1)
            wait(300)
            compare(input.cursorPosition, 2)
            verify(!selection.selected)
        }
        function test_holdAcrossLines() {
            input.text = "первая\nвторая строка"
            hold(10)
            wait(300)
            compare(input.selectedText, "вторая")
        }
    }
}
