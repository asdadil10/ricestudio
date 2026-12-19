import QtQuick
import Quickshell.Io
import Quickshell
import Quickshell.Hyprland
import qs.Ui
import qs.Commons as C

BarWidget {
    id: root
    moduleName: "adil.ricestudio"
    implicitWidth: vertical ? barSize : strip.implicitWidth
    implicitHeight: vertical ? strip.implicitWidth : barSize
    readonly property var displayScreen: root.QsWindow.window ? root.QsWindow.window.screen : null
    readonly property var mon: displayScreen ? Hyprland.monitorFor(displayScreen) : Hyprland.focusedMonitor
    readonly property var ws: mon ? mon.activeWorkspace : null
    readonly property int current: ws ? (ws.id-1)%10 : 0
    readonly property int baseId: ws ? ws.id-current : 1
    readonly property color ice: C.Color.accent
    // The shell exposes muted for borders. Secondary text is a separate
    // palette role, so read it from the same file when the theme changes.
    property string secondary: ""
    FileView {
        path: C.Color.currentThemePath + "/colors.toml"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const match = text().match(/^\s*dark_foreground\s*=\s*["']?(#[0-9a-fA-F]{6})/m)
            root.secondary = match ? match[1] : ""
        }
        onLoadFailed: root.secondary = ""
    }
    function go(i) {
        if (mon && /^[A-Za-z0-9_.-]+$/.test(mon.name))
            Hyprland.dispatch('o.workspaces.focus(' + (i+1) + ', "' + mon.name + '")')
    }
    property var prefs: ({})
    FileView {
        id: prefsFile
        path: Quickshell.env("HOME") + "/.config/ricestudio/live.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { root.prefs=JSON.parse(text()) }
            catch (e) { console.warn("Rice Studio settings", e) }
        }
    }
    Strip {
        id: strip
        anchors.centerIn: parent
        width: implicitWidth
        height: root.barSize
        rotation: root.vertical ? 90 : 0
        uprightLabels: root.vertical
        current: root.current
        ice: root.ice
        ink: C.Color.bar.background
        cfg: Object.assign({}, root.prefs, {accent: root.ice, busyColor: root.ice,
            lineColor: C.Color.muted, muted: root.secondary || Qt.tint(C.Color.bar.background, Qt.alpha(C.Color.bar.text, 0.7))})
        motion: C.Style.duration(100)/100
        occupied: Hyprland.workspaces.values.filter(w=>w.toplevels.values.length>0).map(w=>w.id-root.baseId)
        onChosen: i=>root.go(i)
    }
}
