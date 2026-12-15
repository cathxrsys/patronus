pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material

MediaBubble {
    id: bar
    required property bool mobile
    required property string emojiFamily
    property string selected: ""
    signal picked(string emoji)
    signal expand()
    glassEnabled: glass.active && glass.messageMenu
    radius: height / 2
    height: mobile ? 48 : 42

    Row {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 5
        anchors.rightMargin: 5
        readonly property real cell: width / (choices.count + 1)
        Repeater {
            id: choices
            model: ["❤️", "🔥", "🤣", "🎄", "🤓", "😍", "💋"]
            delegate: AbstractButton {
                id: action
                required property string modelData
                width: row.cell
                height: row.height
                padding: 0
                hoverEnabled: false
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                focusPolicy: Qt.NoFocus
                Accessible.name: modelData
                onClicked: bar.picked(modelData)
                background: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height) - 2
                        height: width
                        radius: width / 2
                        color: Qt.alpha(bar.host.theme.accent, action.down ? 0.20 :
                                        action.modelData === bar.selected ? 0.12 : 0)
                    }
                }
                contentItem: Text {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: action.modelData
                    font.family: bar.emojiFamily
                    font.pixelSize: Math.min(bar.mobile ? 22 : 20, Math.round(action.width * 0.58))
                }
            }
        }
        ChatDownButton {
            width: row.cell
            height: row.height
            diameter: Math.min(width, height) - 2
            host: bar.host
            glass: bar.glass
            glassEnabled: bar.glassEnabled
            backdrop: bar.backdrop
            positionRoot: bar.positionRoot
            focusPolicy: Qt.NoFocus
            Accessible.name: qsTr("More reactions")
            onClicked: bar.expand()
        }
    }
}
