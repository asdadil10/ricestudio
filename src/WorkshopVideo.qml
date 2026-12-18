import QtQuick
import QtMultimedia

Video {
    property bool failed: error !== MediaPlayer.NoError
    property bool singlePlay: false
    signal introFinished()
    loops: singlePlay ? 1 : MediaPlayer.Infinite
    onStopped: if (singlePlay && !failed) introFinished()
    muted: true
    fillMode: VideoOutput.PreserveAspectFit
    function toggle() {
        if (playbackState === MediaPlayer.PlayingState) pause()
        else play()
    }
    readonly property bool hasFrame: !failed && playbackState !== MediaPlayer.StoppedState
    readonly property bool isPlaying: playbackState === MediaPlayer.PlayingState
    onVisibleChanged: if (!visible) pause()
}
