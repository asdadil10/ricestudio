import QtQuick

Item {
    id: strip
    required property var cfg
    property bool uprightLabels: false
    property int current: 0
    property var occupied: [1, 3]
    property color ice: "#96d9de"
    property color ink: "#090f19"
    property real motion: 1
    signal chosen(int slot)
    function val(k, d) {
        return cfg[k] ?? d;
    }
    function luminance(c) {
        function linear(x) {
            return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
    }
    function readable(fg, bg) {
        const a = luminance(fg), b = luminance(bg);
        if ((Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05) >= 4.5)
            return fg;
        return b > 0.179 ? "#000000" : "#ffffff";
    }
    readonly property int step: val("cell", 40) + val("gap", 10)
    readonly property int h: Math.min(height - (uprightLabels ? 6 : 4), val("height", 18))
    readonly property color accent: val("accent", "Theme") === "Theme" ? ice : cfg.accent
    readonly property int speed: val("speed", 245) * motion
    implicitWidth: step * 5 + 2
    implicitHeight: 32
    Repeater {
        model: 4
        delegate: Rectangle {
            required property int index
            x: 1 + (index + 1) * strip.step - width / 2
            y: Math.floor(strip.height / 2)
            width: strip.val("link", "Line") === "Dots" ? 3 : strip.step
            height: strip.val("link", "Line") === "Dots" ? 3 : 1
            radius: 2
            color: strip.val("lineColor", "#56667e")
            visible: strip.val("link", "Line") !== "None"
        }
    }
    Rectangle {
        x: 1 + strip.step * (strip.current + 0.5) - width / 2
        y: (strip.height + strip.h) / 2 + 1
        width: strip.val("cell", 40) * 0.8
        height: 2
        radius: 1
        color: strip.accent
        visible: strip.val("rail", true) && strip.current >= 0 && strip.current < 5
        Behavior on x {
            NumberAnimation {
                duration: strip.speed
                easing.type: Easing.OutCubic
            }
        }
    }
    Row {
        x: 1
        Repeater {
            model: 5
            delegate: Item {
                id: stop
                required property int index
                width: strip.step
                height: strip.height
                readonly property bool selected: strip.current === index
                readonly property bool busy: strip.occupied.includes(index)
                readonly property string kind: selected ? strip.val("active", "Fill") : busy ? strip.val("busy", "Text") : strip.val("idle", "Text")
                readonly property color tone: selected ? strip.accent : busy ? strip.val("busyColor", strip.accent) : strip.val("muted", "#8b9bb2")
                Rectangle {
                    anchors.centerIn: parent
                    scale: !strip.val("hover", true) ? 1 : mouse.pressed ? 0.91 : mouse.containsMouse ? 1.06 : 1
                    Behavior on scale {
                        NumberAnimation {
                            duration: strip.speed * 0.5
                            easing.type: Easing.OutCubic
                        }
                    }
                    width: stop.selected ? strip.val("cell", 40) : Math.min(strip.val("cell", 40), strip.val("rest", 26) + (mouse.containsMouse && strip.val("hover", true) ? 6 : 0))
                    height: strip.h
                    radius: strip.val("radius", 3)
                    border.width: stop.kind === "Outline" ? strip.val("stroke", 1) : 0
                    border.color: stop.tone
                    color: stop.kind === "Fill" ? stop.tone : mouse.containsMouse && strip.val("hover", true) ? Qt.tint(strip.ink, Qt.alpha(strip.accent, 0.13)) : strip.ink
                    Behavior on width {
                        NumberAnimation {
                            duration: strip.speed * 0.7
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on color {
                        ColorAnimation {
                            duration: strip.speed * 0.45
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        // The live side bar rotates the strip around its center.
                        rotation: strip.uprightLabels ? -90 : 0
                        width: strip.uprightLabels ? Math.max(1, parent.height - 2 * parent.border.width) : implicitWidth
                        height: strip.uprightLabels ? Math.max(1, parent.width - 2 * parent.border.width) : implicitHeight
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        fontSizeMode: strip.uprightLabels ? Text.Fit : Text.FixedSize
                        minimumPixelSize: 5
                        readonly property string format: strip.val("label", "01")
                        text: format === "I" ? ["I", "II", "III", "IV", "V"][stop.index] : format === "A" ? String.fromCharCode(65 + stop.index) : format === "Dot" ? "●" : String(stop.index + 1).padStart(format === "01" ? 2 : 1, "0")
                        color: stop.kind === "Fill" ? strip.readable(strip.ink, stop.tone) : strip.readable(stop.tone, strip.ink)
                        font.family: "monospace"
                        font.pixelSize: strip.val("size", 12)
                        font.bold: strip.val("bold", true)
                        Behavior on color {
                            ColorAnimation {
                                duration: strip.speed * 0.45
                            }
                        }
                    }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    width: stop.busy && !stop.selected && strip.val("marks", true) ? 10 : 0
                    height: 2
                    color: strip.accent
                    Behavior on width {
                        NumberAnimation {
                            duration: strip.speed * 0.65
                        }
                    }
                }
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: strip.chosen(stop.index)
                    onWheel: event => strip.chosen((strip.current + (event.angleDelta.y > 0 ? 4 : 1)) % 5)
                }
            }
        }
    }
}
