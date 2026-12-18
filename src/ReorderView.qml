import QtQuick

ListView {
    id: view
    property bool reorderEnabled: true
    property Item held: null
    cacheBuffer: held ? Math.max(0, horizontal ? contentWidth : contentHeight) : 320
    property int destination: -1
    property real pointer: 0
    property real grabOffset: 0
    readonly property bool horizontal: orientation === ListView.Horizontal
    readonly property real scroll: horizontal ? contentX : contentY
    readonly property real extent: horizontal ? width : height
    readonly property real heldSize: held ? (horizontal ? held.width : held.height) : 0
    signal reordered(int source, int target)

    // Keep the model and desktop untouched while peers slide into place.
    function displacement(item) {
        if (!held) return 0;
        if (held === item)
            return pointer + scroll - grabOffset - (horizontal ? item.x : item.y);
        if (item.index > held.index && item.index <= destination)
            return -(heldSize + spacing);
        if (item.index < held.index && item.index >= destination)
            return heldSize + spacing;
        return 0;
    }

    function updateTarget() {
        if (!held) return;
        const position = pointer + scroll;
        let target = held.index;
        for (let i = 0; i < count; ++i) {
            const item = itemAtIndex(i);
            if (!item || item === held) continue;
            const start = horizontal ? item.x : item.y;
            const size = horizontal ? item.width : item.height;
            // Entering the middle third is enough to displace a neighbour.
            if (i < held.index && position <= start + size * 2 / 3) target = Math.min(target, i);
            if (i > held.index && position >= start + size / 3) target = Math.max(target, i);
        }
        destination = target;
    }

    function cancelMove() {
        held = null;
        destination = -1;
    }

    onModelChanged: cancelMove()
    onReorderEnabledChanged: if (!reorderEnabled) cancelMove()
    onVisibleChanged: if (!visible) cancelMove()
    onEnabledChanged: if (!enabled) cancelMove()
    Shortcut {
        sequence: "Escape"
        enabled: !!view.held
        onActivated: view.cancelMove()
    }
    Timer {
        interval: 16
        repeat: true
        running: !!view.held && (view.pointer < 24 || view.pointer > view.extent - 24)
        onTriggered: {
            const origin = view.horizontal ? view.originX : view.originY;
            const length = view.horizontal ? view.contentWidth : view.contentHeight;
            const delta = view.pointer < 24 ? -6 : 6;
            const next = Math.max(origin, Math.min(origin + length - view.extent, view.scroll + delta));
            if (view.horizontal) view.contentX = next;
            else view.contentY = next;
            view.updateTarget();
        }
    }
}
