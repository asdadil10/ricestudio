.pragma library
var fields=[]
function add(page,key,name,value,options){ fields.push({page:page,key:key,name:name,value:value,options:options}) }
var types=["Fill","Outline","Text"]
var widgetsPage = 5
var effectsPage = 6
var workshopPage = 7
var effects = ["Blur", "Shadow", "Glow"]
var pages=["Workspaces","Top Bar","Windows","Motion","Colors","Widgets","Effects","Workshop"]
var pageOrder=[0, 1, widgetsPage, 2, effectsPage, 3, 4, workshopPage]
function range(a,b,unit){return {min:a,max:b,unit:unit||"px"}}
function setup(){
    if(fields.length) return
    function w(k,n,v,o){add(0,k,n,v,o)}
    w("active","Active workspace","Fill",types)
    w("link","Connectors","Line",["Line","Dots","None"])
    w("label","Labels","01",["01","1","I","A","Dot"])
    w("rail","Active underline",true)
    w("gap","Spacing",10,range(0,24))
    w("busy","Occupied workspace","Text",types)
    w("idle","Empty workspace","Text",types)
    w("marks","Occupancy markers",true)
    w("cell","Active width",40,range(24,54))
    w("rest","Inactive width",26,range(18,44))
    w("height","Height",18,range(14,28))
    w("radius","Corner radius",3,range(0,14))
    w("stroke","Outline width",1,range(1,3))
    w("size","Type size",12,range(9,16))
    w("bold","Bold labels",true)
    w("accent","Active color","Theme","color")
    w("muted","Inactive color","#8b9bb2","color")
    w("lineColor","Connector color","#56667e","color")
    w("hover","Hover and press",true)
    w("speed","Transition",245,range(0,500,"ms"))
    add(1,"bar.size-horizontal","Bar height",32,range(24,48))
    add(1,"bar.size-vertical","Side bar width",28,range(24,48))
    add(1,"bar.position","Position","top",["top","bottom","left","right"])
    add(1,"bar.effect","Background","none",["none","glassy","opaque"])
    add(1,"bar.background-alpha","Background opacity",100,range(0,100,"%"))
    add(1,"bar.scale-with-font","Scale with font",true)
    add(widgetsPage,"bar.layout","Widget layout","{}","layout")
    add(1,"bar.background","Surface","#060b13","color")
    add(1,"bar.text","Text","#c8d9e8","color")
    add(1,"bar.active","Alerts","#f6ae98","color")
    add(2,"inner","Inner gap",3,range(0,20))
    add(2,"outer","Outer gap",7,range(0,40))
    add(2,"border","Border width",1,range(0,6))
    add(2,"corners","Corner radius",9,range(0,32))
    add(2,"roundingPower","Rounding power",2,{min:1,max:10,step:0.1,unit:""})
    for (const effect of effects) {
        const prefix = effect.toLowerCase() + "."
        add(effectsPage, prefix + "mode", effect, "System", ["System", "On", "Off"])
        if (effect === "Blur") {
            add(effectsPage, "blur.variant", "Blur style", "Kawase",
                ["Kawase", "Frost", "Ripple", "Drops", "Water", "Fluid jar", "Prism", "Heat shimmer", "Acrylic", "Aurora", "Haze"])
            add(effectsPage, "blur.size", "Blur size", 4, range(1, 100))
            add(effectsPage, "blur.passes", "Blur passes", 2, range(1, 10, "×"))
            add(effectsPage, "blur.brightness", "Blur brightness", 75, range(0, 200, "%"))
            add(effectsPage, "blur.contrast", "Blur contrast", 100, range(0, 200, "%"))
            add(effectsPage, "blur.vibrancy", "Blur vibrancy", 35, range(0, 100, "%"))
            add(effectsPage, "blur.noise", "Blur noise", 1, range(0, 100, "%"))
            add(effectsPage, "blur.popups", "Blur popups", true)
        } else {
            if (effect === "Glow")
                add(effectsPage, "glow.source", "Color source", "System accent", ["System accent", "Border", "Custom"])
            add(effectsPage, prefix + "color", effect + " color", effect === "Glow" ? "#8b71ff" : "#000000", "effectColor")
            add(effectsPage, prefix + "opacity", effect + " opacity", 65, range(0, 100, "%"))
            add(effectsPage, prefix + "range", effect + " range", 18, range(1, 100))
            add(effectsPage, prefix + "power", effect + " falloff", 3, range(1, 4, "×"))
            if (effect === "Shadow") {
                add(effectsPage, "shadow.x", "Horizontal offset", 0, range(-60, 60))
                add(effectsPage, "shadow.y", "Vertical offset", 6, range(-60, 60))
                add(effectsPage, "shadow.sharp", "Sharp shadow", false)
            }
        }
    }
    add(3,"enter","Window entrance",320,range(0,650,"ms"))
    add(3,"zoom","Initial scale",90,range(70,100,"%"))
    add(3,"exit","Window exit",170,range(0,500,"ms"))
    add(3,"axis","Workspace direction","Horizontal",["Horizontal","Vertical"])
    add(3,"travel","Workspace transition",380,range(0,700,"ms"))
    add(3,"distance","Travel distance",32,range(0,100,"%"))
    add(2,"focusColor","Focused border","Theme","color")
    add(2,"edgeColor","Unfocused border","Theme","color")
    add(4,"appearance","Appearance","Auto",["Auto","Dark","Light"])
    ;["Surface","Text","Accent","Muted","Border","Alert"].forEach((name,i)=>
        add(4,"base"+name,name,schemes[0][i+1],"color"))
}
function defaults(page){setup();var o={}; fields.forEach(f=>{if(page===undefined||page===f.page)o[f.key]=f.value});return o}
function preset(page,i){
    var o=defaults(page)
    if (page === 1)
        return {"bar.size-horizontal":[32,26,38,28][i]}
    if(!i)return o
    var overrides=[
      [{active:"Outline",label:"1",rail:false,link:"None",gap:2,radius:10,cell:30},{active:"Text",label:"I",link:"Dots",radius:0,gap:5},{active:"Fill",label:"Dot",link:"None",cell:24,rest:20,gap:0,radius:14,marks:false,rail:false}],
      [{"bar.size-horizontal":26},{"bar.size-horizontal":38},{"bar.size-horizontal":28}],
      [{inner:0,outer:0,corners:0},{inner:8,outer:18,corners:20,border:2},{inner:2,outer:5,corners:4,border:0}],
      [{enter:155,exit:95,travel:185,distance:16,zoom:97},{axis:"Vertical",travel:490,distance:60,enter:420},{enter:0,travel:0,exit:0}]
    ]
    return Object.assign(o,overrides[page][i-1])
}

