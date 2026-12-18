import QtQuick
import QtQuick.Controls

ToolButton {
    id: button
    required property string itemName
    Accessible.name: "Delete " + itemName
    implicitWidth: 30
    implicitHeight: 30
    padding: 0
    hoverEnabled: true
    ToolTip.visible: hovered || visualFocus
    ToolTip.text: Accessible.name
    background: Rectangle {
        color: button.hovered || button.visualFocus ? StudioStyle.selected : "transparent"
        radius: StudioStyle.controlRadius
        border.color: button.visualFocus ? theme.accent : "transparent"
    }
    contentItem: Canvas {
        property color ink: button.hovered || button.visualFocus ? theme.accent : StudioStyle.dim
        onInkChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.translate(width / 2, height / 2)
            ctx.strokeStyle = ink
            ctx.lineWidth = 1.5
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            ctx.moveTo(-7,-5); ctx.lineTo(7,-5)
            ctx.moveTo(-3,-5); ctx.lineTo(-2,-7); ctx.lineTo(2,-7); ctx.lineTo(3,-5)
            ctx.moveTo(-5,-4); ctx.lineTo(-4,7); ctx.lineTo(4,7); ctx.lineTo(5,-4)
            for (let x of [-1.5,1.5]) { ctx.moveTo(x,-2); ctx.lineTo(x,4) }
            ctx.stroke()
        }
    }
}
