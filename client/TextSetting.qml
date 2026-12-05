import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls.Material

// Single-line labelled text field used across the settings page.
// The label sits above a clearly-bordered input box that lights up on focus,
// so it reads unmistakably as "something you can type into".
ColumnLayout {
    id: root
    property int textWeight: Font.Light

    ThemeDark {
        id: theme
    }

    property color accentColor: "white"
    property color lowAccentColor: "lightgray"
    property color lowestAccentColor: "lightgray"
    property color backgroundColor: theme.background
    property string settingText: "Setting Text"
    property string settingName: "settingName"
    property string defaultValue: ""
    property string placeholderText: ""
    property string inputText: settingInput.text

    property color panelBorderColor: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.10)

    Layout.fillWidth: true
    // A little breathing room above each styled field so stacked inputs don't crowd.
    Layout.topMargin: 14

    spacing: 8

    Text {
        text: settingText
        font.pixelSize: 14
        color: accentColor
        font.family: geologicaFont.name
        font.weight: root.textWeight
        Layout.fillWidth: true
    }

    SettingsInput {
        id: settingInput
        Layout.fillWidth: true
        accentColor: root.accentColor
        baseColor: root.backgroundColor
        edgeColor: root.panelBorderColor
        font.weight: root.textWeight
        placeholderText: root.placeholderText
        placeholderTextColor: root.lowAccentColor

        // Seed once so reattaching the Android IME preserves edits.
        Component.onCompleted: text = Settings.getTextSetting(root.settingName, root.defaultValue)
        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData
        onActiveFocusChanged: {
            if (activeFocus && Platform.isAndroid && AndroidSystemUi.available) {
                Qt.callLater(function() {
                    if (settingInput.activeFocus) {
                        settingInput.Window.window.lastKeyboardTarget = settingInput
                        AndroidSystemUi.showKeyboard()
                    }
                })
            }
        }
    }
}
