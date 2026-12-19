import QtQuick

ColorAnimation {
    duration: StudioStyle.fade?.duration ?? 0
    easing.type: Easing.BezierSpline
    easing.bezierCurve: StudioStyle.fade?.points ?? []
}
