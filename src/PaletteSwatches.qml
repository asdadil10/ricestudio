import QtQuick
import QtQuick.Controls
import "Palette.js" as Palette

Row {
    id: swatches
    required property var values
    required property color outline
    property bool interactive: true
    spacing: 4

    Repeater {
        model: Palette.keys
        Rectangle {
            required property string modelData
            required property int index
            width: (swatches.width - 5 * swatches.spacing) / 6
            height: swatches.height
            radius: 2
            color: swatches.values[modelData]
            border.color: swatches.outline
            Accessible.name: Palette.labels[index] + " " + swatches.values[modelData]
            ToolTip.visible: swatches.interactive && hover.hovered
            ToolTip.text: Accessible.name
            HoverHandler { id: hover; enabled: swatches.interactive }
        }
    }
}
