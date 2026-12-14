import QtQuick
import QtQuick.Controls.Material
import QtTest
import ".."

Item {
    id: scene
    width: 540
    height: 360
    readonly property var theme: ({accent: "#88ffdd", redAccent: "#ff7575", background: "#111"})
    readonly property var selectionGlass: ({active: false, messageMenu: true, refraction: 0, blur: 0, tint: 0, highlightBrightness: 0})
    readonly property color messageBubbleFill: "#222"
    readonly property color messageBubbleRim: "#333"
    readonly property Item selectionBackdrop: area
    readonly property alias desktopEditMenu: menu
    DesktopEditMenu { id: menu; host: scene }
    BubbleMenu {
        id: singleActionMenu
        host: scene
        backdrop: area
        compact: false
        BubbleMenu.Entry { text: "Contact info"; hoverEnabled: false }
    }
    BubbleMenu {
        id: messageMenu
        host: scene
        backdrop: area
        property bool hasFile: false
        BubbleMenu.Entry { text: "Reply" }
        BubbleMenu.Entry { text: "Save as…"; offered: messageMenu.hasFile }
        BubbleMenu.Entry { text: "Copy" }
        BubbleMenu.Entry { text: "Delete"; isRed: true }
    }
    TextArea {
        id: area
        ContextMenu.menu: null
        x: 20
        y: 280
        width: 490
        height: 56
        selectByMouse: true
        textFormat: TextEdit.PlainText
        FieldSelection {
            id: areaSelection
            visible: false
            host: scene
        }
    }
    TextField {
        id: field
        ContextMenu.menu: null
        x: 20
        y: 10
        width: 490
        height: 50
        FieldSelection { visible: false; host: scene }
    }
    TestCase {
        name: "DesktopEditMenu"
        when: windowShown
        function init() {
            field.readOnly = false
            field.echoMode = TextInput.Normal
            field.text = "abc def"
            area.text = "hello world"
            area.forceActiveFocus()
            area.select(0, 5)
            wait(20)
        }
        function cleanup() {
            messageMenu.close()
            menu.close()
            tryCompare(menu, "visible", false)
        }
        function test_formatSubmenu() {
            let style = -1
            areaSelection.formatter = {toggleFormat: value => style = value}
            mouseClick(area, 20, 20, Qt.RightButton)
            tryCompare(menu, "opened", true)
            const item = menu.itemAt(7)
            verify(item.visible)
            compare(item.text, "Format")
            compare(item.iconSource, "resources/format.svg")
            mouseClick(item)
            const submenu = item.subMenu
            tryCompare(submenu, "opened", true)
            compare(submenu.count, 7)
            compare(submenu.itemAt(2).text, "Code")
            mouseClick(submenu.itemAt(2))
            compare(style, 32)
            tryCompare(menu, "visible", false)
            compare(area.selectedText, "hello")
            areaSelection.formatter = null
        }
        function test_rightClick() {
            const r = area.positionToRectangle(2)
            mousePress(area, r.x, r.y + r.height / 2, Qt.RightButton)
            wait(30)
            mouseRelease(area, r.x, r.y + r.height / 2, Qt.RightButton)
            tryCompare(menu, "opened", true, 600)
            compare(area.ContextMenu.menu, null)
            compare(area.selectedText, "hello")
            verify(menu.height > 100 && menu.height < 270)
            fuzzyCompare(menu.x, r.x + 6, 1)
            fuzzyCompare(menu.y + menu.height, r.y + r.height / 2 - 6, 1)
            compare(menu.background.bottomLeftRadius, 14)
            compare(menu.background.topLeftRadius, 14)
            verify(menu.width < 200)
            const copy = menu.itemAt(1)
            verify(copy.visible)
            mouseClick(copy)
            tryCompare(menu, "visible", false)
            area.selectAll()
            area.paste()
            compare(area.text, "hello")
        }
        function test_replaceSelection() {
            area.copy()
            field.forceActiveFocus()
            field.select(0, 3)
            mouseClick(field, 18, 24, Qt.RightButton)
            tryCompare(menu, "opened", true)
            compare(field.ContextMenu.menu, null)
            compare(field.selectedText, "abc")
            compare(menu.x, 24)
            compare(menu.y, 30)
            const paste = menu.itemAt(2)
            verify(paste.enabled)
            mouseClick(paste)
            tryCompare(menu, "visible", false)
            compare(field.text, "hello def")
            verify(field.activeFocus)
        }
        function test_password() {
            field.echoMode = TextInput.Password
            field.forceActiveFocus()
            field.select(0, 3)
            mouseClick(field, 18, 24, Qt.RightButton)
            tryCompare(menu, "opened", true)
            verify(!menu.itemAt(0).visible)
            verify(!menu.itemAt(1).visible)
            verify(!menu.itemAt(4).visible)
        }
        function test_readOnly() {
            field.readOnly = true
            field.forceActiveFocus()
            field.selectAll()
            mouseClick(field, 18, 24, Qt.RightButton)
            tryCompare(menu, "opened", true)
            verify(menu.itemAt(1).visible)
            verify(menu.height < 50)
            keyClick(Qt.Key_Escape)
            tryCompare(menu, "visible", false)
            compare(field.selectedText, field.text)
        }
        function test_cutUndoRedo() {
            for (const index of [0, 5, 6]) {
                mouseClick(area, 20, 20, Qt.RightButton)
                tryCompare(menu, "opened", true)
                const action = menu.itemAt(index)
                verify(action.visible)
                mouseClick(action)
                tryCompare(menu, "visible", false)
                compare(area.text, index === 5 ? "hello world" : " world")
            }
        }
        function test_rightEdge() {
            field.text = "long text ".repeat(20)
            field.forceActiveFocus()
            field.select(field.length - 4, field.length)
            mouseClick(field, field.width - 22, 24, Qt.RightButton)
            tryCompare(menu, "opened", true)
            const origin = menu.parent.mapToItem(scene, menu.x, menu.y)
            verify(origin.x + menu.width <= scene.width)
            verify(origin.y + menu.height <= scene.height)
            mouseClick(scene, 5, 5)
            tryCompare(menu, "visible", false)
        }
        function test_clickFarFromCaret() {
            mouseClick(area, 286, 37, Qt.RightButton)
            tryCompare(menu, "opened", true)
            waitForRendering(area)
            compare(menu.x, 292)
            compare(menu.y + menu.height, 31)
        }
        function test_reopenDuringExit() {
            menu.openFor(areaSelection, Qt.point(20, 20))
            tryCompare(menu, "opened", true)
            menu.close()
            // A second right click can arrive before the fade-out finishes.
            menu.openFor(areaSelection, Qt.point(50, 20))
            tryCompare(menu, "opened", true)
            compare(menu.editor, area)
            compare(menu.opacity, 1)
            compare(menu.scale, 1)
            compare(menu.x, 56)
            compare(area.selectedText, "hello")
        }
        function test_singleActionTouchHighlight() {
            const entry = singleActionMenu.itemAt(0)
            for (let i = 0; i < 2; ++i) {
                singleActionMenu.open()
                tryCompare(singleActionMenu, "opened", true)
                // Qt may keep the only row current even without a pointer.
                singleActionMenu.currentIndex = 0
                verify(entry.highlighted)
                compare(entry.background.color.a, 0)
                const finger = touchEvent(entry)
                finger.press(0, entry, 20, 20).commit()
                compare(entry.background.color.a, 0)
                finger.release(0, entry, 20, 20).commit()
                tryCompare(singleActionMenu, "visible", false)
            }
        }
        function test_messageMenuStyle() {
            messageMenu.open()
            tryCompare(messageMenu, "opened", true)
            messageMenu.currentIndex = 0
            verify(messageMenu.itemAt(0).background.color.a > 0)
            compare(messageMenu.background.bottomLeftRadius, 14)
            compare(messageMenu.background.color, scene.messageBubbleFill)
            compare(messageMenu.height, 3 * 32 + 6)
            compare(messageMenu.itemAt(0).iconLeftMargin, menu.itemAt(0).iconLeftMargin)
            compare(messageMenu.itemAt(3).colorRedAccent.toString(), scene.theme.redAccent)
            messageMenu.hasFile = true
            compare(messageMenu.height, 4 * 32 + 6)
            messageMenu.compact = false
            compare(messageMenu.itemAt(0).height, 45)
            compare(messageMenu.background.bottomLeftRadius, 14)
        }
    }
}
