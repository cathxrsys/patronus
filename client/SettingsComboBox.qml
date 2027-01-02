import QtQuick
import QtQuick.Window
import QtQuick.Controls.Material
import QtQuick.Templates as T

ComboBox {
    id: control
    required property color accentColor
    required property color baseColor
    required property var host
    readonly property int optionHeight: options.optionHeight

    implicitHeight: Platform.isMobile ? 46 : 36
    font.pixelSize: Platform.isMobile ? 15 : 14
    font.weight: Font.Normal
    leftPadding: mirrored ? 40 : fieldSurface.textInset
    rightPadding: mirrored ? fieldSurface.textInset : 40
    hoverEnabled: !Platform.isMobile
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    contentItem: Text {
        text: control.displayText
        font: control.font
        color: control.accentColor
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    indicator: Column {
        x: control.mirrored ? fieldSurface.textInset : control.width - width - fieldSurface.textInset
        y: (control.height - height) / 2
        spacing: 3
        scale: 0.9
        opacity: control.down || control.hovered || control.visualFocus ? 0.72 : 0.54
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Chevron { width: 10; height: 6; strokeWidth: 1.35; color: control.accentColor; rotation: 180 }
        Chevron { width: 10; height: 6; strokeWidth: 1.35; color: control.accentColor }
    }

    background: GlassFieldSurface {
        id: fieldSurface
        baseColor: control.baseColor
        edgeColor: Qt.alpha(control.accentColor, 0.12)
        inputFocused: control.down || control.visualFocus
        color: Qt.tint(baseColor, Qt.alpha(control.accentColor, control.down ? 0.07 : control.hovered ? 0.055 : 0.025))
        border.color: control.visualFocus ? Qt.alpha(control.accentColor, 0.65) : "transparent"
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    popup: T.Popup {
        id: menu
        popupType: T.Popup.Item
        y: control.height + 5
        width: control.width
        height: Math.min(Math.min(control.count, Platform.isMobile ? 7 : 9) * control.optionHeight + padding * 2,
                         control.Window.height - 2 * margins)
        margins: 8
        padding: 5
        transformOrigin: y < 0 ? Item.Bottom : Item.Top
        enter: MenuTransition {}
        exit: MenuTransition { closing: true }
        onAboutToShow: Qt.callLater(() => {
            if (visible && control.currentIndex >= 0)
                options.positionViewAtIndex(control.currentIndex, ListView.Center)
        })

        background: ChoiceMenu.Surface {
            host: control.host
            backdrop: host.selectionBackdrop
        }

        contentItem: ChoiceMenu.Options {
            id: options
            accentColor: control.accentColor
            model: menu.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
        }
    }

    delegate: Option { picker: control }

    // The profile style picker supplies a live preview as its content item.
    component Option: ChoiceMenu.Option {
        required property int index
        required property SettingsComboBox picker
        selected: picker.currentIndex === index
        accentColor: picker.accentColor
        text: picker.textAt(index)
        font: picker.font
        width: picker.popup.availableWidth
        height: picker.optionHeight
        hoverEnabled: picker.hoverEnabled
        highlighted: picker.highlightedIndex === index
    }
}
