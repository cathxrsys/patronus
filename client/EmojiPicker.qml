import QtQuick
import App.Ui 1.0
import QtQuick.Layouts
import QtQuick.Controls.Material
import "EmojiData.js" as EmojiData

// Emoji picker popup shown above the composer's smile button.
//
// Renders the bundled Unicode set (EmojiData.js, generated from Unicode's
// emoji-test.txt ∩ bundled font coverage) grouped into the standard nine
// categories, plus a synthetic "recent" group persisted via Settings. Emits
// `picked(emoji)` — the composer inserts it at the caret.
//
// Relies on ids/properties resolved from Main.qml's context (theme,
// Fonts, geologicaFont, Settings, Platform, mainWindow), the same
// dynamic-scoping pattern BoolSetting/TextSetting already use.
Popup {
    id: root
    required property bool keyboardInMotion

    signal picked(string emoji)
    signal backspace()
    property TextEdit keyboardTarget: null
    property bool reactionMode: false

    // close() starts the popup's exit transition. Only return focus once
    // the popup has actually closed, and only for the keyboard button.
    function switchToKeyboard(editor) {
        keyboardTarget = editor
        close()
    }

    onClosed: {
        const editor = keyboardTarget
        keyboardTarget = null
        if (!editor) return
        Qt.callLater(() => {
            if (root.visible || !editor || !editor.visible || !editor.enabled) return
            editor.forceActiveFocus()
            if (!editor.activeFocus) return
            if (Platform.isAndroid && AndroidSystemUi.available) {
                mainWindow.lastKeyboardTarget = editor
                AndroidSystemUi.showKeyboardWithHints(editor.inputMethodHints)
            } else {
                Qt.inputMethod.show()
            }
        })
    }

    property var filteredItems: null
    readonly property bool filtered: filteredItems !== null

    padding: 0
    modal: false
    // Never takes focus — stealing it would drop the composer's soft keyboard.
    // The composer's caret (cursorPosition) persists without focus, so inserts
    // still land correctly. Tapping an emoji stays inside the popup, so it
    // doesn't self-close.
    focus: false
    closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape

    readonly property int pad: 8
    readonly property int minCell: Platform.isMobile ? 44 : 38
    // Keeps the panel off the window edges. On mobile Main.qml already insets the
    // panel 8px on each side (x: 8, width: parent.width - 16), so here this mainly
    // holds the 8px gap above the bottom nav bar; on desktop it clamps the floating
    // bubble inside the window. (Must agree with the mobile x/width, or a popup too
    // wide for the margin gets shoved off the right edge.)
    margins: 8
    width: Platform.isMobile ? Math.min(mainWindow.width - 16, 340) : 348
    height: filtered ? Math.min(Platform.isMobile ? 260 : 296,
                                2 * pad + Math.ceil(currentList.length / grid.columns) * grid.cellHeight)
                     : (Platform.isMobile ? 260 : 296)

    // ---- recents (stored as a single space-separated string) ----
    property var recent: []
    function loadRecent() {
        var s = Settings.getTextSetting("recentEmoji", "")
        var parts = s.length > 0 ? s.split(" ") : []
        var out = []
        for (var i = 0; i < parts.length; i++)
            if (parts[i].length > 0)
                out.push(parts[i])
        recent = out
    }
    function pushRecent(e) {
        // Suggestions can insert an emote before the panel has been opened.
        if (!visible) loadRecent()
        var arr = recent.slice()
        // Older picker entries omitted the emoji presentation selector.
        var key = e.replace(/\uFE0F/g, "")
        var idx = arr.findIndex(entry => entry.replace(/\uFE0F/g, "") === key)
        if (idx !== -1)
            arr.splice(idx, 1)
        arr.unshift(e)
        if (arr.length > 32)
            arr = arr.slice(0, 32)
        recent = arr
        Settings.setTextSetting("recentEmoji", arr.join(" "))
    }

    function pickEntry(code) {
        // Updating the query or recents can destroy the clicked grid delegate.
        // Finish the action in the popup's context.
        if (!filtered) pushRecent(code)
        picked(code)
    }

    // ---- current view (one category at a time) ----
    readonly property var cats: EmojiData.categories
    property string currentKey: "recent"

    function listFor(key) {
        if (key === "recent") {
            var r = []
            for (var k = 0; k < recent.length; k++)
                r.push({ e: recent[k], source: Emotes.lookup(recent[k]).source || "" })
            return r
        }
        if (key === "custom")
            return Emotes.items
        for (var c = 0; c < cats.length; c++)
            if (cats[c].key === key)
                return cats[c].emoji
        return []
    }
    readonly property var currentList: filtered ? filteredItems : listFor(currentKey)
    onFilteredItemsChanged: grid.positionViewAtBeginning()

    onAboutToShow: {
        if (!filtered) {
            loadRecent()
            currentKey = recent.length > 0 ? "recent" : "smileys"
        }
    }

    background: Rectangle {
        radius: 12
        // Same treatment as the composer pill: background+1% brightness, plus
        // the tapered PanelBorder stroke (see PanelBorder.qml) instead of a
        // flat uniform border.
        color: mainWindow.mixColors(theme.background, Qt.rgba(1, 1, 1, 1), 0.01)

        PanelBorder {
            edgeColor: mainWindow.chatPanelBorderColor
        }
    }

    contentItem: ColumnLayout {
        spacing: 6

        // ---- grid ----
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: root.pad
            Layout.bottomMargin: root.filtered ? root.pad : 0
            Layout.leftMargin: root.pad
            Layout.rightMargin: root.pad
            GridView {
                id: grid
                anchors.fill: parent
                // Let the last row scroll completely past the floating button.
                bottomMargin: erase.visible ? erase.height + 8 : 0
                clip: true
                model: root.currentList

                // Show stills first, then start one visible row at a time.
                readonly property bool canAnimate: root.opened && !root.keyboardInMotion
                                                   && !moving && Application.state === Qt.ApplicationActive
                property int activeRows: 0
                onCanAnimateChanged: activeRows = 0
                onModelChanged: activeRows = 0
                Timer {
                    interval: grid.activeRows === 0 ? 90 : 40
                    repeat: true
                    running: grid.canAnimate && grid.activeRows < Math.ceil(grid.height / grid.cellHeight)
                    onTriggered: ++grid.activeRows
                }

                readonly property int columns: Math.max(6, Math.floor(width / root.minCell))
                cellWidth: Math.floor(width / columns)
                cellHeight: cellWidth
                readonly property int emoteSize: cellWidth - 8
                readonly property int emojiSize: Math.round(cellWidth * (Platform.isMobile ? 0.52 : 0.64))
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: PatronusScrollBar { thumbColor: theme.accent }

                // Empty state (mostly: recents tab before anything was picked).
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 24
                    visible: grid.count === 0
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: qsTr("No recent emoji yet")
                    color: theme.lowAccent
                    font.family: geologicaFont.name
                    font.pixelSize: 12
                }

                delegate: Item {
                    width: grid.cellWidth
                    height: grid.cellHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: root.filtered ? 0 : 7
                        color: cellHover.hovered ? mainWindow.mixColors(theme.background, theme.accent, 0.14)
                                                 : "transparent"
                    }
                    readonly property bool inView: y + height > grid.contentY
                                                   && y < grid.contentY + grid.height
                    PickerEmote {
                        anchors.centerIn: parent
                        width: grid.emoteSize
                        height: width
                        source: root.visible && parent.inView && modelData.source
                                ? modelData.source : ""
                        playing: parent.inView && grid.canAnimate && grid.activeRows > 0
                                 && parent.y < grid.contentY + grid.activeRows * grid.cellHeight
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !modelData.source
                        text: modelData.source ? "" : modelData.e
                        font.family: Fonts.emojiFamily
                        font.pixelSize: grid.emojiSize
                    }
                    ToolTip.visible: cellHover.hovered && !!modelData.source
                    ToolTip.text: modelData.code || modelData.e || ""
                    ToolTip.delay: 450
                    Accessible.name: modelData.code || modelData.n || modelData.e || ""
                    HoverHandler { id: cellHover; enabled: !Platform.isMobile }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.pickEntry(modelData.code || modelData.e)
                    }
                }
            }

            AbstractButton {
                id: erase
                visible: Platform.isMobile && !root.filtered && !root.reactionMode
                width: 44
                height: width
                anchors.right: parent.right
                anchors.rightMargin: 2
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2
                focusPolicy: Qt.NoFocus
                Accessible.name: qsTr("Backspace")
                onClicked: root.backspace()
                background: MediaBubble {
                    host: mainWindow
                    glass: glassPreferences
                    backdrop: grid
                    roundButton: true
                }
                contentItem: Item {
                    ColorImage {
                        anchors.centerIn: parent
                        width: 23
                        height: width
                        source: "resources/backspace.svg"
                        accentColor: theme.accent
                        opacity: erase.down ? 0.6 : 1
                    }
                }
            }
        }

        // ---- category tab strip ----
        Rectangle {
            visible: !root.filtered
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: mainWindow.chatPanelBorderColor
            opacity: 0.6
        }
        RowLayout {
            id: categories
            readonly property int iconSize: 16
            visible: !root.filtered
            Layout.fillWidth: true
            Layout.leftMargin: root.pad / 2
            Layout.rightMargin: root.pad / 2
            Layout.bottomMargin: 4
            spacing: 0

            // Recently used, the bundled emotes, then Unicode categories.
            Repeater {
                model: root.filtered ? [] : [{ key: "recent", icon: "🕒" }, { key: "custom", icon: "" }].concat(root.cats)
                delegate: Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Platform.isMobile ? 34 : 30
                    readonly property bool active: root.currentKey === modelData.key

                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.height - 4
                        height: width
                        radius: 6
                        visible: parent.active || tabHover.hovered
                        color: parent.active ? mainWindow.mixColors(theme.background, theme.accent, 0.18)
                                             : mainWindow.mixColors(theme.background, Qt.rgba(1, 1, 1, 1), 0.05)
                    }
                    PickerEmote {
                        anchors.centerIn: parent
                        width: categories.iconSize + 2
                        height: width
                        source: root.visible && modelData.key === "custom" ? Emotes.tabIcon : ""
                        playing: grid.canAnimate && grid.activeRows > 0
                        opacity: parent.active ? 1.0 : 0.72
                    }
                    Text {
                        anchors.centerIn: parent
                        text: modelData.icon
                        font.family: Fonts.emojiFamily
                        font.pixelSize: categories.iconSize
                        opacity: parent.active ? 1.0 : 0.72
                    }
                    HoverHandler { id: tabHover; enabled: !Platform.isMobile }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.currentKey = modelData.key
                            grid.positionViewAtBeginning()
                        }
                    }
                }
            }
        }
    }
}
