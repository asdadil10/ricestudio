import QtQuick
import "BarLayout.js" as Bar

Item {
    id: sample
    required property var entry
    required property var values
    required property color accent
    property int size: 14
    property bool compact: false
    property bool iconOnly: false
    readonly property string widgetId: typeof entry === "string" ? entry : entry?.id ?? ""
    readonly property bool workspaces: ["adil.ricestudio", "omarchy.workspaces"].includes(widgetId)
    readonly property string label: {
        if (iconOnly) return "";
        if (widgetId === "omarchy.clock")
            return Qt.formatDateTime(new Date(), compact ? "HH:mm" : entry?.format || "ddd HH:mm");
        if (compact) return "";
        return ({"omarchy.audio":"72%", "omarchy.power":"86%", "omarchy.weather":"24°",
                 "omarchy.keyboard-layout":"EN"})[widgetId] ?? "";
    }
    implicitWidth: workspaces ? workspacePreview.width : status.implicitWidth
    implicitHeight: size * 1.5

    Row {
        id: status
        visible: !sample.workspaces
        anchors.centerIn: parent
        spacing: 4
        Text {
            objectName: "bar-icon-" + sample.widgetId
            anchors.verticalCenter: parent.verticalCenter
            text: Bar.icon(sample.widgetId)
            font.family: StudioStyle.icons.name
            font.pixelSize: sample.size
            color: sample.values["bar.text"]
        }
        Text {
            visible: text.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: sample.label
            font.pixelSize: sample.size
            color: sample.values["bar.text"]
        }
    }
    Loader {
        id: workspacePreview
        active: sample.workspaces
        anchors.centerIn: parent
        sourceComponent: Item {
            implicitWidth: strip.width * strip.scale
            implicitHeight: strip.height * strip.scale
            Strip {
                id: strip
                anchors.centerIn: parent
                cfg: sample.values
                height: cfg["bar.size-horizontal"]
                ice: sample.accent
                ink: cfg["bar.background"]
                scale: Math.min(sample.size / 13, sample.size * (sample.compact ? 8 : 15) / width)
                enabled: false
                motion: 0
            }
        }
    }
}
