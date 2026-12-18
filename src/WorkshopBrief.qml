import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

StudioDialog {
    id: dialog
    required property var controller
    property bool discuss
    property bool propertiesMode: false
    property var snapshot: ({})
    property var excluded: []
    property string agent
    property string agentLabel
    property string lastKind
    property string reference
    property string currentWallpaper
    readonly property var styles: controller.inventory.styles || []
    readonly property bool wallpaper: controller.kind === "wallpaper"
    readonly property bool animation: wallpaper && intent.currentIndex === 2
    function begin(explore) {
        if (lastKind !== controller.kind) {
            direction.clear()
            creationName.clear()
            choice.currentIndex = 0
            styleChoice.currentIndex = 0
            lastKind = controller.kind
        }
        discuss = explore
        agent = controller.inventory.agent || ""
        agentLabel = controller.agentLabel
        snapshot = controller.design()
        reference = snapshot.Wallpaper || ""
        currentWallpaper = controller.current.wallpaper || ""
        sourceChoice.currentIndex = excluded.includes("Wallpaper") || !reference ? 2 :
            reference === currentWallpaper ? 1 : 0
        form.contentItem.contentY = 0
        open()
    }
    function submit(chat, copy) {
        let context = Object.assign({}, snapshot)
        for (let name of excluded) delete context[name]
        if (sourceChoice.currentIndex === 2) delete context.Wallpaper
        const brief = {direction: direction.text, choice: choice.currentText}
        if (styleChoice.currentIndex > 0)
            brief.style = styles[styleChoice.currentIndex - 1].key
        if (wallpaper) {
            brief.intent = intent.currentText
            brief.preserve = preserve.currentText
            if (animation) {
                brief.motion = motion.currentText
                brief.performance = performanceChoice.currentText
            }
        }
        const request = {op:"request", task: animation ? "wallpaper-animation" : controller.kind,
                    context: context, brief: brief, discuss: chat, agent: copy ? "" : agent}
        if (creationName.text.trim() && !discuss) request.name = creationName.text.trim()
        controller.run(request)
        close()
    }
    parent: Overlay.overlay
    width: Math.min(parent.width - 40, 680)
    height: Math.min(parent.height - 40, 660)
    title: (discuss ? "Explore ideas" : "Creative brief") + "  /  " + controller.heading
    contentItem: ColumnLayout {
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "All questions are optional. " + (dialog.agent ? dialog.agentLabel + " may send the selected context to an external provider." : "No compatible default agent detected. Copy the brief to use elsewhere.")
            color: StudioStyle.dim
        }
        ScrollView {
            id: form
            Layout.fillHeight: true
            Layout.fillWidth: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: form.availableWidth - 14
                TextField {
                    id: creationName
                    Layout.fillWidth: true
                    visible: !dialog.discuss
                    placeholderText: "Creation name (optional)"
                    maximumLength: 60
                }
                Label { text: "Direction" }
                TextArea {
                    id: direction
                    Layout.fillWidth: true
                    wrapMode: TextEdit.Wrap
                    placeholderText: "Make something that fits my desktop"
                    selectByMouse: true
                }
                GridLayout {
                    columns: 2
                    Layout.fillWidth: true
                    Label { text: "Source" }
                    StudioComboBox {
                        id: sourceChoice
                        Layout.fillWidth: true
                        model: ["Selected reference", "Current wallpaper", "No wallpaper"]
                        onActivated: {
                            const next = Object.assign({}, dialog.snapshot)
                            const url = currentIndex === 0 ? dialog.reference : currentIndex === 1 ? dialog.currentWallpaper : ""
                            if (url) next.Wallpaper = url
                            else delete next.Wallpaper
                            dialog.excluded = dialog.excluded.filter(k => k !== "Wallpaper")
                            if (!url) dialog.excluded = dialog.excluded.concat("Wallpaper")
                            dialog.snapshot = next
                        }
                    }
                    Label { text: "Visual reference" }
                    StudioComboBox {
                        id: styleChoice
                        objectName: "visual-reference"
                        Layout.fillWidth: true
                        model: ["Match shared context"].concat(dialog.styles.map(s => s.title))
                    }
                    Label {
                        Layout.columnSpan: 2
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: StudioStyle.dim
                        text: dialog.styles[styleChoice.currentIndex - 1]?.keywords ||
                            "Workshop suggests a style and keywords from the context you share."
                    }
                    Label { text: "Creative choices" }
                    StudioComboBox {
                        id: choice
                        Layout.fillWidth: true
                        model: dialog.wallpaper ? ["Decide for me", "Minimal", "Landscape", "Geometric"] :
                            controller.kind === "font" ? ["Decide for me", "Code clarity", "Compact labels", "Symbol coverage"] :
                            controller.art ? ["Decide for me", "Monogram", "Emblem", "Silhouette", "Mascot"] :
                            ["Decide for me", "Shared motif", "Shared palette"]
                    }
                    Label { visible: dialog.wallpaper; text: "Task" }
                    StudioComboBox { id: intent; visible: dialog.wallpaper; Layout.fillWidth: true; model: ["Create", "Recolor", "Animate"] }
                    Label { visible: dialog.wallpaper; text: "Preserve" }
                    StudioComboBox { id: preserve; visible: dialog.wallpaper; Layout.fillWidth: true; model: ["Decide for me", "Composition and colors", "Composition", "Colors"] }
                    Label { visible: dialog.animation; text: "Motion" }
                    StudioComboBox { id: motion; visible: dialog.animation; Layout.fillWidth: true; model: ["Decide for me", "Subtle", "Expressive"] }
                    Label { visible: dialog.animation; text: "Performance" }
                    StudioComboBox { id: performanceChoice; visible: dialog.animation; Layout.fillWidth: true; model: ["Decide for me", "Battery friendly", "High quality"] }
                }
                RowLayout {
                    Layout.topMargin: 10
                    Layout.fillWidth: true
                    Label { text: "Share design context"; font.bold: true; Layout.fillWidth: true }
                    Chip { text: "Preview"; chosen: !dialog.propertiesMode; onClicked: dialog.propertiesMode = false }
                    Chip { objectName: "context-properties"; text: "Properties"; chosen: dialog.propertiesMode; onClicked: dialog.propertiesMode = true }
                }
                Repeater {
                    model: Object.keys(dialog.snapshot)
                    ContextSection {
                        required property string modelData
                        Layout.fillWidth: true
                        category: modelData
                        value: dialog.snapshot[modelData]
                        shared: !dialog.excluded.includes(modelData)
                        propertiesMode: dialog.propertiesMode
                        onShareRequested: include => {
                            dialog.excluded = include ? dialog.excluded.filter(k => k !== modelData) : dialog.excluded.concat(modelData)
                            if (modelData === "Wallpaper")
                                sourceChoice.currentIndex = include ? (dialog.snapshot.Wallpaper === dialog.currentWallpaper ? 1 : 0) : 2
                        }
                    }
                }
            }
        }
        RowLayout {
            Chip { text: "Cancel"; onClicked: dialog.close() }
            Item { Layout.fillWidth: true }
            Chip { text: "Copy brief"; enabled: !controller.busy; onClicked: dialog.submit(dialog.discuss, true) }
            Chip { visible: !!dialog.agent; enabled: !controller.busy; text: "Discuss with agent"; onClicked: dialog.submit(true, false) }
            Chip { visible: !!dialog.agent && !dialog.discuss; enabled: !controller.busy; primary: true; text: "Make with " + dialog.agentLabel; onClicked: dialog.submit(false, false) }
        }
    }
}
