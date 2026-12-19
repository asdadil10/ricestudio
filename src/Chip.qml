import QtQuick
import QtQuick.Controls

Button {
    id: chip
    property bool chosen: false
    property bool primary: false
    opacity: enabled ? 1 : 0.42
    implicitHeight: StudioStyle.controlHeight
    horizontalPadding: (ApplicationWindow.window?.width ?? 1060) < 960 ? 8 : 14
    leftPadding: horizontalPadding
    rightPadding: horizontalPadding
    topInset: 0
    bottomInset: 0
    background: Rectangle {
        radius: StudioStyle.controlRadius
        Behavior on color { StudioTint {} }
        color: chip.primary && chip.enabled ? theme.accent : chip.chosen ? StudioStyle.selected : chip.hovered ? Qt.tint(theme.background, StudioStyle.line) : StudioStyle.panel
        border.width: chip.visualFocus && chip.chosen ? 2 : 1
        border.color: chip.chosen || chip.visualFocus ? theme.accent : StudioStyle.line
    }
    contentItem: Label {
        text: chip.text
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.pixelSize: StudioStyle.controlFontSize
        font.bold: chip.chosen
        color: chip.primary && chip.enabled ? theme.accentForeground : theme.foreground
    }
}
