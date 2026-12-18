.pragma library

var zones = ["left", "centerBegin", "center", "centerEnd", "right", "tray", "hidden"]
var labels = ["Leading", "Before center", "Center", "After center", "Trailing", "Tray", "Hidden"]

function entries(layout, zone) {
    return layout[zone] || []
}

function name(entry) {
    const id = typeof entry === "string" ? entry : entry?.id || ""
    if (id === "adil.ricestudio" || id === "omarchy.workspaces") return "Workspaces"
    const short = id.split(".").pop()
    return short.replace(/[-_]/g, " ").replace(/^./, letter => letter.toUpperCase())
}

// Font Awesome Free glyphs included in StudioIcons.ttf.
var icons = {
    menu:"\uf0c9", clock:"\uf017", audio:"\uf028", network:"\uf1eb",
    bluetooth:"\uf293", power:"\uf240", weather:"\uf185", media:"\uf04b",
    indicators:"\uf0f3", tray:"\uf077", monitor:"\uf108", camera:"\uf030",
    "keyboard-layout":"\uf11c", "system-update":"\uf021", agents:"\uf121",
    elsewhen:"\uf0ac", omacontrol:"\uf1de", plume:"\uf040", panel:"\uf130",
    mv7plus:"\uf130", keyfleet:"\uf084", preamp:"\uf1de", "omaproton-vpn":"\uf132"
}

function icon(id) {
    return icons[id.split(".").pop()] ?? "\uf12e"
}

function move(layout, from, index, to, destination) {
    const result = JSON.parse(JSON.stringify(layout))
    const source = entries(result, from)
    if (!source[index]) return result
    const widget = source.splice(index, 1)[0]
    const target = entries(result, to)
    target.splice(Math.max(0, Math.min(destination, target.length)), 0, widget)
    result[to] = target
    return result
}

function hide(layout, zone, index) {
    const hidden = entries(layout, "hidden")
    const result = move(layout, zone, index, "hidden", hidden.length)
    const origins = hidden.map((_, i) => layout.hiddenOrigins?.[i] ?? null)
    result.hiddenOrigins = origins.concat([{zone:zone, index:index}])
    return result
}

function restore(layout, index) {
    const origin = layout.hiddenOrigins?.[index]
    const zone = zones.slice(0, -1).includes(origin?.zone) ? origin.zone : "left"
    const destination = Math.min(origin?.index ?? entries(layout, zone).length, entries(layout, zone).length)
    const result = move(layout, "hidden", index, zone, destination)
    const origins = entries(layout, "hidden")
        .map((_, i) => layout.hiddenOrigins?.[i] ?? null).filter((_, i) => i !== index)
    if (origins.some(origin => origin))
        result.hiddenOrigins = origins
    else
        delete result.hiddenOrigins
    if (!result.hidden.length)
        delete result.hidden
    return {layout:result, zone:zone, index:destination}
}
