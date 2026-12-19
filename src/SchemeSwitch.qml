import QtQuick
import QtQuick.Controls

Switch {
    id: control
    indicator: Rectangle {
        implicitWidth: 46
        implicitHeight: 26
        x: control.mirrored ? control.width - width - control.rightPadding : control.leftPadding
        y: (control.height - height) / 2
        radius: height / 2
        Behavior on color { StudioTint {} }
        color: control.checked ? theme.accent : Qt.tint(theme.background, Qt.alpha(theme.accent, 0.12))
        border.width: control.visualFocus ? 2 : 1
        border.color: control.visualFocus ? theme.foreground : control.checked ? theme.accent : StudioStyle.dim
        opacity: control.enabled ? 1 : 0.45
        Rectangle {
            width: 18
            height: width
            radius: width / 2
            x: 4 + control.visualPosition * (parent.width - width - 8)
            anchors.verticalCenter: parent.verticalCenter
            color: control.checked ? theme.accentForeground : theme.foreground
            Behavior on x {
                enabled: !control.down
                StudioMotion { profile: StudioStyle.fade }
            }
        }
    }
}
