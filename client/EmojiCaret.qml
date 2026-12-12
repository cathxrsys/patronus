pragma ComponentBehavior: Bound
import QtQuick

// While the emoji panel replaces the IME, moving the caret must not give
// Android a new focus event. Map through the ScrollView for multiline text.
MouseArea {
    id: caret
    required property TextEdit editor

    // Material normally hides its cursor as soon as the IME loses focus.
    // Keep the same blinking caret for emoji input in chat and in captions.
    readonly property Component cursorDelegate: Component {
        Rectangle {
            id: cursor
            width: 2
            color: caret.editor.color
            visible: (caret.editor.activeFocus || caret.visible)
                     && caret.editor.enabled && !caret.editor.readOnly
                     && caret.editor.selectionStart === caret.editor.selectionEnd
            Connections {
                target: caret.editor
                function onCursorPositionChanged() {
                    cursor.opacity = 1
                    if (blink.running) blink.restart()
                }
            }
            Timer {
                id: blink
                repeat: true
                interval: Application.styleHints.cursorFlashTime / 2
                running: cursor.visible && interval > 0
                onTriggered: cursor.opacity = cursor.opacity ? 0 : 1
                onRunningChanged: cursor.opacity = 1
            }
        }
    }

    function moveCaret(mouse) {
        const point = mapToItem(editor, mouse.x, mouse.y)
        editor.cursorPosition = editor.positionAt(point.x, point.y)
        editor.cursorVisible = true
    }

    onVisibleChanged: {
        if (editor && !editor.activeFocus) editor.cursorVisible = visible
    }
    onPressed: mouse => moveCaret(mouse)
    onPositionChanged: mouse => { if (pressed) moveCaret(mouse) }
}
