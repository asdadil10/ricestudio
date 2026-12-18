.pragma library

var keys = ["baseSurface","baseText","baseAccent","baseMuted","baseBorder","baseAlert"]
var labels = ["Surface","Text","Accent","Muted text","Border","Alert"]
var roles = ["bar.background","bar.text","accent","muted","lineColor","bar.active"]
var defaults = ["#060b13","#c8d9e8","#96d9de","#8b9bb2","#56667e","#f6ae98"]
function valid(v) { return typeof v==="string" && /^#[0-9a-f]{6}$/i.test(v) }
function rgb(s) {return [1,3,5].map(i=>parseInt(s.substr(i,2),16))}
function hex(values) {return "#"+values.map(v=>Math.max(0,Math.min(255,Math.round(v))).toString(16).padStart(2,"0")).join("")}
function mix(a,b,t) {
    let dst=rgb(b)
    return hex(rgb(a).map((v,i)=>v*(1-t)+dst[i]*t))
}
function luminance(s) {
    let v=rgb(s).map(x=>x/255).map(x=>x<=0.04045?x/12.92:Math.pow((x+0.055)/1.055,2.4))
    return v[0]*0.2126+v[1]*0.7152+v[2]*0.0722
}
function contrast(a,b) {
    let x=luminance(a)+0.05,y=luminance(b)+0.05
    return Math.max(x,y)/Math.min(x,y)
}
function dark(bg) {return contrast(bg,"#ffffff")>=contrast(bg,"#000000")}
function legible(fg,bg,min) {
    if(contrast(fg,bg)>=min)return fg
    const target=dark(bg)?"#ffffff":"#000000"
    let lo=0,hi=1
    for(let i=0;i<10;i++){
        const t=(lo+hi)/2
        if(contrast(mix(fg,target,t),bg)>=min)hi=t
        else lo=t
    }
    return mix(fg,target,hi)
}
function inputs(row) {
    let result={}
    keys.forEach((k,i)=>result[k]=row[i+1])
    return result
}
function migrate(data) {
    let result={}
    keys.forEach((k,i)=>result[k]=valid(data[k])?data[k]:valid(data[roles[i]])?data[roles[i]]:defaults[i])
    result.appearance=["Auto","Dark","Light"].includes(data.appearance)?data.appearance:"Auto"
    return result
}
function resolve(cfg, changes) {
    let data=Object.assign({},cfg,changes)
    let bg=data.baseSurface
    if(data.appearance==="Light" && dark(bg)) bg=mix(bg,"#ffffff",0.92)
    if(data.appearance==="Dark" && !dark(bg)) bg=mix(bg,"#000000",0.89)
    const text=legible(data.baseText,bg,4.5)
    const tone=legible(data.baseAccent,bg,4.5)
    const edge=legible(data.baseBorder,bg,3)
    return Object.assign({},changes,{
        accent:tone, muted:legible(data.baseMuted,bg,4.5), lineColor:edge,
        "bar.background":bg, "bar.text":text, "bar.active":legible(data.baseAlert,bg,4.5),
        focusColor:tone, edgeColor:edge
    })
}

// Omarchy generates its application configs from these named colors.
function system(cfg) {
    const r=resolve(cfg,{}), bg=r["bar.background"], fg=r["bar.text"]
    const night=dark(bg), ink=night?"#ffffff":"#000000"
    const colors={
        mode:night?"dark":"light", background:bg, foreground:fg, accent:r.accent,
        selection:mix(bg,r.accent,0.22), muted:r.lineColor,
        splash_accent:r.accent, splash_foreground:fg,
        dark_background:mix(bg,"#000000",night?0.23:0.045),
        darker_background:mix(bg,"#000000",night?0.42:0.09),
        lighter_background:mix(bg,"#ffffff",night?0.055:0.45),
        dark_foreground:r.muted, light_foreground:mix(fg,ink,0.18),
        bright_foreground:mix(fg,ink,0.42), red:r["bar.active"]
    }
    const hues={yellow:"#e7bd62",orange:"#ee9553",green:"#70c48c",cyan:"#57c4cd",
                blue:"#649aff",magenta:"#c98beb",brown:"#bd8867"}
    for(let key in hues)
        colors[key]=legible(mix(hues[key],r.accent,0.16),bg,4.5)
    for(let key of ["red","yellow","green","cyan","blue","magenta"])
        colors["bright_"+key]=mix(colors[key],ink,0.24)
    return colors
}

var outputKeys=["accent","muted","lineColor","focusColor","edgeColor","bar.background","bar.text","bar.active"]
function basic(cfg) {
    let data={appearance:cfg.appearance}
    for(let k of keys)data[k]=cfg[k]
    return data
}
function shape(cfg) {
    let data=Object.assign({},cfg)
    for(let k of outputKeys.concat(keys,["appearance"]))delete data[k]
    return data
}
function imported(info) {
    let c=info.colors
    let input=migrate(info.inputs || {baseSurface:c.background,baseText:c.foreground,
        baseAccent:c.accent,baseMuted:c.dark_foreground || c.foreground,
        baseBorder:c.muted,baseAlert:c.red})
    return Object.assign(input,{accent:c.accent || input.baseAccent,muted:c.dark_foreground || input.baseMuted,
        lineColor:c.muted || input.baseBorder,focusColor:c.accent || input.baseAccent,
        edgeColor:c.muted || input.baseBorder,"bar.background":c.background || input.baseSurface,
        "bar.text":c.foreground || input.baseText,"bar.active":c.red || input.baseAlert})
}
function compose(cfg,info) {
    let out=system(cfg)
    if(!info.colors)return out
    const initial=imported(info), c=info.colors
    const surface=cfg.baseSurface!==initial.baseSurface || cfg.appearance!==initial.appearance
    const accent=cfg.baseAccent!==initial.baseAccent
    const changed={
        baseText:["foreground","bright_foreground","light_foreground","splash_foreground"],
        baseAccent:["accent","splash_accent","selection"],
        baseAlert:["red","bright_red"],baseMuted:["dark_foreground"],baseBorder:["muted"]
    }
    if(!surface) {
        for(let k in changed)if(cfg[k]===initial[k])
            for(let key of changed[k])if(valid(c[key]))out[key]=c[key]
        for(let key of ["background","dark_background","darker_background","lighter_background"])
            if(valid(c[key]))out[key]=c[key]
        out.mode=info.light?"light":"dark"
    }
    for(let k of ["yellow","green","cyan","blue","magenta","orange","brown"]) {
        for(let key of [k,"bright_"+k])if(key in out && valid(c[key])){
            let value=accent?mix(c[key],out.accent,0.16):c[key]
            out[key]=surface||accent?legible(value,out.background,4.5):value
        }
    }
    return out
}
function display(cfg,info) {
    const c=compose(cfg,info)
    return {accent:c.accent,muted:c.dark_foreground,lineColor:c.muted,focusColor:c.accent,
        edgeColor:c.muted,"bar.background":c.background,"bar.text":c.foreground,"bar.active":c.red}
}
