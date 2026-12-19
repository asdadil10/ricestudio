.pragma library
.import "Catalog.js" as Cat
.import "Palette.js" as Palette

// Keep reading the original recipe metadata in saved profiles and looks.
var modes = [
    ["Compact", "Balanced", "Airy"], ["Slim", "Balanced", "Tall"],
    ["Tight", "Soft", "Spacious"], ["Quick", "Glide", "Cinematic"],
    ["Subtle", "Balanced", "Bold"]
]
var ranges = ["Subtle", "Balanced", "Bold"]

function read(data, fields) {
    const keys = fields.filter(f => f.page === 4 || f.options !== "color").map(f => f.key)
    const pins = String(data._pins || "").split(",").filter(k => keys.includes(k))
    const meta = {_pins: [...new Set(pins)].sort().join(",")}
    for (let page = 0; page < modes.length; page++) {
        const suffix = page || ""
        const seed = data["_variant" + suffix], density = data["_density" + suffix]
        meta["_variant" + suffix] = Number.isInteger(seed) ? Math.abs(seed) % 4096 : 0
        meta["_density" + suffix] = modes[page].includes(density) ? density : modes[page][1]
    }
    return meta
}

function unpinned(cfg, values) {
    const copy = Object.assign({}, values)
    for (const key of cfg._pins.split(",")) delete copy[key]
    return copy
}

function groups(page, cfg) {
    const vertical = ["left", "right"].includes(cfg["bar.position"])
    return [
        [
            {label:"Labels", keys:["label", "size", "bold"]},
            {label:"Shapes", keys:["active", "busy", "idle", "height", "radius", "stroke"]},
            {label:"Spacing", keys:["gap", "cell", "rest"]},
            {label:"Indicators", keys:["link", "rail", "marks"]}
        ],
        [
            {label:"Thickness", keys:[vertical ? "bar.size-vertical" : "bar.size-horizontal"]},
            {label:"Background", keys:["bar.effect"]},
            {label:"Opacity", keys:["bar.background-alpha"]},
            {label:"Font scaling", keys:["bar.scale-with-font"]}
        ],
        [
            {label:"Gaps", keys:["inner", "outer"]},
            {label:"Borders", keys:["border"]},
            {label:"Corners", keys:["corners"]}
        ],
        [
            {label:"Timing", keys:["enter", "exit", "travel"]},
            {label:"Travel", keys:["axis", "distance"]},
            {label:"Zoom", keys:["zoom"]}
        ],
        Palette.keys.map((key, index) => ({label:Palette.labels[index], keys:[key]}))
    ][page] || []
}

function settings(page, cfg, stored) {
    const density = cfg["_density" + (page || "")]
    const legacyRange = ranges[modes[page]?.indexOf(density)] ?? "Balanced"
    return {
        preserve:stored?.preserve ?? true,
        range:ranges.includes(stored?.range) ? stored.range : legacyRange,
        aspects:Array.isArray(stored?.aspects) ? stored.aspects : groups(page, cfg).map(group => group.label)
    }
}

function domain(field, current, level, preserve) {
    const options = field.options
    if (Array.isArray(options))
        return options
    if (typeof current === "boolean")
        return [current, !current]
    if (options === "color") {
        const tones = preserve ? ["#ffffff", "#000000"] : ["#ffffff", "#000000", "#ff3030", "#17de70", "#376aff", "#f3be30"]
        const values = new Set([current.toLowerCase()])
        for (const tone of tones)
            for (const amount of [0.025, 0.05, 0.08, 0.11, 0.14, 0.17, 0.2, 0.23, 0.26])
                values.add(Palette.mix(current, tone, amount * [0.6, 1, 2][level]))
        return [...values]
    }
    const step = options.unit === "ms" ? 10 : 1
    const radius = Math.max(step, Math.round((options.max - options.min) * [0.09, 0.22, 0.45][level]))
    const values = [current]
    for (let offset = -Math.floor(radius / step) * step; offset <= radius; offset += step) {
        const value = Math.min(options.max, Math.max(options.min, current + offset))
        if (!values.includes(value)) values.push(value)
    }
    return values
}

