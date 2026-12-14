import QtQuick
import QtQuick.Controls.Material

Menu {
    id: popup
    required property var host
    required property Item backdrop
    property bool compact: true

    popupType: Popup.Item
    enter: MenuTransition {}
    exit: MenuTransition { closing: true }
    topInset: 0
    bottomInset: 0
    padding: compact ? 3 : 0
    verticalPadding: padding

    // Size before opening, even while the menu's children are invisible.
    readonly property size rowsSize: {
        let widest = 150
        let total = 0
        for (let i = 0; i < count; ++i) {
            const row = itemAt(i)
            if (!row?.offered) continue
            widest = Math.max(widest, row.implicitWidth)
            total += row.height
        }
        return Qt.size(widest, total)
    }
    width: rowsSize.width + 2 * padding
    height: rowsSize.height + 2 * padding
    onOpened: contentItem.forceLayout()
    background: MediaBubble {
        host: popup.host
        glass: popup.host.selectionGlass
        glassEnabled: glass.active && glass.messageMenu
        backdrop: popup.backdrop
    }

    component Entry: MyMenuItem {
        property bool offered: true
        visible: offered
        height: offered ? (menu?.compact ? 32 : implicitHeight) : 0
        leftAlign: true
        iconLeftMargin: menu?.compact ? 6 : 15
        extraLabelMargin: menu?.compact ? 4 : 0
        colorAccent: menu?.host?.theme?.accent ?? "transparent"
        colorRedAccent: menu?.host?.theme?.redAccent ?? "transparent"
        opacity: enabled ? 1 : 0.45
    }
}
