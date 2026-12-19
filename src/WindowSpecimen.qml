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

    function sides(gap) {
        return typeof gap === "string" ? gap.split(" ").map(Number) : [gap, gap, gap, gap];
    }
    readonly property var outside: sides(values.outer)
    readonly property var inside: sides(values.inner)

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
        anchors.horizontalCenterOffset: (preview.outside[3] - preview.outside[1]) * preview.detailScale / 2
        anchors.verticalCenterOffset: (preview.thumbnail && preview.motion ? -7 : 0)
            + (preview.outside[0] - preview.outside[2]) * preview.detailScale / 4
        width: Math.max(1, parent.width - (preview.outside[1] + preview.outside[3]) * preview.detailScale)
        height: Math.max(1, parent.height - (preview.thumbnail && preview.motion ? 14 : 0)
                         - (preview.outside[0] + preview.outside[2]) / 2 * preview.detailScale)
        transform: Translate { id: slide }
        Row {
            anchors.fill: parent
            spacing: Math.min(width / 4, (preview.inside[1] + preview.inside[3]) * preview.detailScale)
            Repeater {
                model: 2
                Item {
                    id: pane
                    required property int index
                    width: (pair.width - parent.spacing) * (index === 0 ? 0.6 : 0.4)
                    height: pair.height
                    Canvas {
                        anchors.fill: parent
                        readonly property real radius: preview.values.corners * preview.detailScale
                        readonly property real power: preview.values.roundingPower ?? 2
                        readonly property color surface: preview.values["bar.background"]
                        readonly property real stroke: preview.values.border ? Math.max(1, preview.values.border * preview.detailScale) : 0
                        readonly property color edge: pane.index
                            ? (preview.values.edgeColor === "Theme" ? preview.outline : preview.values.edgeColor)
                            : (preview.values.focusColor === "Theme" ? preview.accent : preview.values.focusColor)
                        onRadiusChanged: requestPaint()
                        onPowerChanged: requestPaint()
                        onSurfaceChanged: requestPaint()
                        onStrokeChanged: requestPaint()
                        onEdgeChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            const inset = stroke / 2;
                            const r = Math.max(0, Math.min(width / 2, height / 2, radius) - inset);
                            // Sample each quarter of a superellipse, clockwise from the top.
                            const exponent = 2 / Math.max(1, power);
                            ctx.beginPath();
                            for (let corner = 0; corner < 4; ++corner) {
                                const cx = corner < 2 ? width - inset - r : inset + r;
                                const cy = corner === 0 || corner === 3 ? inset + r : height - inset - r;
                                for (let i = 0; i <= 16; ++i) {
                                    const angle = (corner - 1 + i / 16) * Math.PI / 2;
                                    const x = Math.cos(angle), y = Math.sin(angle);
                                    const curve = v => Math.abs(v) < 1e-8 ? 0 : Math.sign(v) * Math.pow(Math.abs(v), exponent);
                                    ctx.lineTo(cx + r * curve(x), cy + r * curve(y));
                                }
                            }
                            ctx.closePath();
                            ctx.fillStyle = surface;
                            ctx.fill();
                            if (stroke) {
                                ctx.strokeStyle = edge;
                                ctx.lineWidth = stroke;
                                ctx.stroke();
                            }
                        }
                    }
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
