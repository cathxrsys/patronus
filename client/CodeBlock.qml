pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import App.Ui 1.0

Rectangle {
    id: block
    required property var host
    required property Item backdrop
    required property bool mobile
    required property string code
    required property string language
    readonly property alias editor: source
    signal copyCode(string text)
    signal layoutToggled()
    readonly property var lines: code.split("\n")
    readonly property bool foldable: lines.length >= 10
    property bool expanded: false
    readonly property bool folded: foldable && !expanded
    readonly property int visibleLineCount: folded ? 7 : lines.length
    readonly property var starts: {
        const positions = []
        let offset = 0
        for (let i = 0; i < visibleLineCount; ++i) {
            positions.push(offset)
            offset += lines[i].length + 1
        }
        return positions
    }
    readonly property bool oled: highlighter.supported && !highlighter.highContrast
    readonly property color ink: oled ? "#d4d4d4" : host.theme.text
    readonly property color subtle: host.theme.halfAccent
    radius: 9
    color: oled && !host.useThemeCodeBackground ? "#000000" : host.theme.codeBackground
    PanelBorder {
        edgeColor: block.host.messageBubbleRim
        z: 1
    }
    implicitHeight: header.height + listing.height + (foldable ? footer.height : 10)
    onCodeChanged: {
        expanded = false
        wrapButton.checked = true
    }
    function copy() {
        block.copyCode(code)
        copied.restart()
    }
    Timer { id: copied; interval: 1500 }

    Item {
        id: header
        width: parent.width
        height: 34
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: wrapButton.left
            anchors.rightMargin: 10
            text: block.language || qsTranslate("Main", "Code")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: "JetBrains Mono"
            font.pixelSize: 12
            font.weight: Font.Medium
            color: block.subtle
        }
        MouseArea {
            anchors.left: parent.left
            anchors.right: wrapButton.left
            height: parent.height
            cursorShape: Qt.PointingHandCursor
            onClicked: block.copy()
        }
        AbstractButton {
            id: wrapButton
            anchors.right: copyButton.left
            width: 36
            height: parent.height
            checkable: true
            checked: true
            text: qsTranslate("Main", "Word wrap")
            Accessible.name: text
            ToolTip.text: text
            ToolTip.delay: 500
            ToolTip.visible: !block.mobile && hovered
            onToggled: block.layoutToggled()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            ColorImage {
                anchors.centerIn: parent
                width: 19
                height: 19
                source: wrapButton.checked ? "resources/text-wrap.svg" : "resources/text-wrap-disabled.svg"
                accentColor: wrapButton.down ? block.host.theme.accent : block.subtle
            }
        }
        AbstractButton {
            id: copyButton
            anchors.right: parent.right
            width: 36
            height: parent.height
            text: copied.running ? qsTranslate("Main", "Copied") : qsTranslate("Main", "Copy")
            Accessible.name: text
            onClicked: block.copy()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            ColorImage {
                anchors.centerIn: parent
                source: copied.running ? "resources/checked.svg" : "resources/copy.svg"
                accentColor: copied.running ? block.host.theme.accent : block.subtle
                width: 15
                height: 15
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: block.host.messageBubbleRim
        }
    }

    Item {
        id: listing
        anchors.top: header.bottom
        width: parent.width
        height: viewport.y + viewport.height + (viewport.overflow ? scrollBar.height : 0)
        readonly property real gutter: 17 + Math.max(2, String(block.lines.length).length) * 7.3
        Repeater {
            model: block.starts
            delegate: Text {
                required property int index
                required property int modelData
                // Match logical lines even when long lines wrap.
                y: {
                    const layoutWidth = source.width
                    const layoutHeight = source.contentHeight
                    return viewport.y + source.positionToRectangle(Math.min(modelData, source.length)).y
                }
                width: listing.gutter - 10
                horizontalAlignment: Text.AlignRight
                text: index + 1
                font: source.font
                color: block.subtle
                opacity: 0.55
            }
        }
        Flickable {
            id: viewport
            x: listing.gutter
            y: 8
            width: Math.max(1, parent.width - x - 10)
            height: source.height
            contentWidth: Math.max(width, source.width)
            contentHeight: height
            readonly property bool overflow: !wrapButton.checked && contentWidth > width
            clip: overflow
            interactive: overflow
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            onOverflowChanged: if (!overflow) {
                cancelFlick()
                contentX = 0
            }
            ScrollBar.horizontal: PatronusScrollBar {
                id: scrollBar
                parent: listing
                x: viewport.x
                y: viewport.y + viewport.height
                width: viewport.width
                implicitHeight: 8
                thumbColor: block.subtle
                interactive: !block.mobile
            }
            MessageText {
                id: source
                wrapMode: wrapButton.checked ? TextEdit.WrapAtWordBoundaryOrAnywhere : TextEdit.NoWrap
                width: wrapButton.checked ? viewport.width : undefined
                host: block.host
                backdrop: block.backdrop
                mobile: block.mobile
                textFormat: TextEdit.PlainText
                text: block.folded ? block.lines.slice(0, block.visibleLineCount).join("\n") : block.code
                font.family: "JetBrains Mono"
                font.pixelSize: 12
                color: block.ink
                SyntaxHighlighter {
                    id: highlighter
                    textDocument: source.textDocument
                    language: block.language
                    highContrast: block.host.currentThemeKey === "highContrast"
                }
                onTapped: block.copy()
                TapHandler {
                    enabled: !block.mobile
                    onTapped: if (source.selectionStart === source.selectionEnd) block.copy()
                }
            }
        }
        Rectangle {
            visible: block.folded && !source.showingHandles
            anchors.bottom: viewport.bottom
            width: parent.width
            height: Math.min(54, viewport.height)
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(block.color, 0) }
                GradientStop { position: 1; color: block.color }
            }
        }
        MouseArea {
            width: listing.gutter
            height: parent.height
            cursorShape: Qt.PointingHandCursor
            onClicked: block.copy()
        }
    }
    AbstractButton {
        id: footer
        anchors.bottom: parent.bottom
        visible: block.foldable
        width: parent.width
        height: 36
        text: block.folded ? qsTranslate("Main", "Show all %1 lines").arg(block.lines.length)
                           : qsTranslate("Main", "Collapse")
        onClicked: {
            block.expanded = !block.expanded
            block.layoutToggled()
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.PointingHandCursor
        }
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 5
                Text {
                    text: footer.text
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: footer.down ? block.subtle : block.host.theme.accent
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, footer.width - 34)
                    elide: Text.ElideRight
                }
                ColorImage {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16
                    height: 16
                    source: "resources/chevron-down.svg"
                    rotation: block.folded ? 0 : 180
                    accentColor: block.host.theme.accent
                }
            }
        }
    }
}
