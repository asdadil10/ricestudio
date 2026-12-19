import QtQuick

StudioMotion {
    required property Item surface
    required property var trigger
    property bool initialized: false
    target: surface
    property: "opacity"
    profile: StudioStyle.fade
    from: 0.55
    to: 1
    Component.onCompleted: initialized = true
    onTriggerChanged: {
        if (initialized && surface.visible && duration > 0)
            restart()
    }
}
