import QtQuick
import QtTest
import ".."

Item {
    id: scene
    width: 360
    height: 300
    readonly property var theme: ({ background: "#111", text: "#fff", accent: "#fc0" })
    readonly property var selectionGlass: ({ active: false, refraction: 0, tint: 0, blur: 0, highlightBrightness: 0 })
    readonly property color messageBubbleFill: "#222"
    readonly property color messageBubbleRim: "#333"

    QtObject {
        id: playback
        property bool playing: true
        property bool playbackPaused: false
        property int playbackDurationMs: 2000
        property int playbackPositionMs: 500
        property real speed: 1
        function choose(rate) { speed = rate }
        function toggleCurrentPlayback() {
            playing = !playing
            playbackPaused = !playing
        }
        function stopPlayback() {
            playing = false
            playbackPaused = false
        }
    }
    Item { id: background; anchors.fill: parent }
    VoicePlaybackControls {
        id: bar
        x: 8
        width: scene.width - 16
        height: 34
        host: scene
        backdrop: background
        player: playback
        preferences: playback
        family: "Sans"
        author: "A very long author name that must leave the controls visible"
        sentAt: "вчера в 04:57"
    }
    Item {
        id: bubble
        y: 200
        width: 300
        height: 60
        property int replies: 0
        property real position: -1
        DragHandler {
            target: null
            enabled: !track.pressed
            yAxis.enabled: false
            onActiveChanged: if (active) bubble.replies++
        }
        VoiceSeekArea {
            id: track
            x: 50
            width: 200
            height: 24
            Binding {
                target: bar
                property: "seekPreview"
                when: track.pressed
                value: track.ratio
            }
            onSeekRequested: position => bubble.position = position
        }
    }
    TestCase {
        name: "VoicePlayback"
        when: windowShown
        function init() {
            playback.speed = 1
            playback.playing = true
            playback.playbackPaused = false
            verify(waitForPolish(scene.Window.window))
        }
        function test_shortAuthorFits() {
            const label = findChild(bar, "voiceAuthor")
            bar.author = "You"
            verify(waitForPolish(scene.Window.window))
            verify(!label.truncated)
            verify(label.width >= label.implicitWidth)
            bar.author = "A very long author name that must leave the controls visible"
            verify(waitForPolish(scene.Window.window))
            verify(label.truncated)
        }
        function test_dragWaveform() {
            bubble.replies = 0
            mousePress(track, 180, 12)
            mouseMove(track, 40, 12)
            mouseMove(track, 20, 12)
            verify(track.pressed)
            fuzzyCompare(track.ratio, 0.1, 0.001)
            mouseRelease(track, 20, 12)
            fuzzyCompare(bubble.position, 0.1, 0.001)
            compare(bubble.replies, 0)
            mouseDrag(bubble, 210, 45, -90, 0)
            compare(bubble.replies, 1)
        }
        function test_touchWaveform() {
            bubble.replies = 0
            const finger = touchEvent(track)
            finger.press(0, track, 175, 12).commit()
            wait(track.pressAndHoldInterval + 100)
            verify(track.pressed)
            tryCompare(bar, "progress", 0.875)
            finger.move(0, track, 120, 12).commit()
            finger.move(0, track, 50, 12).commit()
            finger.move(0, track, 30, 12).commit()
            tryCompare(track, "pressed", true)
            tryCompare(bar, "progress", 0.15)
            finger.release(0, track, 30, 12).commit()
            tryCompare(bubble, "position", 0.15)
            compare(bubble.replies, 0)
            compare(bar.progress, 0.25)
        }
        function test_tapAndDragPastEnd() {
            mouseClick(track, 80, 12)
            fuzzyCompare(bubble.position, 0.4, 0.001)
            mouseDrag(track, 20, 12, 210, 0)
            compare(bubble.position, 1)
        }
        function test_pauseResumeAndClose() {
            compare(bar.progress, 0.25)
            mouseClick(bar, 18, 17)
            verify(playback.playbackPaused)
            verify(bar.active)
            mouseClick(bar, 18, 17)
            verify(playback.playing)
            mouseClick(bar, bar.width - 18, 17)
            verify(!bar.active)
        }
        function test_quickSpeed() {
            for (const rate of [1.5, 2, 1]) {
                mouseClick(bar, bar.width - 52, 17)
                compare(playback.speed, rate)
            }
        }
        function test_holdSpeed() {
            mousePress(bar, bar.width - 52, 17)
            wait(600)
            mouseRelease(bar, bar.width - 52, 17)
            compare(playback.speed, 1)
            // Center preset in the bottom row of the picker.
            mouseClick(scene, bar.x + bar.width - 132, bar.height + 102)
            compare(playback.speed, 1.2)
            wait(150)
        }
    }
}
