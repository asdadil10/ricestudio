import QtQuick
import QtQuick.Controls

Rectangle {
    id: canvas
    required property var draft
    required property string family
    required property int columns
    required property int alignment
    required property bool saving
    property alias text: input.text
    readonly property int widest: backend.artworkWidth(input.text)
    readonly property int rows: input.text.replace(/\n+$/, "").split("\n").length
    readonly property bool overflow: widest > columns || rows > 26
    readonly property string missing: visible ? backend.missingGlyphs(input.font.family, input.text) : ""
    readonly property bool editing: input.activeFocus
    signal edited()
    function load(value) {
        input.text = value
        input.cursorPosition = 0
        viewport.contentItem.contentX = 0
        viewport.contentItem.contentY = 0
    }
    color: draft["bar.background"] || theme.background
    radius: StudioStyle.controlRadius
    border.color: input.activeFocus ? theme.accent : StudioStyle.line
    TextMetrics { id: metrics; font: input.font; text: "0" }
    ScrollView {
        id: viewport
        anchors.fill: parent
        anchors.margins: 2
        clip: true
        TextArea {
            id: input
            objectName: "workshop-editor"
            Accessible.name: "Edit artwork"
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.NoWrap
            font.family: canvas.family || "monospace"
            font.pixelSize: Math.max(11, Math.min(26, Math.floor((viewport.width - 32) / (canvas.columns * 0.61)),
                Math.floor((viewport.height - 20) / (1.40 * Math.min(27, Math.max(11, input.lineCount))))))
            color: canvas.draft["bar.text"] || theme.foreground
            selectionColor: theme.accent
            selectedTextColor: theme.accentForeground
            readOnly: canvas.saving
            background: null
            selectByMouse: true
            placeholderText: "Click to type or paste artwork"
            placeholderTextColor: Qt.alpha(color, 0.65)
            // Offset the whole block together so each line keeps its indentation.
            readonly property real cell: metrics.advanceWidth
            readonly property real block: text.length ? canvas.widest * cell : placeholderText.length * cell
            readonly property real inset: Math.max(0, (canvas.columns - canvas.widest) * cell)
            leftPadding: Math.max(12, Math.floor((viewport.width - block) / 2 +
                (text.length ? (canvas.alignment - 1) * inset / 2 : 0)))
            rightPadding: 12
            verticalAlignment: TextEdit.AlignVCenter
            topPadding: 10
            bottomPadding: 10
            onTextChanged: canvas.edited()
        }
    }
}
