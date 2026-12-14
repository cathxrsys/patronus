pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material

// One menu per window. Keep the original text selection while the popup
// has focus, including in fields that normally deselect on focus loss.
BubbleMenu {
    id: menu
    backdrop: field?.backdrop ?? host.selectionBackdrop
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    margins: 6
    readonly property int cursorGap: 6
    property FieldSelection field: null
    property bool closing: false
    property FieldSelection nextField: null
    property point nextPosition
    readonly property var editor: field?.editor ?? null
    readonly property bool writable: field?.writable ?? false
    readonly property bool hasText: !!editor?.length
    readonly property bool allSelected: hasText && editor.selectionEnd - editor.selectionStart === editor.length
    signal copyAll(string text)

    function openFor(target, position) {
        if (!target?.editor?.visible) return
        // Qt ignores open() during the exit transition. Keep the latest
        // request until the previous editor has released its selection.
        if (closing) {
            nextField = target
            nextPosition = position
            return
        }
        field = target
        if (!rowsSize.height) {
            field = null
            return
        }
        parent = target.editor
        const pointer = parent.mapToItem(parent.Overlay.overlay, position.x, position.y)
        x = position.x + cursorGap
        y = pointer.y >= height + topMargin + cursorGap
            ? position.y - height - cursorGap : position.y + cursorGap
        open()
    }
    onAboutToHide: closing = true
    onClosed: {
        closing = false
        field = null
        if (nextField) {
            Qt.callLater(menu.openFor, nextField, nextPosition)
            nextField = null
        }
    }

    Binding {
        target: menu.editor
        property: "persistentSelection"
        value: true
        when: !!menu.editor
    }

    BubbleMenu.Entry {
        text: qsTranslate("Main", "Cut")
        iconSource: "resources/cut.svg"
        hotKey: "Ctrl+X"
        offered: menu.writable && !!menu.field?.canCopy
        onTriggered: menu.field.copySelection(true)
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Copy")
        iconSource: "resources/copy.svg"
        hotKey: "Ctrl+C"
        offered: menu.field?.canCopy ?? false
        onTriggered: menu.field.copySelection(false)
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Paste")
        iconSource: "resources/paste.svg"
        hotKey: "Ctrl+V"
        offered: menu.writable
        enabled: menu.editor?.canPaste ?? false
        onTriggered: {
            menu.editor.forceActiveFocus()
            menu.editor.paste()
        }
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Select All")
        iconSource: "resources/selectall.svg"
        hotKey: "Ctrl+A"
        offered: menu.hasText && !menu.allSelected
        onTriggered: menu.editor.selectAll()
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Copy All")
        iconSource: "resources/copy.svg"
        offered: menu.hasText && !menu.allSelected && !menu.field?.masked
        onTriggered: {
            const adapter = menu.field.clipboardAdapter
            menu.copyAll(adapter ? adapter.plainText.replace(/\u200B/g, "") : menu.editor.text)
        }
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Undo")
        iconSource: "resources/undo.svg"
        hotKey: "Ctrl+Z"
        offered: menu.writable && !!menu.editor?.canUndo
        onTriggered: menu.editor.undo()
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Redo")
        iconSource: "resources/redo.svg"
        hotKey: "Ctrl+Y"
        offered: menu.writable && !!menu.editor?.canRedo
        onTriggered: menu.editor.redo()
    }
    delegate: BubbleMenu.Entry {
        offered: menu.field?.canFormat ?? false
        iconSource: "resources/format.svg"
        Material.foreground: colorAccent
    }
    BubbleMenu {
        id: formatMenu
        readonly property var target: menu.field
        title: qsTranslate("Main", "Format")
        host: menu.host
        backdrop: menu.backdrop
        Instantiator {
            model: menu.field?.formatActions ?? []
            delegate: BubbleMenu.Entry {
                required property var modelData
                text: modelData.label
                iconSource: ""
                hotKey: modelData.shortcut ?? ""
                onTriggered: {
                    if (formatMenu.target?.canFormat)
                        formatMenu.target.formatter.toggleFormat(modelData.style)
                }
            }
            onObjectAdded: (index, item) => formatMenu.insertItem(index, item)
            onObjectRemoved: (index, item) => formatMenu.removeItem(item)
        }
    }
    BubbleMenu.Entry {
        text: qsTranslate("Main", "Clear")
        iconSource: "resources/clear.svg"
        isRed: true
        offered: menu.writable && menu.hasText
        onTriggered: menu.editor.clear()
    }
}
