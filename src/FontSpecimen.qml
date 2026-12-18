import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    required property var families
    required property string family
    required property string caption
    required property int size
    required property var draft
    signal picked(string name)
    readonly property var rows: [
        ["Terminal", "$ git status --short\n M src/Main.qml"],
        ["Code", "const id = 0x10;\nif (a != b) return;"],
        ["Characters", "0 O o    1 l I |    5 S"],
        ["Workspaces & symbols", "01  02  03    ◆ ◇ → ✓"],
        ["Line drawing", "╭─────╮   /\\   ░▒▓█\n╰─────╯  /__\\"]]
    readonly property string missing: visible && family ? backend.missingGlyphs(family, rows.map(row => row[1]).join("")) : ""
    color: StudioStyle.panel
    border.color: StudioStyle.line
    radius: StudioStyle.controlRadius
    implicitHeight: body.implicitHeight + 32
    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10
        Label { text: panel.caption; font.bold: true; color: theme.accent }
        StudioComboBox {
            id: selector
            objectName: "font-" + panel.caption
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            model: panel.families
            currentIndex: panel.families.indexOf(panel.family)
            displayText: panel.family || "No monospace fonts found"
            enabled: count > 0
            onActivated: i => panel.picked(textAt(i))
        }
        Rectangle {
            color: panel.draft["bar.background"] || theme.background
            radius: StudioStyle.controlRadius
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: samples.implicitHeight + 28
            ColumnLayout {
                id: samples
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12
                Repeater {
                    model: panel.rows
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 3
                        Label {
                            text: modelData[0].toUpperCase()
                            color: Qt.alpha(panel.draft["bar.text"] || theme.foreground, 0.65)
                            font.pixelSize: 10
                            font.letterSpacing: 1
                            font.bold: true
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: panel.size * 1.5 * modelData[1].split("\n").length
                            verticalAlignment: Text.AlignVCenter
                            text: modelData[1]
                            textFormat: Text.PlainText
                            font.family: panel.family || "monospace"
                            font.pixelSize: panel.size
                            color: panel.draft["bar.text"] || theme.foreground
                            clip: true
                        }
                    }
                }
            }
        }
        Label {
            Layout.fillWidth: true
            text: panel.missing ? "Missing glyphs   " + panel.missing : "All sample glyphs available"
            color: panel.missing ? theme.accent : StudioStyle.dim
            font.pixelSize: 12
            elide: Text.ElideRight
        }
    }
}
