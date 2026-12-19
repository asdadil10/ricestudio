import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ComboBox {
    id: control
    font.pixelSize: StudioStyle.controlFontSize
    Material.foreground: theme.foreground
    implicitHeight: StudioStyle.controlHeight
    topInset: 0
    bottomInset: 0
    background: Rectangle {
        radius: StudioStyle.controlRadius
        Behavior on color { StudioTint {} }
        color: control.hovered ? Qt.tint(theme.background, StudioStyle.line) : StudioStyle.panel
        border.color: control.visualFocus || control.down ? theme.accent : StudioStyle.line
    }
}