// Editor presets adjust shape and timing independently of color schemes.
function style(page,index) {
    var copy=preset(page,index)
    fields.forEach(f=>{if(f.options==="color") delete copy[f.key]})
    return copy
}
function supported(values) {
    setup()
    var result={}
    fields.forEach(f=>{ if(values && f.key in values)result[f.key]=values[f.key] })
    // Earlier profiles stored only the picker value. Preserve explicit colors.
    if ("glow.color" in result && !("glow.source" in result)
            && (result["glow.color"] !== "#8b71ff" || result["glow.mode"] === "On"))
        result["glow.source"] = "Custom"
    return result
}
function glowColor(values) {
    if (values["glow.source"] === "System accent") return values.accent
    if (values["glow.source"] === "Border") return values.edgeColor
    return values["glow.color"]
}
// Background, foreground, highlight, secondary text, separators and alerts.
var schemes = [
    ["After Hours", "#060b13", "#c8d9e8", "#96d9de", "#8b9bb2", "#56667e", "#f6ae98"],
    ["Catppuccin Mocha", "#1e1e2e", "#cdd6f4", "#89b4fa", "#9ca3bd", "#585b70", "#f38ba8"],
    ["Tokyo Night", "#1a1b26", "#a9b1d6", "#7aa2f7", "#8088b0", "#414868", "#f7768e"],
    ["Gruvbox", "#282828", "#d4be98", "#7daea3", "#a8967e", "#665c54", "#ea6962"],
    ["Nord", "#2e3440", "#d8dee9", "#81a1c1", "#9fa7b4", "#4c566a", "#bf616a"],
    ["Kanagawa", "#1f1f28", "#dcd7ba", "#dcd7ba", "#a7a492", "#54546D", "#c34043"],
    ["Everforest", "#2d353b", "#d3c6aa", "#7fbbb3", "#918f84", "#475258", "#e67e80"],
    ["Matte Black", "#121212", "#bebebe", "#e68e0d", "#8a8a8a", "#333333", "#D35F5F"],
    ["Hackerman", "#0B0C16", "#ddf7ff", "#82FB9C", "#a4b2ca", "#2d3450", "#50f872"],
    ["Ethereal", "#060B1E", "#ffcead", "#7d82d9", "#b6a6b2", "#6d7db6", "#ED5B5A"],
    ["Rosé Pine", "#191724", "#e0def4", "#ebbcba", "#a29fba", "#524f67", "#eb6f92"],
    ["Dracula", "#282a36", "#f8f8f2", "#bd93f9", "#adb5d8", "#6272a4", "#ff5555"],
    ["Catppuccin Latte","#eff1f5","#4c4f69","#1e66f5","#6c6f85","#9ca0b0","#d20f39"],
    ["Rosé Pine Dawn","#faf4ed","#575279","#286983","#797593","#9893a5","#b4637a"],
    ["Solarized Light","#fdf6e3","#073642","#268bd2","#586e75","#93a1a1","#dc322f"],
    ["Solarized Dark", "#002b36", "#eee8d5", "#2aa198", "#93a1a1", "#586e75", "#dc322f"],
 ]
function matches(cfg,values) {
    return Object.keys(values).every(k=>values[k]===cfg[k])
}
