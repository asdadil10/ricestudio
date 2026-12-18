import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

StudioDialog {
    id: dialog
    objectName: "creation-dialog"
    parent: Overlay.overlay
    width: Math.min(420, parent.width - 40)
    focus: true
    property var operation: ({})
    property bool busy
    signal confirmed(var args)
    function begin(args, suggestion) {
        operation = args
        field.text = suggestion
        open()
    }
    title: operation.op === "rename" ? "Rename creation" :
           operation.op === "recolor" ? "Save recolored wallpaper" :
           operation.op === "import" ? "Save wallpaper" :
           operation.collection ? "Save matching set" : "Save creation"
    onOpened: { field.forceActiveFocus(); field.selectAll() }
    onAccepted: confirmed(Object.assign({}, operation, {name: field.text.trim()}))
    contentItem: ColumnLayout {
        spacing: 14
        TextField {
            id: field
            objectName: "creation-name"
            Layout.fillWidth: true
            placeholderText: "Name your creation"
            Accessible.name: "Creation name"
            maximumLength: 60
            selectByMouse: true
            onAccepted: if (save.enabled) dialog.accept()
        }
        Label {
            visible: dialog.operation.op === "recolor"
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: StudioStyle.dim
            text: "Saves to Workshop and the current theme. Your desktop changes only when you apply it."
        }
        RowLayout {
            Item { Layout.fillWidth: true }
            Chip { text: "Cancel"; onClicked: dialog.reject() }
            Chip {
                id: save
                objectName: "confirm-creation"
                text: dialog.operation.op === "rename" ? "Rename" : dialog.operation.op === "recolor" ? "Recolor" : "Save"
                primary: true
                enabled: !dialog.busy && !!field.text.trim()
                onClicked: dialog.accept()
            }
        }
    }
}