function visualKey(cfg, keys, page) {
    const visual = Object.assign({}, cfg)
    if (page === 0) {
        visual.rest = Math.min(cfg.rest, cfg.cell)
        visual.height = Math.min(cfg.height, cfg["bar.size-horizontal"] - 4)
        visual.radius = [
            cfg.active === "Text" ? 0 : Math.min(cfg.radius, visual.height / 2, cfg.cell / 2),
            cfg.busy === "Text" && cfg.idle === "Text" ? 0 : Math.min(cfg.radius, visual.height / 2, visual.rest / 2)
        ]
        if (![cfg.active, cfg.busy, cfg.idle].includes("Outline")) visual.stroke = 0
        if (cfg.busy === "Text" && cfg.idle === "Text") visual.rest = 0
        if (!cfg.rail && [cfg.active, cfg.busy, cfg.idle].every(kind => kind === "Text")) visual.height = 0
    } else if (page === 1) {
        if (cfg["bar.effect"] === "none") visual["bar.background-alpha"] = 0
        if (cfg["bar.effect"] === "glassy") visual["bar.background-alpha"] = Math.min(60, cfg["bar.background-alpha"])
    } else if (page === 3) {
        if (!cfg.travel || !cfg.distance) {
            visual.axis = ""
            visual.distance = 0
            visual.travel = 0
        }
        if (!cfg.enter) visual.zoom = 100
    } else if (page === 4) {
        for (const key of keys) visual[key] = String(cfg[key]).toLowerCase()
    }
    return JSON.stringify(keys.map(key => visual[key]))
}

// Each row explores a family. Within it, change emphasis without
// independently rolling every field. Domains enforce the selected range.
function compose(cfg, page, free, domains, start, attempt, level, preserve) {
    const family = (Math.floor(attempt / 3) + start) % 3
    // A seeded offset keeps the three samples in a row related while
    // regenerating changes their proportions and palette intensity.
    const offset = ((start * 7919 + family * 137) % 997) / 997
    const phase = (attempt + start) % 3
    const strength = (phase - 1) * 0.72 + (offset - 0.5) * 0.56
    const result = {}
    function set(key, target) {
        const index = free.indexOf(key)
        if (index < 0) return
        const choices = domains[index]
        if (typeof target === "number")
            result[key] = choices.reduce((best, n) => Math.abs(n - target) < Math.abs(best - target) ? n : best)
        else if (choices.includes(target)) result[key] = target
    }
    function shift(key, direction) {
        const index = free.indexOf(key)
        if (index < 0) return
        const choices = domains[index]
        const edge = direction < 0 ? Math.min(...choices) : Math.max(...choices)
        set(key, cfg[key] + Math.abs(direction) * (edge - cfg[key]))
    }
    if (page === 0) {
        const label = ["01", "1", "I", "A", "Dot"][(attempt + start) % 5]
        set("label", label)
        set("active", ["Fill", "Outline", "Text"][family])
        set("busy", family === 0 ? "Outline" : "Text")
        set("idle", "Text")
        set("rail", family === 2)
        set("marks", family !== 0)
        set("link", ["None", "Line", "Dots"][family])
        set("bold", family !== 0)
        set("stroke", family === 1 ? 2 : 1)
        shift("height", strength)
        shift("gap", strength)
        shift("cell", strength)
        shift("rest", strength)
        shift("size", strength * 0.6)
        set("radius", [0, 5, 14][phase % 3])
    } else if (page === 1) {
        shift("bar.size-horizontal", strength)
        shift("bar.size-vertical", strength)
        const effect = ["opaque", "glassy", "none"][family]
        set("bar.effect", effect)
        const mode = result["bar.effect"] ?? cfg["bar.effect"]
        if (mode === "glassy" && free.includes("bar.background-alpha")) {
            const current = Math.min(60, cfg["bar.background-alpha"])
            const change = Math.round(strength * [5, 12, 24][level])
            result["bar.background-alpha"] = Math.max(0, Math.min(60, current + change))
        }
        if (mode === "opaque") shift("bar.background-alpha", -Math.abs(strength))
        set("bar.scale-with-font", strength >= 0)
    } else if (page === 2) {
        shift("inner", strength)
        shift("outer", strength)
        shift("corners", [strength, -0.7, 0.85][family])
        set("border", [1, 2, 0][family])
    } else if (page === 3) {
        shift("enter", strength)
        shift("travel", strength)
        shift("exit", strength)
        shift("distance", strength * 0.8)
        shift("zoom", -strength * 0.8)
        set("axis", family === 1 ? "Vertical" : "Horizontal")
    } else {
        const dark = Palette.dark(cfg.baseSurface)
        const tint = ["#ffc18c", "#92cfff", "#c8a2ff"][family]
        const amount = [0.08, 0.17, 0.3][level] * (0.25 + phase * 0.28 + offset * 0.19)
        for (const key of free) {
            const lift = family === 0 ? dark !== (key === "baseSurface") : family === 1
            const tone = preserve ? (lift ? "#ffffff" : "#000000") : tint
            result[key] = Palette.mix(cfg[key], tone, key === "baseSurface" ? amount * 0.55 : amount)
        }
    }
    return result
}

