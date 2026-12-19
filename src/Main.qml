import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import "Catalog.js" as Cat
import "BarLayout.js" as Bar
import "Palette.js" as Palette
import "Variations.js" as Variations

ApplicationWindow {
    id: win
    width: 1060
    height: 748
    minimumWidth: 850
    minimumHeight: 580
    readonly property bool compactLayout: height < 650
    readonly property int sidebarWidth: width < 960 ? 168 : 194
    readonly property real contentGutter: Math.max(0, (width - sidebarWidth - 1260) / 2)
    readonly property int specimenHeight: page === Cat.effectsPage ? (compactLayout ? 192 : 256)
        : compactLayout ? (page === Cat.widgetsPage ? 195 : 155) : 209
    visible: true
    title: "Rice Studio"
    color: theme.background
    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground
    property int page: 0
    readonly property bool supportsVariations: page >= 0 && page <= 4
    property string effectGroup: "Blur"
    readonly property string effectPrefix: effectGroup.toLowerCase() + "."
    function setEffect(key, value) {
        const patch = {[key]:value};
        if (key === "glow.color")
            patch["glow.source"] = "Custom";
        if (!key.endsWith(".mode"))
            patch[key.split(".")[0] + ".mode"] = "On";
        edit(patch);
    }
    property int slot: 0
    function navigate(offset) {
        const index = Cat.pageOrder.indexOf(page);
        page = Cat.pageOrder[(index + Cat.pageOrder.length + offset) % Cat.pageOrder.length];
    }
    property bool gallery: false
    readonly property var selectedScheme: Cat.schemes.find(r => Cat.matches(cfg, Palette.inputs(r)))
    readonly property string suffix: page === 0 ? "" : String(page)
    function derive(changes) {
        return Object.assign({}, changes, Palette.display(Object.assign({},cfg,changes),activeInfo));
    }
    function themeTitle(slug) {
        return slug.split("-").map(word=>word.charAt(0).toUpperCase()+word.slice(1)).join(" ");
    }
    function chooseScheme(row) {
        edit(derive(Variations.unpinned(cfg, Palette.inputs(row))));
        gallery = false;
    }
    function openGallery() {
        if (!supportsVariations)
            return;
        presetFilter = 0;
        gallery = !gallery;
    }
    property int presetFilter: 0
    onPresetFilterChanged: previewTile = null

    function restore(base, data) {
        const merged = Object.assign({}, base, Cat.supported(data));
        const legacy = Object.keys(data).length > 0 && !("baseSurface" in data);
        return Object.assign(merged, Palette.migrate(legacy ? data : merged), Variations.read(Object.assign({}, base, data), Cat.fields));
    }
    readonly property var geometryKeys: ["inner", "outer", "border", "corners", "roundingPower"]
    readonly property var appliedGeometry: overrides(applied)
    property var inheritedGeometry: ({})
    property string geometryStatus: ""
    function overrides(values) {
        return geometryKeys.filter(k => values["_custom_" + k]);
    }
    function fieldChanged(key) {
        return cfg[key] !== saved[key] || cfg["_custom_" + key] !== saved["_custom_" + key];
    }
    function useSystem(key) {
        edit({[key]:inheritedGeometry[key] ?? saved[key], ["_custom_" + key]:false});
    }
    readonly property bool pendingSystemValue: appliedGeometry.some(key => !cfg["_custom_" + key])
    function desktopProfile(values) {
        const result = Palette.shape(values);
        result._ownedGeometry = overrides(values);
        for (const key of geometryKeys)
            delete result["_custom_" + key];
        return result;
    }
    function observeGeometry(values) {
        if (!ready || conflictPaths || backend.recoveryError())
            return;
        const baseline = {}, draft = {}, mismatches = [], missing = [];
        for (const key of geometryKeys) {
            if (!(key in values)) {
                missing.push(key);
                continue;
            }
            if (appliedGeometry.includes(key)) {
                if (applied[key] !== values[key])
                    mismatches.push(key + " " + applied[key] + " → " + values[key]);
                continue;
            }
            baseline[key] = values[key];
            if (!cfg["_custom_" + key])
                draft[key] = values[key];
        }
        geometryStatus = mismatches.length ? qsTr("Desktop differs from requested settings · %1").arg(mismatches.join(", "))
            : missing.length ? qsTr("Could not verify desktop settings · %1").arg(missing.join(", ")) : "";
        inheritedGeometry = Object.assign({}, inheritedGeometry, baseline);
        const update = snapshot => {
            const next = Object.assign({}, snapshot);
            for (const key in baseline)
                if (!snapshot["_custom_" + key])
                    next[key] = baseline[key];
            return next;
        };
        const previousNotice = notice;
        history = history.map(update);
        future = future.map(update);
        applied = Object.assign({}, applied, baseline);
        const inheritedSaved = {};
        for (const key in baseline)
            if (!saved["_custom_" + key])
                inheritedSaved[key] = baseline[key];
        saved = Object.assign({}, saved, inheritedSaved);
        cfg = Object.assign({}, cfg, draft);
        notice = previousNotice;
    }
    function initialSaved() {
        const stored = backend.read("saved");
        const settings = restore(Cat.defaults(), stored);
        const owned = backend.geometryOwnership();
        for (const key of geometryKeys)
            settings["_custom_" + key] = owned.includes(key);
        const current = backend.currentBar();
        // Read actual shell settings on launch. Hidden widgets belong to
        // Rice Studio and are carried in the profile instead of shell.json.
        const desktopLayout = JSON.parse(current["bar.layout"]);
        const remembered = JSON.parse(stored["bar.layout"] ?? "{}");
        if (remembered.hidden?.length) {
            desktopLayout.hidden = remembered.hidden;
            if (remembered.hiddenOrigins)
                desktopLayout.hiddenOrigins = remembered.hiddenOrigins;
        }
        current["bar.layout"] = JSON.stringify(desktopLayout);
        return Object.assign(settings, current);
    }
    property var saved: initialSaved()
    property var cfg: restore(saved, backend.read("live"))
    property string widgetZone: "left"
    property int widgetIndex: -1
    readonly property var widgetLayout: JSON.parse(cfg["bar.layout"])
    readonly property var selectedWidget: Bar.entries(widgetLayout, widgetZone)[widgetIndex]
    readonly property string selectedWidgetId: typeof selectedWidget === "string" ? selectedWidget : selectedWidget?.id ?? ""
    readonly property var widgetSettings: selectedWidget && typeof selectedWidget === "object"
        ? Object.keys(selectedWidget).filter(key => key !== "id" && (selectedWidgetId !== "omarchy.clock" || key !== "format"))
        : []
    function selectZone(zone) {
        widgetZone = zone;
        widgetIndex = Bar.entries(widgetLayout, zone).length ? 0 : -1;
    }
    function toggleWidgetVisibility() {
        if (!selectedWidget || saving)
            return;
        if (widgetZone === "hidden") {
            const restored = Bar.restore(widgetLayout, widgetIndex);
            edit({"bar.layout": JSON.stringify(restored.layout)});
            widgetZone = restored.zone;
            widgetIndex = restored.index;
        } else {
            const next = Bar.hide(widgetLayout, widgetZone, widgetIndex);
            edit({"bar.layout": JSON.stringify(next)});
            widgetIndex = Math.min(widgetIndex, Bar.entries(next, widgetZone).length - 1);
        }
    }
    readonly property bool canReorder: page === Cat.widgetsPage && widgetZone !== "hidden" && !saving && !comparing
    function reorderWidget(source, target) {
        if (!canReorder || source === target)
            return;
        widgetIndex = source;
        moveWidget(widgetZone, target);
    }
    function moveWidget(zone, destination) {
        if (!selectedWidget || saving)
            return;
        const next = Bar.move(widgetLayout, widgetZone, widgetIndex, zone, destination);
        edit({"bar.layout": JSON.stringify(next)});
        widgetZone = zone;
        widgetIndex = Math.min(destination, Bar.entries(next, zone).length - 1);
        Qt.callLater(barWidgets.revealSelection);
    }
    function setPreferences(next) {
        const problem = backend.write("preferences", next);
        if (problem) {
            error = problem;
            return false;
        }
        preferences = next;
        return true;
    }
    function setClockFormat(format) {
        if (selectedWidgetId !== "omarchy.clock" || saving)
            return;
        const copy = JSON.parse(JSON.stringify(widgetLayout));
        const entry = typeof selectedWidget === "string" ? {id:selectedWidget} : selectedWidget;
        copy[widgetZone][widgetIndex] = Object.assign({}, entry, {format:format});
        edit({"bar.layout": JSON.stringify(copy)});
    }
    property bool exploring: false
    property int firstSeed: 1
    property int sampleReplay: 0
    property var dragOrigin: null
    readonly property var pins: cfg._pins ? cfg._pins.split(",") : []
    readonly property var variationPreferences: Variations.settings(page, cfg, preferences.variations?.[page])
    readonly property var variationResult: exploring && supportsVariations
        ? Variations.options(cfg, firstSeed, page, variationPreferences) : ({items:[]})
    readonly property var candidates: variationResult.items
    function clearCandidate() {
        previewTile = null;
        candidateIndex = -1;
        keyboardCompare = false;
    }
    function setVariationPreferences(change) {
        const next = Object.assign({}, variationPreferences, change);
        const components = Object.assign({}, preferences.variations, {[page]:next});
        if (setPreferences(Object.assign({}, preferences, {variations:components})))
            clearCandidate();
    }
    function toggleAspect(label) {
        const aspects = variationPreferences.aspects;
        setVariationPreferences({aspects: aspects.includes(label)
            ? aspects.filter(aspect => aspect !== label) : aspects.concat([label])});
    }
    property int candidateIndex: -1
    property bool keyboardCompare: false
    readonly property bool comparing: compare.pressed || keyboardCompare
    onComparingChanged: if (ready && page === 3) Qt.callLater(windowSpecimen.replay)
    readonly property var stagedCandidate: exploring && candidateIndex >= 0 ? candidates[candidateIndex]?.values : null
    // A fleeting preview is separate from the variation selected for Keep.
    property Item previewTile: null
    readonly property var shown: comparing ? (stagedCandidate ? cfg : saved)
        : previewTile ? previewTile.sample : stagedCandidate
        ? Object.assign({}, cfg, page === 4 ? derive(stagedCandidate) : stagedCandidate) : cfg
    readonly property var changedFields: {
        Cat.setup();
        return Cat.fields.filter(f =>
            (f.page === 4 || f.options !== "color") && fieldChanged(f.key));
    }
    property var preferences: backend.read("preferences")
    function setPins(next) {
        if (saving)
            return;
        const value = [...new Set(next.filter(Boolean))].sort().join(",");
        if (!setPreferences(Object.assign({}, preferences, {_pins:value})))
            return;
        cfg = Object.assign({},cfg,{_pins:value});
    }
    function togglePin(key) {
        setPins(pins.includes(key) ? pins.filter(k => k !== key) : pins.concat([key]));
    }
    readonly property var tabChanges: changedFields.filter(field => field.page === page)
    readonly property bool reloadFailed: backend.desktopStatus.Hyprland === "Written · reload failed"
    readonly property bool reloading: backend.desktopStatus.Hyprland === "Reloading"
    function restoreChanges(fields) {
        if (saving || !fields.length || !checkPreview())
            return;
        endDrag(false);
        clearCandidate();
        const patch = {};
        for (const field of fields) {
            patch[field.key] = saved[field.key];
            if (geometryKeys.includes(field.key))
                patch["_custom_" + field.key] = saved["_custom_" + field.key];
        }
        if (fields.some(field => field.page === 4)) {
            for (const key of Palette.outputKeys)
                patch[key] = saved[key];
        }
        edit(patch);
        if (page === Cat.widgetsPage && !selectedWidget)
            selectZone(widgetZone);
    }
    function resetField(field) {
        const values = {[field.key]:saved[field.key]};
        if (geometryKeys.includes(field.key))
            values["_custom_" + field.key] = saved["_custom_" + field.key];
        edit(field.page === 4 ? derive(values) : values);
    }
    function explore() {
        if (!supportsVariations)
            return;
        clearCandidate();
        firstSeed = (cfg["_variant" + suffix] + 1) % 4096;
        exploring = true;
        gallery = true;
        Qt.callLater(focusGrid);
    }
    function styleValues(i) {
        const values = Cat.style(page, i);
        if (page === 2) {
            for (const key of geometryKeys)
                if (i === 0 || (i === 1 && key === "border"))
                    values[key] = inheritedGeometry[key] ?? saved[key];
        }
        if (page === 1 && ["left","right"].includes(cfg["bar.position"])) {
            values["bar.size-vertical"] = values["bar.size-horizontal"];
            delete values["bar.size-horizontal"];
        }
        return Variations.unpinned(cfg, values);
    }
    function chooseTile(index) {
        previewTile = null;
        keyboardCompare = false;
        candidateIndex = index;
        if (page === 3)
            replay();
    }
    function keepCandidate() {
        if (!stagedCandidate || saving)
            return;
        edit(page === 4 ? derive(stagedCandidate) : stagedCandidate);
        gallery = false;
    }
    onGalleryChanged: {
        previewTile = null;
        if (gallery) {
            Qt.callLater(() => {
                if (gallery && !exploring) styleTiles.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason);
            });
            return;
        }
        exploring = false;
        clearCandidate();
    }
    function endDrag(cancel) {
        if (!dragOrigin)
            return;
        const origin = dragOrigin;
        dragOrigin = null;
        if (cancel) {
            cfg = origin;
            return;
        }
        if (!Cat.matches(cfg, origin)) {
            history = history.slice(-79).concat([origin]);
            future = [];
        }
    }
    property var looks: backend.read("looks")
    property var componentStore: backend.read("components")
    function lookPage(look) {
        const fields = Cat.fields.filter(field => field.key in look && field.options !== "layout");
        return fields.length && fields.every(field => field.page === fields[0].page) ? fields[0].page : -1;
    }
    readonly property var savedComponents: {
        const legacy = Object.keys(looks).filter(name => lookPage(looks[name]) === page)
            .map(name => ({name:name, values:looks[name], legacy:true}));
        return (componentStore[page] ?? []).concat(legacy);
    }
    readonly property var builtIns: styles.map((name, index) => ({name, builtIn:index}))
    readonly property var recentComponents: savedComponents.slice(0, 4)
    DeleteDialog { id: deletePreset }
    function confirmPresetDelete(name, fromLooks) {
        const target = page
        deletePreset.confirm(name, "Your current settings will stay as they are.", () => {
            if (fromLooks) {
                const next = Object.assign({}, looks)
                delete next[name]
                error = backend.write("looks", next)
                if (!error) looks = next
            } else {
                const remaining = componentStore[target].filter(entry => entry.name !== name)
                const next = Object.assign({}, componentStore, {[target]:remaining})
                error = backend.write("components", next)
                if (!error) componentStore = next
            }
        })
    }
    function saveComponent() {
        const name = componentName.text.trim();
        if (!name || savedComponents.some(entry => entry.name === name))
            return;
        const values = {};
        for (const field of group)
            values[field.key] = shown[field.key];
        const entries = [{name:name, values:values}].concat(componentStore[page] ?? []);
        const next = Object.assign({}, componentStore, {[page]:entries});
        error = backend.write("components", next);
        if (!error) {
            componentStore = next;
            savePreset.close();
        }
    }
    function componentValues(entry) {
        if (entry.builtIn !== undefined) return styleValues(entry.builtIn);
        const patch = {};
        for (const field of group)
            if (field.key in entry.values)
                patch[field.key] = entry.values[field.key];
        const values = Variations.unpinned(cfg, patch);
        return page === 4 ? derive(values) : values;
    }
    function loadComponent(entry) {
        edit(componentValues(entry));
        gallery = false;
    }
    function replayPreview() {
        if (page === 3 && previewTile) windowSpecimen.replay();
    }
    // Bridge the space between tiles without delaying entry or keyboard previews.
    Timer {
        id: hoverReturn
        interval: 140
        onTriggered: win.previewTile = null
    }
    onPreviewTileChanged: {
        hoverReturn.stop();
        if (!ready) return;
        if (previewTile) keyboardCompare = false;
        if (page === 3) {
            if (previewTile) Qt.callLater(replayPreview);
            else windowSpecimen.reset();
        } else if (page === 0 && previewTile) {
            replay();
        }
    }
    component PreviewGrid: GridView {
        focus: true
        function preview(index) {
            currentIndex = index;
            forceActiveFocus(Qt.MouseFocusReason);
            if (currentItem) win.previewTile = currentItem;
        }
        onCurrentItemChanged: if (activeFocus && currentItem && visible) win.previewTile = currentItem
        onVisibleChanged: if (!visible && win.previewTile === currentItem) win.previewTile = null
        Keys.onReturnPressed: if (currentItem) currentItem.click()
        Keys.onEnterPressed: if (currentItem) currentItem.click()
    }
    component PreviewChip: Chip {
        id: tile
        required property int index
        required property var sample
        required property Repeater tiles
        property int columns: 1
        hoverEnabled: true
        function move(delta) {
            const origin = win.previewTile?.tiles === tiles ? win.previewTile.index : index;
            const next = tiles.itemAt(Math.max(0, Math.min(tiles.count - 1, origin + delta)));
            if (!next) return;
            hoverReturn.stop();
            next.forceActiveFocus(Qt.TabFocusReason);
            if (win.exploring) win.chooseTile(next.index);
            else win.previewTile = next;
        }
        onHoveredChanged: {
            if (hovered && visible) {
                hoverReturn.stop();
                if (win.gallery || !(win.activeFocusItem instanceof TextInput))
                    forceActiveFocus(Qt.MouseFocusReason);
                win.previewTile = tile;
            } else if (win.previewTile === tile && visible) {
                hoverReturn.restart();
            }
        }
        onActiveFocusChanged: if (!activeFocus && !hovered && !hoverReturn.running && win.previewTile === tile) win.previewTile = null
        onVisibleChanged: if (!visible && win.previewTile === tile) win.previewTile = null
        Keys.onLeftPressed: move(-1)
        Keys.onRightPressed: move(1)
        Keys.onUpPressed: move(-columns)
        Keys.onDownPressed: move(columns)
        Keys.onReturnPressed: click()
        Keys.onEnterPressed: click()
    }
    function focusGrid() {
        if (exploring && !variationSettings.visible && !savePreset.visible)
            variationTiles.itemAt(Math.max(0, candidateIndex))?.forceActiveFocus(Qt.TabFocusReason);
    }
    property var history: []
    property var future: []
    property string error: ""
    property bool live: false
    property var applied: ({})
    readonly property var group: {
        Cat.setup();
        return Cat.fields.filter(f => f.page === win.page && (f.page === 4 || f.options !== "color"));
    }
    readonly property bool dirty: changedFields.length > 0
    readonly property var styles: [["Transit", "Outline", "Roman", "Orbit"], ["Standard", "Slim", "Tall", "Compact"], ["Balanced", "Flush", "Soft", "Bare"], ["Glide", "Fast", "Lift", "Cut"], [], [], [], []][page]
    function geometry(values) {
        const result = Palette.shape(values);
        delete result._pins;
        return result;
    }
    property bool geometryPending: false
    function extendedGlass(values) {
        return values["bar.effect"] === "glassy" && values["bar.background-alpha"] > 35;
    }

    property string conflictPaths: ""
    function checkPreview() {
        if (conflictPaths) {
            conflictDialog.open();
            return false;
        }
        conflictPaths = backend.previewConflicts().join("\n");
        if (!conflictPaths)
            return true;
        pending.stop();
        tint.stop();
        quitAfterSave = false;
        conflictDialog.open();
        return false;
    }
    function reviewPreview() {
        conflictPaths = "";
        if (checkPreview()) {
            error = "";
            if (live) {
                apply();
                refreshPalette();
            }
        }
    }
    StudioDialog {
        id: conflictDialog
        objectName: "preview-conflict"
        width: Math.min(540, win.width - 60)
        title: qsTr("Desktop files changed externally")
        standardButtons: backend.recoveryError() ? Dialog.Cancel : Dialog.Cancel | Dialog.RestoreDefaults
        onAboutToShow: {
            if (!backend.recoveryError())
                standardButton(Dialog.RestoreDefaults).text = qsTr("Back up and restore all");
        }
        contentItem: Label {
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: backend.recoveryError() || (win.error ? win.error + "\n\n" : "") + win.conflictPaths + "\n\n" + qsTr("Cancel keeps your draft and pauses desktop updates. Restore backs up changed files, restores the pre-preview files and discards edits across all tabs.")
        }
        onReset: {
            close();
            win.error = backend.restorePreview();
            if (win.error) {
                win.conflictPaths = "";
                win.checkPreview();
                return;
            }
            win.conflictPaths = "";
            win.edit(Object.assign({}, win.saved, {_pins:win.cfg._pins}));
            pending.stop();
            tint.stop();
            win.applied = Object.assign({}, win.cfg);
            win.refreshPalette();
        }
    }
    function apply(force = false) {
        if (saving) {
            geometryPending = true;
            return;
        }
        if (!checkPreview())
            return;
        geometryPending = false;
        let shell = {}, windows = geometryKeys.some(k =>
            cfg["_custom_" + k] !== applied["_custom_" + k]);
        for (let f of Cat.fields)
            if (f.options !== "color" && (force || applied[f.key] !== cfg[f.key])) {
                if (f.page === 2 || f.page === 3 || f.page === Cat.effectsPage)
                    windows = true;
                if (f.page === 1 || f.page === Cat.widgetsPage)
                    shell[f.key] = cfg[f.key];
            }
        // Above the shell's 35% glass cap, use a translucent bar with
        // a dedicated blur rule. Only crossing the cap changes the rule.
        if (extendedGlass(cfg) !== extendedGlass(applied))
            windows = true;
        if ("bar.effect" in shell || "bar.background-alpha" in shell) {
            shell["bar.effect"] = cfg["bar.effect"];
            shell["bar.background-alpha"] = Math.min(cfg["bar.effect"] === "glassy" ? 60 : 100,
                                                      cfg["bar.background-alpha"]);
        }
        if ("bar.layout" in shell)
            shell["bar.expected-layout"] = applied["bar.layout"];
        const snapshot = desktopProfile(cfg);
        error = backend.preview(snapshot, shell, windows ? Object.assign({}, cfg, {_ownedGeometry:snapshot._ownedGeometry}) : {});
        if (!error) {
            applied = Object.assign({}, cfg);
            if (!dirty)
                backend.finishPreview();
        } else
            checkPreview();
    }

    function edit(values) {
        previewTile = null;
        keyboardCompare = false;
        if (saving)
            return;
        let next = Object.assign({}, cfg, values);
        for (const key of geometryKeys) {
            const flag = "_custom_" + key;
            if (key in values && !(flag in values) && values[key] !== cfg[key])
                next[flag] = saved[flag] || values[key] !== saved[key];
        }
        if (("bar.effect" in values || "bar.background-alpha" in values)
                && next["bar.effect"] === "glassy" && next["bar.background-alpha"] > 60
                && !pins.includes("bar.background-alpha"))
            next["bar.background-alpha"] = 60;
        if (!Object.keys(values).some(k => next[k] !== cfg[k]))
            return;
        if (!dragOrigin) {
            history = history.slice(-79).concat([cfg]);
            future = [];
        }
        cfg = next;
    }
    function undo(redo) {
        if (saving)
            return;
        endDrag(false);
        let src = redo ? future : history;
        if (!src.length)
            return;
        if (redo) {
            history = history.concat([cfg]);
            future = src.slice(0, -1);
        } else {
            future = future.concat([cfg]);
            history = src.slice(0, -1);
        }
        clearCandidate();
        cfg = Object.assign({}, src[src.length - 1], {_pins:cfg._pins});
        if (page === Cat.widgetsPage)
            widgetIndex = Math.min(widgetIndex, Bar.entries(widgetLayout, widgetZone).length - 1);
    }
    readonly property bool paletteChanged: !Cat.matches(cfg, Palette.basic(saved))
    property var activeInfo: ({})
    property string activeSlug: activeInfo?.slug ?? ""
    property string action: ""
    property var saving: null
    property bool quitAfterSave: false
    property string notice: ""
    property string details: ""
    property string failedAction: ""
    property string failedSlug: ""
    function retryTheme() {
        if (failedAction)
            request(failedAction, failedSlug);
    }
    property bool previewed: false
    property var desktopPalette: null
    property bool refreshPending: false
    property bool pickerRestorePending: false
    function restorePickerPreview() {
        if (desktopPalette === picker.previousPreview &&
                (desktopPalette || !backend.recoveryNeeded()))
            return;
        if (picker.previousPreview)
            request("preview", activeSlug, picker.previousPreview);
        else if (previewed || backend.recoveryNeeded())
            request("revert");
    }
    property bool savePending: false
    property string lastPalette: ""
    function rememberDraft() {
        if (!activeSlug)
            return;
        const drafts = backend.read("drafts");
        if (paletteChanged)
            drafts[activeSlug] = Palette.basic(cfg);
        else
            delete drafts[activeSlug];
        const problem = backend.write("drafts", drafts);
        if (problem)
            error = problem;
    }
    function importTheme(info, keepDraft, interruptedDraft = null) {
        if (!info.slug)
            return;
        ready = false;
        dragOrigin = null;
        picker.editing = false;
        if (picker.visible)
            picker.close();
        pending.stop();
        tint.stop();
        refreshPending = false;
        savePending = false;
        activeInfo = info;
        const colors = Palette.imported(info);
        saved = Object.assign({}, saved, colors);
        cfg = Object.assign({}, cfg, colors);
        applied = Object.assign({}, applied, colors);
        if (keepDraft) {
            const draft = interruptedDraft ?? backend.read("drafts")[info.slug];
            if (draft) {
                cfg = Object.assign({}, cfg, derive(Palette.migrate(draft)));
                notice = "Unsaved palette restored in the editor. Edit or save to apply it.";
            }
        }
        lastPalette = JSON.stringify(Palette.basic(cfg));
        history = [];
        future = [];
        previewed = false;
        desktopPalette = null;
        ready = true;
        if (live && !Cat.matches(geometry(cfg), geometry(applied)))
            pending.restart();
    }
    function syncExternal() {
        if (!ready || saving)
            return;
        const info = backend.currentTheme();
        if (!info.slug || (info.slug === activeSlug && info.generation === activeInfo.generation
                && JSON.stringify(info.colors) === JSON.stringify(activeInfo.observed ?? activeInfo.colors)))
            return;
        rememberDraft();
        details = "";
        importTheme(info, true);
        if (backend.recoveryNeeded())
            request("recover");
    }
    function request(kind, target = activeSlug, snapshot = cfg) {
        if (saving)
            return;
        tint.stop();
        refreshPending = false;
        saving = snapshot;
        failedSlug = target;
        failedAction = "";
        action = kind;
        notice = "";
        error = backend.changeTheme(kind === "revertSave" ? "revert" : kind, target, Palette.compose(snapshot,activeInfo), Palette.basic(snapshot));
        if (error) {
            saving = null;
            action = "";
            quitAfterSave = false;
        }
    }
    function refreshPalette() {
        if (conflictPaths)
            return;
        if (saving) {
            refreshPending = true;
            return;
        }
        if (live && paletteChanged) {
            if (!desktopPalette || !Cat.matches(cfg, Palette.basic(desktopPalette)))
                request("preview");
        } else if (previewed || backend.recoveryNeeded()) {
            request("revert");
        }
    }
    function finishSave(snapshot) {
        if (!checkPreview())
            return;
        error = backend.write("saved", desktopProfile(snapshot));
        if (!error) {
            backend.finishPreview();
            saved = snapshot;
            rememberDraft();
        }
        if (quitAfterSave && !error && !dirty)
            Qt.quit();
        quitAfterSave = false;
    }
    function save(closeAfter = false) {
        if (saving) {
            if (action === "preview" || action === "revert")
                savePending = true;
            return;
        }
        if (!checkPreview())
            return;
        quitAfterSave = closeAfter;
        pending.stop();
        tint.stop();
        apply();
        if (error || conflictPaths)
            return;
        if (paletteChanged)
            request("save");
        else if (previewed)
            request("revertSave");
        else
            finishSave(cfg);
    }
    Timer {
        id: tint
        interval: 500
        onTriggered: win.refreshPalette()
    }
    Connections {
        target: theme
        function onChanged() { win.syncExternal(); }
        function onConfigReloaded() { backend.refreshGeometry(); }
    }
    Connections {
        target: backend
        function onGeometryRead(values) { win.observeGeometry(values); }
        function onWorkshopFinished(response) {
            if (!response.current || response.themeSlug !== win.activeSlug) return;
            const media = response.current;
            const image = media.still || (media.wallpaper && !/\.(mp4|mov|m4v|avi|mkv|webm)$/i.test(media.wallpaper)
                ? media.wallpaper + "#" + media.revision : "");
            if (String(win.activeInfo.image || "") !== image)
                win.activeInfo = Object.assign({}, win.activeInfo, {image:image});
        }
        function onThemeFinished(message, status) {
            const snapshot = win.saving, kind = win.action;
            win.action = "";
            win.saving = null;
            win.error = message;
            win.failedAction = message ? kind : "";
            win.details = status;
            if (win.closeAfterCancel) {
                win.closeAfterCancel = false;
                Qt.callLater(() => win.close());
                return;
            }
            if (win.geometryPending && win.live)
                pending.restart();
            const info = backend.currentTheme();
            if (message) {
                win.quitAfterSave = false;
                win.savePending = false;
                if (info.slug && info.slug !== win.activeSlug)
                    win.syncExternal();
            } else if (kind === "switch" || kind === "reset" || kind === "recover") {
                if (kind === "reset") {
                    const drafts = backend.read("drafts");
                    delete drafts[win.activeSlug];
                    backend.write("drafts",drafts);
                }
                const draft = kind === "recover" && info.slug === win.activeSlug
                    ? win.activeInfo.interruptedDraft : null;
                win.importTheme(info, kind !== "reset", draft);
            } else if (info.slug && info.slug !== win.activeSlug) {
                win.syncExternal();
            } else {
                win.previewed = kind === "preview";
                win.desktopPalette = win.previewed ? snapshot : null;
                if (kind === "save") {
                    win.activeInfo = info;
                    win.finishSave(snapshot);
                    win.notice = win.error || win.conflictPaths
                        ? qsTr("Theme saved. Other changes still need review.") : "Theme saved.";
                } else {
                    // Ignore our own watcher event without replacing the saved palette.
                    win.activeInfo = Object.assign({},win.activeInfo,{generation:info.generation,observed:info.colors});
                    if (kind === "revertSave")
                        win.finishSave(snapshot);
                    else if (win.quitAfterSave) {
                        win.quitAfterSave = false;
                        Qt.quit();
                    }
                }
            }
            if (win.pickerRestorePending) {
                win.pickerRestorePending = false;
                win.restorePickerPreview();
            } else if (win.savePending && !message) {
                win.savePending = false;
                win.save();
            } else if (win.refreshPending && !tint.running && !message)
                win.refreshPalette();
        }
    }
    function replay() {
        slot = (slot + 1) % 5;
        if (page === 3)
            windowSpecimen.replay();
    }
    onCfgChanged: {
        notice = "";
        if (ready) {
            const nextPalette = JSON.stringify(Palette.basic(cfg));
            if (nextPalette !== lastPalette) {
                lastPalette = nextPalette;
                tint.stop();
                refreshPending = false;
                if (live && !conflictPaths && !picker.restoring) {
                    tint.interval = picker.editing ? 1500 : 500;
                    tint.restart();
                }
            }
        }
        if (live && !conflictPaths && ready && !Cat.matches(geometry(cfg), geometry(applied)))
            pending.restart();
        if (ready && page === 3)
            windowSpecimen.replay();
    }
    property bool ready: false
    Component.onCompleted: {
        // The native bar can also be edited from Omarchy while Rice Studio is closed.
        for (const field of Cat.fields.filter(f => (f.page === 1 || f.page === Cat.widgetsPage) && f.options !== "color"))
            cfg[field.key] = saved[field.key];
        cfg = Object.assign({}, cfg, "_pins" in preferences
            ? {_pins:Variations.read(preferences,Cat.fields)._pins} : {});
        applied = Object.assign({}, cfg);
        ready = true;
        importTheme(backend.currentTheme(),true);
        backend.refreshGeometry();
        const draft = backend.recoveredDraft();
        if (Object.keys(draft).length) {
            applied = Object.assign({}, saved);
            const recovered = Cat.supported(draft);
            for (const key of geometryKeys)
                recovered["_custom_" + key] = draft._ownedGeometry?.includes(key) ??
                    (saved["_custom_" + key] || (key in recovered && recovered[key] !== saved[key]));
            cfg = Object.assign({}, cfg, recovered);
            notice = qsTr("Interrupted preview recovered in the editor. Desktop preview is off.");
        }
        if (backend.recoveryError())
            error = backend.recoveryError();
        if (Object.keys(draft).length || error)
            Qt.callLater(() => win.checkPreview());
        if (backend.recoveryNeeded())
            request("recover");
    }
    onPageChanged: {
        previewTile = null;
        keyboardCompare = false;
        gallery = false;
        controls.positionViewAtBeginning();
        variationSettings.close();
        savePreset.close();
        windowSpecimen.reset();
        if (page === Cat.widgetsPage && !selectedWidget)
            selectZone(widgetZone);
        if (page === 3)
            windowSpecimen.replay();
    }
    Timer {
        id: pending
        interval: 105
        onTriggered: win.apply()
    }
    property bool closeAfterCancel: false
    onClosing: event => {
        if (workshop.applying) {
            event.accepted = false;
        } else if (saving) {
            event.accepted = false;
            closeAfterCancel = true;
            backend.cancelTheme();
        } else if (!dirty && previewed) {
            event.accepted = false;
            quitAfterSave = true;
            request("revert");
        } else if (dirty) {
            event.accepted = false;
            ask.open();
        }
    }
    StudioDialog {
        id: ask
        objectName: "close-all-dialog"
        title: qsTr("Apply changes across all tabs before closing?")
        onAboutToShow: {
            standardButton(Dialog.Save).text = qsTr("Apply all");
            standardButton(Dialog.Discard).text = qsTr("Discard all");
        }
        standardButtons: Dialog.Save | Dialog.Discard | Dialog.Cancel
        onAccepted: {
            win.save(true);
        }
        onDiscarded: {
            if (!win.checkPreview())
                return;
            win.cfg = Object.assign({},win.saved,{_pins:win.cfg._pins});
            pending.stop();
            win.apply();
            tint.stop();
            win.rememberDraft();
            if (win.conflictPaths)
                return;
            if (!win.error && (win.previewed || backend.recoveryNeeded())) {
                win.quitAfterSave = true;
                win.request("revert");
            } else if (!win.error)
                Qt.quit();
        }
    }
    Shortcut {
        sequence: "C"
        enabled: win.page !== Cat.workshopPage && !picker.visible && !profile.visible && !schemes.visible && !variationSettings.visible
                 && !(win.activeFocusItem instanceof TextField)
        onActivated: win.keyboardCompare = !win.keyboardCompare
    }
    Shortcut {
        sequence: "Ctrl+S"
        enabled: win.page !== Cat.workshopPage && !picker.visible && !savePreset.visible && !profile.visible
        onActivated: win.reloadFailed && !win.dirty ? backend.retryReload() : win.save()
    }
    Shortcut {
        sequence: "Ctrl+Z"
        enabled: win.page !== Cat.workshopPage && !picker.visible
        onActivated: win.undo(false)
    }
    Shortcut {
        sequence: "Ctrl+Shift+Z"
        enabled: win.page !== Cat.workshopPage && !picker.visible
        onActivated: win.undo(true)
    }
    Shortcut {
        sequence: "Ctrl+Q"
        onActivated: win.close()
    }
    Shortcut {
        sequence: "Space"
        enabled: !savePreset.visible && !profile.visible && !variationSettings.visible && (win.page === 0 || win.page === 3)
        onActivated: win.replay()
    }
    Shortcut {
        sequence: "Ctrl+Down"
        onActivated: win.navigate(1)
    }
    Shortcut {
        sequence: "Ctrl+Up"
        onActivated: win.navigate(-1)
    }
    Shortcut {
        sequence: "Ctrl+L"
        onActivated: profile.open()
    }
    Shortcut {
        sequence: "Ctrl+J"
        enabled: !profile.visible && !variationSettings.visible && win.supportsVariations
        onActivated: win.explore()
    }
    Shortcut {
        sequence: "Escape"
        enabled: !picker.visible && !savePreset.visible && !variationSettings.visible && (!!win.dragOrigin || win.gallery)
        onActivated: {
            if (win.dragOrigin)
                win.endDrag(true);
            else
                win.gallery = false;
        }
    }
    Shortcut {
        sequence: "Ctrl+G"
        onActivated: win.page === Cat.workshopPage ? workshop.toggleGallery() : win.openGallery()
    }
    Shortcut {
        sequence: "Ctrl+P"
        onActivated: {
            win.page = 4;
            schemes.palettes = true;
            schemes.open();
        }
    }
    Shortcut {
        sequence: "F1"
        onActivated: help.open()
    }
    StudioDialog {
        id: variationSettings
        onClosed: Qt.callLater(win.focusGrid)
        objectName: "variation-settings-dialog"
        title: "Variation settings"
        width: 460
        standardButtons: Dialog.Close
        contentItem: ColumnLayout {
            spacing: 8
            Label { text: "How far to vary" }
            StudioComboBox {
                objectName: "variation-range"
                Layout.fillWidth: true
                model: Variations.ranges
                currentIndex: Variations.ranges.indexOf(win.variationPreferences.range)
                Accessible.name: "How far to vary"
                onActivated: win.setVariationPreferences({range:currentText})
            }
            SchemeSwitch {
                visible: win.page === 4
                objectName: "preserve-color"
                text: "Preserve color"
                checked: win.variationPreferences.preserve
                onClicked: win.setVariationPreferences({preserve:checked})
            }
            Label { text: "Aspects to vary"; font.bold: true }
            Repeater {
                model: variationSettings.visible ? Variations.groups(win.page, win.cfg) : []
                RowLayout {
                    required property var modelData
                    readonly property var protectedKeys: modelData.keys.filter(key => win.pins.includes(key))
                    Layout.fillWidth: true
                    spacing: 6
                    CheckBox {
                        objectName: "vary-" + modelData.label
                        Layout.preferredHeight: 33
                        Layout.fillWidth: true
                        text: modelData.label
                        checked: win.variationPreferences.aspects.includes(modelData.label)
                        onClicked: win.toggleAspect(modelData.label)
                    }
                    Label {
                        visible: protectedKeys.length > 0
                        Layout.maximumWidth: 235
                        wrapMode: Text.WordWrap
                        text: protectedKeys.length === modelData.keys.length ? "Protected"
                            : "Protected · " + protectedKeys.map(key => Cat.fields.find(field => field.key === key).name).join(", ")
                        color: StudioStyle.dim
                    }
                }
            }
        }
    }
    StudioDialog {
        id: help
        title: "Keyboard"
        standardButtons: Dialog.Ok
        Label {
            text: "Workshop    Ctrl + 1–5 tools, Ctrl + B brief, Esc collapse library\nCtrl + J    Component variations\nArrows    Preview presets and variations\nEnter    Choose the highlighted option\nC    Toggle compare\nCtrl + P    Color schemes\nCtrl + G    All presets\nCtrl + L    Saved looks\nSpace    Preview next state\nCtrl + ↑ / ↓    Change component\nCtrl + Z    Undo\nCtrl + Shift + Z    Redo\nCtrl + S    Apply all\nCtrl + Q    Close"
            lineHeight: 1.6
        }
    }
    StudioDialog {
        id: savePreset
        objectName: "save-preset-dialog"
        focus: true
        onClosed: Qt.callLater(win.focusGrid)
        title: qsTr("Save preset") + " · " + Cat.pages[win.page]
        width: 390
        onAboutToShow: componentName.clear()
        onOpened: componentName.forceActiveFocus()
        contentItem: ColumnLayout {
            TextField {
                id: componentName
                objectName: "component-name"
                Layout.fillWidth: true
                maximumLength: 40
                placeholderText: qsTr("Preset name")
                onAccepted: win.saveComponent()
            }
            Label {
                visible: win.savedComponents.some(entry => entry.name === componentName.text.trim())
                text: "Choose a different name"
            }
            RowLayout {
                Item { Layout.fillWidth: true }
                Chip { text: "Cancel"; onClicked: savePreset.close() }
                Chip {
                    text: qsTr("Save preset")
                    primary: true
                    enabled: !!componentName.text.trim() && !win.savedComponents.some(entry => entry.name === componentName.text.trim())
                    onClicked: win.saveComponent()
                }
            }
        }
    }
    StudioDialog {
        id: profile
        width: 360
        title: "Saved looks"
        standardButtons: Dialog.Close
        contentItem: Column {
            TextField {
                id: nameField
                width: parent.width
                placeholderText: "New look name"
                maximumLength: 40
            }
            Chip {
                text: "Save a copy"
                enabled: !win.saving && nameField.text.trim().length > 0 && !Object.keys(win.looks).includes(nameField.text.trim())
                onClicked: {
                    let data = {};
                    for (let f of Cat.fields)
                        if ((f.page === 4 || f.options !== "color") && f.options !== "layout")
                            data[f.key] = win.cfg[f.key];
                    Object.assign(data, Variations.read(win.cfg, Cat.fields));
                    let copy = Object.assign({}, win.looks, {
                        [nameField.text.trim()]: data
                    });
                    win.error = backend.write("looks", copy);
                    if (!win.error) {
                        win.looks = copy;
                        nameField.clear();
                    }
                }
            }
            CheckBox {
                id: replacePins
                text: "Replace my pins with this look’s pins"
                checked: false
            }
            ListView {
                width: parent.width
                height: Math.min(256, contentHeight)
                clip: true
                model: Object.keys(win.looks).filter(name => win.lookPage(win.looks[name]) === -1 && Object.keys(Cat.supported(win.looks[name])).length > 0)
                delegate: ItemDelegate {
                    required property string modelData
                    width: ListView.view.width
                    enabled: !win.saving
                    text: modelData
                    rightPadding: 46
                    DeleteButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        itemName: modelData
                        onClicked: win.confirmPresetDelete(modelData, true)
                    }
                    onClicked: {
                        const look = win.looks[modelData];
                        let values = replacePins.checked ? Cat.supported(look)
                                                         : Variations.unpinned(win.cfg, Cat.supported(look));
                        if ("_pins" in look) {
                            const meta = Variations.read(look, Cat.fields);
                            if (replacePins.checked)
                                win.setPins(meta._pins.split(","));
                            if (!("baseSurface" in look))
                                Object.assign(values, replacePins.checked ? Palette.migrate(look)
                                                                         : Variations.unpinned(win.cfg, Palette.migrate(look)));
                            delete meta._pins;
                            Object.assign(values, meta);
                        }
                        for (const key of Palette.outputKeys)
                            delete values[key];
                        // A look may come from another machine with different widgets.
                        delete values["bar.layout"];
                        win.edit(Palette.keys.some(k => k in values) ? win.derive(values) : values);
                        profile.close();
                    }
                }
            }
        }
    }
    Dialogs.ColorDialog {
        id: effectPicker
        property string fieldKey
        options: Dialogs.ColorDialog.DontUseNativeDialog
        onAccepted: win.setEffect(fieldKey, selectedColor.toString().slice(0, 7))
    }
    Dialogs.ColorDialog {
        id: picker
        objectName: "palette-color-dialog"
        property string keyName: ""
        property bool editing: false
        property bool restoring: false
        property var previousPreview: null
        options: Dialogs.ColorDialog.DontUseNativeDialog
        function updateColor() {
            if (!keyName || !win.dragOrigin)
                return;
            const color = "#" + selectedColor.toString().slice(-6);
            if (Palette.valid(color))
                win.edit(win.derive({[keyName]:color}));
        }
        onSelectedColorChanged: if (visible) updateColor()
        onAccepted: {
            updateColor();
            editing = false;
            win.endDrag(false);
        }
        onRejected: {
            restoring = true;
            editing = false;
            tint.stop();
            win.endDrag(true);
            restoring = false;
            if (win.saving && win.action === "preview") {
                win.pickerRestorePending = true;
            } else {
                win.restorePickerPreview();
            }
        }
    }
    StudioDialog {
        id: schemes
        width: Math.min(win.width - 50, 740)
        height: Math.min(win.height - 50, 600)
        title: "Browse colors"
        standardButtons: Dialog.Close
        onAboutToHide: win.previewTile = null
        onOpened: (palettes ? paletteList : themeList).forceActiveFocus(Qt.TabFocusReason)
        onPalettesChanged: if (visible) {
            win.previewTile = null;
            (palettes ? paletteList : themeList).forceActiveFocus(Qt.TabFocusReason);
        }
        property bool palettes: false
        property var installed: []
        onAboutToShow: {
            const list = backend.installedThemes();
            installed = list.filter(t => t.slug === win.activeSlug).concat(list.filter(t => t.slug !== win.activeSlug));
        }
        contentItem: ColumnLayout {
            RowLayout {
                Chip {
                    text: "Themes"
                    objectName: "themes-tab"
                    chosen: !schemes.palettes
                    onClicked: schemes.palettes = false
                }
                Chip {
                    text: "Palettes"
                    objectName: "palettes-tab"
                    chosen: schemes.palettes
                    onClicked: schemes.palettes = true
                }
                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    color: StudioStyle.dim
                    text: schemes.palettes ? "Keep the current wallpaper" : "Switch theme and wallpaper"
                }
            }
            PreviewGrid {
                id: themeList
                visible: !schemes.palettes
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                cellWidth: width / 3
                cellHeight: 145
                model: schemes.visible && !schemes.palettes ? schemes.installed : []
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    id: card
                    required property var modelData
                    required property int index
                    text: win.themeTitle(modelData.slug)
                    readonly property var sample: Object.assign({}, win.cfg, Palette.imported(modelData))
                    hoverEnabled: true
                    onHoveredChanged: if (hovered) themeList.preview(index)
                    readonly property bool current: modelData.slug === win.activeSlug
                    objectName: "theme-" + modelData.slug
                    width: GridView.view.cellWidth - 9
                    height: 136
                    enabled: !win.saving
                    padding: 8
                    background: Rectangle {
                        radius: 7
                        color: win.previewTile === card ? StudioStyle.selected : StudioStyle.panel
                        border.color: card.current ? theme.accent : StudioStyle.line
                    }
                    contentItem: Column {
                        spacing: 5
                        Rectangle {
                            color: card.modelData.colors.background ?? theme.background
                            width: parent.width
                            height: 78
                            clip: true
                            Image {
                                anchors.fill: parent
                                source: card.modelData.image ?? ""
                                asynchronous: true
                                sourceSize.width: 420
                                fillMode: Image.PreserveAspectCrop
                            }
                        }
                        Row {
                            Repeater {
                                model: Palette.keys.map(k => Palette.imported(card.modelData)[k])
                                Rectangle {
                                    required property string modelData
                                    width: (card.width - 16) / 6
                                    height: 12
                                    color: modelData
                                }
                            }
                        }
                        Label {
                            width: parent.width
                            elide: Text.ElideRight
                            text: (card.current ? "●  " : "") + win.themeTitle(card.modelData.slug) + (card.modelData.custom || card.modelData.wallpapersEdited ? "  ·  Edited" : "")
                            color: card.current ? theme.accent : theme.foreground
                            font.pixelSize: 13
                        }
                    }
                    onClicked: {
                        schemes.close();
                        if (!current) {
                            themeConfirmation.slug = modelData.slug;
                            themeConfirmation.open();
                        }
                    }
                }
            }
            PreviewGrid {
                visible: schemes.palettes
                Layout.fillWidth: true
                Layout.fillHeight: true
                id: paletteList
                clip: true
                cellWidth: width / 3
                cellHeight: 75
                model: Cat.schemes
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    id: swatch
                    required property var modelData
                    required property int index
                    objectName: "palette-" + index
                    text: modelData[0]
                    readonly property var sample: Object.assign({}, win.cfg, win.derive(Variations.unpinned(win.cfg, Palette.inputs(modelData))))
                    hoverEnabled: true
                    onHoveredChanged: if (hovered) paletteList.preview(index)
                    width: paletteList.cellWidth - 9
                    height: 68
                    onClicked: {
                        win.chooseScheme(modelData);
                        schemes.close();
                    }
                    background: Rectangle {
                        color: win.previewTile === swatch ? StudioStyle.selected : StudioStyle.panel
                        radius: 6
                        border.color: win.selectedScheme?.[0] === swatch.modelData[0] ? theme.accent : StudioStyle.line
                    }
                    contentItem: Column {
                        spacing: 9
                        Label {
                            text: swatch.modelData[0]
                            font.pixelSize: 13
                        }
                        Row {
                            Repeater {
                                model: swatch.modelData.slice(1)
                                Rectangle {
                                    required property string modelData
                                    width: (swatch.width - 32) / 6
                                    height: 23
                                    color: modelData
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    StudioDialog {
        id: themeConfirmation
        property string slug: ""
        width: 380
        title: "Switch to " + win.themeTitle(slug) + "?"
        standardButtons: Dialog.Apply | Dialog.Cancel
        contentItem: Label {
            text: "This switches the system theme and wallpaper."
            wrapMode: Text.WordWrap
        }
        onApplied: {
            close();
            win.rememberDraft();
            win.request("switch", slug);
        }
    }
    StudioDialog {
        id: changes
        width: Math.min(660, win.width - 60)
        height: Math.min(440, win.height - 60)
        title: qsTr("Unsaved changes")
        standardButtons: Dialog.Close
        contentItem: ListView {
            clip: true
            model: win.changedFields
            ScrollBar.vertical: ScrollBar {}
            delegate: ItemDelegate {
                required property var modelData
                width: ListView.view.width
                enabled: !win.saving
                text: Cat.pages[modelData.page] + " / " + modelData.name + "    "
                      + (modelData.options === "layout" ? "Edited · Reset" :
                          win.saved[modelData.key] + " → " + win.cfg[modelData.key] + "    ·    Reset")
                onClicked: win.resetField(modelData)
            }
        }
    }
    StudioDialog {
        id: pinTray
        width: 420
        height: Math.min(440, win.height - 60)
        title: "Pinned settings"
        standardButtons: Dialog.Close
        contentItem: ListView {
            clip: true
            model: Cat.fields.filter(f => win.pins.includes(f.key))
            ScrollBar.vertical: ScrollBar {}
            delegate: ItemDelegate {
                required property var modelData
                width: ListView.view.width
                enabled: !win.saving
                text: Cat.pages[modelData.page] + " / " + modelData.name + "    ·    Unpin"
                onClicked: win.togglePin(modelData.key)
            }
        }
    }
    StudioDialog {
        id: desktopReport
        width: Math.min(570, win.width - 60)
        title: qsTr("Desktop status")
        standardButtons: Dialog.Close
        contentItem: ColumnLayout {
            Repeater {
                model: Object.keys(backend.desktopStatus)
                Label {
                    required property string modelData
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: modelData + " · " + backend.desktopStatus[modelData]
                }
            }
            Label {
                visible: !!win.details || !!win.error || !!win.geometryStatus
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: win.error || win.geometryStatus || win.details
            }
            Chip {
                visible: !!win.failedAction || !!backend.desktopStatus.Desktop || win.reloadFailed
                text: win.failedAction ? qsTr("Retry theme refresh") : backend.desktopStatus.Desktop
                    ? qsTr("Retry desktop writes") : qsTr("Retry reload")
                enabled: !win.saving
                onClicked: {
                    if (win.failedAction)
                        win.retryTheme();
                    else if (backend.desktopStatus.Desktop)
                        win.apply(true);
                    else
                        backend.retryReload();
                }
            }
        }
    }
    StudioDialog {
        id: confirmReset
        width: Math.min(win.width - 40, 480)
        title: "Restore the original theme?"
        standardButtons: Dialog.Reset | Dialog.Cancel
        contentItem: Label { text: "This removes saved and unsaved color edits for " + win.activeSlug + "." }
        onReset: {
            close();
            win.request("reset");
        }
    }
    StudioDialog {
        id: compatibility
        width: Math.min(win.width - 40, 490)
        title: "Application colors"
        standardButtons: Dialog.Close
        contentItem: Label {
            wrapMode: Text.Wrap
            text: "Omarchy refreshes the shell, terminal profiles, GTK, Qt and supported editors. Some apps require a restart or use their own themes.\n\n" +
                  (win.activeInfo.bundledCode ? "VS Code follows this theme’s bundled extension.\n" : "VS Code can use the generated palette.\n") +
                  (win.error || win.details || "No refresh errors reported.")
        }
    }
    component Caption: Label {
        color: StudioStyle.dim
        font.pixelSize: 11
        font.letterSpacing: 1.5
        font.bold: true
    }
    component Thumbnail: Item {
        id: thumbnailRoot
        required property var values
        property bool playing: false
        onPlayingChanged: if (thumbLoader.item instanceof WindowSpecimen && thumbLoader.item.motion) {
            if (playing) thumbLoader.item.replay();
            else thumbLoader.item.reset();
        }
        clip: true
        Loader {
            id: thumbLoader
            anchors.fill: parent
            sourceComponent: [workspaceThumb, barThumb, windowThumb, windowThumb, paletteThumb][win.page] ?? null
        }
        Component {
            id: workspaceThumb
            Rectangle {
                radius: 3
                color: thumbnailRoot.values["bar.background"]
                Strip {
                    anchors.centerIn: parent
                    cfg: thumbnailRoot.values
                    ink: cfg["bar.background"]
                    ice: theme.accent
                    height: cfg["bar.size-horizontal"]
                    current: win.slot
                    motion: 0
                    enabled: false
                    scale: Math.min(win.gallery && !win.exploring ? 1.35 : 1, (parent.width - 8) / Math.max(width, 290), (parent.height - 4) / height)
                }
            }
        }
        Component {
            id: barThumb
            BarSpecimen {
                values: thumbnailRoot.values
                wallpaper: win.activeInfo.image ?? ""
                layout: JSON.parse(values["bar.layout"])
                accent: theme.accent
                outline: StudioStyle.line
                thumbnail: true
                interactive: false
            }
        }
        Component {
            id: windowThumb
            WindowSpecimen {
                id: sample
                values: thumbnailRoot.values
                accent: theme.accent
                outline: theme.colors.muted
                motion: win.page === 3
                thumbnail: true
                Connections {
                    target: win
                    function onSampleReplayChanged() { if (sample.motion) sample.replay(); }
                }
            }
        }
        Component {
            id: paletteThumb
            Item {
                PaletteSwatches {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: parent.height * 0.62
                    values: thumbnailRoot.values
                    outline: StudioStyle.line
                    interactive: false
                }
            }
        }
    }
    RowLayout {
        anchors.fill: parent
        spacing: 0
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true
        Rectangle {
            Layout.preferredWidth: win.sidebarWidth
            Layout.fillHeight: true
            color: StudioStyle.panel
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 15
                spacing: 5
                Label {
                    text: "◈  Rice Studio"
                    font.bold: true
                    font.pixelSize: win.width < 960 ? 17 : 20
                    color: theme.accent
                    Layout.leftMargin: 8
                    Layout.preferredHeight: 50
                    verticalAlignment: Text.AlignVCenter
                }
                Caption {
                    text: "COMPONENTS"
                    Layout.leftMargin: 10
                    Layout.preferredHeight: 28
                }
                ListView {
                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    clip: true
                    Layout.maximumHeight: Cat.pages.length * 39
                    Layout.minimumHeight: Cat.pages.length * 39
                    model: Cat.pageOrder
                    currentIndex: Cat.pageOrder.indexOf(win.page)
                    delegate: ItemDelegate {
                        id: navItem
                        required property int index
                        required property int modelData
                        width: ListView.view.width
                        height: 39
                        text: Cat.pages[modelData]
                        onClicked: win.page = modelData
                        background: Rectangle {
                            radius: Math.min(6, theme.radius)
                            Behavior on color { StudioTint {} }
                            color: win.page === navItem.modelData ? Qt.alpha(theme.accent, 0.15) : navItem.hovered ? StudioStyle.line : "transparent"
                        }
                        contentItem: Label {
                            leftPadding: 9
                            text: navItem.text
                            font.pixelSize: 13
                            font.bold: win.page === navItem.modelData
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
                Item {
                    Layout.fillHeight: true
                }
                Chip {
                    text: qsTr("Desktop status")
                    Layout.fillWidth: true
                    onClicked: desktopReport.open()
                }
                Chip {
                    text: "Saved looks"
                    Layout.fillWidth: true
                    onClicked: profile.open()
                }
                Chip {
                    text: "Shortcuts    F1"
                    Layout.fillWidth: true
                    onClicked: help.open()
                }
            }
        }
        Item { Layout.preferredWidth: win.contentGutter }
        Workshop {
            id: workshop
            ContentFade { surface: workshop; trigger: workshop.visible }
            lastTool: win.preferences.workshopTool || "wallpaper"
            onToolChosen: tool => win.setPreferences(Object.assign({}, win.preferences, {workshopTool:tool}))
            visible: win.page === Cat.workshopPage
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.margins: win.compactLayout ? 16 : 22
            draft: win.cfg
            paletteInfo: win.activeInfo
            locked: win.saving
        }
        ColumnLayout {
            id: editorPage
            ContentFade { surface: editorPage; trigger: win.page }
            visible: win.page !== Cat.workshopPage
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.margins: win.compactLayout ? 16 : 22
            spacing: win.compactLayout ? 8 : 12
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: Cat.pages[win.page]
                    elide: Text.ElideRight
                    font.pixelSize: 24
                    font.bold: true
                    Layout.fillWidth: true
                }
                Repeater {
                    model: [qsTr("Undo"), qsTr("Redo")]
                    Chip {
                        required property int index
                        required property string modelData
                        text: index ? "↷" : "↶"
                        Accessible.name: modelData
                        ToolTip.visible: hovered || visualFocus
                        ToolTip.text: modelData + (index ? " (Ctrl+Shift+Z)" : " (Ctrl+Z)")
                        horizontalPadding: 8
                        contentItem: Label {
                            text: parent.text
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 22
                        }
                        enabled: !win.saving && (index ? win.future : win.history).length > 0
                        onClicked: win.undo(index === 1)
                    }
                }
                Chip {
                    objectName: "change-summary"
                    // Reserve the widest localized state so Undo and Redo stay put.
                    FontMetrics {
                        id: summaryMetrics
                        font.pixelSize: StudioStyle.controlFontSize
                        font.bold: true
                    }
                    implicitWidth: leftPadding + rightPadding + Math.ceil(Math.max(
                        summaryMetrics.advanceWidth(qsTr("%n unsaved changes", "", 888)),
                        summaryMetrics.advanceWidth(qsTr("%n unsaved changes", "", 1)),
                        summaryMetrics.advanceWidth(qsTr("Reload failed")),
                        summaryMetrics.advanceWidth(qsTr("Saved"))))
                    text: win.dirty ? qsTr("%n unsaved changes", "", win.changedFields.length)
                        : win.reloadFailed ? qsTr("Reload failed") : qsTr("Saved")
                    chosen: win.dirty
                    onClicked: win.dirty ? changes.open() : desktopReport.open()
                }
                Chip {
                    objectName: "discard-all"
                    text: qsTr("Discard all")
                    enabled: win.dirty && !win.saving
                    ToolTip.visible: hovered || visualFocus
                    ToolTip.text: qsTr("Restore saved settings across all tabs")
                    onClicked: win.restoreChanges(win.changedFields)
                }
                Chip {
                    objectName: "apply-all"
                    FontMetrics { id: applyMetrics; font.pixelSize: StudioStyle.controlFontSize }
                    implicitWidth: leftPadding + rightPadding + Math.ceil(Math.max(
                        applyMetrics.advanceWidth(qsTr("Apply all")),
                        applyMetrics.advanceWidth(qsTr("Retry reload"))))
                    readonly property bool retry: win.reloadFailed && !win.dirty
                    text: retry ? qsTr("Retry reload") : qsTr("Apply all")
                    primary: true
                    enabled: (!win.saving || win.action === "preview") && (win.dirty || retry) && !win.savePending
                    onClicked: retry ? backend.retryReload() : win.save()
                }
            }
            Rectangle {
                Layout.fillWidth: true
                objectName: "shared-specimen"
                Layout.preferredHeight: win.specimenHeight
                radius: theme.radius
                clip: true
                color: win.page === 0 ? win.shown["bar.background"] : StudioStyle.panel
                border.color: StudioStyle.line
                SchemeSwitch {
                    objectName: "live-desktop"
                    enabled: !win.saving
                    id: liveControl
                    z: 4
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    y: 2
                    text: qsTr("Preview on Desktop")
                    checked: win.live
                    onClicked: {
                        if (!win.checkPreview()) {
                            checked = Qt.binding(() => win.live);
                            return;
                        }
                        win.live = checked;
                        tint.stop();
                        pending.stop();
                        if (checked) {
                            win.apply();
                        } else {
                            const draft = win.cfg;
                            win.cfg = Object.assign({}, win.saved, {_pins:draft._pins});
                            win.apply();
                            win.cfg = draft;
                        }
                        win.refreshPalette();
                    }
                }
                Caption {
                    x: 15
                    y: 13
                    readonly property string side: win.shown["bar.position"]
                    readonly property string heading: win.comparing ? (win.stagedCandidate ? "CURRENT SETTINGS" : "SAVED SETTINGS")
                        : win.previewTile ? "PREVIEW   /   " + win.previewTile.text
                        : win.stagedCandidate ? "VARIATION PREVIEW" : win.page === 4 ? "SYSTEM PREVIEW" : "PREVIEW"
                    width: liveControl.x - 24
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: (win.page === 1 || win.page === Cat.widgetsPage) && ["left", "right"].includes(side)
                          ? heading + "   /   " + side.toUpperCase() + " BAR  ·  SHOWN HORIZONTALLY"
                          : heading
                    color: win.page === 0 ? win.shown["bar.text"] : StudioStyle.dim
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: win.page === 0 || win.page === 3
                    onClicked: win.replay()
                }
                Strip {
                    anchors.centerIn: parent
                    z: 1
                    visible: win.page === 0
                    cfg: win.shown
                    ice: theme.accent
                    ink: cfg["bar.background"]
                    height: cfg["bar.size-horizontal"]
                    current: win.slot
                    onChosen: i => win.slot = i
                    scale: win.page === 0 ? Math.min(1.65, (parent.width - 40) / width) : 1
                }
                BarSpecimen {
                    visible: win.page === 1 || win.page === Cat.widgetsPage
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 16
                    y: 36
                    height: parent.height - 88
                    values: win.shown
                    wallpaper: win.activeInfo.image ?? ""
                    layout: JSON.parse(win.shown["bar.layout"])
                    selectedIndex: win.widgetIndex
                    reorderEnabled: win.canReorder
                    onWidgetReordered: (source, target) => win.reorderWidget(source, target)
                    onWidgetPicked: index => {
                        win.widgetIndex = index;
                        Qt.callLater(barWidgets.revealSelection);
                    }
                    selectedZone: win.page === Cat.widgetsPage ? win.widgetZone : ""
                    accent: theme.accent
                    outline: StudioStyle.line
                    onZonePicked: zone => {
                        win.page = Cat.widgetsPage;
                        win.selectZone(zone);
                    }
                }
                Row {
                    id: samples
                    visible: win.page === 4
                    readonly property var tones: visible ? Palette.compose(win.shown,win.activeInfo) : ({})
                    x: 16
                    y: 37
                    width: parent.width - 32
                    height: parent.height - 94
                    spacing: 10
                    Repeater {
                        model: samples.visible ? 2 : 0
                        Rectangle {
                            required property int index
                            readonly property var t: samples.tones
                            width: (samples.width - samples.spacing) * (index ? 0.42 : 0.58)
                            height: samples.height
                            radius: Math.min(12, win.shown.corners)
                            color: t.background ?? "transparent"
                            border.color: (index ? t.muted : t.accent) ?? "transparent"
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                x: 14
                                width: parent.width - 28
                                spacing: samples.height > 90 ? 9 : 3
                                Text {
                                    text: index ? "Applications" : "❯  ~/Work"
                                    font.family: index ? win.font.family : "monospace"
                                    font.bold: true
                                    color: t.accent ?? "transparent"
                                }
                                Rectangle {
                                    width: parent.width
                                    height: samples.height > 90 || index ? 24 : 18
                                    radius: 4
                                    color: (index ? t.selection : t.background) ?? "transparent"
                                    Text {
                                        x: index ? 8 : 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: index ? "Terminal" : "main   •   3 files changed"
                                        font.family: index ? win.font.family : "monospace"
                                        color: t.foreground ?? "transparent"
                                    }
                                }
                                PaletteSwatches {
                                    visible: !index
                                    width: 176
                                    height: 9
                                    values: win.shown
                                    outline: Qt.alpha(samples.tones.foreground, 0.32)
                                }
                                Text {
                                    visible: samples.height > 90 && index
                                    x: 8
                                    text: "File manager"
                                    color: t.dark_foreground ?? "transparent"
                                }
                            }
                        }
                    }
                }
                Loader {
                    active: win.page === Cat.effectsPage
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 15
                    y: 32
                    height: parent.height - 84
                    sourceComponent: EffectsSpecimen {
                        values: win.shown
                        wallpaper: win.activeInfo.image ?? ""
                    }
                }
                WindowSpecimen {
                    id: windowSpecimen
                    objectName: "window-specimen"
                    visible: win.page === 2 || win.page === 3
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -9
                    width: parent.width * 0.72
                    height: parent.height - 87
                    values: win.shown
                    accent: theme.accent
                    outline: theme.colors.muted
                }
                Row {
                    z: 3
                    spacing: 6
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: 10
                    Chip {
                        visible: win.supportsVariations
                        text: "Variations"
                        chosen: win.exploring
                        objectName: "explore"
                        onClicked: win.exploring ? win.gallery = false : win.explore()
                    }
                    Chip {
                        id: compare
                        objectName: "compare"
                        text: "Compare"
                        enabled: win.dirty || !!win.stagedCandidate
                        ToolTip.visible: hovered
                        ToolTip.text: "Hold to compare (C toggles)"
                    }
                    Chip {
                        visible: win.supportsVariations && win.pins.length > 0
                        text: win.pins.length + " pinned"
                        enabled: win.pins.length > 0
                        onClicked: pinTray.open()
                    }
                }
                Text {
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.margins: 12
                    color: win.page === 0 ? win.shown["bar.text"] : StudioStyle.dim
                    font.pixelSize: 11
                    text: win.page === Cat.effectsPage ? "System uses your desktop settings" : win.page === Cat.widgetsPage ? (win.canReorder && barWidgets.count > 1 ? "Drag widgets to reorder" : "Choose a zone") : win.page === 1 ? "Choose a zone to edit widgets" : win.page === 2 ? "" : win.page === 3 ? "SPACE / Replay simulation" : win.page === 4 ? (Palette.dark(win.shown["bar.background"]) ? "DARK" : "LIGHT") + "  /  RESOLVED" : win.page === 0 && win.cfg.height > win.cfg["bar.size-horizontal"] - 4 ? "Height limited to " + (win.cfg["bar.size-horizontal"] - 4) + " px by bar" : "SPACE   /   Preview next state"
                }
            }
            ColumnLayout {
                id: galleryPanel
                ContentFade { surface: galleryPanel; trigger: win.gallery + "/" + win.exploring }
                visible: win.gallery
                Layout.fillHeight: !win.exploring
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    visible: win.exploring
                    Layout.fillWidth: true
                    Chip {
                        objectName: "variation-settings"
                        text: "Variation settings"
                        onClicked: variationSettings.open()
                    }
                    Chip {
                        objectName: "more"
                        text: "Regenerate"
                        enabled: win.candidates.length > 1
                        onClicked: {
                            win.clearCandidate();
                            win.firstSeed = (win.firstSeed + 11) % 4096;
                            Qt.callLater(win.focusGrid);
                        }
                    }
                    Chip {
                        visible: win.page === 3
                        text: win.width < 960 ? "Replay" : "Replay samples"
                        enabled: win.candidates.length > 0
                        onClicked: win.sampleReplay++;
                    }
                    Item { Layout.fillWidth: true }
                    Chip {
                        text: qsTr("Save preset")
                        enabled: !!win.stagedCandidate && !win.comparing
                        onClicked: savePreset.open()
                    }
                    Chip {
                        text: "Keep"
                        objectName: "keep-variation"
                        primary: true
                        enabled: !!win.stagedCandidate && !win.saving
                        onClicked: win.keepCandidate()
                    }
                }
                GridLayout {
                    visible: win.exploring
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 6
                    rowSpacing: 6
                    uniformCellWidths: true
                    Repeater {
                        id: variationTiles
                        model: win.candidates
                        delegate: PreviewChip {
                            required property var modelData
                            tiles: variationTiles
                            columns: 3
                            id: variant
                            objectName: "tile-" + (index + 1)
                            Layout.row: Math.floor(index / 3)
                            Layout.column: index % 3
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                            implicitHeight: Math.min(112, 60 + (win.height - win.minimumHeight) * 0.17)
                            horizontalPadding: 6
                            verticalPadding: 5
                            chosen: win.previewTile ? win.previewTile === variant : win.candidateIndex === index
                            text: "Variation " + (index + 1)
                            Accessible.description: ToolTip.text
                            sample: Object.assign({}, win.cfg,
                                win.page === 4 ? win.derive(modelData.values) : modelData.values)
                            onClicked: {
                                win.chooseTile(index);
                                forceActiveFocus(Qt.TabFocusReason);
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: modelData.changes.map(k => Cat.fields.find(f => f.key === k)?.name ?? k).join(", ")
                            contentItem: Thumbnail { values: variant.sample; playing: variant.chosen }
                        }
                    }
                }
                Label {
                    visible: win.exploring && !!win.variationResult.status
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: win.variationResult.status ?? ""
                    color: StudioStyle.dim
                }
                RowLayout {
                    visible: !win.exploring
                    Chip {
                        text: qsTr("Back")
                        onClicked: win.gallery = false
                    }
                    Repeater {
                        model: [qsTr("All"), qsTr("Built-in"), qsTr("Saved")]
                        Chip {
                            required property int index
                            required property string modelData
                            visible: win.page !== 4
                            text: modelData
                            chosen: win.presetFilter === index
                            objectName: "preset-filter-" + index
                            onClicked: win.presetFilter = index
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Chip {
                        text: qsTr("Save preset")
                        onClicked: { win.previewTile = null; savePreset.open(); }
                    }
                }
                Flickable {
                    id: componentLibrary
                    StudioScroll { id: presetScroll; view: componentLibrary }
                    ContentFade { surface: componentLibrary; trigger: win.presetFilter }
                    objectName: "component-library"
                    visible: !win.exploring
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: presetGrid.height
                    ScrollBar.vertical: ScrollBar {}
                    GridLayout {
                        id: presetGrid
                        width: parent.width - 10
                        columns: 2
                        uniformCellWidths: true
                        columnSpacing: 10
                        rowSpacing: 8
                        Repeater {
                            id: styleTiles
                            model: !win.gallery || win.exploring ? [] : win.presetFilter === 1 ? win.builtIns
                                : win.presetFilter === 2 ? win.savedComponents : win.savedComponents.concat(win.builtIns)
                            onCountChanged: {
                                presetScroll.stop()
                                componentLibrary.contentY = 0
                            }
                            PreviewChip {
                                id: styleTile
                                required property var modelData
                                readonly property bool builtin: modelData.builtIn !== undefined
                                tiles: styleTiles
                                columns: 2
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.preferredHeight: Math.max(104, Math.min(180, (componentLibrary.height - 10) / 2))
                                objectName: "tile-" + index
                                text: modelData.name
                                sample: Object.assign({}, win.cfg, win.componentValues(modelData))
                                chosen: win.previewTile ? win.previewTile === styleTile : Cat.matches(win.cfg, win.componentValues(modelData))
                                onClicked: win.loadComponent(modelData)
                                onActiveFocusChanged: {
                                    if (activeFocus) presetScroll.contain(y, height);
                                }
                                contentItem: ColumnLayout {
                                    objectName: styleTile.builtin ? "default-component-" + styleTile.modelData.builtIn
                                        : "saved-component-" + styleTile.index
                                    Thumbnail {
                                        objectName: "style-preview-" + styleTile.index
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        values: styleTile.sample
                                        playing: win.previewTile === styleTile
                                    }
                                    RowLayout {
                                        Label {
                                            Layout.fillWidth: true
                                            text: styleTile.text
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            font.bold: true
                                        }
                                        Label {
                                            visible: styleTile.builtin
                                            text: qsTr("Built-in")
                                            color: StudioStyle.dim
                                        }
                                        DeleteButton {
                                            visible: !styleTile.builtin
                                            objectName: "delete-component-" + styleTile.index
                                            itemName: styleTile.text
                                            onClicked: win.confirmPresetDelete(styleTile.text, !!styleTile.modelData.legacy)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Label {
                        visible: !styleTiles.count
                        text: qsTr("No saved presets yet")
                        x: 10
                        y: 10
                    }
                }
            }
            RowLayout {
                visible: !win.gallery && win.page !== Cat.widgetsPage
                spacing: 8
                Layout.fillWidth: true
                Row {
                    visible: win.page === 4
                    spacing: 5
                    Repeater {
                        model: ["Auto", "Dark", "Light"]
                        Chip {
                            required property string modelData
                            objectName: "mode-" + modelData
                            text: modelData
                            chosen: win.cfg.appearance === modelData
                            enabled: !win.saving
                            onClicked: win.edit(win.derive({
                                appearance: modelData
                            }))
                        }
                    }
                }
                Repeater {
                    model: win.page === Cat.effectsPage ? Cat.effects : []
                    Chip {
                        required property string modelData
                        objectName: "effect-" + modelData
                        text: modelData
                        chosen: win.effectGroup === modelData
                        onClicked: {
                            win.effectGroup = modelData;
                            controls.positionViewAtBeginning();
                        }
                    }
                }
                Repeater {
                    id: quickTiles
                    model: win.page < 4 ? 4 : 0
                    PreviewChip {
                        id: quickTile
                        tiles: quickTiles
                        sample: Object.assign({}, win.cfg, entry ? win.componentValues(entry) : win.styleValues(index))
                        readonly property var entry: win.recentComponents[index]
                        text: entry?.name ?? win.styles[index] ?? ""
                        objectName: "preset-" + text
                        Layout.maximumWidth: Math.max(68, (win.width - win.sidebarWidth - 410) / 4)
                        chosen: win.previewTile ? win.previewTile === quickTile : entry ? Cat.matches(win.cfg, win.componentValues(entry)) : win.page < 4 && Cat.matches(win.cfg, win.styleValues(index))
                        onClicked: entry ? win.loadComponent(entry) : win.edit(win.styleValues(index))
                        ToolTip.visible: hovered
                        ToolTip.text: text
                    }
                }
                Chip {
                    visible: win.page < 4
                    text: qsTr("All presets")
                    objectName: "more-components"
                    onClicked: win.openGallery()
                }
                Item { visible: win.page < 4; Layout.fillWidth: true }
                Chip {
                    visible: win.page < 4
                    text: qsTr("Save preset")
                    objectName: "save-component"
                    onClicked: savePreset.open()
                }
                Item {
                    visible: win.page >= 4
                    Layout.fillWidth: true
                }
                Chip {
                    visible: win.page === 4
                    text: qsTr("Themes")
                    onClicked: { schemes.palettes = false; schemes.open(); }
                }
                Chip {
                    visible: win.page === 4 && win.activeInfo.custom === true
                    text: win.width < 960 ? "Reset" : "Reset to original"
                    enabled: !win.saving
                    onClicked: confirmReset.open()
                }
                Chip {
                    visible: win.page === 4
                    text: win.details ? "Apps  •" : "Apps"
                    onClicked: compatibility.open()
                }
            }
            RowLayout {
                visible: win.page === 4 && !win.gallery
                Layout.fillWidth: true
                Repeater {
                    id: colorTiles
                    model: win.page === 4 ? win.recentComponents : []
                    PreviewChip {
                        required property var modelData
                        tiles: colorTiles
                        sample: Object.assign({}, win.cfg, win.componentValues(modelData))
                        chosen: win.previewTile === this
                        text: modelData.name
                        Layout.maximumWidth: (win.width - win.sidebarWidth - 280) / 4
                        onClicked: win.loadComponent(modelData)
                    }
                }
                Chip { text: qsTr("All presets"); onClicked: win.openGallery() }
                Item { Layout.fillWidth: true }
                Chip { text: qsTr("Save preset"); onClicked: savePreset.open() }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: StudioStyle.line
            }
            ColumnLayout {
                id: colorPanel
                ContentFade { surface: colorPanel; trigger: win.gallery }
                visible: win.page === 4 && !win.gallery
                enabled: !win.saving
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    Label {
                        text: win.themeTitle(win.activeSlug) + (win.paletteChanged ? "   ·   " + (win.selectedScheme?.[0] ?? "Custom palette") : win.activeInfo.custom ? "   ·   Customized" : "")
                        elide: Text.ElideRight
                        font.bold: true
                        font.pixelSize: 16
                        Layout.fillWidth: true
                    }
                    Label {
                        text: win.shown.appearance === "Auto" ? "Detected " + (Palette.dark(win.shown.baseSurface) ? "dark" : "light") : win.shown.appearance + " override"
                        color: StudioStyle.dim
                    }
                }
                GridLayout {
                    columns: 3
                    columnSpacing: 10
                    rowSpacing: 10
                    Layout.fillWidth: true
                    Repeater {
                        model: Palette.keys
                        Rectangle {
                            id: base
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.minimumWidth: 155
                            Layout.preferredWidth: 210
                            Layout.preferredHeight: win.compactLayout ? 67 : 86
                            color: StudioStyle.panel
                            radius: 7
                            border.color: StudioStyle.line
                            Rectangle {
                                id: patch
                                objectName: "swatch-" + base.modelData
                                anchors.left: parent.left
                                anchors.leftMargin: 9
                                anchors.top: parent.top
                                anchors.topMargin: 9
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 9
                                width: Math.min(56, base.width * 0.26)
                                radius: 4
                                color: win.shown[base.modelData]
                                border.color: StudioStyle.line
                                Accessible.role: Accessible.Button
                                Accessible.name: "Choose " + Palette.labels[base.index]
                                activeFocusOnTab: !win.gallery
                                function openPicker() {
                                    picker.keyName = base.modelData;
                                    picker.selectedColor = win.cfg[base.modelData];
                                    win.dragOrigin = win.cfg;
                                    picker.previousPreview = win.desktopPalette;
                                    picker.editing = true;
                                    picker.open();
                                }
                                Keys.onReturnPressed: openPicker()
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: !win.gallery
                                    onClicked: patch.openPicker()
                                }
                            }
                            Item {
                                anchors.left: patch.right
                                anchors.leftMargin: 9
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                height: 60
                                Label {
                                    text: Palette.labels[base.index]
                                    width: Math.max(0, (resetColor.visible ? resetColor.x : lock.x) - x)
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                    font.bold: true
                                    anchors.verticalCenter: lock.verticalCenter
                                }
                                ToolButton {
                                    id: lock
                                    leftPadding: 0
                                    rightPadding: 0
                                    topPadding: 0
                                    bottomPadding: 0
                                    visible: !win.gallery
                                    height: 26
                                    anchors.right: parent.right
                                    readonly property bool pinned: win.pins.includes(base.modelData)
                                    contentItem: PinIndicator { pinned: lock.pinned }
                                    objectName: "pin-" + base.modelData
                                    Accessible.name: (pinned ? "Unpin " : "Pin ") + Palette.labels[base.index]
                                    ToolTip.visible: hovered
                                    ToolTip.text: "Keep this input across schemes and variations"
                                    onClicked: win.togglePin(base.modelData)
                                }
                                ResetButton {
                                    id: resetColor
                                    anchors.right: lock.left
                                    width: 26
                                    height: 26
                                    enabled: !win.saving && win.cfg[base.modelData] !== win.saved[base.modelData]
                                    visible: !win.gallery && win.cfg[base.modelData] !== win.saved[base.modelData]
                                    Accessible.name: "Reset " + Palette.labels[base.index]
                                    onClicked: win.resetField({key:base.modelData,page:4})
                                }
                                Label {
                                    anchors.top: lock.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 34
                                    verticalAlignment: Text.AlignVCenter
                                    visible: win.gallery || win.comparing
                                    text: win.shown[base.modelData]
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                }
                                TextField {
                                    id: hexField
                                    visible: !win.gallery && !win.comparing
                                    Accessible.name: Palette.labels[base.index] + " hex value"
                                    objectName: "hex-" + base.modelData
                                    anchors.top: lock.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 34
                                    topPadding: 3
                                    bottomPadding: 5
                                    leftPadding: 0
                                    rightPadding: 0
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    selectByMouse: true
                                    text: win.cfg[base.modelData]
                                    onTextEdited: if (Palette.valid(text))
                                        win.edit(win.derive({[base.modelData]:text.toLowerCase()}))
                                    onEditingFinished: {
                                        if (!win.gallery && !win.comparing && Palette.valid(text))
                                            win.edit(win.derive({
                                                [base.modelData]: text.toLowerCase()
                                            }));
                                        text = Qt.binding(() => win.cfg[base.modelData]);
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: win.page === Cat.widgetsPage
                enabled: !win.saving
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Repeater {
                        model: Bar.zones
                        Chip {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            horizontalPadding: 4
                            text: Bar.labels[index]
                            objectName: "bar-zone-" + modelData
                            chosen: win.widgetZone === modelData
                            onClicked: win.selectZone(modelData)
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    id: widgetPanel
                    ContentFade { surface: widgetPanel; trigger: win.widgetZone }
                    Layout.fillHeight: true
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4
                        Label {
                            text: Bar.labels[Bar.zones.indexOf(win.widgetZone)] + " widgets"
                            font.bold: true
                        }
                        ReorderView {
                            id: barWidgets
                            readonly property int rowHeight: 35
                            StudioScroll { id: widgetScroll; view: barWidgets }
                            onHeldChanged: if (held) widgetScroll.stop()
                            function revealSelection() {
                                if (visible && !held && win.widgetIndex >= 0)
                                    widgetScroll.contain(originY + win.widgetIndex * rowHeight, rowHeight)
                            }
                            reorderEnabled: win.canReorder
                            onReordered: (source, target) => win.reorderWidget(source, target)
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: Bar.entries(win.widgetLayout, win.widgetZone)
                            ScrollBar.vertical: ScrollBar {}
                            delegate: ItemDelegate {
                                required property var modelData
                                required property int index
                                width: ListView.view.width
                                height: barWidgets.rowHeight
                                objectName: "bar-widget-" + index
                                text: Bar.name(modelData)
                                highlighted: index === win.widgetIndex || rowHandle.moving
                                z: rowHandle.moving ? 5 : 1
                                transform: Translate { y: rowHandle.offset }
                                ReorderHandle {
                                    id: rowHandle
                                    view: barWidgets
                                    accent: theme.accent
                                    z: 2
                                }
                                Text {
                                    visible: rowHandle.enabled
                                    anchors.right: parent.right
                                    anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "≡"
                                    font.pixelSize: 19
                                    color: StudioStyle.dim
                                }
                                onClicked: win.widgetIndex = index
                                Keys.onReturnPressed: win.widgetIndex = index
                            }
                            Label {
                                anchors.centerIn: parent
                                visible: !barWidgets.count
                                text: "No widgets in this zone"
                                color: StudioStyle.dim
                            }
                        }
                    }
                    ScrollView {
                        id: widgetInspector
                        readonly property bool hiddenZone: win.widgetZone === "hidden"
                        Layout.preferredWidth: win.width < 960 ? 245 : 285
                        Layout.maximumWidth: Layout.preferredWidth
                        Layout.fillHeight: true
                        contentWidth: availableWidth
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        ColumnLayout {
                            width: widgetInspector.availableWidth
                            spacing: 4
                            Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: win.selectedWidget ? Bar.name(win.selectedWidget) : "Select a widget"
                                font.bold: true
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                visible: !widgetInspector.hiddenZone
                                Chip {
                                    text: "Move earlier"
                                    objectName: "bar-move-earlier"
                                    enabled: win.widgetIndex > 0
                                    onClicked: win.moveWidget(win.widgetZone, win.widgetIndex - 1)
                                }
                                Chip {
                                    text: "Move later"
                                    objectName: "bar-move-later"
                                    enabled: !!win.selectedWidget && win.widgetIndex + 1 < barWidgets.count
                                    onClicked: win.moveWidget(win.widgetZone, win.widgetIndex + 1)
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                StudioComboBox {
                                    objectName: "bar-move-zone"
                                    Layout.fillWidth: true
                                    visible: !widgetInspector.hiddenZone
                                    enabled: !!win.selectedWidget
                                    readonly property var destinations: Bar.zones.slice(0, -1).filter(zone => zone !== win.widgetZone)
                                    model: ["Move to zone"].concat(destinations.map(zone => Bar.labels[Bar.zones.indexOf(zone)]))
                                    Accessible.name: "Move to zone"
                                    onActivated: index => {
                                        if (index > 0) {
                                            const zone = destinations[index - 1];
                                            win.moveWidget(zone, Bar.entries(win.widgetLayout, zone).length);
                                        }
                                        currentIndex = 0;
                                    }
                                }
                                Chip {
                                    objectName: "bar-toggle-visibility"
                                    text: widgetInspector.hiddenZone ? "Restore" : "Hide"
                                    enabled: !!win.selectedWidget
                                    onClicked: win.toggleWidgetVisibility()
                                }
                            }
                            Label {
                                visible: clockFormat.visible
                                text: "Clock format"
                            }
                            TextField {
                                id: clockFormat
                                objectName: "bar-clock-format"
                                Layout.fillWidth: true
                                implicitHeight: 34
                                visible: win.selectedWidgetId === "omarchy.clock"
                                text: win.selectedWidget?.format ?? ""
                                placeholderText: "e.g. HH:mm"
                                Accessible.name: "Clock format"
                                onEditingFinished: {
                                    if (text.trim())
                                        win.setClockFormat(text.trim());
                                    text = Qt.binding(() => win.selectedWidget?.format ?? "");
                                }
                            }
                            Repeater {
                                model: win.widgetSettings
                                ColumnLayout {
                                    required property string modelData
                                    objectName: "widget-setting-" + modelData
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Label {
                                        text: modelData === "formatAlt" ? "Alternate clock format"
                                            : modelData === "verticalFormat" ? "Vertical clock format" : modelData
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                        text: JSON.stringify(win.selectedWidget?.[modelData] ?? "")
                                        color: StudioStyle.dim
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ListView {
                id: controls
                ContentFade { surface: controls; trigger: win.effectGroup + "/" + win.gallery }
                visible: (win.page < 4 || win.page === Cat.effectsPage) && !win.gallery
                enabled: !win.saving
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: win.page === Cat.effectsPage ? win.group.filter(f => f.key.startsWith(win.effectPrefix))
                    : win.page === 4 ? [] : win.group.filter(f => f.options !== "layout"
                    && (f.key !== "bar.background-alpha" || win.cfg["bar.effect"] !== "none")
                    && (f.key !== "bar.size-horizontal" || ["top","bottom"].includes(win.cfg["bar.position"]))
                    && (f.key !== "bar.size-vertical" || ["left","right"].includes(win.cfg["bar.position"])))
                spacing: 1
                ScrollBar.vertical: ScrollBar {}
                delegate: Item {
                    id: field
                    required property var modelData
                    readonly property var opt: modelData.options
                    readonly property var value: win.cfg[modelData.key]
                    function set(v) {
                        if (modelData.page === Cat.effectsPage) {
                            win.setEffect(modelData.key, v);
                            return;
                        }
                        win.edit({
                            [modelData.key]: v
                        });
                    }
                    width: ListView.view.width - 14
                    readonly property bool gap: modelData.key === "inner" || modelData.key === "outer"
                    readonly property bool mixed: gap && typeof value === "string"
                    readonly property var sides: mixed ? value.split(" ").map(Number) : [value, value, value, value]
                    property bool expanded: false
                    height: 54 + (expanded ? sideControls.height : 0)
                    clip: gap
                    Behavior on height { enabled: field.gap; StudioMotion {} }
                    Column {
                        id: sideControls
                        y: 54
                        width: parent.width - 88
                        x: 52
                        visible: field.expanded || field.height > 54
                        enabled: field.expanded
                        Repeater {
                            model: field.gap ? [qsTr("Top"), qsTr("Right"), qsTr("Bottom"), qsTr("Left")] : []
                            RowLayout {
                                required property int index
                                required property string modelData
                                width: sideControls.width
                                height: 42
                                Label { Layout.preferredWidth: 100; text: parent.modelData }
                                Slider {
                                    Layout.fillWidth: true
                                    objectName: field.modelData.key + "-" + parent.index
                                    Accessible.name: field.modelData.name + " " + parent.modelData
                                    from: 0
                                    to: Math.max(field.opt.max, field.sides[parent.index])
                                    stepSize: 1
                                    value: field.sides[parent.index]
                                    onPressedChanged: {
                                        if (pressed)
                                            win.dragOrigin = win.cfg;
                                        else
                                            win.endDrag(false);
                                    }
                                    onMoved: {
                                        const next = field.sides.slice();
                                        next[parent.index] = value;
                                        field.set(next.every(v => v === next[0]) ? next[0] : next.join(" "));
                                    }
                                }
                                Label {
                                    Layout.preferredWidth: 65
                                    horizontalAlignment: Text.AlignRight
                                    text: field.sides[parent.index] + " px"
                                    color: theme.accent
                                }
                            }
                        }
                    }
                    Chip {
                        id: pin
                        visible: field.modelData.page !== Cat.effectsPage
                        width: visible ? implicitWidth : 0
                        objectName: "pin-" + field.modelData.key
                        y: (54 - height) / 2
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0
                        implicitWidth: implicitHeight
                        contentItem: PinIndicator { pinned: pin.chosen }
                        chosen: win.pins.includes(field.modelData.key)
                        Accessible.name: (chosen ? "Unpin " : "Pin ") + field.modelData.name
                        ToolTip.visible: hovered
                        ToolTip.text: chosen ? "Allow bulk changes" : "Keep during variations, styles and palettes"
                        onClicked: win.togglePin(field.modelData.key)
                    }
                    Label {
                        anchors.left: pin.right
                        anchors.leftMargin: 14
                        anchors.verticalCenter: pin.verticalCenter
                        text: field.modelData.key === "bar.background-alpha" && win.cfg["bar.effect"] === "glassy"
                            ? "Glass tint" : field.modelData.name
                        font.pixelSize: 13
                    }
                    Loader {
                        anchors.right: parent.right
                        anchors.rightMargin: 36
                        y: (54 - height) / 2
                        sourceComponent: field.opt === "effectColor" ? effectColor
                            : field.modelData.key === "blur.variant" ? blurStyle
                            : field.opt && field.opt.length !== undefined ? choices : field.opt ? slider : toggle
                    }
                    ResetButton {
                        anchors.right: parent.right
                        y: (54 - height) / 2
                        width: 34
                        enabled: !win.saving && win.fieldChanged(field.modelData.key)
                        Accessible.name: "Reset " + field.modelData.name
                        onClicked: win.resetField(field.modelData)
                    }
                    Component {
                        id: effectColor
                        Chip {
                            readonly property string swatch: field.modelData.key === "glow.color"
                                ? Cat.glowColor(win.cfg) : field.value
                            objectName: "picker-" + field.modelData.key
                            text: swatch
                            leftPadding: 50
                            Accessible.name: field.modelData.name
                            Rectangle {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 26
                                height: 18
                                radius: 4
                                color: parent.swatch
                                border.color: StudioStyle.line
                            }
                            onClicked: {
                                effectPicker.fieldKey = field.modelData.key;
                                effectPicker.selectedColor = swatch;
                                effectPicker.open();
                            }
                        }
                    }
                    Component {
                        id: blurStyle
                        StudioComboBox {
                            width: 200
                            model: field.opt
                            currentIndex: field.opt.indexOf(field.value)
                            Accessible.name: field.modelData.name
                            onActivated: field.set(currentText)
                        }
                    }
                    Component {
                        id: choices
                        Row {
                            spacing: 5
                            Repeater {
                                model: field.opt
                                Chip {
                                    required property string modelData
                                    objectName: field.modelData.key + "-" + modelData
                                    text: field.modelData.key === "bar.effect"
                                        ? ({none:"Clear", glassy:"Glass blur", opaque:"Solid"})[modelData] : modelData
                                    chosen: field.value === modelData
                                    onClicked: field.set(modelData)
                                }
                            }
                        }
                    }
                    Component {
                        id: toggle
                        SchemeSwitch {
                            implicitWidth: indicator.implicitWidth
                            leftPadding: 0
                            rightPadding: 0
                            checked: !!field.value
                            onClicked: field.set(checked)
                        }
                    }
                    Component {
                        id: slider
                        RowLayout {
                            width: Math.min(ownership.visible ? 455 : 370, field.width - 230)
                            Chip {
                                id: ownership
                                readonly property string key: field.modelData.key
                                readonly property bool custom: !!win.cfg["_custom_" + key]
                                objectName: "ownership-" + key
                                visible: win.geometryKeys.includes(key)
                                text: custom ? qsTr("Custom") : qsTr("System")
                                chosen: custom
                                enabled: custom && !win.saving
                                Accessible.name: custom ? qsTr("Use system value for %1").arg(field.modelData.name) : text
                                ToolTip.visible: hovered && custom
                                ToolTip.text: qsTr("Use system value for %1").arg(field.modelData.name)
                                onClicked: win.useSystem(key)
                            }
                            Chip {
                                visible: field.gap
                                objectName: "sides-" + field.modelData.key
                                chosen: field.expanded
                                text: qsTr("Sides") + (chosen ? " ▴" : " ▾")
                                Accessible.name: field.modelData.name + " " + qsTr("Sides")
                                onClicked: field.expanded = !field.expanded
                            }
                            Slider {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 80
                                from: field.opt.min
                                to: field.modelData.key === "bar.background-alpha" && win.cfg["bar.effect"] === "glassy" ? 60 : field.opt.max
                                stepSize: field.opt.step ?? 1
                                value: field.mixed ? field.sides[0] : Number(field.value)
                                objectName: "slider-" + field.modelData.key
                                Accessible.name: field.modelData.name
                                onPressedChanged: {
                                    if (pressed)
                                        win.dragOrigin = win.cfg;
                                    else
                                        win.endDrag(false);
                                }
                                onMoved: field.set(field.opt.step ? Number(value.toFixed(1)) : value)
                            }
                            Label {
                                Layout.preferredWidth: 65
                                horizontalAlignment: Text.AlignRight
                                text: field.mixed ? qsTr("Mixed") : field.modelData.key === "bar.background-alpha" && win.cfg["bar.effect"] === "glassy" ? Math.min(60, field.value) + " %" : field.modelData.key === "rest" && field.value > win.cfg.cell ? win.cfg.cell + " / " + field.value + " px" : field.modelData.key === "height" && field.value > win.cfg["bar.size-horizontal"] - 4 ? (win.cfg["bar.size-horizontal"] - 4) + " / " + field.value + " px" : field.value + " " + field.opt.unit
                                color: theme.accent
                            }
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: StudioStyle.line
                        opacity: 0.5
                    }
                }
            }
            Item { Layout.fillHeight: win.page === 4 && !win.gallery }
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: StudioStyle.controlHeight
                Layout.maximumHeight: StudioStyle.controlHeight
                spacing: 12
                Chip {
                    objectName: "reset-tab"
                    visible: !win.gallery
                    text: qsTr("Reset tab")
                    enabled: win.tabChanges.length > 0 && !win.saving
                    ToolTip.visible: hovered || visualFocus
                    ToolTip.text: qsTr("Restore saved settings for %1").arg(Cat.pages[win.page])
                    Accessible.description: ToolTip.text
                    onClicked: win.restoreChanges(win.tabChanges)
                }
                Label {
                    id: statusMessage
                    ContentFade { surface: statusMessage; trigger: statusMessage.text }
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 0
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                    ToolTip.visible: truncated && messageHover.hovered
                    ToolTip.text: text
                    HoverHandler { id: messageHover }
                    readonly property bool active: win.pendingSystemValue || !!win.geometryStatus || !!win.conflictPaths || !!win.error || win.reloadFailed || !!win.saving || !!win.notice || win.reloading
                    color: win.conflictPaths || win.error || win.reloadFailed ? theme.colors.red : StudioStyle.dim
                    text: win.conflictPaths ? qsTr("External changes detected. Desktop updates paused.") : win.error || (win.reloadFailed ? qsTr("Settings written. Hyprland reload failed.")
                        : win.saving ? qsTr("Refreshing theme…") : win.reloading ? qsTr("Reloading Hyprland…")
                        : win.pendingSystemValue ? qsTr("Preview or apply to read the system value.")
                        : win.notice || win.geometryStatus)
                }
                Chip {
                    objectName: "review-preview"
                    visible: statusMessage.active
                    text: win.conflictPaths ? qsTr("Review changes") : win.saving ? qsTr("Cancel refresh") : qsTr("Details")
                    onClicked: win.conflictPaths ? win.reviewPreview() : win.saving ? backend.cancelTheme() : desktopReport.open()
                }
            }
        }
        Item { Layout.preferredWidth: win.contentGutter }
    }
}
