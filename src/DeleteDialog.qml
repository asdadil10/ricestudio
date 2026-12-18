import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

StudioDialog {
    id: dialog
    parent: Overlay.overlay
    width: Math.min(420, parent.width - 48)
    focus: true
    title: "Delete saved item?"
    property string message
    property var action
    function confirm(name, detail, callback) {
        message = "Delete “" + name + "”? " + detail
        action = callback
        open()
    }
    onAccepted: action()
    contentItem: ColumnLayout {
        spacing: 18
        Label {
            Layout.fillWidth: true
            text: dialog.message
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
        RowLayout {
            Item { Layout.fillWidth: true }
            Chip { id: cancel; text: "Cancel"; onClicked: dialog.reject() }
            Chip { objectName: "confirm-delete"; text: "Delete"; primary: true; onClicked: dialog.accept() }
        }
    }
    onOpened: cancel.forceActiveFocus()
}
