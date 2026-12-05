import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import "WallpaperArt.js" as Art

ColumnLayout {
    id: root
    signal palettePicked()
    readonly property bool compact: Platform.isMobile
    required property var preferences
    required property string settingsFontFamily
    required property color surfaceColor
    required property color previewBorderColor
    required property color borderColor
    required property color backgroundColor
    required property color textColor
    required property color accentColor
    readonly property bool patterned: preferences.design !== "plain"
    readonly property var designs: [
        { key: "plain", label: qsTr("Plain") },
        { key: "space", label: qsTr("Space") },
        { key: "garden", label: qsTr("Botanical") },
        { key: "sea", label: qsTr("Sea") },
        { key: "trail", label: qsTr("Outdoors") },
        { key: "cafe", label: qsTr("Café") },
        { key: "music", label: qsTr("Music") },
        { key: "winter", label: qsTr("New Year") },
        { key: "computer", label: qsTr("Computers") },
        { key: "hacker", label: qsTr("Hacker") },
        { key: "gaming", label: qsTr("Gaming") }
    ]
    readonly property var palettes: [
        { key: "theme", label: qsTr("Theme color") },
        { key: "aurora", label: qsTr("Aurora") },
        { key: "sunset", label: qsTr("Sunset") },
        { key: "ocean", label: qsTr("Ocean") },
        { key: "blossom", label: qsTr("Blossom") },
        { key: "ember", label: qsTr("Ember") },
        { key: "forest", label: qsTr("Forest") },
        { key: "glacier", label: qsTr("Glacier") },
        { key: "berry", label: qsTr("Berry") },
        { key: "prism", label: qsTr("Prism") }
    ]
    Layout.fillWidth: true
    Material.accent: accentColor
    Material.foreground: textColor

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: root.compact ? 100 : 128
        color: root.backgroundColor
        radius: 14
        ChatWallpaper {
            anchors.fill: parent
            anchors.margins: 5
            preferences: root.preferences
        }
        PanelBorder {
            edgeColor: root.previewBorderColor
        }
        AbstractButton {
            id: shuffle
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 2
            width: 44
            height: 44
            padding: 11
            visible: root.patterned
            hoverEnabled: true
            Accessible.name: qsTr("Shuffle pattern")
            ToolTip.visible: hovered && !root.compact
            ToolTip.text: Accessible.name
            background: Rectangle {
                anchors.centerIn: parent
                width: 32
                height: 32
                radius: 16
                color: shuffle.down || shuffle.hovered ? root.surfaceColor : root.backgroundColor
                PanelBorder { edgeColor: shuffle.visualFocus ? root.accentColor : root.previewBorderColor }
            }
            contentItem: ColorImage {
                source: "resources/update.svg"
                accentColor: root.accentColor
            }
            onClicked: {
                root.preferences.seed = Math.floor(Math.random() * 2147483648)
                root.preferences.save()
            }
        }
    }

    SettingsComboBox {
        Layout.fillWidth: true
        Layout.preferredHeight: 34
        font.family: root.settingsFontFamily
        accentColor: root.accentColor
        baseColor: root.backgroundColor
        surfaceColor: root.surfaceColor
        borderColor: root.borderColor
        model: root.designs
        textRole: "label"
        currentIndex: model.findIndex(item => item.key === root.preferences.design)
        Accessible.name: qsTr("Chat wallpaper")
        onActivated: index => {
            root.preferences.design = model[index].key
            root.preferences.save()
        }
    }

    Text {
        Layout.topMargin: root.compact ? 3 : 8
        visible: root.patterned
        text: root.compact ? qsTr("Color") + " · " + root.palettes.find(p => p.key === root.preferences.palette).label : qsTr("Color")
        font.family: root.settingsFontFamily
        font.pixelSize: 14
        color: root.accentColor
    }

    GridLayout {
        Layout.fillWidth: true
        visible: root.patterned
        columns: Math.max(1, Math.min(5, Math.floor((root.width + 8) / (root.compact ? 48 : 106))))
        uniformCellWidths: true
        columnSpacing: root.compact ? 4 : 8
        rowSpacing: root.compact ? 0 : 8

        Repeater {
            model: root.palettes
            delegate: AbstractButton {
                id: card
                required property var modelData
                readonly property var stops: Art.gradients[modelData.key]
                readonly property bool selected: root.preferences.palette === modelData.key
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredHeight: root.compact ? 44 : 64
                padding: root.compact ? 5 : 8
                text: modelData.label
                Accessible.role: Accessible.RadioButton
                Accessible.checked: selected
                hoverEnabled: true
                onClicked: {
                    root.preferences.palette = modelData.key
                    root.preferences.save()
                    root.palettePicked()
                }

                background: Rectangle {
                    radius: 14
                    color: card.hovered || card.visualFocus ? root.surfaceColor : root.backgroundColor
                    PanelBorder { edgeColor: root.previewBorderColor }
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 6
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: card.stops ? card.stops[0] : root.preferences.ink }
                            GradientStop { position: 0.5; color: card.stops ? card.stops[1] : root.preferences.ink }
                            GradientStop { position: 1; color: card.stops ? card.stops[2] : root.preferences.ink }
                        }
                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.rightMargin: 4
                            width: 20
                            height: 20
                            radius: width / 2
                            color: root.surfaceColor
                            border.color: Qt.alpha(root.accentColor, 0.45)
                            visible: card.selected
                            ColorImage {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                source: "resources/checked.svg"
                                accentColor: root.accentColor
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !root.compact
                        text: card.text
                        color: card.selected || card.visualFocus ? root.accentColor : root.textColor
                        font.family: root.settingsFontFamily
                        font.pixelSize: 12
                        font.weight: card.selected ? Font.Medium : Font.Normal
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    component Adjustment: SettingsAdjustment {
        preferences: root.preferences
        range: Art.ranges[key]
        accentColor: root.accentColor
        settingsFontFamily: root.settingsFontFamily
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.topMargin: root.compact ? 8 : 16
        visible: root.patterned
        columns: root.compact ? 1 : 2
        uniformCellWidths: true
        columnSpacing: 20
        rowSpacing: root.compact ? 0 : 4

        Adjustment { label: qsTr("Opacity"); key: "strength" }
        Adjustment { label: qsTr("Spacing"); key: "spacing" }
        Adjustment { label: qsTr("Size variation"); key: "variation" }
        Adjustment { label: qsTr("Rotation range"); key: "tilt" }
        Adjustment { label: qsTr("Density"); key: "density" }
    }
}
