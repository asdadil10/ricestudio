import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import "Catalog.js" as Cat

Item {
    id: preview
    required property var values
    required property url wallpaper
    readonly property bool blur: values["blur.mode"] === "On"
    readonly property bool shadow: values["shadow.mode"] === "On"
    readonly property bool glow: values["glow.mode"] === "On"
    readonly property color glowColor: Cat.glowColor(values)
    readonly property real strength: Math.min(1, Math.sqrt(values["blur.size"] * values["blur.passes"]) / 10)
    clip: true
    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
    layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: sceneMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 0.5
    }
    Rectangle {
        id: sceneMask
        anchors.fill: parent
        radius: StudioStyle.controlRadius
        visible: false
        layer.enabled: true
    }

    Item {
        id: scene
        anchors.fill: parent
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: preview.values.accent }
                GradientStop { position: 0.52; color: preview.values["bar.background"] }
                GradientStop { position: 1; color: preview.values["bar.active"] }
            }
        }
        Image {
            anchors.fill: parent
            source: preview.wallpaper
            sourceSize.width: 1280
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
        }
    }

    Repeater {
        id: shade
        model: preview.shadow ? Math.min(48, preview.values["shadow.range"]) : 0
        Rectangle {
            required property int index
            readonly property real fraction: index / shade.count
            readonly property real spread: fraction * preview.values["shadow.range"] * 0.7
            readonly property real opacityScale: preview.values["shadow.opacity"] / 100
            function density(distance) {
                return opacityScale * Math.pow(1 - distance, preview.values["shadow.power"]);
            }
            x: surface.x + preview.values["shadow.x"] - spread
            y: surface.y + preview.values["shadow.y"] - spread
            width: surface.width + 2 * spread
            height: surface.height + 2 * spread
            radius: surface.radius + spread
            // Composite soft, nested silhouettes to avoid seams at fractional scales.
            readonly property real outer: density((index + 1) / shade.count)
            color: Qt.alpha(preview.values["shadow.color"], preview.values["shadow.sharp"]
                ? (index === shade.count - 1 ? opacityScale : 0)
                : (density(fraction) - outer) / Math.max(0.001, 1 - outer))
        }
    }

    Item {
        id: surface
        anchors.centerIn: parent
        width: Math.round(Math.min(520, parent.width * 0.62))
        height: Math.round(parent.height * 0.72)
        readonly property real radius: Math.min(height / 2, preview.values.corners)
        clip: true
        Rectangle {
            id: surfaceMask
            anchors.fill: parent
            visible: false
            radius: surface.radius
            layer.enabled: true
        }
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: surfaceMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 0.5
        }
        MultiEffect {
            visible: preview.blur
            source: scene
            x: -surface.x
            y: -surface.y
            width: scene.width
            height: scene.height
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: 48
            blur: preview.strength
            brightness: preview.values["blur.brightness"] / 100 - 1
            contrast: preview.values["blur.contrast"] / 100 - 1
            saturation: preview.values["blur.vibrancy"] / 100
        }
        Rectangle {
            anchors.fill: parent
            radius: surface.radius
            color: Qt.alpha(preview.values["bar.background"], 0.78)
            border.width: preview.values.border
            border.color: preview.values.accent
        }
        Repeater {
            model: preview.glow ? Math.floor(Math.min(surface.height / 2, preview.values["glow.range"])) : 0
            Rectangle {
                required property int index
                anchors.fill: parent
                anchors.margins: index
                radius: Math.max(0, surface.radius - index)
                color: "transparent"
                border.width: 1
                border.color: Qt.alpha(preview.glowColor, preview.values["glow.opacity"] / 100
                    * Math.pow(1 - index / preview.values["glow.range"], preview.values["glow.power"]))
            }
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 15
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                visible: surface.height >= 96
                spacing: 6
                Repeater {
                    model: [preview.values.accent, preview.values.muted, preview.values["bar.text"]]
                    Rectangle {
                        required property string modelData
                        width: 8
                        height: 8
                        radius: 4
                        color: modelData
                    }
                }
                Item { Layout.fillWidth: true }
                Text { text: "~/Work"; color: preview.values["bar.text"]; font.family: "monospace"; font.pixelSize: 12 }
            }
            Rectangle {
                visible: surface.height >= 96
                Layout.fillWidth: true
                height: 1
                color: Qt.alpha(preview.values["bar.text"], 0.16)
            }
            Row {
                Layout.fillHeight: true
                spacing: 9
                Text { anchors.verticalCenter: parent.verticalCenter; text: "❯"; color: preview.values.accent; font.pixelSize: 16 }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "git status"; font.family: "monospace"; font.pixelSize: 14; color: preview.values["bar.text"] }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 15; color: preview.values.accent }
            }
        }
    }
}
