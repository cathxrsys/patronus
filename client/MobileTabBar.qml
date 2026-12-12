pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id: bar
    required property var host
    required property var glass
    required property Item backdrop
    required property string family
    required property string activeKey
    required property var tabs
    signal chosen(string key)
    readonly property color inactiveColor: Qt.alpha(host.theme.lowAccent, Math.min(1, host.theme.lowAccent.a + 0.08))

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: 24
    anchors.rightMargin: 24
    height: 58

    WallpaperGlass {
        anchors.fill: parent
        visible: bar.visible && bar.glass.active
        preferences: bar.glass
        backdropItem: bar.backdrop
        sampleOrigin: bar.parent ? bar.parent.mapToItem(bar.backdrop, bar.x, bar.y) : Qt.point(0, 0)
        cornerRadius: bar.height / 2
        backdrop: bar.host.theme.background
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: bar.glass.active ? "transparent" : bar.host.chatPanelSurface
        PanelBorder { edgeColor: bar.host.glassBorderColor }
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        spacing: 0

        Repeater {
            model: bar.tabs
            delegate: Item {
                id: tab
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                readonly property color tint: modelData.key === bar.activeKey ? bar.host.theme.accent : bar.inactiveColor

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: 9
                    anchors.bottomMargin: 9
                    spacing: 0

                    ColorImage {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                        source: tab.modelData.icon
                        accentColor: tab.tint
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: tab.modelData.title
                        color: tab.tint
                        font.family: bar.family
                        font.pixelSize: 9
                        font.weight: Font.Medium
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: bar.chosen(tab.modelData.key)
                }
            }
        }
    }
}
