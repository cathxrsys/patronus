pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material
import "NameStyleParser.js" as NSP
import "NameStylePresets.js" as Presets

// -----------------------------------------------------------------------------
// NameStyleField
//
// Self-contained editor for a "unique name style": a preset picker, an editable
// CSS field (restricted subset), a live validity hint and a live preview of the
// user's own "First Last" with the style applied.
//
// Read `styleCss` to get the current value to save. `valid` tells whether the
// current text passes the strict parser (invalid styles are simply ignored when
// rendering, but the hint lets the user know).
// -----------------------------------------------------------------------------
ColumnLayout {
    id: root
    required property var host
    property int textWeight: Font.Light

    FontLoader {
        id: geologicaFont
        source: "resources/fonts/geologica.ttf"
    }
    ThemeDark {
        id: theme
    }

    property color accentColor: theme.accent
    property color lowAccentColor: theme.lowAccent
    property color lowestAccentColor: theme.lowestAccent
    property color backgroundColor: theme.background

    property string settingName: "nameStyle"
    property string previewFirstName: "Ivan"
    property string previewLastName: "Ivanov"

    // Raw-CSS editing is for people who know CSS, so it stays collapsed by
    // default; everyone else just picks a preset. Toggled from the "Style" header.
    property bool cssExpanded: false

    // Public outputs.
    property alias styleCss: cssArea.text
    readonly property bool valid: NSP.isValid(cssArea.text)

    Layout.fillWidth: true
    spacing: 8

    Text {
        text: qsTr("Preset")
        font.pixelSize: 14
        color: root.accentColor
        font.family: geologicaFont.name
        font.weight: root.textWeight
        Layout.fillWidth: true
    }

    SettingsComboBox {
        id: presetPicker
        host: root.host
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredHeight: Platform.isMobile ? 46 : 42
        Accessible.name: qsTr("Preset")
        font.family: geologicaFont.name
        accentColor: root.accentColor
        baseColor: root.backgroundColor
        model: [{ name: qsTr("Default (no style)"), css: "" }, ...Presets.list]
        textRole: "name"
        currentIndex: {
            const css = cssArea.text.trim()
            return model.findIndex(option => option.css.trim() === css)
        }
        displayText: currentIndex < 0 ? qsTr("Custom") : currentText
        onActivated: index => cssArea.text = model[index].css

        delegate: SettingsComboBox.Option {
            id: preset
            picker: presetPicker
            contentItem: StyledName {
                firstName: preset.text
                styleCss: presetPicker.model[preset.index].css
                fallbackColor: presetPicker.accentColor
                pixelSize: 15
                fontFamily: presetPicker.font.family
                fontWeight: Font.Medium
                elide: Text.ElideRight
            }
        }
    }

    // ---- editable CSS (advanced, collapsed by default) ---------------------
    // Clickable header that expands/collapses the raw-CSS editor below.
    Item {
        id: cssHeader
        Layout.fillWidth: true
        Layout.topMargin: 4
        implicitHeight: cssHeaderRow.implicitHeight

        RowLayout {
            id: cssHeaderRow
            anchors.left: parent.left
            width: Math.min(implicitWidth, parent.width)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Text {
                text: qsTr("Style")
                font.pixelSize: 14
                color: root.accentColor
                font.family: geologicaFont.name
                font.weight: root.textWeight
            }
            Text {
                text: qsTr("(CSS — for advanced users)")
                font.pixelSize: 11
                color: root.lowAccentColor
                font.family: geologicaFont.name
                font.weight: root.textWeight
                verticalAlignment: Text.AlignVCenter
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Chevron {
                color: root.accentColor
                Layout.alignment: Qt.AlignVCenter
                rotation: root.cssExpanded ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: 120 } }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.cssExpanded = !root.cssExpanded
        }
    }

    ContinuousRectangle {
        visible: root.cssExpanded
        Layout.fillWidth: true
        Layout.preferredHeight: Math.max(70, cssArea.contentHeight + cssArea.topPadding + cssArea.bottomPadding + 2)
        color: "transparent"
        border.color: cssArea.text.length > 0 && !root.valid ? theme.redAccent : root.lowestAccentColor
        border.width: 1
        radius: 4

        TextArea {
            id: cssArea
            ContextMenu.menu: null
            selectionColor: root.accentColor
            FieldSelection {}
            anchors.fill: parent
            text: Settings.getTextSetting(root.settingName, "")
            leftPadding: 10
            rightPadding: 10
            topPadding: 8
            bottomPadding: 8
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            font.pixelSize: 12
            font.family: "Roboto"
            color: root.accentColor
            selectedTextColor: root.backgroundColor
            Material.foreground: root.accentColor
            Material.background: root.lowAccentColor
            background: Rectangle { color: "transparent" }
            // No predictive text: this is code, not prose.
            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
        }
    }

    Text {
        Layout.fillWidth: true
        font.pixelSize: 11
        font.family: geologicaFont.name
        visible: root.cssExpanded && cssArea.text.length > 0
        text: root.valid ? qsTr("Style is valid") : qsTr("Invalid style — it will not be applied")
        color: root.valid ? root.accentColor : theme.redAccent
    }

    // ---- live preview ------------------------------------------------------
    Text {
        text: qsTr("Preview")
        font.pixelSize: 14
        color: root.accentColor
        font.family: geologicaFont.name
        font.weight: root.textWeight
        Layout.fillWidth: true
        Layout.topMargin: 4
    }

    ContinuousRectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 64
        radius: 4
        color: root.backgroundColor
        border.color: Qt.alpha(root.lowestAccentColor, root.lowestAccentColor.a * 0.5)
        border.width: 1

        StyledName {
            anchors.centerIn: parent
            width: parent.width - 24
            firstName: root.previewFirstName.length > 0 ? root.previewFirstName : "Anonymous"
            lastName: root.previewLastName
            styleCss: cssArea.text
            fallbackColor: root.accentColor
            pixelSize: 24
            fontFamily: geologicaFont.name
            fontWeight: Font.Medium
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }
}
