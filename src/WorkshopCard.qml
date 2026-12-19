import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: card
    required property string kind
    required property var asset
    required property var draft
    property string subtitle
    property bool selected: false
    property bool removable: false
    property bool processing: false
    signal deleteRequested()
    hoverEnabled: true
    padding: 10
    background: Rectangle {
        Behavior on color { StudioTint {} }
        color: card.selected ? StudioStyle.selected : StudioStyle.panel
        radius: StudioStyle.controlRadius
        border.color: card.visualFocus || card.hovered || card.selected ? theme.accent : StudioStyle.line
    }
    contentItem: ColumnLayout {
        spacing: 6
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: card.processing
            color: theme.background
            radius: StudioStyle.controlRadius
            BusyIndicator {
                objectName: "creation-progress"
                anchors.centerIn: parent
                width: 28
                height: 28
                running: card.processing && card.visible
                Accessible.name: "Saving " + card.text
            }
        }
        WorkshopPreview {
            visible: !card.processing
            kind: card.kind
            asset: card.asset
            draft: card.draft
            small: true
            Layout.fillWidth: true
            Layout.fillHeight: true
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 2
            DeleteButton {
                visible: card.removable
                itemName: card.text
                objectName: card.asset.native ? "delete-" + card.objectName : "delete-draft-" + (card.asset.id || "")
                onClicked: card.deleteRequested()
            }
            Label {
                Layout.fillWidth: true
                text: card.text
                textFormat: Text.PlainText
                font.bold: true
                elide: Text.ElideRight
            }
            Item {
                visible: card.kind === "wallpaper" && !card.processing && (!!card.asset.intro || /\.(mp4|mov|m4v|avi|mkv|webm)$/i.test(card.asset.wallpaper || ""))
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                Accessible.name: card.asset.intro ? "Startup animation" : "Animated wallpaper"
                ToolTip.visible: animationHover.hovered
                ToolTip.text: Accessible.name
                HoverHandler { id: animationHover }
                Row {
                    anchors.centerIn: parent
                    height: 16
                    spacing: 3
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: 3
                            height: index === 1 ? 14 : 8
                            radius: 1.5
                            anchors.verticalCenter: parent.verticalCenter
                            color: theme.accent
                            SequentialAnimation on scale {
                                running: card.visible && (card.hovered || card.visualFocus || card.selected)
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.54; duration: 310 + index * 75; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 310 + index * 75; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }
            }
        }
        Label {
            Layout.fillWidth: true
            visible: !!card.subtitle
            text: card.subtitle
            color: StudioStyle.dim
            font.pixelSize: 12
            elide: Text.ElideRight
        }
    }
}
