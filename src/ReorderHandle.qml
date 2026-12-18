import QtQuick

MouseArea {
    id: handle
    required property ReorderView view
    required property color accent
    readonly property bool moving: view.held === parent
    property real offset: view.displacement(parent)
    property point start
    property bool dragged: false

    anchors.fill: parent
    enabled: view.reorderEnabled && view.count > 1
    hoverEnabled: true
    cursorShape: moving ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    pressAndHoldInterval: 320
    Behavior on offset {
        enabled: !!handle.view.held && !handle.moving
        NumberAnimation { duration: 125; easing.type: Easing.OutCubic }
    }
    function begin() {
        if (dragged || view.held) return;
        dragged = true;
        view.cancelFlick();
        view.pointer = view.horizontal ? start.x : start.y;
        view.grabOffset = view.pointer + view.scroll - (view.horizontal ? parent.x : parent.y);
        view.destination = parent.index;
        view.held = parent;
    }
    onPressed: mouse => {
        dragged = false;
        start = mapToItem(view, mouse.x, mouse.y);
        preventStealing = mouse.source === Qt.MouseEventNotSynthesized;
    }
    onPressAndHold: {
        preventStealing = true;
        begin();
    }
    onPositionChanged: mouse => {
        if (!pressed) return;
        const point = mapToItem(view, mouse.x, mouse.y);
        const delta = view.horizontal ? point.x - start.x : point.y - start.y;
        if (!dragged && preventStealing && Math.abs(delta) >= Qt.styleHints.startDragDistance)
            begin();
        if (!moving) return;
        view.pointer = view.horizontal ? point.x : point.y;
        view.updateTarget();
    }
    onReleased: mouse => {
        if (!moving) return;
        const point = mapToItem(view, mouse.x, mouse.y);
        const target = view.destination;
        const source = parent.index;
        view.cancelMove();
        if (view.contains(point) && target !== source)
            view.reordered(source, target);
    }
    onCanceled: if (moving) view.cancelMove()
    onClicked: if (!dragged) parent.click()
    Rectangle {
        anchors.fill: parent
        radius: 5
        visible: handle.moving
        color: Qt.alpha(handle.accent, 0.18)
        border.color: handle.accent
        border.width: 2
    }
}
