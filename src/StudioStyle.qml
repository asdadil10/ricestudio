pragma Singleton
import QtQuick

QtObject {
    readonly property color panel: Qt.tint(theme.background, Qt.alpha(theme.foreground, 0.055))
    readonly property color line: Qt.alpha(theme.foreground, 0.14)
    readonly property color dim: Qt.alpha(theme.foreground, 0.68)
    readonly property color selected: Qt.tint(theme.background, Qt.alpha(theme.accent, 0.18))
    readonly property int controlRadius: Math.min(7, theme.radius)
    readonly property int controlHeight: 36
    readonly property int controlFontSize: 13
    readonly property FontLoader icons: FontLoader { source: "StudioIcons.ttf" }
}
