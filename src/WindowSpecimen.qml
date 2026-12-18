import QtQuick

Item {
    id: preview
    required property var values
    required property color accent
    required property color outline
    property bool thumbnail: false
    property bool motion: false
    readonly property bool playing: animation.running
    readonly property real detailScale: thumbnail ? 0.46 : 1
    readonly property real travelOffset: values.distance * (thumbnail ? 0.46 : 2)

    function reset() {
        animation.stop();
        pair.opacity = 1;
        pair.scale = 1;
        slide.x = 0;
        slide.y = 0;
    }

    function replay() {
        reset();
        animation.start();
    }

    Item {
        id: pair
        anchors.centerIn: parent
        anchors.verticalCenterOffset: preview.thumbnail && preview.motion ? -7 : 0
        width: Math.max(1, parent.width - preview.values.outer * 2 * preview.detailScale)
        height: Math.max(1, parent.height - (preview.thumbnail && preview.motion ? 14 : 0)
                         - preview.values.outer * preview.detailScale)
        transform: Translate { id: slide }
        Row {
            anchors.fill: parent
            spacing: Math.min(width / 4, preview.values.inner * 2 * preview.detailScale)
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    width: (pair.width - parent.spacing) * (index === 0 ? 0.6 : 0.4)
                    height: pair.height
                    radius: preview.values.corners * preview.detailScale
                    color: preview.values["bar.background"]
                    border.width: preview.values.border ? Math.max(1, preview.values.border * preview.detailScale) : 0
                    border.color: index
                        ? (preview.values.edgeColor === "Theme" ? preview.outline : preview.values.edgeColor)
                        : (preview.values.focusColor === "Theme" ? preview.accent : preview.values.focusColor)
                    Text {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: preview.thumbnail ? 5 : 12
                        color: preview.values["bar.text"]
                        text: index ? "Files" : "❯ ~/Work"
                        font.family: "monospace"
                        font.pixelSize: preview.thumbnail ? 8 : 13
                        visible: !preview.thumbnail || parent.height >= 18
                    }
                }
            }
        }
    }

    Text {
        visible: preview.thumbnail && preview.motion
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        anchors.bottom: parent.bottom
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 7
        color: preview.values["bar.text"]
        font.pixelSize: 9
        text: preview.values.enter + " / " + preview.values.exit + " / " + preview.values.travel + " ms"
            + "   " + (preview.values.axis === "Horizontal" ? "→ " : "↓ ") + preview.values.distance + "%"
            + "   ·   " + preview.values.zoom + "%"
    }

    SequentialAnimation {
        id: animation
        NumberAnimation {
            target: pair
            property: "opacity"
            from: 1
            to: 0
            duration: preview.values.exit
        }
        ParallelAnimation {
            NumberAnimation {
                target: pair
                property: "opacity"
                from: 0
                to: 1
                duration: preview.values.enter
            }
            NumberAnimation {
                target: pair
                property: "scale"
                from: preview.values.zoom / 100
                to: 1
                duration: preview.values.enter
                easing.type: Easing.OutQuint
            }
            NumberAnimation {
                target: slide
                property: preview.values.axis === "Horizontal" ? "x" : "y"
                from: preview.values.travel ? preview.travelOffset : 0
                to: 0
                duration: preview.values.travel
                easing.type: Easing.OutQuint
            }
        }
    }
}
