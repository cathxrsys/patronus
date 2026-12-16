pragma ComponentBehavior: Bound
import QtQuick
import QtMultimedia

// The chat owns audible playback so recycling a message delegate only
// detaches the video output. The same panel can still pause or close it.
MediaPlayer {
    id: playback
    required property var transfers
    required property real speed
    property string clipUrl: ""
    readonly property bool active: clipUrl.length > 0
    property bool playbackPaused: false
    property real seekPreview: -1
    readonly property int playbackDurationMs: duration
    readonly property int playbackPositionMs: seekPreview < 0 ? position : Math.round(duration * seekPreview)
    audioOutput: AudioOutput { muted: playback.seekPreview >= 0 }
    playbackRate: speed

    function startClip(url) {
        if (active) stopPlayback()
        clipUrl = url.toString()
        transfers.loadVideo(playback, url)
        play()
    }
    function stopPlayback() {
        if (!active) return
        stop()
        seekPreview = -1
        playbackPaused = false
        videoOutput = null
        clipUrl = ""
        transfers.loadVideo(playback, "")
    }
    function toggleCurrentPlayback() {
        if (!active) return
        playbackPaused = !playbackPaused
        sync()
    }
    function sync() {
        if (!active) return
        if (playbackPaused || seekPreview >= 0) pause()
        else play()
    }
    onMediaStatusChanged: {
        if (mediaStatus === MediaPlayer.EndOfMedia || mediaStatus === MediaPlayer.InvalidMedia)
            stopPlayback()
    }
}
