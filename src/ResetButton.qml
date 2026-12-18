import QtQuick
import QtQuick.Controls

ToolButton {
    id: reset
    text: "↶"
    padding: 0
    contentItem: Text {
        text: reset.text
        font.pixelSize: 17
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: !reset.enabled ? Qt.alpha(theme.foreground, 0.38)
            : reset.hovered || reset.visualFocus ? theme.accent : theme.foreground
    }
}
