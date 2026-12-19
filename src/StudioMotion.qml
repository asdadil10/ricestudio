import QtQuick

NumberAnimation {
    property var profile: StudioStyle.move
    duration: profile?.duration ?? 0
    easing.type: Easing.BezierSpline
    easing.bezierCurve: profile?.points ?? []
}
