import QtQuick
import QtTest
import ".."

Item {
    id: scene
    width: 300
    height: 300
    QtObject {
        id: playback
        property string clipUrl
        readonly property bool active: !!clipUrl
        property bool playbackPaused: false
        property bool seekable: true
        property real seekPreview: -1
        property int position: 0
        property int duration: 10000
        property int playbackState: 0
        readonly property int playbackDurationMs: duration
        readonly property int playbackPositionMs: seekPreview >= 0 ? seekPreview * duration : position
        property var videoOutput
        function startClip(url) { clipUrl = url.toString(); position = 0 }
        function toggleCurrentPlayback() { playbackPaused = !playbackPaused }
        function sync() {}
    }
    VideoNotePlayer {
        id: tile
        anchors.fill: parent
        inputUrl: "file:///test.mp4"
        player: playback
        canPlay: true
        accent: "white"
        holdInterval: 400
    }
    TestCase {
        name: "VideoNotePlayer"
        when: windowShown
        function init() {
            playback.clipUrl = ""
            playback.playbackPaused = false
            mouseClick(tile, 150, 150)
            verify(tile.selected)
        }
        function test_seekWhilePaused() {
            mouseClick(tile, 150, 150)
            verify(playback.playbackPaused)
            mousePress(tile, 292, 150)
            verify(tile.seeking)
            compare(playback.position, 2500)
            mouseMove(tile, 150, 292, 90)
            compare(playback.playbackPositionMs, 5000)
            mouseRelease(tile, 8, 150)
            compare(playback.position, 7500)
            compare(playback.seekPreview, -1)
            verify(playback.playbackPaused)
            mouseClick(tile, 150, 150)
            verify(!playback.playbackPaused)
            compare(playback.position, 7500)
        }
        function test_switchAndRestart() {
            playback.position = 8000
            playback.startClip("file:///second.mp4")
            verify(!tile.selected)
            mouseClick(tile, 150, 150)
            verify(tile.selected)
            compare(playback.position, 0)
        }
    }
}
