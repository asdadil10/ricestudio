import QtQuick

Chip {
    id: control
    objectName: "compare-playback"
    required property var current
    required property var draft
    required property bool comparing
    readonly property var panes: [current, draft].filter(pane => pane.hasMedia)
    readonly property bool hasIntro: panes.some(pane => !pane.video)
    readonly property bool failed: panes.some(pane => pane.unavailable)
    readonly property bool ready: panes.every(pane => pane.playback?.hasVideo)
    readonly property bool playing: panes.some(pane => pane.playback?.isPlaying)
    visible: comparing && panes.length > 0
    enabled: ready && !failed
    text: failed ? "Playback unavailable" : !ready ? "Loading…"
        : playing ? (hasIntro ? "Stop preview" : "Pause")
        : panes.length === 2 ? "Play both" : hasIntro ? "Preview intro" : "Play loop"
    function reset() {
        for (const pane of [current, draft])
            if (pane.playback) pane.playback.stop()
    }
    onComparingChanged: reset()
    onVisibleChanged: if (!visible) reset()
    onFailedChanged: if (failed) reset()
    onClicked: {
        if (playing && hasIntro) {
            reset()
            return
        }
        const pause = playing
        for (const pane of panes) {
            if (pause) pane.playback.pause()
            else pane.playback.play()
        }
    }
    // Correct decoder drift for matching source/recolor pairs only.
    Timer {
        interval: 300
        repeat: true
        running: control.visible && control.playing && control.panes.length === 2
        onTriggered: {
            const a = control.current.playback, b = control.draft.playback
            if (a?.isPlaying && b?.isPlaying && b.seekable && Math.abs(a.duration - b.duration) < 100
                && Math.abs(a.position - b.position) > 120)
                b.seek(a.position)
        }
    }
}
