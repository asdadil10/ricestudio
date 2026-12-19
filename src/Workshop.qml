import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import "Catalog.js" as Cat
import "Palette.js" as Palette

ColumnLayout {
    id: studio
    objectName: "workshop"
    required property var paletteInfo
    required property var draft
    required property bool locked
    readonly property var cards: [
        ["wallpaper", "Wallpapers", "Import, recolor or animate"],
        ["screensaver", "Screensaver", "Text artwork  ·  80 × 26"],
        ["about", "About", "Emblems  ·  54 × 26"],
        ["font", "Fonts", "Compare type and symbols"],
        ["matching-set", "Matching set", "Bring all four together"]]
    required property string lastTool
    signal toolChosen(string tool)
    property int section: 0
    Component.onCompleted: section = Math.max(0, cards.findIndex(c => c[0] === lastTool))
    readonly property string kind: cards[section]?.[0] || ""
    readonly property string heading: cards[section]?.[1] || "Workshop"
    readonly property bool art: section === 1 || section === 2
    readonly property bool setView: section === 4
    readonly property bool wallpaper: section === 0
    property var inventory: ({current:{}, items:[], fonts:[]})
    readonly property var current: inventory.current
    readonly property bool canApply: changeCurrent || !!selected.id || (!!selected.native && selected.wallpaper !== current.wallpaper)
    readonly property var backgrounds: inventory.backgrounds || []
    readonly property bool editedWallpapers: inventory.removedOriginals > 0
    readonly property var wallpaperTiles: !wallpaper ? [] : backgrounds.map(bg =>
        inventory.items.find(i => i.published === bg.wallpaper) || bg)
    readonly property string themeName: (inventory.themeSlug || "Current desktop").split("-")
        .map(s => s.charAt(0).toUpperCase() + s.slice(1)).join(" ")
    readonly property string themeLabel: themeName + (editedWallpapers ? "  ·  Edited" : "")
    property int libraryFilter: 0
    property var hoveredAsset: null
    Timer { id: hoverReturn; interval: 140; onTriggered: studio.hoveredAsset = null }
    function clearHover() {
        hoverReturn.stop()
        hoveredAsset = null
    }
    onLibraryFilterChanged: clearHover()
    property real libraryOrigin: 0
    property bool revealPending: false
    property bool collapsing: false
    property real extraOpacity: 1
    StudioScroll { id: libraryScroll; view: scroll.contentItem as Flickable }
    Connections {
        target: scroll.contentItem
        function onMovementStarted() {
            // A manual gesture takes over from either direction of travel.
            studio.revealPending = false
            overflowFade.stop()
            studio.collapsing = false
            studio.extraOpacity = 1
        }
    }
    StudioMotion {
        id: overflowFade
        target: studio
        property: "extraOpacity"
        profile: studio.collapsing ? StudioStyle.scrollOut : StudioStyle.scrollIn
        onFinished: if (studio.collapsing) studio.more = false
    }
    onMoreChanged: {
        clearHover()
        libraryScroll.stop()
        overflowFade.stop()
        collapsing = false
        revealPending = more
        extraOpacity = more ? 0 : 1
        if (more) libraryOrigin = scroll.contentItem.contentY
    }
    function revealLibraryRow() {
        if (!revealPending || !more || collapsing) return
        revealPending = false
        const row = libraryGrid.cardHeight + libraryGrid.spacing
        const bottom = libraryGrid.y + libraryGrid.cardHeight + row
        const distance = Math.min(row, Math.max(0, bottom - scroll.availableHeight - libraryOrigin))
        libraryScroll.moveTo(libraryOrigin + distance)
        overflowFade.to = 1
        overflowFade.restart()
    }
    function collapseLibrary(destination) {
        clearHover()
        revealPending = false
        overflowFade.stop()
        collapsing = true
        // Retain the extra cards until the viewport has returned. Shrinking
        // the model first would clamp contentY before it could animate.
        libraryScroll.moveTo(destination)
        if (!overflowFade.duration || !visible) {
            more = false
            return
        }
        overflowFade.to = 0
        overflowFade.start()
    }
    onInventoryChanged: clearHover()
    readonly property string themeKey: (paletteInfo.slug || "") + "/" + (paletteInfo.generation || "")
    onThemeKeyChanged: if (visible) themeRefresh.restart()
    Timer { id: themeRefresh; interval: 160; onTriggered: studio.scan() }
    readonly property string agentLabel: ({"opencode":"OpenCode","claude":"Claude Code","local":"Local model","cursor-agent":"Cursor","omp":"Oh My Pi","openclaw":"OpenClaw"})[inventory.agent] ||
        (inventory.agent ? inventory.agent[0].toUpperCase() + inventory.agent.slice(1) : "agent")
    property var selected: ({})
    property var choices: []
    property bool comparing: false
    property bool more: false
    property bool busy: false
    property bool scanning: false
    property bool recoloring: false
    property int pendingCard: -1
    property bool pendingBrief: false
    property bool applying: false
    property string notice
    property string prompt
    readonly property var playbackSource: selected.wallpaper ? selected : current
    readonly property bool sourceVideo: /\.(mp4|mov|m4v|webm|mkv|avi)$/i.test(playbackSource.wallpaper || "")
    readonly property string defaultPlayback: sourceVideo ? "loop" : playbackSource.intro ? "once" : "still"
    property string playbackOverride: ""
    readonly property string playbackMode: playbackOverride || defaultPlayback
    readonly property bool changeCurrent: wallpaper && !selected.wallpaper && playbackMode !== defaultPlayback
    function setPlayback(mode) {
        if (sourceVideo && mode !== "loop" && !playbackSource.still) {
            run({op:"poster", url:playbackSource.wallpaper, mode:mode})
            return
        }
        playbackOverride = mode === defaultPlayback ? "" : mode
        if (wallpaper && !comparing)
            Qt.callLater(() => {
                if (studio.playbackMode === "once") draftPreview.playIntro = true
                else if (studio.playbackMode === "loop") draftPreview.playback?.play()
            })
    }
    property string candidate
    property string baseFont
    readonly property var recent: inventory.items.filter(item => {
        if (setView) return cards.slice(0,4).every(c => !!item[c[0]])
        if (!item[kind]) return false
        return !wallpaper || (!item.inTheme && !item.published && (!item.theme || item.theme === inventory.themeSlug))
    })
    readonly property var preview: {
        let item = Object.assign({}, current, selected)
        if (selected.wallpaper && !selected.revision) delete item.revision
        if (selected.wallpaper && !selected.still) delete item.still
        if (selected.wallpaper && !selected.intro) delete item.intro
        if (art) item[kind] = editor.text
        if (section === 3) item.font = candidate || current.font
        if ((wallpaper || setView) && playbackOverride) {
            const clip = sourceVideo ? playbackSource.wallpaper : playbackSource.intro
            item.wallpaper = playbackMode === "loop" ? clip : sourceVideo ? playbackSource.still : playbackSource.wallpaper
            if (playbackMode === "once") item.intro = clip
            else delete item.intro
            if (playbackMode === "loop" && !sourceVideo) item.still = playbackSource.wallpaper
        }
        return item
    }
    property string processingName
    readonly property var library: {
        const drafts = processingName ? [{processing:true, name:processingName}].concat(recent) : recent
        if (!wallpaper || libraryFilter === 2) return drafts
        if (libraryFilter === 1) return wallpaperTiles
        return drafts.concat(wallpaperTiles)
    }
    function draftName(item) {
        if (item.name) return item.name
        if (item.font && !item.wallpaper) return item.font
        const type = item.wallpaper ? (item.about ? "Matching set" : "Wallpaper")
            : item.screensaver ? "Screensaver" : "About"
        return (item.label || type) + " · " + item.id.slice(0,4)
    }
    function suggestedName(args) {
        if (args.op === "rename") return selected.name || ""
        if (args.op === "import" || args.op === "recolor") {
            const file = decodeURIComponent(args.url.split("/").pop()).replace(/\.[^.]+$/, "")
            const stem = args.op === "recolor" && selected.name ? selected.name :
                file.replace(/^\d+[-_]/, "").replace(/[-_]+/g, " ")
            return stem.charAt(0).toUpperCase() + stem.slice(1) + (args.op === "recolor" ? " · Recolor" : "")
        }
        if (args.collection) return "Matching set"
        if (args.assets.font) return args.assets.font
        if (args.assets.screensaver && args.assets.about) return "Shared artwork"
        return selected.name ? selected.name + " · Copy" : heading + " artwork"
    }
    CreationDialog {
        id: naming
        busy: studio.busy
        onConfirmed: args => studio.run(args)
    }
    Shortcut {
        sequence: "Ctrl+S"
        enabled: studio.visible && studio.art && !studio.busy && !naming.visible && !brief.visible && !conversion.visible && !!editor.text.trim() && !editor.overflow
        onActivated: studio.saveArt(false)
    }
    readonly property int pixelWidth: Math.round(Screen.width * Screen.devicePixelRatio)
    readonly property int pixelHeight: Math.round(Screen.height * Screen.devicePixelRatio)
    function design() {
        const palette = Palette.compose(draft, paletteInfo)
        const context = {Palette: {colors:palette, appearance:draft.appearance,
                contrast:Number(Palette.contrast(palette.background, palette.foreground).toFixed(2))},
            Typography:{current:current.font, installed:inventory.fonts},
            Display:{width:pixelWidth, height:pixelHeight, ratio:pixelWidth / pixelHeight, scaling:Screen.devicePixelRatio},
            Pins:[], Windows:{}, Motion:{}, Bar:{}, Workspaces:{}}
        if (preview.wallpaper) context.Wallpaper = preview.wallpaper
        if (setView) context.Artwork = {about:preview.about, screensaver:preview.screensaver}
        if (art && editor.text) context.Artwork = editor.text
        if (section === 3) context.Typography.candidate = candidate
        for (const f of Cat.fields) {
            if (f.options === "layout") continue
            if ((draft._pins || "").split(",").includes(f.key)) context.Pins.push(f.key)
            if (f.options === "color" || f.page === 4) continue
            const group = ["Workspaces","Bar","Windows","Motion","","","Windows"][f.page]
            if (group) context[group][f.key] = draft[f.key]
        }
        return context
    }
    function run(args) {
        if (["save", "recolor", "import", "rename"].includes(args.op) && !args.name) {
            const base = suggestedName(args).slice(0, 60)
            let suggestion = base
            if (args.op !== "rename") {
                let number = 2
                while (inventory.items.some(i => i.name === suggestion))
                    suggestion = base.slice(0, 54) + " " + number++
            }
            naming.begin(args, suggestion)
            return
        }
        if (busy) return
        if (args.op !== "scan") notice = ""
        if (["save", "recolor", "import"].includes(args.op)) {
            more = false
            libraryFilter = 0
            processingName = args.name
            Qt.callLater(() => {
                if (processingName) libraryScroll.moveTo(scroll.contentHeight - scroll.availableHeight)
            })
        }
        scanning = args.op === "scan"
        recoloring = args.op === "recolor"
        busy = true
        applying = ["apply","restore"].includes(args.op)
        backend.workshop(args)
    }
    property bool rescan: false
    function scan() {
        if (!visible) return
        if (busy) rescan = true
        else run({op:"scan"})
    }
    Timer {
        interval: 12000
        running: studio.visible && studio.inventory.pending === true
        repeat: true
        onTriggered: studio.scan()
    }
    function choose(item) {
        clearHover()
        selected = item
        playbackOverride = ""
        choices = setView ? cards.slice(0,4).map(c => c[0]) : [kind]
        if (art) {
            editor.load(item[kind] || current[kind] || "")
            alignment.currentIndex = 0
        }
        baseFont = current.font || inventory.fonts[0] || ""
        candidate = item.font || inventory.fonts.find(name => name !== baseFont) || baseFont
        comparing = false
        if (more) collapseLibrary(0)
        else libraryScroll.moveTo(0)
    }
    function openCard(i) {
        if (scanning) {
            pendingCard = i
            return
        }
        if (section === i) return
        more = false
        section = i
        toolChosen(kind)
        libraryFilter = 0
        notice = ""
        choose({})
    }
    function toggleGallery() {
        if (collapsing) {
            overflowFade.stop()
            collapsing = false
            revealPending = true
            revealLibraryRow()
        } else if (more) collapseLibrary(libraryOrigin)
        else if (library.length > libraryGrid.columns) more = true
    }
    function saveArt(both) {
        const assets = both ? {screensaver:editor.text, about:editor.text} : {[kind]:editor.text}
        run({op:"save", assets:assets, alignment:alignment.currentText})
    }
    function makeSet() {
        let assets = {}
        for (let i = 0; i < 4; ++i) {
            const key = cards[i][0]
            assets[key] = preview[key]
        }
        run({op:"save", collection:true, assets:assets})
    }
    onVisibleChanged: {
        if (visible) scan()
        else {
            clearHover()
            if (collapsing) more = false
        }
    }
    Connections {
        target: backend
        function onWorkshopChanged() { studio.scan() }
        function onWorkshopFinished(response) {
            studio.processingName = ""
            studio.busy = false
            studio.scanning = false
            studio.recoloring = false
            if (studio.rescan) { studio.rescan = false; Qt.callLater(studio.scan) }
            studio.applying = false
            if (response.error) {
                studio.pendingCard = -1
                studio.pendingBrief = false
                studio.notice = response.error
                if (response.error.includes("Partial restoration")) studio.scan()
                return
            }
            const previousCount = studio.inventory.current.font === undefined ? -1 : studio.inventory.items.length
            const changedTheme = studio.inventory.themeSlug !== response.themeSlug
            const old = studio.current
            studio.inventory = response
            if (response.poster && studio.selected.wallpaper === response.posterSource) {
                studio.selected = Object.assign({}, studio.selected, {still:response.poster})
                studio.setPlayback(response.posterMode)
            }
            if (!studio.selected.wallpaper && old.wallpaper !== studio.current.wallpaper)
                studio.playbackOverride = ""
            if (changedTheme) {
                studio.libraryFilter = 0
                studio.more = false
                studio.archivedId = ""
                if (studio.wallpaper) {
                    studio.deletedId = ""
                    studio.choose({})
                }
            }
            if (studio.selected.native && (changedTheme || studio.current.wallpaper === studio.selected.wallpaper || !studio.backgrounds.some(i =>
                    i.wallpaper === studio.selected.wallpaper && i.revision === studio.selected.revision)))
                studio.choose({})
            if (studio.art && !studio.selected.id && editor.text === old[studio.kind] && old[studio.kind] !== studio.current[studio.kind])
                editor.load(studio.current[studio.kind] || "")
            if (studio.section === 3 && studio.baseFont === old.font) studio.baseFont = studio.current.font || ""
            if (previousCount < 0 && !studio.selected.id) studio.choose({})
            if (studio.pendingCard >= 0) {
                studio.openCard(studio.pendingCard)
                studio.pendingCard = -1
            }
            if (studio.pendingBrief) {
                studio.pendingBrief = false
                if (studio.visible) brief.begin(false)
            }
            if (response.message) studio.notice = response.message
            else if (response.warning) studio.notice = response.warning
            else if (studio.inventory.items.length > previousCount && previousCount >= 0) studio.notice = "New creation ready."
            if (response.prompt) {
                studio.prompt = response.prompt
                if (response.copy) {
                    backend.copyBrief(response.prompt)
                    studio.notice = "Brief copied with project and skill paths."
                }
            }
            if (studio.wallpaper && studio.selected.id && response.items.some(i =>
                    i.id === studio.selected.id && i.inTheme)) studio.choose({})
            if (response.archived) {
                studio.archivedId = response.archived
                studio.deletedId = ""
            }
            if (response.recovered) studio.archivedId = ""
            if (response["delete"]) {
                studio.archivedId = ""
                studio.deletedId = response["delete"]
                if (studio.selected.id === studio.deletedId) studio.choose({})
            }
            if (response.undelete) studio.deletedId = ""
            if (response.converted) {
                editor.load(response.converted)
            }
            if (response.renamed && studio.selected.id === response.renamed)
                studio.selected = response.items.find(i => i.id === response.renamed)
            if (response.selected) studio.choose(response.items.find(i => i.id === response.selected))
        }
    }
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) studio.scan() }
    }
    Shortcut { sequence: "Escape"; enabled: studio.visible && !studio.busy && studio.more && !naming.visible && !brief.visible && !restoreDialog.visible && !originalsDialog.visible && !conversion.visible && !removeDraft.visible; onActivated: if (!studio.collapsing) studio.collapseLibrary(studio.libraryOrigin) }
    Shortcut { sequence: "Ctrl+1"; enabled: studio.visible && (!studio.busy || studio.scanning) && !naming.visible && !brief.visible; onActivated: studio.openCard(0) }
    Shortcut { sequence: "Ctrl+2"; enabled: studio.visible && (!studio.busy || studio.scanning) && !naming.visible && !brief.visible; onActivated: studio.openCard(1) }
    Shortcut { sequence: "Ctrl+3"; enabled: studio.visible && (!studio.busy || studio.scanning) && !naming.visible && !brief.visible; onActivated: studio.openCard(2) }
    Shortcut { sequence: "Ctrl+4"; enabled: studio.visible && (!studio.busy || studio.scanning) && !naming.visible && !brief.visible; onActivated: studio.openCard(3) }
    Shortcut { sequence: "Ctrl+5"; enabled: studio.visible && (!studio.busy || studio.scanning) && !naming.visible && !brief.visible; onActivated: studio.openCard(4) }
    Shortcut {
        sequence: "Ctrl+B"
        enabled: studio.visible && !naming.visible && !brief.visible && (!studio.busy || studio.scanning)
        onActivated: {
            if (studio.scanning) studio.pendingBrief = true
            else brief.begin(false)
        }
    }
    WorkshopBrief { id: brief; objectName: "workshop-brief"; controller: studio }
    StudioDialog {
        id: restoreDialog
        parent: Overlay.overlay
        title: "Restore the last Workshop backup?"
        standardButtons: Dialog.Ok | Dialog.Cancel
        Label { text: "This replaces the affected assets and configuration with their previous versions." }
        onAccepted: studio.run({op:"restore"})
    }
    StudioDialog {
        id: originalsDialog
        parent: Overlay.overlay
        property string slug
        title: "Restore original wallpapers?"
        width: Math.min(440, parent.width - 40)
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: "Add missing originals back to " + studio.themeName + ". Your current wallpaper, custom files and theme settings will stay as they are."
            }
        }
        onAccepted: studio.run({op:"restoreOriginals", slug:slug})
    }
    component RestoreOriginals: Chip {
        visible: studio.editedWallpapers
        enabled: !studio.busy && !studio.locked
        text: "Restore originals"
        onClicked: {
            originalsDialog.slug = studio.inventory.themeSlug
            originalsDialog.open()
        }
    }
    readonly property bool inspector: wallpaper && scroll.availableWidth >= 785 && !comparing
    readonly property bool sideBySide: setView && scroll.width >= 785 && !comparing
    readonly property int panelHeight: sideBySide ? Math.max(410, Math.min(550, scroll.height - 185))
        : art ? Math.max(335, Math.min(565, scroll.height - 185))
        : wallpaper ? Math.max(260, Math.min(535, scroll.height - 212)) : Math.max(225, Math.min(535, scroll.height * 0.48))
    component Panel: Rectangle {
        color: StudioStyle.panel
        border.color: StudioStyle.line
        radius: StudioStyle.controlRadius
    }
    component Heading: Label { font.pixelSize: 15; font.bold: true }
    property string archivedId
    property string deletedId
    DeleteDialog { id: removeDraft; objectName: "delete-workshop-dialog" }
    function confirmDelete(item, title) {
        if (item.native) {
            const request = {op:"deleteWallpaper", url:item.wallpaper, revision:item.revision, slug:inventory.themeSlug}
            removeDraft.confirm(title, "Remove this wallpaper from the theme chooser."
                + (item.bundled ? " It stays removed until you restore it." : "")
                + (item.wallpaper === current.wallpaper ? " Your desktop will switch to another wallpaper." : ""),
                () => studio.run(request))
            return
        }
        const included = cards.slice(0,4).filter(c => !!item[c[0]]).map(c => c[1])
        const detail = included.length > 1 ? "This removes the saved entry from " + included.join(", ") + ". " : ""
        const ident = item.id
        removeDraft.confirm(title, detail + (item.theme ? "This also removes the recolor from the theme’s wallpaper chooser. " : "")
                            + (item.published && item.published === current.wallpaper ? "Your desktop will switch to another wallpaper." : "Original files will stay in place."),
                            () => studio.run({op:"delete", id:ident}))
    }
    StudioDialog {
        id: conversion
        objectName: "convert-dialog"
        parent: Overlay.overlay
        width: Math.min(440, parent.width - 40)
        title: "Image to text"
        focus: true
        contentItem: ColumnLayout {
            spacing: 12
            GridLayout {
                columns: 2
                columnSpacing: 20
                rowSpacing: 10
                Layout.fillWidth: true
                Label { text: "Style" }
                StudioComboBox { id: mode; model: ["Braille","Block","ASCII"]; Layout.fillWidth: true }
                Label { text: "Width" }
                SpinBox { id: columns; from: 1; to: studio.section === 2 ? 54 : 80; value: to; editable: true; Layout.fillWidth: true }
                Label { text: "Height" }
                SpinBox { id: rows; from: 1; to: 26; value: 26; editable: true; Layout.fillWidth: true }
                Label { text: "Threshold" }
                RowLayout {
                    Slider { id: threshold; from: 0; to: 100; stepSize: 1; value: 50; Layout.fillWidth: true }
                    Label { text: Math.round(threshold.value) + "%"; Layout.preferredWidth: 44 }
                }
                Item {}
                CheckBox { id: invert; text: "Invert colors" }
            }
            RowLayout {
                Item { Layout.fillWidth: true }
                Chip { text: "Cancel"; onClicked: conversion.close() }
                Chip { text: "Choose image…"; primary: true; onClicked: { conversion.close(); picker.open() } }
            }
        }
    }
    Dialogs.FileDialog {
        id: picker
        nameFilters: studio.art ? ["Images (*.png *.svg)"] : ["Wallpapers (*.png *.jpg *.jpeg *.bmp *.webp *.gif *.mp4 *.m4v *.mov *.mkv *.avi *.webm)"]
        onAccepted: studio.run(studio.art ? {op:"convert", url:selectedFile.toString(), width:columns.value, height:rows.value,
            mode:mode.currentText.toLowerCase(), threshold:threshold.value, invert:invert.checked} :
            {op:"import",url:selectedFile.toString()})
    }
    RowLayout {
        Layout.fillWidth: true
        Label { text: "Workshop"; font.bold: true; font.pixelSize: 22; Layout.fillWidth: true }
        Chip { text: "Refresh"; enabled: !studio.busy; onClicked: studio.scan() }
        Chip { text: "Explore ideas"; enabled: !studio.busy; onClicked: brief.begin(true) }
        Chip { text: "Make with " + studio.agentLabel; primary: true; enabled: !studio.busy; onClicked: brief.begin(false) }
    }
    RowLayout {
        Layout.fillWidth: true
        Repeater {
            model: studio.cards
            Chip {
                required property var modelData
                required property int index
                objectName: "workshop-" + modelData[0]
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                text: modelData[1]
                chosen: studio.section === index
                Accessible.selected: chosen
                ToolTip.visible: hovered
                ToolTip.text: modelData[2] + "  ·  Ctrl+" + (index + 1)
                enabled: !studio.busy || studio.scanning
                onClicked: studio.openCard(index)
            }
        }
    }
    ScrollView {
        id: scroll
        ContentFade { surface: scroll; trigger: studio.section + "/" + studio.comparing }
        Layout.fillHeight: true
        Layout.fillWidth: true
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            width: scroll.availableWidth - 12
            spacing: 16
            GridLayout {
                Layout.fillWidth: true
                visible: studio.section !== 3
                columns: studio.sideBySide ? 2 : 1
                columnSpacing: 14
                rowSpacing: 12
                Panel {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: studio.panelHeight
                    GridLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        columns: studio.inspector ? 2 : 1
                        columnSpacing: 16
                        rowSpacing: 12
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.columnSpan: studio.inspector ? 2 : 1
                            Heading {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: studio.hoveredAsset ? "Preview  ·  " + studio.draftName(studio.hoveredAsset) : studio.art ? "Artwork" : studio.selected.native ? studio.selected.name : studio.selected.id ? "Saved preview" : studio.setView ? "Collection preview" : "Current wallpaper"
                            }
                            Label {
                                visible: studio.art && !editor.editing
                                color: StudioStyle.dim
                                text: "Click to edit"
                                font.pixelSize: 12
                            }
                            Item { Layout.fillWidth: true }
                            Chip { objectName: "open-conversion"; visible: studio.art; text: "Image to text…"; enabled: !studio.busy; onClicked: conversion.open() }
                            ComparisonPlayback {
                                id: sharedPlayback
                                current: currentPreview
                                draft: draftPreview
                                comparing: studio.wallpaper && studio.comparing
                            }
                            Chip {
                                objectName: "workshop-compare"
                                text: "Compare"
                                chosen: studio.comparing
                                onClicked: studio.comparing = !studio.comparing
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 10
                            ColumnLayout {
                                visible: studio.comparing
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.fillHeight: true
                                Label { text: "Current"; color: StudioStyle.dim }
                                WorkshopPreview {
                                    id: currentPreview
                                    linked: sharedPlayback.comparing
                                    onMediaChanged: if (linked) sharedPlayback.reset()
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    kind: studio.kind
                                    draft: studio.draft
                                    asset: studio.current
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.fillHeight: true
                                Label { visible: studio.comparing; text: "Draft"; color: StudioStyle.dim }
                                WorkshopPreview {
                                    id: draftPreview
                                    linked: sharedPlayback.comparing
                                    onMediaChanged: if (linked) sharedPlayback.reset()
                                    visible: !studio.art || !!studio.hoveredAsset
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    kind: studio.kind
                                    draft: studio.draft
                                    hoverPlayback: studio.wallpaper && !!studio.hoveredAsset
                                    asset: studio.hoveredAsset || studio.preview
                                }
                                ArtworkCanvas {
                                    id: editor
                                    visible: studio.art && !studio.hoveredAsset
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    draft: studio.draft
                                    family: studio.current.font || "monospace"
                                    columns: columns.to
                                    alignment: alignment.currentIndex
                                    saving: !!studio.processingName
                                    onEdited: if (studio.art && text !== studio.selected[studio.kind]) studio.selected = ({})
                                }
                            }
                        }
                        RowLayout {
                            visible: studio.art
                            Layout.fillWidth: true
                            spacing: 8
                            Label {
                                Layout.fillWidth: true
                                color: editor.overflow ? theme.accent : StudioStyle.dim
                                text: editor.widest + " × " + editor.rows + " / " + columns.to + " × 26" + (editor.overflow ? "  ·  Clipping" : "")
                            }
                            Label { text: "Alignment"; visible: scroll.width > 700; color: StudioStyle.dim }
                            StudioComboBox {
                                id: alignment
                                Accessible.name: "Artwork alignment"
                                onActivated: studio.selected = ({})
                                model: ["Left","Center","Right"]
                                Layout.preferredWidth: 110
                            }
                            Chip { text: "Use for both"; enabled: !studio.busy && !!editor.text.trim(); onClicked: studio.saveArt(true) }
                            Chip { text: "Save draft"; chosen: true; enabled: !studio.busy && !!editor.text.trim() && !editor.overflow; onClicked: studio.saveArt(false) }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: studio.art && !!editor.missing
                            textFormat: Text.PlainText
                            text: "Missing glyphs   " + editor.missing
                            elide: Text.ElideRight
                            color: theme.accent
                        }
                        GridLayout {
                            visible: studio.wallpaper
                            columns: studio.inspector ? 1 : 4
                            Layout.fillWidth: !studio.inspector
                            Layout.preferredWidth: studio.inspector ? 192 : 1
                            Layout.fillHeight: studio.inspector
                            rowSpacing: 10
                            columnSpacing: 10
                            Heading { visible: studio.inspector; text: "Wallpaper" }
                            Label {
                                visible: studio.inspector
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideMiddle
                                textFormat: Text.PlainText
                                text: studio.selected.name || studio.backgrounds.find(bg => bg.wallpaper === studio.current.wallpaper)?.name || studio.themeName
                                color: StudioStyle.dim
                            }
                            Label {
                                visible: studio.inspector
                                text: studio.preview.intro ? "Startup intro" : /\.(mp4|mov|m4v|webm|mkv|avi)$/i.test(studio.preview.wallpaper || "") ? "Video" : "Still image"
                                color: StudioStyle.dim
                            }
                            Item { visible: studio.inspector; Layout.fillHeight: true }
                            RowLayout {
                                Rectangle { width: 20; height: 20; radius: 5; color: studio.draft["bar.background"]; border.color: StudioStyle.line }
                                Rectangle { width: 20; height: 20; radius: 5; color: studio.draft.accent }
                                Label { visible: studio.inspector; text: "Draft palette"; color: StudioStyle.dim }
                            }
                            Chip {
                                Layout.fillWidth: studio.inspector
                                text: "Recolor to palette"
                                ToolTip.visible: hovered
                                ToolTip.text: studio.preview.intro ? "Add the recolored wallpaper and its startup intro to the current theme" : "Add the recolored wallpaper to the current theme"
                                enabled: !!studio.preview.wallpaper && !studio.busy
                                onClicked: studio.run({op:"recolor",url:studio.preview.wallpaper,playback:studio.playbackMode,intro:studio.preview.intro || "",dark:studio.draft["bar.background"],light:studio.draft.accent})
                            }
                            Item { visible: !studio.inspector; Layout.fillWidth: true }
                            Chip { Layout.fillWidth: studio.inspector; text: "Import…"; enabled: !studio.busy; onClicked: picker.open() }
                        }
                    }
                }
                Panel {
                    visible: studio.setView
                    Layout.preferredWidth: studio.sideBySide ? Math.min(365, scroll.width * 0.38) : 1
                    Layout.fillWidth: !studio.sideBySide
                    Layout.preferredHeight: studio.sideBySide ? studio.panelHeight : 326
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        Heading { text: "Collection assets" }
                        Repeater {
                            model: studio.cards.slice(0,4)
                            RowLayout {
                                required property var modelData
                                readonly property string key: modelData[0]
                                Layout.fillWidth: true
                                spacing: 4
                                CheckBox {
                                    visible: !!studio.selected.id
                                    checked: studio.choices.includes(key)
                                    Accessible.name: "Apply " + modelData[1]
                                    onClicked: studio.choices = checked ? studio.choices.concat(key) : studio.choices.filter(k => k !== key)
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Label { text: modelData[1]; color: StudioStyle.dim; font.pixelSize: 12 }
                                    StudioComboBox {
                                        property var sources: [studio.current].concat(studio.inventory.items.filter(i => !!i[key]))
                                        model: sources.map((s,i) => i ? studio.draftName(s) : "Current")
                                        Layout.minimumWidth: 0
                                        Layout.fillWidth: true
                                        currentIndex: Math.max(0, sources.findIndex(s => s[key] === (studio.selected[key] || studio.current[key])))
                                        onActivated: i => {
                                            const source = sources[i]
                                            let changes = {id:"", [key]:source[key]}
                                            if (key === "wallpaper") {
                                                changes.still = source.still
                                                changes.intro = source.intro
                                                studio.playbackOverride = ""
                                            }
                                            studio.selected = Object.assign({}, studio.selected, changes)
                                        }
                                    }
                                }
                            }
                        }
                        Item { Layout.fillHeight: true }
                        Chip { text: "Save collection"; Layout.fillWidth: true; chosen: true; enabled: !studio.busy; onClicked: studio.makeSet() }
                    }
                }
            }
            ColumnLayout {
                visible: studio.section === 3
                Layout.fillWidth: true
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "Sample size"; color: StudioStyle.dim }
                    Slider {
                        id: fontSize
                        readonly property int maximumSize: Math.min(26, Math.max(13, Math.floor((scroll.width / 2 - 74) / 15)))
                        readonly property int pixels: Math.round(11 + value * (maximumSize - 11))
                        from: 0
                        to: 1
                        value: 0.63
                        Accessible.name: "Sample size"
                        Layout.preferredWidth: 145
                    }
                    Label { text: fontSize.pixels + " px"; Layout.preferredWidth: 50 }
                    Item { Layout.fillWidth: true }
                    Chip { text: "Save candidate"; chosen: true; enabled: !!studio.candidate && !studio.busy; onClicked: studio.run({op:"save", assets:{font:studio.candidate}}) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    FontSpecimen {
                        caption: "Reference"
                        family: studio.baseFont
                        families: studio.inventory.fonts
                        draft: studio.draft
                        size: fontSize.pixels
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        onPicked: name => studio.baseFont = name
                    }
                    FontSpecimen {
                        caption: "Candidate"
                        family: studio.hoveredAsset?.font || studio.candidate
                        families: studio.inventory.fonts
                        draft: studio.draft
                        size: fontSize.pixels
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        onPicked: name => { studio.selected = ({}); studio.candidate = name }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Heading { text: "Library" }
                Repeater {
                    model: studio.wallpaper ? ["All", "Theme", "Drafts"] : []
                    Chip {
                        required property int index
                        required property string modelData
                        objectName: "library-filter-" + index
                        Layout.preferredWidth: 74
                        text: modelData
                        chosen: studio.libraryFilter === index
                        onClicked: { studio.libraryFilter = index; studio.more = false }
                    }
                }
                Label {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    color: StudioStyle.dim
                    text: (studio.wallpaper ? studio.themeLabel + "  ·  " : "") + studio.library.length
                }
                Chip {
                    objectName: studio.wallpaper ? "undo-wallpaper" : "undo-delete-draft"
                    visible: (studio.wallpaper && !!studio.archivedId) || !!studio.deletedId
                    enabled: !studio.busy
                    text: "Undo delete"
                    onClicked: studio.run(studio.archivedId ? {op:"recoverWallpaper",id:studio.archivedId}
                                                            : {op:"undelete",id:studio.deletedId})
                }
                Chip {
                    visible: studio.more && studio.library.length > libraryGrid.columns
                    Layout.preferredWidth: 104
                    text: "Show less"
                    onClicked: studio.toggleGallery()
                }
            }
            Panel {
                visible: !studio.library.length
                Layout.fillWidth: true
                Layout.preferredHeight: 76
                Label {
                    anchors.centerIn: parent
                    color: StudioStyle.dim
                    text: studio.wallpaper && studio.libraryFilter !== 2 ? "Import a wallpaper or make one with your agent."
                        : "Saved drafts and completed agent results will appear here."
                }
            }
            Grid {
                id: libraryGrid
                ContentFade { surface: libraryGrid; trigger: studio.libraryFilter }
                readonly property int cardHeight: 142
                onPositioningComplete: if (studio.revealPending) Qt.callLater(studio.revealLibraryRow)
                readonly property int remaining: !studio.more && studio.library.length > libraryGrid.columns
                    ? studio.library.length - libraryGrid.columns + 1 : 0
                readonly property int cardWidth: Math.max(1, Math.floor((libraryGrid.width - libraryGrid.spacing * (libraryGrid.columns - 1)) / libraryGrid.columns))
                Layout.fillWidth: true
                columns: scroll.availableWidth >= 950 ? 5 : scroll.availableWidth >= 740 ? 4 : 3
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                spacing: 10
                Repeater {
                    model: libraryGrid.remaining ? studio.library.slice(0, libraryGrid.columns - 1) : studio.library
                    WorkshopCard {
                        required property var modelData
                        required property int index
                        readonly property int themeIndex: studio.wallpaper ? studio.wallpaperTiles.findIndex(tile => tile.wallpaper === modelData.wallpaper && tile.id === modelData.id) : -1
                        readonly property bool applied: studio.wallpaper && !!studio.current.wallpaper &&
                            [modelData.wallpaper, modelData.published].includes(studio.current.wallpaper)
                        readonly property string title: studio.draftName(modelData)
                        objectName: themeIndex >= 0 ? "theme-wallpaper-" + themeIndex : "creation-" + index
                        opacity: studio.more && index >= libraryGrid.columns - 1 ? studio.extraOpacity : 1
                        width: libraryGrid.cardWidth
                        height: libraryGrid.cardHeight
                        processing: !!modelData.processing
                        removable: !processing && (themeIndex < 0 || studio.backgrounds.length > 1)
                        onDeleteRequested: studio.confirmDelete(modelData, title)
                        kind: studio.kind
                        draft: studio.draft
                        asset: modelData
                        text: (applied ? "✓  " : studio.wallpaper && themeIndex < 0 && !processing ? "Draft  ·  " : "") + title
                        selected: !processing && (modelData.id ? studio.selected.id === modelData.id : studio.selected.wallpaper === modelData.wallpaper)
                        enabled: !studio.busy && !processing && !studio.collapsing
                        onHoveredChanged: {
                            if (hovered && enabled) {
                                hoverReturn.stop()
                                studio.hoveredAsset = modelData
                            } else if (studio.hoveredAsset && studio.hoveredAsset.id === modelData.id
                                       && studio.hoveredAsset.wallpaper === modelData.wallpaper) hoverReturn.restart()
                        }
                        onClicked: studio.choose(applied && modelData.native ? {} : modelData)
                    }
                }
                Chip {
                    visible: libraryGrid.remaining > 0
                    width: libraryGrid.cardWidth
                    height: libraryGrid.cardHeight
                    text: "View all"
                    Accessible.name: "View all, " + libraryGrid.remaining + " more"
                    onClicked: studio.toggleGallery()
                    contentItem: Item {}
                    Column {
                        spacing: 6
                        anchors.centerIn: parent
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "+" + libraryGrid.remaining
                            font.pixelSize: 28
                            font.bold: true
                            color: theme.accent
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "View all"
                            color: StudioStyle.dim
                        }
                    }
                }
            }
        }
    }
    RowLayout {
        Chip {
            text: "Actions…"
            onClicked: actions.popup()
            Menu {
                id: actions
                MenuItem {
                    text: "Rename…"
                    enabled: !!studio.selected.id && !studio.busy
                    onTriggered: studio.run({op:"rename", id:studio.selected.id})
                }
                MenuItem {
                    text: "Restore last backup…"
                    enabled: studio.inventory.canRestore === true && !studio.busy && !studio.locked
                    onTriggered: restoreDialog.open()
                }
            }
        }
        RestoreOriginals { objectName: "restore-originals"; visible: studio.wallpaper && studio.editedWallpapers }
        Label {
            Layout.fillWidth: true
            color: StudioStyle.dim
            textFormat: Text.PlainText
            Layout.minimumWidth: 0
            text: studio.selected.native ? studio.selected.name : studio.wallpaper && !studio.selected.id ? "Current wallpaper" : studio.selected.id ? "Selected  ·  " + studio.draftName(studio.selected) : "Select a saved creation to apply"
            elide: Text.ElideRight
        }
        Chip {
            visible: studio.wallpaper && !studio.canApply && !!studio.current.still
            text: "Save still"
            enabled: !studio.busy
            onClicked: studio.run({op:"import", url:studio.current.still})
        }
        StudioComboBox {
            visible: (studio.wallpaper || (studio.setView && !!studio.selected.id)) && studio.defaultPlayback !== "still"
            enabled: !studio.busy
            Accessible.name: "Wallpaper playback"
            Layout.preferredWidth: 178
            model: ["Still image", "Play once", "Loop continuously"]
            currentIndex: ["still", "once", "loop"].indexOf(studio.playbackMode)
            onActivated: index => studio.setPlayback(["still", "once", "loop"][index])
        }
        Chip { text: "Current"; visible: studio.wallpaper; enabled: studio.canApply && !studio.busy; onClicked: studio.choose({}) }
        Chip {
            objectName: "workshop-apply"
            Layout.preferredWidth: 110
            text: studio.setView && studio.choices.length === 4 ? "Apply set" : "Apply"
            primary: true
            enabled: studio.canApply && (studio.changeCurrent || !!studio.choices.length) && !studio.busy && !studio.locked
            onClicked: {
                const args = {op:"apply", kinds:studio.choices, playback:studio.playbackOverride}
                if (studio.changeCurrent) {
                    args.currentWallpaper = studio.current.wallpaper
                    args.revision = studio.current.revision
                    args.kinds = ["wallpaper"]
                } else if (studio.selected.native) {
                    args.native = studio.selected.wallpaper
                    args.revision = studio.selected.revision
                } else args.id = studio.selected.id
                studio.run(args)
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumHeight: StudioStyle.controlHeight
        Layout.maximumHeight: StudioStyle.controlHeight
        Label {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            Layout.minimumWidth: 0
            Layout.preferredWidth: 0
            maximumLineCount: 1
            id: workshopStatus
            ContentFade { surface: workshopStatus; trigger: workshopStatus.text }
            ToolTip.visible: truncated && noticeHover.hovered
            ToolTip.text: text
            HoverHandler { id: noticeHover }
            elide: Text.ElideRight
            color: StudioStyle.dim
            text: studio.recoloring ? (studio.preview.intro ? "Recoloring wallpaper and startup intro…" : "Recoloring wallpaper…") : studio.busy ? "Working…" : studio.notice || studio.inventory.warning || ""
        }
        Chip { visible: !!studio.prompt; text: "Copy brief"; onClicked: backend.copyBrief(studio.prompt) }
    }
}
