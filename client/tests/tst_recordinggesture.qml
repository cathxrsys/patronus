import QtQuick
import QtTest
import ".."

Item {
    width: 300
    height: 300
    RecordingGesture {
        id: button
        x: 120
        y: 200
        width: 50
        height: 50
        legacy: true
        recording: false
        property int toggles: 0
        property int starts: 0
        property int sends: 0
        property int cancels: 0
        RecordingButtonIcon {
            id: glyph
            anchors.fill: parent
            recordSource: Qt.resolvedUrl("../resources/mic.svg")
            showSend: button.recording && !button.holding
            tint: "white"
            iconSize: 24
        }
        onToggleMode: toggles++
        onStartRecording: { recording = true; starts++ }
        onActivate: {
            if (recording) finishRecording(true)
            else startRecording()
        }
        onFinishRecording: send => {
            recording = false
            if (send) sends++
            else cancels++
        }
    }

    TestCase {
        name: "RecordingGesture"
        when: windowShown
        function init() {
            button.abort()
            button.legacy = true
            button.recording = false
            button.toggles = button.starts = button.sends = button.cancels = 0
        }
        function test_tap() {
            mouseClick(button, 25, 25)
            compare(button.toggles, 1)
            compare(button.starts, 0)
            compare(button.sends, 0)
        }
        function test_holdAndReleaseOutside() {
            mousePress(button, 25, 25)
            tryCompare(button, "holding", true)
            verify(button.showGuide)
            mouseMove(button, 25, -10)
            verify(button.progress > 0 && button.progress < 1)
            mouseRelease(button, 25, -10)
            compare(button.starts, 1)
            compare(button.sends, 1)
            compare(button.toggles, 0)
            verify(!button.showGuide)
        }
        function test_quickSwipeLocksBeforeHold() {
            mousePress(button, 25, 25)
            mouseMove(button, 25, -65)
            verify(button.locked)
            mouseRelease(button, 25, -65)
            verify(button.recording)
            compare(button.sends, 0)
            mouseClick(button, 25, 25)
            compare(button.sends, 1)
            compare(button.starts, 1)
            compare(button.toggles, 0)
        }
        function test_lockSurvivesReturnToButton() {
            mousePress(button, 25, 25)
            tryCompare(button, "holding", true)
            compare(glyph.sendProgress, 0)
            mouseMove(button, 25, -70)
            compare(button.progress, 1)
            verify(glyph.sendProgress < 1)
            mouseMove(button, 25, 25)
            mouseRelease(button, 25, 25)
            verify(button.recording)
            compare(button.starts, 1)
            compare(button.sends, 0)
            tryCompare(glyph, "sendProgress", 1)
            mouseClick(button, 25, 25)
            tryCompare(glyph, "sendProgress", 0)
        }
        function test_abort() {
            mousePress(button, 25, 25)
            tryCompare(button, "holding", true)
            button.abort()
            mouseRelease(button, 25, 25)
            compare(button.cancels, 1)
            compare(button.sends, 0)
            compare(button.toggles, 0)
        }
        function test_touchHoldAndLock() {
            const finger = touchEvent(button)
            finger.press(0, button, 25, 25).commit()
            tryCompare(button, "holding", true)
            finger.move(0, button, 25, -65).commit()
            tryCompare(button, "locked", true)
            finger.release(0, button, 25, -65).commit()
            tryCompare(button, "pressed", false)
            compare(button.starts, 1)
            compare(button.sends, 0)
            verify(button.recording)
        }
        function test_touchHoldAndSend() {
            const finger = touchEvent(button)
            finger.press(0, button, 25, 25).commit()
            tryCompare(button, "holding", true)
            finger.release(0, button, 25, 25).commit()
            tryCompare(button, "sends", 1)
            compare(button.starts, 1)
            compare(button.toggles, 0)
        }
        function test_defaultGestures() {
            button.legacy = false
            mousePress(button, 25, 25)
            mouseMove(button, 25, -15)
            mouseRelease(button, 25, -15)
            compare(button.toggles, 1)
            compare(button.starts, 0)
            mouseClick(button, 25, 25)
            verify(button.recording)
            mouseClick(button, 25, 25)
            compare(button.sends, 1)
        }
    }
}
