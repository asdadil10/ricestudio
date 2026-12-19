import QtQuick
import QtQuick.Controls

Dialog {
    anchors.centerIn: parent
    modal: true
    enter: Transition {
        StudioMotion { profile: StudioStyle.popupIn; property: "opacity"; from: 0; to: 1 }
    }
    exit: Transition {
        StudioMotion { profile: StudioStyle.popupOut; property: "opacity"; to: 0 }
    }
    background: Rectangle {
        color: theme.background
        radius: theme.radius
        border.color: StudioStyle.line
    }
    Overlay.modal: Rectangle { color: Qt.alpha(theme.background, 0.68) }
}
