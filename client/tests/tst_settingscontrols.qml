import QtQuick
import QtQuick.Controls.Material
import QtTest
import ".."

Item {
    id: scene
    width: 360
    height: 600
    property int backs: 0
    readonly property var theme: ({accent: "#ffffff", background: "#111111"})
    readonly property color messageBubbleFill: "#222222"
    readonly property color messageBubbleRim: "#333333"
    readonly property Item selectionBackdrop: scene
    readonly property GlassPreferences selectionGlass: GlassPreferences { docked: false }
    FontLoader { id: geologicaFont; source: "../resources/fonts/geologica.ttf" }

    BackButton {
        id: back
        backAction: () => ++scene.backs
    }

    SettingsComboBox {
        id: picker
        host: scene
        x: 16
        y: 80
        width: scene.width - 32
        accentColor: scene.theme.accent
        baseColor: scene.theme.background
        model: ["One", "Two", "Three"]
    }

    NameStyleField {
        id: styles
        host: scene
        x: 16
        y: 380
        width: scene.width - 32
        styleCss: ""
    }

    ChoiceMenu {
        id: timer
        host: scene
        backdrop: scene
        x: scene.width - width - 10
        y: 60
        height: Math.min(implicitHeight, 100)
        choices: [{text: "Off", value: 0}, {text: "1 second", value: 1},
                  {text: "1 minute", value: 60}, {text: "7 days", value: 604800}]
        currentValue: 604800
        onChosen: value => currentValue = value
    }
    SignalSpy { id: choices; target: timer; signalName: "chosen" }

    TestCase {
        name: "SettingsControls"
        when: windowShown

        function test_backAction() {
            mouseClick(back)
            compare(scene.backs, 1)
            back.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Space)
            compare(scene.backs, 2)
        }

        function test_menuGlass() {
            mouseClick(picker)
            tryCompare(picker.popup, "opened", true)
            const bubble = picker.popup.background
            verify(bubble instanceof MediaBubble)
            compare(bubble.backdrop, scene.selectionBackdrop)
            compare(bubble.glassEnabled, scene.GraphicsInfo.api !== GraphicsInfo.Software)
            scene.selectionGlass.messageMenu = false
            compare(bubble.glassEnabled, false)
            compare(bubble.color, scene.messageBubbleFill)
            scene.selectionGlass.messageMenu = true
            keyClick(Qt.Key_Escape)
            tryCompare(picker.popup, "visible", false)
        }

        function test_timerMenu() {
            timer.open()
            tryCompare(timer, "opened", true)
            compare(timer.count, timer.choices.length)
            verify(timer.background instanceof MediaBubble)
            verify(timer.contentItem.contentY > timer.contentItem.originY)
            verify(timer.itemAt(3).selected)
            keyClick(Qt.Key_Escape)
            tryCompare(timer, "visible", false)
            compare(choices.count, 0)

            timer.open()
            tryCompare(timer, "opened", true)
            mouseClick(timer.itemAt(2))
            tryCompare(timer, "visible", false)
            compare(choices.count, 1)
            compare(timer.currentValue, 60)
            verify(timer.itemAt(2).selected)
            verify(!timer.itemAt(3).selected)
        }

        function test_selection() {
            picker.currentIndex = 0
            mouseClick(picker.indicator)
            tryCompare(picker.popup, "opened", true)
            const list = picker.popup.contentItem
            verify(list.itemAtIndex(0).selected)
            mouseClick(list.itemAtIndex(1))
            tryCompare(picker.popup, "visible", false)
            compare(picker.displayText, "Two")

            picker.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Space)
            tryCompare(picker.popup, "opened", true)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Return)
            tryCompare(picker.popup, "visible", false)
            compare(picker.displayText, "Three")
        }

        function test_presetPreview() {
            const presets = styles.children.find(item => item instanceof SettingsComboBox)
            styles.styleCss = "color: red"
            compare(presets.currentIndex, -1)
            styles.styleCss = presets.model[2].css
            compare(presets.currentIndex, 2)
            mouseClick(presets)
            tryCompare(presets.popup, "opened", true)
            const list = presets.popup.contentItem
            verify(list.itemAtIndex(2).selected)
            mouseClick(list.itemAtIndex(1))
            tryCompare(presets.popup, "visible", false)
            compare(styles.styleCss, presets.model[1].css)

            const last = presets.count - 1
            styles.styleCss = presets.model[last].css
            mouseClick(presets)
            tryCompare(presets.popup, "opened", true)
            verify(list.contentY > list.originY)
            verify(list.itemAtIndex(last).selected)
            keyClick(Qt.Key_Escape)
            tryCompare(presets.popup, "visible", false)
            compare(styles.styleCss, presets.model[last].css)
        }
    }
}
