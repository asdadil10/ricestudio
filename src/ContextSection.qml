import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: section
    required property string category
    required property var value
    required property bool shared
    required property bool propertiesMode
    property bool expanded: false
    signal shareRequested(bool include)
    spacing: 3
    readonly property string summary: {
        const v = value
        if (v === undefined) return ""
        switch (category) {
        case "Palette": return v.colors.mode + "  ·  " + v.contrast + "∶1"
        case "Typography": return v.current || "System font"
        case "Display": return v.width + " × " + v.height + "  ·  " + Math.round(v.scaling * 100) + "%"
        case "Pins": return v.length ? v.join(", ") : "No pins"
        case "Windows": return v.corners + " px corners  ·  " + v.border + " px border"
        case "Bar": return v["bar.position"] + "  ·  " + v["bar.effect"]
        case "Motion": return v.axis + "  ·  " + v.travel + " ms"
        case "Workspaces": return v.active + "  ·  " + v.label
        case "Wallpaper": return decodeURIComponent(v.split("/").pop())
        case "Artwork": return typeof v === "string" ? v.trimEnd().split("\n").length + " lines" : "Screensaver and About"
        }
        return ""
    }
    Rectangle { Layout.fillWidth: true; height: 1; color: StudioStyle.line }
    RowLayout {
        Layout.fillWidth: true
        CheckBox {
            objectName: "share-" + section.category
            text: section.category
            checked: section.shared
            onClicked: section.shareRequested(checked)
            Layout.preferredWidth: 160
        }
        Row {
            visible: !section.propertiesMode && section.category === "Palette"
            spacing: 4
            Repeater {
                model: section.value?.colors ? ["background", "foreground", "accent", "muted", "blue", "red"] : []
                Rectangle {
                    required property string modelData
                    width: 18
                    height: 18
                    radius: 4
                    color: section.value.colors[modelData]
                    border.color: StudioStyle.line
                }
            }
        }
        Image {
            visible: !section.propertiesMode && section.category === "Wallpaper" && !!source.toString()
            source: section.category === "Wallpaper" && /\.(png|webp|jpe?g|bmp|gif)$/i.test(section.value) ? section.value : ""
            sourceSize.width: 160
            Layout.preferredWidth: 62
            Layout.preferredHeight: 34
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            clip: true
        }
        Label {
            Layout.fillWidth: true
            text: section.propertiesMode ? "" : section.summary
            color: StudioStyle.dim
            font.family: section.category === "Typography" ? section.value?.current || "monospace" : Qt.application.font.family
            textFormat: Text.PlainText
            elide: Text.ElideRight
        }
        Chip {
            objectName: "expand-" + section.category
            text: section.expanded ? "Collapse" : "Details"
            Accessible.name: text + " " + section.category
            onClicked: section.expanded = !section.expanded
        }
    }
    Label {
        property real reveal: section.expanded ? 1 : 0
        Behavior on reveal { StudioMotion {} }
        visible: section.expanded || reveal > 0
        clip: true
        Layout.minimumHeight: 0
        Layout.preferredHeight: implicitHeight * reveal
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.bottomMargin: 8 * reveal
        wrapMode: Text.WrapAnywhere
        textFormat: Text.PlainText
        font.family: "monospace"
        font.pixelSize: 12
        color: StudioStyle.dim
        text: !visible ? "" : section.propertiesMode ? JSON.stringify(section.value, null, 2)
            : typeof section.value === "string" ? section.value
            : Object.entries(section.value).map(([key,v]) => key + "    " +
                (v && typeof v === "object" ? Object.values(v).join("  ·  ") : String(v))).join("\n")
    }
}
