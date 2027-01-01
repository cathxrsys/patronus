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
    // 0 sizes tabs by their labels, 1 gives every tab the same width.
    readonly property real equalWidthWeight: 0.35
    signal chosen(string key)

    readonly property int bottomGap: 23
    readonly property int occupiedHeight: height + bottomGap
    readonly property int activeIndex: tabs.findIndex(tab => tab.key === activeKey)
    readonly property Item activeTab: activeIndex >= 0 && activeIndex < buttons.count
                                      ? buttons.itemAt(activeIndex) : null

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    // Reserve the same space per tab in the main menu and the attachment picker.
    width: Math.min(80 * tabs.length + 2 * row.anchors.margins, parent.width - 24)
    height: 56

    WallpaperGlass {
        anchors.fill: parent
        visible: bar.visible && bar.glass.active
        preferences: bar.glass
        backdropItem: bar.backdrop
        sampleOrigin: bar.parent ? bar.parent.mapToItem(bar.backdrop, bar.x, bar.y) : Qt.point(0, 0)
        cornerRadius: bar.height / 2
        backdrop: bar.host.theme.background
    }
    ContinuousRectangle {
        anchors.fill: parent
        radius: height / 2
        color: bar.glass.active ? "transparent" : bar.host.chatPanelSurface
        PanelBorder { edgeColor: bar.host.glassBorderColor }
    }

    ContinuousRectangle {
        visible: bar.activeTab !== null
        x: row.x + (bar.activeTab?.x ?? 0)
        y: row.y
        width: bar.activeTab?.width ?? 0
        height: row.height
        radius: height / 2
        color: Qt.alpha(bar.host.theme.accent, 0.025)
        PanelBorder { edgeColor: bar.host.messageBubbleRim }

        Behavior on x {
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
    }

    // Measure using the bold font so changing selection never shifts the tabs.
    FontMetrics {
        id: metrics
        font.family: bar.family
        font.pixelSize: 12
        font.weight: Font.Bold
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: 4
        spacing: 0

        Repeater {
            id: buttons
            model: bar.tabs
            delegate: Item {
                id: tab
                required property var modelData
                required property int index
                readonly property bool selected: index === bar.activeIndex
                property real activation: selected ? 1 : 0
                Behavior on activation {
                    NumberAnimation { duration: 180; easing.type: Easing.InOutQuad }
                }
                opacity: 0.70 + 0.30 * activation
                readonly property color tint: bar.host.mixColors(bar.host.theme.text, bar.host.theme.accent, activation)
                readonly property string title: modelData.shortTitle && metrics.advanceWidth(modelData.title) > row.width / buttons.count - 8
                                                ? modelData.shortTitle : modelData.title
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 48
                Layout.preferredWidth: (metrics.advanceWidth(title) + 28) * (1 - bar.equalWidthWeight)
                                       + bar.equalWidthWeight * row.width / bar.tabs.length

                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.title
                Accessible.selected: selected
                Accessible.onPressAction: bar.chosen(modelData.key)

                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 4
                    width: 24
                    height: 24
                    ColorImage {
                        anchors.fill: parent
                        source: "resources/navigation/" + tab.modelData.key + ".svg"
                        accentColor: tab.tint
                        opacity: 1 - tab.activation
                    }
                    ColorImage {
                        anchors.fill: parent
                        source: "resources/navigation/" + tab.modelData.key + "-active.svg"
                        accentColor: tab.tint
                        opacity: tab.activation
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 28
                    width: parent.width - 8
                    height: 18
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    text: tab.title
                    color: tab.tint
                    font.family: bar.family
                    font.pixelSize: metrics.font.pixelSize
                    font.weight: tab.selected ? Font.Bold : Font.Medium
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: bar.chosen(tab.modelData.key)
                }
            }
        }
    }
}
