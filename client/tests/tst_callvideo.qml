import QtQuick
import QtMultimedia
import QtTest
import ".."

Item {
    width: 900
    height: 900
    QtObject {
        id: mockStreams
        property bool localVisible: false
        property bool remoteVisible: false
        property bool attached: false
        function attach(local, remote) { attached = local !== remote && !!local && !!remote }
    }
    CallVideoSurface {
        id: surface
        width: 390
        height: 840
        streams: mockStreams
        topInset: 60
        sideInset: 0
        bottomInset: 100
    }
    SignalSpy { id: moves; target: surface; signalName: "windowDragRequested" }
    SignalSpy { id: taps; target: surface; signalName: "tapped" }
    TestCase {
        name: "CallVideoLayout"
        when: windowShown
        function init() {
            surface.width = 390
            surface.height = 840
            surface.horizontal = 1
            surface.vertical = 0.14
            mockStreams.localVisible = false
            mockStreams.remoteVisible = false
            moves.clear()
            taps.clear()
        }
        function test_drag_data() {
            return [{tag: "mouse", touch: false}, {tag: "touch", touch: true}]
        }
        function test_drag(data) {
            mockStreams.localVisible = true
            mockStreams.remoteVisible = true
            const local = findChild(surface, "localVideo")
            const origin = Qt.point(local.x, local.y)
            const x = Math.round(local.x + 18)
            const y = Math.round(local.y + 28)
            const finger = data.touch ? touchEvent(surface) : null
            if (finger) finger.press(0, surface, x, y).commit()
            else mousePress(surface, x, y)
            for (let i = 1; i <= 20; i++) {
                if (finger) finger.move(0, surface, x - 10*i, y + 18*i).commit()
                else mouseMove(surface, x - 10*i, y + 18*i, 2, Qt.LeftButton)
                wait(5)
                if (i >= 3) {
                    fuzzyCompare(local.x, origin.x - 10*i, 1)
                    fuzzyCompare(local.y, origin.y + 18*i, 1)
                }
            }
            if (finger) finger.release(0, surface, x - 200, y + 360).commit()
            else mouseRelease(surface, x - 200, y + 360)
            compare(moves.count, 0)
            compare(taps.count, 0)
            mockStreams.remoteVisible = false
            mockStreams.remoteVisible = true
            fuzzyCompare(local.x, origin.x - 200, 1)
            fuzzyCompare(local.y, origin.y + 360, 1)
        }
        function test_switches_data() {
            return [{tag: "portrait", w: 390, h: 840},
                    {tag: "landscape", w: 840, h: 390},
                    {tag: "desktop", w: 640, h: 640}]
        }
        function test_switches(data) {
            surface.width = data.w
            surface.height = data.h
            verify(mockStreams.attached)
            const local = findChild(surface, "localVideo")
            const remote = findChild(surface, "remoteVideo")
            const preview = local.children.find(item => item instanceof VideoOutput)
            verify(!local.visible && !remote.visible)
            mockStreams.localVisible = true
            verify(local.visible && !remote.visible)
            verify(!preview.layer.enabled)
            compare(local.width, surface.width)
            compare(local.height, surface.height)
            mouseDrag(surface, 70, 120, 80, 30)
            compare(moves.count, 1)
            compare(taps.count, 0)
            mockStreams.remoteVisible = true
            verify(remote.visible && local.visible)
            verify(preview.layer.enabled)
            compare(remote.width, surface.width)
            compare(remote.height, surface.height)
            verify(local.width < surface.width / 2 && local.x > surface.width / 2)
            const right = local.x
            mouseDrag(local, local.width / 2, local.height / 2, -95, 25)
            verify(local.x < right)
            verify(local.y >= surface.topInset)
            compare(moves.count, 1)
            compare(taps.count, 0)
            mouseDrag(surface, 40, 120, 70, 25)
            compare(moves.count, 2)
            compare(taps.count, 0)
            mouseClick(surface, 40, 120)
            compare(taps.count, 1)
            mockStreams.remoteVisible = false
            verify(!preview.layer.enabled)
            compare(local.x, 0)
            compare(local.y, 0)
            compare(local.width, surface.width)
            compare(local.height, surface.height)
            mockStreams.localVisible = false
            mockStreams.remoteVisible = true
            verify(remote.visible && !local.visible)
            mockStreams.remoteVisible = false
            verify(!surface.active)
        }
    }
}
