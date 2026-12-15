import QtQuick
import QtTest
import ".."

Item {
    id: scene
    width: 360
    height: 100
    readonly property var theme: ({accent: "white", background: "#111111"})
    readonly property color messageBubbleFill: "#222222"
    readonly property color messageBubbleRim: "gray"
    Item { id: underlay }
    ReactionBar {
        id: bar
        host: scene
        backdrop: underlay
        glass: ({active: false, refraction: 0, blur: 0, tint: 0, highlightBrightness: 0})
        width: mobile ? 322 : 284
        mobile: true
        emojiFamily: "Sans"
    }
    SignalSpy { id: choices; target: bar; signalName: "picked" }
    SignalSpy { id: expand; target: bar; signalName: "expand" }
    Component {
        id: glassMenu
        Item {
            id: popup
            width: 284
            height: 90
            readonly property var prefs: ({active: true, messageMenu: true, refraction: 0,
                                          blur: 0, tint: 0, highlightBrightness: 0})
            ReactionBar {
                id: strip
                width: parent.width
                mobile: false
                host: scene
                glass: popup.prefs
                backdrop: underlay
                emojiFamily: "Sans"
            }
            Item {
                anchors.fill: parent
                MediaBubble {
                    anchors.fill: parent
                    anchors.topMargin: strip.height + 6
                    positionRoot: popup
                    host: scene
                    glass: popup.prefs
                    glassEnabled: true
                    backdrop: underlay
                }
            }
        }
    }
    TestCase {
        name: "ReactionBar"
        when: windowShown
        function test_glassTracksPopup() {
            const popup = createTemporaryObject(glassMenu, scene)
            verify(waitForPolish(scene.Window.window))
            const surfaces = []
            function collect(item) {
                if (item instanceof WallpaperGlass) surfaces.push(item)
                for (const child of item.children) collect(child)
            }
            collect(popup)
            compare(surfaces.length, 3)
            for (const position of [Qt.point(6, 2), Qt.point(65, 9)]) {
                popup.x = position.x
                popup.y = position.y
                for (const surface of surfaces)
                    compare(surface.sampleOrigin, surface.mapToItem(underlay, 0, 0))
            }
        }
        function test_desktopHover() {
            bar.mobile = false
            mouseMove(scene, scene.width - 1, scene.height - 1)
            verify(waitForPolish(bar.Window.window))
            const before = grabImage(bar)
            mouseMove(bar, 5 + (bar.width - 10) / 16, bar.height / 2)
            wait(150)
            verify(grabImage(bar).equals(before))
        }
        function test_select_data() {
            return [{tag: "mobile", mobile: true}, {tag: "desktop", mobile: false}]
        }
        function test_select(data) {
            bar.mobile = data.mobile
            choices.clear()
            expand.clear()
            verify(waitForPolish(bar.Window.window))
            const cell = (bar.width - 10) / 8
            for (let i = 0; i < 7; ++i) {
                mouseClick(bar, 5 + (i + 0.5) * cell, bar.height / 2)
                compare(choices.count, i + 1)
                verify(choices.signalArguments[i][0].length > 0)
            }
            compare(expand.count, 0)
            mouseClick(bar, bar.width - 5 - cell / 2, bar.height / 2)
            compare(expand.count, 1)
            compare(choices.count, 7)
        }
    }
}
