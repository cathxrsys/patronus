pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import App.Ui 1.0

// The document handles mouse selection and link hit testing. Clipboard
// operations always take plain text, expanding inline emotes to shortcodes.
TextEdit {
    id: view
    required property var host
    required property Item backdrop
    required property bool mobile
    property alias playing: adapter.playing
    readonly property alias editor: view
    readonly property alias plainText: adapter.plainText
    readonly property bool showingHandles: mobile && activeFocus && selectionStart !== selectionEnd
    signal openLink(string url)
    signal tapped(point position)
    readOnly: true
    selectByMouse: !mobile
    activeFocusOnPress: !mobile
    persistentSelection: false
    textFormat: TextEdit.RichText
    wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
    font.family: "Roboto"
    selectionColor: color == host.theme.background ? host.theme.background : host.theme.accent
    selectedTextColor: color == host.theme.background ? host.theme.accent : host.theme.background
    ContextMenu.menu: null
    function copyText() {
        return selectionStart === selectionEnd ? "" :
            adapter.expandedText(selectionStart, selectionEnd)
    }
    function selectMessage() {
        forceActiveFocus()
        selectAll()
        handles.item?.showActions()
    }
    onLinkActivated: link => {
        if (!mobile) { deselect(); openLink(link) }
    }
    function copyMono(point) {
        const rects = adapter.copyMonoAt(point.x, point.y)
        if (!rects.length) return false
        highlights.model = rects
        flash.restart()
        return true
    }
    Item {
        id: feedback
        anchors.fill: parent
        opacity: 0
        Repeater {
            id: highlights
            delegate: Rectangle {
                required property rect modelData
                x: modelData.x - 1
                y: modelData.y
                width: modelData.width + 2
                height: modelData.height
                color: "white"
                radius: 3
            }
        }
        NumberAnimation on opacity {
            id: flash
            running: false
            from: 0.21
            to: 0
            duration: 340
            easing.type: Easing.OutQuad
            onFinished: highlights.model = []
        }
    }
    MouseArea {
        anchors.fill: parent
        enabled: !view.mobile
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        cursorShape: containsMouse && view.textFormat === TextEdit.RichText
                     && (view.linkAt(mouseX, mouseY) || adapter.monoAt(mouseX, mouseY))
                     ? Qt.PointingHandCursor : Qt.IBeamCursor
    }
    TapHandler {
        enabled: !view.mobile && view.textFormat === TextEdit.RichText
        onTapped: point => {
            if (view.selectionStart === view.selectionEnd)
                view.copyMono(point.position)
        }
    }
    EmoteEditor {
        id: adapter
        editor: view
        pixelSize: view.font.pixelSize
    }
    Loader {
        id: handles
        anchors.fill: parent
        z: 2
        active: view.mobile
        sourceComponent: FieldSelection {
            editor: view
            host: view.host
            backdrop: view.backdrop
            visible: true
            message: true
            clipboardAdapter: adapter
            onMessageTapped: point => {
                const link = view.linkAt(point.x, point.y)
                if (link) view.openLink(link)
                else if (view.textFormat === TextEdit.PlainText || !view.copyMono(point))
                    view.tapped(point)
            }
        }
    }
}
