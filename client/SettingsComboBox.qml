import QtQuick
import QtQuick.Controls.Material

ComboBox {
    id: control
    required property color accentColor
    required property color baseColor
    required property color surfaceColor
    required property color borderColor

    leftPadding: 0
    rightPadding: 0
    contentItem: Text {
        leftPadding: fieldSurface.textInset
        rightPadding: 16 + control.indicator.width + control.spacing
        text: control.displayText
        font.pixelSize: 13
        font.family: control.font.family
        font.weight: Font.Normal
        color: control.accentColor
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    indicator: ColorImage {
        x: control.width - width - 10
        y: (control.height - height) / 2
        width: 14
        height: 14
        source: "resources/arrow_left.svg"
        rotation: -90
        accentColor: control.accentColor
    }

    background: GlassFieldSurface {
        id: fieldSurface
        baseColor: control.baseColor
        edgeColor: Qt.rgba(control.accentColor.r, control.accentColor.g, control.accentColor.b, 0.10)
    }

    popup: Popup {
        y: control.height
        width: control.width
        padding: 0
        background: Rectangle {
            color: control.surfaceColor
            border.color: control.borderColor
            border.width: 1
            radius: 14

            PanelBorder {
                edgeColor: control.borderColor
            }
        }

        contentItem: ListView {
            clip: true
            implicitHeight: Math.min(contentHeight, control.Window.height - 16)
            ScrollIndicator.vertical: ScrollIndicator {}
            model: control.popup.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
        }
    }

    delegate: ItemDelegate {
        id: option
        required property int index
        hoverEnabled: !Platform.isMobile
        highlighted: hoverEnabled && control.highlightedIndex === index

        width: control.width
        padding: 10

        background: Rectangle {
            // Transparent base reveals the popup's elevated surface; hover
            // brightens it ~3% via a theme-agnostic white overlay.
            color: option.highlighted ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
            radius: 8
            anchors.fill: parent
            anchors.margins: 2
        }

        contentItem: Text {
            text: control.textAt(option.index)
            font.pixelSize: 13
            font.family: control.font.family
            font.weight: Font.Normal
            color: control.accentColor
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
    }
}
