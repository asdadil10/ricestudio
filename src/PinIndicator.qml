import QtQuick
import QtQuick.Controls

Item {
    id: indicator
    required property bool pinned
    implicitWidth: 18
    implicitHeight: 18
    Rectangle {
        anchors.centerIn: parent
        width: 10
        height: 10
        rotation: 45
        antialiasing: true
        Behavior on color { StudioTint {} }
        color: indicator.pinned ? theme.accent : "transparent"
        border.color: indicator.pinned ? theme.accent : theme.foreground
        border.width: 1.5
    }
}
