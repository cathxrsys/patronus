import QtQuick
import QtQuick.Controls.Material
import QtQuick.Controls.impl as ControlsImpl
import QtQuick.Templates as T
import QtQml.Models

// A button opens this menu directly. Combo boxes share its visuals but let
// Qt handle their delegate model, keyboard navigation and selection.
T.Menu {
    id: popup
    required property var host
    required property Item backdrop
    required property var choices
    required property int currentValue
    signal chosen(int value)

    popupType: T.Popup.Item
    margins: 8
    padding: 5
    font.pixelSize: Platform.isMobile ? 15 : 14
    font.weight: Font.Normal
    implicitWidth: Math.max(164, ...choices.map(choice => Math.ceil(metrics.advanceWidth(choice.text)) + 54))
    implicitHeight: choices.length * list.optionHeight + 2 * padding
    enter: MenuTransition {}
    exit: MenuTransition { closing: true }

    FontMetrics { id: metrics; font: popup.font }
    background: Surface {
        host: popup.host
        backdrop: popup.backdrop
    }
    contentItem: Options {
        id: list
        model: popup.contentModel
        currentIndex: popup.currentIndex
        accentColor: popup.host.theme.accent
    }
    onAboutToShow: Qt.callLater(() => {
        const index = choices.findIndex(choice => choice.value === currentValue)
        if (visible && index >= 0)
            list.positionViewAtIndex(index, ListView.Center)
    })

    Instantiator {
        model: popup.choices
        delegate: Option {
            required property var modelData
            width: popup.availableWidth
            height: list.optionHeight
            text: modelData.text
            selected: modelData.value === popup.currentValue
            accentColor: popup.host.theme.accent
            font: popup.font
            onTriggered: popup.chosen(modelData.value)
        }
        onObjectAdded: (index, item) => popup.insertItem(index, item)
        onObjectRemoved: (index, item) => popup.removeItem(item)
    }

    component Surface: MediaBubble {
        glass: host.selectionGlass
        glassEnabled: glass.active && glass.messageMenu && GraphicsInfo.api !== GraphicsInfo.Software
    }

    component Options: ListView {
        id: options
        required property color accentColor
        readonly property int optionHeight: Platform.isMobile ? 44 : 34
        clip: true
        highlightMoveDuration: 0
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: PatronusScrollBar { thumbColor: options.accentColor }
    }

    component Option: T.MenuItem {
        id: option
        required property bool selected
        required property color accentColor
        leftPadding: mirrored ? 12 : 32
        rightPadding: mirrored ? 32 : 12
        verticalPadding: 0
        hoverEnabled: !Platform.isMobile
        Accessible.selected: selected
        HoverHandler { cursorShape: Qt.PointingHandCursor }

        background: ContinuousRectangle {
            radius: 11
            color: Qt.alpha(option.accentColor, option.down ? 0.16 : option.hoverEnabled && option.highlighted ? 0.075 : 0)
            ControlsImpl.IconImage {
                visible: option.selected
                anchors.verticalCenter: parent.verticalCenter
                x: option.mirrored ? parent.width - width - 8 : 8
                width: 18
                height: 18
                source: "resources/checked.svg"
                sourceSize: Qt.size(54, 54)
                color: option.accentColor
            }
        }

        contentItem: Text {
            text: option.text
            font: option.font
            color: option.accentColor
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
    }
}
