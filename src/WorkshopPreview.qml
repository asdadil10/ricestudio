import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: preview
    required property string kind
    required property var asset
    required property var draft
    property bool small: false
    property bool homePreview: false
    readonly property bool collection: setView && !small
    readonly property bool setView: kind === "matching-set"
    readonly property string url: asset.wallpaper || ""
    readonly property string intro: asset.intro || ""
    property bool playIntro: false
    property bool hoverPlayback: false
    property bool linked: false
    readonly property bool hasMedia: kind === "wallpaper" && !small && (video || !!intro)
    readonly property var playback: player.item
    readonly property bool unavailable: player.status === Loader.Error || !!player.item?.failed
    signal mediaChanged()
    onLinkedChanged: playIntro = false
    onUrlChanged: { playIntro = false; mediaChanged() }
    onIntroChanged: { playIntro = false; mediaChanged() }
    onVisibleChanged: if (!visible) playIntro = false
    readonly property bool video: /\.(mp4|mov|m4v|avi|mkv|webm)$/i.test(url)
    readonly property string sample: "01  02  03   ◆  ◇  →  ✓\n$ git status\nlet id = 0x10;\n0 O   1 l I   {} [] <>\n╭───╮  /\\  ░▒▓█\n╰───╯ /__\\"
    color: draft["bar.background"] || theme.background
    radius: StudioStyle.controlRadius
    clip: true
    Image {
        visible: !player.item?.hasFrame && !hoverPlayer.item?.hasFrame
        anchors.fill: parent
        source: (preview.setView || preview.kind === "wallpaper") ?
            (preview.video ? preview.asset.still || "" : preview.url && preview.asset.revision ? preview.url + "#" + preview.asset.revision : preview.url) : ""
        sourceSize.width: preview.small && !preview.homePreview ? 600 : 1800
        fillMode: preview.small || preview.setView ? Image.PreserveAspectCrop : Image.PreserveAspectFit
        asynchronous: true
        autoTransform: true
    }
    // Keep transient playback independent of manual playback and Compare.
    Loader {
        id: hoverPlayer
        anchors.fill: parent
        readonly property var hovered: preview.visible && preview.hoverPlayback && preview.hasMedia
            ? preview.asset : null
        // Adjacent animated cards keep the hover state active. Give each
        // card a fresh player, even when two cards share the same clip.
        onHoveredChanged: {
            if (item) item.stop()
            source = ""
            if (hovered) Qt.callLater(startHover)
        }
        function startHover() {
            if (!hovered || item) return
            setSource("WorkshopVideo.qml", {
                singlePlay: !preview.video,
                source: preview.video ? preview.url : preview.intro
            })
        }
        onLoaded: item.play()
    }
    Loader {
        id: player
        anchors.fill: parent
        active: preview.visible && !preview.hoverPlayback && preview.hasMedia && (preview.video || preview.playIntro || preview.linked)
        source: "WorkshopVideo.qml"
        onLoaded: {
            item.singlePlay = Qt.binding(() => !preview.video)
            item.source = Qt.binding(() => preview.video ? preview.url : preview.intro)
            if (preview.playIntro && !preview.linked) item.play()
        }
        Connections {
            target: player.item
            function onIntroFinished() { preview.playIntro = false }
        }
    }
    Label {
        anchors.centerIn: parent
        visible: preview.kind === "wallpaper" && (!preview.url || (preview.video && !preview.asset.still && !player.item?.isPlaying && !hoverPlayer.item?.isPlaying))
        text: preview.video ? "Video wallpaper" : "Choose a wallpaper"
        color: preview.draft["bar.text"] || theme.foreground
        font.pixelSize: 12
    }
    Chip {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.margins: 8
        visible: !preview.hoverPlayback && !preview.linked && preview.hasMedia
        enabled: !player.active || (!!player.item && !player.item.failed)
        text: !enabled ? "Playback unavailable · check Qt Multimedia and codecs"
            : preview.intro ? (preview.playIntro ? "Stop intro" : "Preview intro")
            : player.item?.isPlaying ? "Pause" : "Play loop"
        onClicked: {
            if (preview.intro) preview.playIntro = !preview.playIntro
            else player.item.toggle()
        }
    }
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: preview.collection ? Math.min(195, parent.height * 0.54) : parent.height
        visible: preview.setView
        color: Qt.alpha(preview.color, preview.collection ? 0.88 : 0.64)
    }
    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: preview.small ? 8 : 14
        height: Math.max(0, (preview.collection ? Math.min(195, parent.height * 0.54) : parent.height) - (preview.small ? 16 : 28))
        visible: preview.kind !== "wallpaper"
        Repeater {
            model: preview.setView ? ["screensaver", "about", "font"] : preview.kind === "wallpaper" ? [] : [preview.kind]
            ColumnLayout {
                required property string modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Label {
                    visible: preview.collection
                    text: modelData === "font" ? preview.asset.font || "Monospace" : modelData === "about" ? "About" : "Screensaver"
                    font.pixelSize: 12
                    color: preview.draft.accent || theme.accent
                    font.bold: true
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.minimumHeight: 0
                    Layout.preferredHeight: 1
                    Layout.preferredWidth: 1
                    clip: true
                    // Center the grid as a whole. Per-line centering moves individual glyphs.
                    Text {
                        id: sampleText
                        width: parent.width
                        height: parent.height
                        x: Math.max(0, (width - paintedWidth) / 2)
                        textFormat: Text.PlainText
                        text: modelData === "font" ? preview.sample : preview.asset[modelData] || "·"
                        font.family: preview.asset.font || "monospace"
                        font.pixelSize: preview.small ? 18 : 28
                        minimumPixelSize: 2
                        fontSizeMode: Text.Fit
                        horizontalAlignment: Text.AlignLeft
                        verticalAlignment: Text.AlignVCenter
                        color: preview.draft["bar.text"] || theme.foreground
                        clip: true
                    }
                }
                Label {
                    Layout.fillWidth: true
                    property string missing: preview.small ? "" : backend.missingGlyphs(sampleText.font.family, sampleText.text)
                    visible: !!missing
                    textFormat: Text.PlainText
                    text: "Missing glyphs  " + missing
                    elide: Text.ElideRight
                    color: preview.draft["bar.active"] || theme.accent
                }
            }
        }
    }
}
