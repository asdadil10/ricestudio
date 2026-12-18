import QtQuick
import QtQuick.Controls

Dialog {
    anchors.centerIn: parent
    modal: true
    background: Rectangle {
        color: theme.background
        radius: theme.radius
        border.color: StudioStyle.line
    }
    Overlay.modal: Rectangle { color: Qt.alpha(theme.background, 0.68) }
}
