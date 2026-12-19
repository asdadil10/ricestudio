import QtQuick

StudioMotion {
    id: motion
    required property Flickable view
    target: view
    property: "contentY"
    property Connections gestures: Connections {
        target: motion.view
        function onMovementStarted() { motion.stop() }
        function onVisibleChanged() { if (!motion.view.visible) motion.stop() }
    }
    function contain(y, height) {
        stop()
        if (y < view.contentY) moveTo(y)
        else if (y + height > view.contentY + view.height)
            moveTo(y + height - view.height)
    }
    function moveTo(y) {
        stop()
        const top = view.originY
        const end = Math.max(top, Math.min(y, top + view.contentHeight - view.height))
        if (view.moving) view.cancelFlick()
        profile = end < view.contentY ? StudioStyle.scrollOut : StudioStyle.scrollIn
        if (!duration || !view.visible || Math.abs(end - view.contentY) < 1) {
            view.contentY = end
            return
        }
        from = view.contentY
        to = end
        start()
    }
}
