import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import "BarLayout.js" as Bar

Item {
    id: preview
    required property var layout
    required property var values
    required property color accent
    required property color outline
    property string selectedZone: ""
    property bool interactive: true
    property bool thumbnail: false
    property url wallpaper
    property int selectedIndex: -1
    readonly property bool expanded: selectedZone !== "" && !thumbnail
    readonly property string effect: values["bar.effect"]
    readonly property real tint: effect === "none" ? 0
        : Math.min(effect === "glassy" ? 0.60 : 1, values["bar.background-alpha"] / 100)
    property bool reorderEnabled: false
    signal widgetReordered(int source, int target)
    signal widgetPicked(int index)
    signal zonePicked(string zone)
    readonly property string position: values["bar.position"]
    readonly property bool vertical: position === "left" || position === "right"
    // Unfold side bars so the five zones use the full preview width.
    readonly property real thickness: values[vertical ? "bar.size-vertical" : "bar.size-horizontal"]
    readonly property color textColor: values["bar.text"]

    Rectangle {
        anchors.fill: parent
        radius: 6
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.tint(preview.values["bar.background"], Qt.alpha(preview.accent, 0.28)) }
            GradientStop { position: 0.55; color: preview.values["bar.background"] }
            GradientStop { position: 1; color: Qt.tint(preview.values["bar.background"], Qt.alpha(preview.values["bar.active"], 0.22)) }
        }
        border.color: preview.outline
    }

    Image {
        id: backdrop
        anchors.fill: parent
        source: preview.visible ? preview.wallpaper : ""
        sourceSize.width: preview.thumbnail ? 400 : 1280
        fillMode: Image.PreserveAspectCrop
        clip: true
        asynchronous: true
        opacity: preview.expanded ? 0.28 : 0.78
    }
    Item {
        visible: preview.effect === "glassy" && backdrop.status === Image.Ready
        x: strip.x
        y: strip.y
        width: strip.width
        height: strip.height
        clip: true
        MultiEffect {
            x: -strip.x
            y: -strip.y
            width: preview.width
            height: preview.height
            source: backdrop
            blurEnabled: parent.visible
            blur: 0.8
            blurMax: preview.thumbnail ? 12 : 32
        }
    }
    Rectangle {
        id: strip
        x: 0
        y: preview.position === "bottom" ? preview.height - height : 0
        width: preview.width
        height: Math.min(preview.height, preview.thickness * (preview.thumbnail ? 0.82 : 1))
        radius: 5
        color: Qt.alpha(preview.values["bar.background"], preview.tint)
        Rectangle {
            anchors.fill: parent
            visible: preview.effect === "glassy"
            radius: 5
            color: Qt.alpha(preview.textColor, 0.07)
            border.color: Qt.alpha(preview.textColor, 0.24)
        }
        border.color: preview.outline
        Grid {
            anchors.fill: parent
            anchors.margins: 2
            columns: 5
            rows: 1
            Repeater {
                model: Bar.zones.slice(0, 5)
                delegate: AbstractButton {
                    id: zone
                    required property int index
                    required property string modelData
                    readonly property var widgets: Bar.entries(preview.layout, modelData)
                    width: parent.width / 5
                    height: parent.height
                    objectName: preview.interactive ? "pick-bar-zone-" + modelData : ""
                    enabled: preview.interactive
                    activeFocusOnTab: preview.interactive
                    Accessible.name: Bar.labels[index] + " widgets"
                    onClicked: preview.zonePicked(modelData)
                    Keys.onReturnPressed: preview.zonePicked(modelData)
                    background: Rectangle {
                        radius: 3
                        color: preview.selectedZone === zone.modelData || zone.hovered
                            ? Qt.alpha(preview.accent, 0.18) : "transparent"
                        border.color: preview.selectedZone === zone.modelData || zone.visualFocus
                            ? preview.accent : "transparent"
                    }
                    contentItem: Item {
                        clip: true
                        Row {
                            anchors.centerIn: parent
                            spacing: preview.thumbnail ? 3 : 7
                            scale: Math.min(1, (parent.width - 6) / Math.max(1, width),
                                            parent.height / Math.max(1, height))
                            Repeater {
                                // Keep icons legible when a whole zone is only a few pixels wide.
                                model: preview.thumbnail
                                    ? zone.widgets.slice(0, Math.max(1, Math.floor(zone.width / 15))) : zone.widgets
                                WidgetSample {
                                    required property var modelData
                                    entry: modelData
                                    values: preview.values
                                    accent: preview.accent
                                    compact: preview.thumbnail || zone.widgets.length > 5
                                    iconOnly: (preview.thumbnail && zone.width < 55) || (compact && zone.widgets.length > 1)
                                    size: (preview.thumbnail ? 10 : 14) * (preview.values["bar.scale-with-font"] ? 1.12 : 1)
                                }
                            }
                        }
                        Text {
                            visible: !zone.widgets.length && preview.expanded
                            anchors.centerIn: parent
                            text: Bar.labels[zone.index]
                            color: Qt.alpha(preview.textColor, 0.65)
                            font.pixelSize: 11
                        }
                    }
                    ToolTip.visible: hovered
                    ToolTip.text: Bar.labels[index] + " · " + widgets.length + " widgets"
                }
            }
        }
    }

    Row {
        visible: !preview.expanded && !preview.thumbnail
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: strip.height * (preview.position === "bottom" ? -0.5 : 0.5)
        spacing: 12
        Rectangle {
            width: 300
            height: 24
            radius: 5
            color: Qt.alpha(preview.values["bar.background"], 0.85)
            Text {
                anchors.centerIn: parent
                color: preview.textColor
                font.pixelSize: 11
                text: preview.thickness + " px   ·   "
                    + (preview.effect === "none" ? "Clear" : (preview.effect === "glassy" ? "Glass blur" : "Solid") + "  " + Math.round(preview.tint * 100) + "%")
                    + "   ·   " + (preview.values["bar.scale-with-font"] ? "Scales with font" : "Fixed size")
            }
        }
    }
    ReorderView {
        id: detail
        reorderEnabled: preview.reorderEnabled
        onReordered: (source, target) => preview.widgetReordered(source, target)
        objectName: "expanded-zone"
        visible: preview.expanded
        x: 6
        readonly property real availableHeight: preview.height - strip.height
        readonly property int inset: availableHeight >= 60 ? 6 : 2
        y: (preview.position === "bottom" ? 0 : strip.height) + inset
        width: preview.width - 12
        height: Math.max(0, availableHeight - 2 * inset)
        clip: true
        orientation: ListView.Horizontal
        spacing: 6
        model: visible ? Bar.entries(preview.layout, preview.selectedZone) : []
        currentIndex: preview.selectedIndex
        highlightMoveDuration: 120
        ScrollBar.horizontal: ScrollBar {}
        delegate: AbstractButton {
            id: detailWidget
            required property var modelData
            required property int index
            objectName: "expanded-widget-" + index
            height: detail.height
            width: Math.min(detail.width, Math.max(76, sample.implicitWidth + 28,
                caption.visible ? Math.ceil(caption.implicitWidth) + 28 : 0))
            padding: 0
            Accessible.name: Bar.name(modelData)
            z: handle.moving ? 5 : 1
            transform: Translate { x: handle.offset }
            ReorderHandle {
                id: handle
                view: detail
                accent: preview.accent
                z: 2
            }
            onClicked: preview.widgetPicked(index)
            Keys.onReturnPressed: preview.widgetPicked(index)
            background: Rectangle {
                radius: 5
                color: Qt.alpha(preview.values["bar.background"], 0.72)
                border.color: detailWidget.index === preview.selectedIndex || detailWidget.hovered
                    ? preview.accent : preview.outline
            }
            contentItem: Item {
                WidgetSample {
                    id: sample
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: caption.visible ? -(caption.height + 4) / 2 : 0
                    scale: Math.min(1, (parent.width - 16) / Math.max(1, implicitWidth),
                                    (parent.height - (caption.visible ? caption.height + 10 : 2)) / Math.max(1, implicitHeight))
                    entry: detailWidget.modelData
                    values: preview.values
                    accent: preview.accent
                    size: Math.max(10, Math.min(19, detail.height * 0.42))
                }
                Text {
                    id: caption
                    visible: detail.height >= 48
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: detail.height >= 60 ? 9 : 5
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 20
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: Bar.name(detailWidget.modelData)
                    color: preview.textColor
                    font.pixelSize: 11
                }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: detail.count === 0
            text: "No widgets in this zone"
            color: preview.textColor
        }
    }
}