function gcd(a, b) {
    while (b) {
        const remainder = a % b
        a = b
        b = remainder
    }
    return a
}

function options(cfg, start, page, settings) {
    const selected = groups(page, cfg).filter(group => settings.aspects.includes(group.label))
    const keys = selected.reduce((keys, group) => keys.concat(group.keys), [])
    const pins = cfg._pins.split(",")
    // Preserve a four-sided gap until the user explicitly chooses a uniform value.
    const free = keys.filter(key => !pins.includes(key) &&
        (!(key === "inner" || key === "outer") || typeof cfg[key] === "number"))
    if (!free.length)
        return {items:[], status:keys.some(key => !pins.includes(key))
            ? "Mixed gaps are preserved. Choose a uniform gap or another aspect."
            : keys.length ? "All selected settings are protected by pins." : "Select an aspect in Variation settings."}

    const level = ranges.indexOf(settings.range)
    const domains = free.map(key => domain(Cat.fields.find(field => field.key === key), cfg[key], level, settings.preserve))
    const total = domains.reduce((product, values) => product * values.length, 1)
    const previewKeys = groups(page, cfg).reduce((keys, group) => keys.concat(group.keys), [])
    const seen = new Set([visualKey(cfg, previewKeys, page)])
    const items = []
    // Walk the finite set without repeats. A coprime stride visits every
    // combination, including the last few outcomes when most fields are pinned.
    let position = ((start + 1) * 2654435761) % total
    let stride = 1 + ((start + 7) * 1597334677) % total
    while (gcd(stride, total) !== 1) stride++
    function add(values) {
        const merged = Object.assign({}, cfg, values)
        if (page === 0) {
            if ((merged.active === merged.busy || merged.active === merged.idle) && !merged.rail && free.includes("rail"))
                values.rail = true
            if ("rest" in values && merged.rest > merged.cell) delete values.rest
        }
        if (page === 3 && "exit" in values && merged.enter > 0 && merged.exit > merged.enter && "enter" in values)
            delete values.exit
        const key = visualKey(Object.assign({}, cfg, values), previewKeys, page)
        if (seen.has(key)) return
        seen.add(key)
        const changes = Object.keys(values).filter(key => values[key] !== cfg[key])
        const seed = (start + items.length) % 4096
        const patch = {}
        for (const key of changes) patch[key] = values[key]
        patch["_variant" + (page || "")] = seed
        patch["_density" + (page || "")] = modes[page][level]
        items.push({values:patch, seed:seed, changes:changes})
    }
    for (let attempt = 0; attempt < 9; attempt++)
        add(compose(cfg, page, free, domains, start, attempt, level, settings.preserve))
    for (let attempt = 0; attempt < total && items.length < 9; attempt++) {
        const values = {}
        let index = position
        domains.forEach((domain, axis) => {
            values[free[axis]] = domain[index % domain.length]
            index = Math.floor(index / domain.length)
        })
        position = (position + stride) % total
        add(values)
    }
    const selection = selected.length === 1 ? "the selected aspect (" + selected[0].label + ")" : "the selected aspects"
    const constraint = selection + (free.length < keys.length ? " and protected settings" : " and range")
    const status = items.length === 9 ? "" : items.length === 0
        ? "No visible variations with " + constraint + "."
        : "Only " + items.length + (items.length === 1 ? " variation fits " : " variations fit ") + constraint + "."
    return {items:items, status:status}
}
