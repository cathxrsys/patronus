pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: body
    required property var layout
    required property var host
    required property Item backdrop
    required property color foreground
    required property bool mobile
    required property bool playing
    property int pixelSize: 14
    signal openLink(string url)
    signal tapped(point position)
    signal copyCode(string text)
    signal codeToggled()
    spacing: 6

    // Resolve the editor in delegate coordinates, including wrapped code
    // and captions below an album. Ignore the bubble's empty margins.
    function codeAt(origin, x, y) {
        for (let i = 0; i < parts.count; ++i) {
            const item = parts.itemAt(i)?.item
            if (item instanceof CodeBlock && item.contains(item.mapFromItem(origin, x, y)))
                return true
        }
        return false
    }
    function plainText() {
        const sections = []
        for (let i = 0; i < parts.count; ++i) {
            const item = parts.itemAt(i)?.item
            if (item) sections.push(item instanceof CodeBlock ? item.code : item.plainText)
        }
        return sections.join("\n")
    }
    function editorAt(origin, x, y) {
        for (let i = 0; i < parts.count; ++i) {
            const editor = parts.itemAt(i)?.item?.editor
            if (editor?.visible && editor.contains(editor.mapFromItem(origin, x, y)))
                return editor
        }
        return null
    }
    function selectMessage() {
        const first = parts.itemAt(0)?.item?.editor
        if (first) first.selectMessage()
    }
    Repeater {
        id: parts
        model: body.layout.parts ?? []
        delegate: Loader {
            id: section
            required property var modelData
            width: body.width
            z: item?.editor?.showingHandles ? 2 : 0
            sourceComponent: modelData.code !== undefined ? snippet : prose
            Component {
                id: prose
                MessageText {
                    id: proseText
                    host: body.host
                    backdrop: body.backdrop
                    mobile: body.mobile
                    text: section.modelData.html
                    font.pixelSize: body.pixelSize
                    color: body.foreground
                    playing: body.playing
                    onOpenLink: url => body.openLink(url)
                    onTapped: position => body.tapped(proseText.mapToItem(body, position))
                }
            }
            Component {
                id: snippet
                CodeBlock {
                    host: body.host
                    backdrop: body.backdrop
                    mobile: body.mobile
                    code: section.modelData.code
                    language: section.modelData.language
                    onCopyCode: text => body.copyCode(text)
                    onFoldToggled: {
                        body.forceLayout()
                        body.codeToggled()
                    }
                }
            }
        }
    }
}
