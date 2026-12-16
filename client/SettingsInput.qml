import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Controls.Material

Basic.TextField {
    id: input
    ContextMenu.menu: null
    FieldSelection { id: selection }
    required property color accentColor
    required property color baseColor
    property color edgeColor: Qt.alpha(accentColor, 0.10)
    property bool password: false

    function focusForInput() {
        if (!activeFocus)
            forceActiveFocus()
        else if (Platform.isAndroid)
            Qt.callLater(selection.showKeyboard)
    }

    echoMode: password && !reveal.pressed ? TextInput.Password : TextInput.Normal
    passwordMaskDelay: 0
    font.letterSpacing: echoMode === TextInput.Password ? 3 : 0
    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData
                      | (password ? Qt.ImhHiddenText : 0)
    // Change password and Next can focus an editor without a tap.
    onActiveFocusChanged: {
        if (password && activeFocus && Platform.isAndroid && focusReason !== Qt.MouseFocusReason)
            Qt.callLater(selection.showKeyboard)
    }

    implicitHeight: 44
    leftPadding: surface.textInset
    rightPadding: reveal.visible ? reveal.width + 4 : 12
    topPadding: 0
    bottomPadding: 0
    verticalAlignment: TextInput.AlignVCenter
    horizontalAlignment: TextInput.AlignLeft
    font.family: "Roboto"
    font.pixelSize: 14
    color: accentColor
    selectionColor: accentColor
    selectedTextColor: baseColor
    Material.foreground: accentColor
    Material.accent: accentColor

    Basic.Button {
        id: reveal
        visible: input.password && input.length > 0
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 44
        height: parent.height
        z: 3
        padding: 0
        background: null
        hoverEnabled: false
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        focusPolicy: Qt.NoFocus
        Accessible.name: qsTranslate("Main", "Show")
        display: AbstractButton.IconOnly
        icon.source: "resources/eye.svg"
        icon.width: 20
        icon.height: 20
        icon.color: input.accentColor
    }

    background: GlassFieldSurface {
        id: surface
        baseColor: input.baseColor
        edgeColor: input.edgeColor
        inputFocused: input.activeFocus
    }
}
