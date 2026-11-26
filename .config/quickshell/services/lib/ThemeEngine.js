.pragma library

// The theme engine's pure logic (THEMES.md, Phase 2). No QML, no I/O: the
// service reads the theme files and settings and hands them in here.
//
//   validate(json, id)          → { ok, theme, warnings }   a theme.json made safe
//   resolve(themes, state)      → { parts, sources }        the parts the shell wears
//   mixPalette(fixed, wal, pal) → { colors, fallbacks }     "Colours from wallpaper" on
//   walFile(colors, wallpaper)  → pywal colors.json object  for `wal --theme`
//   contrast(a, b)              → WCAG ratio of two #rrggbb colours
//
// A theme is made of parts. Each part resolves on its own:
//   Blur's value ← the active theme ← the theme mixed in for that part ← my override
// (later wins, field by field). A part switched off uses Blur's (plus my override).
// Blur itself is the empty theme: every field it leaves out means "as today",
// so with Blur active nothing in the shell changes.
//
// Nothing here throws on bad input: a bad field is dropped (with a warning), a
// bad part is ignored, a bad file falls back to Blur.

const PARTS = ["palette", "typography", "shape", "effects", "motion", "surfaceOpen", "popups",
               "dialogs", "lockscreen", "decorations", "transition", "wallpapers", "extras"]

const HEX = /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/
const ID = /^[a-z][a-z0-9-]{0,31}$/
const SAFE_TEXT = /^[^\0\n\r`$\\]{0,200}$/                 // names, fonts, labels
const SAFE_PATH = /^[A-Za-z0-9_.~\/ -]{1,300}$/            // asset / wallpaper paths, relative or ~/…

// The colour roles a palette may set. Text levels, fills and lines derive from
// `ink` the way Colors.qml does today; a theme sets them only where it differs.
const ROLES = ["background", "surface", "panel", "card", "raised", "field", "ink", "muted", "accent", "accent2",
               "accent3", "onAccent", "danger", "warning", "success", "info", "line", "button", "buttonHover",
               "buttonPressed", "onButton", "primary", "onPrimary", "selection", "glow", "shadow", "scrim", "decoration",
               "trim", "gold", "status", "frame", "frameAlt", "stone", "stoneLow", "paper", "paperLow", "paperInk",
               "hpGood", "hpWarn", "hpLow", "hpFrame", "windowTop", "windowBottom",
               "btnTop", "btnBottom", "btnTopHover", "btnBottomHover"]       // a theme's own button gradient (kit --btn-*)

// Field types: "color", "bool", "text", "path", "id", ["enum", …], [min, max] (a number),
// { "*": type } (a map of that type), "colors" (role → colour), "list:<type>".
const SCHEMA = {
    palette: {
        mode: ["enum", "dark", "light"], pywalDefault: "bool", colors: "colors", panelAlpha: [0, 1],
        signature: "list:role", tint: "list:role", tintAmount: [0, 1],
        variants: { "*": "colors" }, defaultVariant: "id", variantModes: { "*": ["enum", "dark", "light"] },
        variantNames: { "*": "text" }
    },
    typography: {
        family: "text", display: "text", displayCase: ["enum", "none", "upper", "lower"], displayWeight: [100, 900],
        displayItalic: "bool", displayTracking: [-0.2, 0.5], labelTracking: [-0.2, 0.5], labelCase: ["enum", "none", "upper"], clockWeight: [100, 900],
        pixelSize: [8, 32], bold: "bool", tracking: [-5, 10], mono: "text"
    },
    shape: {
        outline: ["enum", "rounded", "cut", "parallelogram", "stone", "hud", "square"],
        join: ["enum", "concave", "straight", "cut", "none"], joinRadius: [0, 80], cut: [0, 80], lean: [0, 40],
        radius: [0, 40], barRadius: [0, 60], panelRadius: [0, 80], popupRadius: [0, 60], buttonRadius: [0, 40],
        cardRadius: [0, 40], dialogRadius: [0, 60], fieldRadius: [0, 40], barButtonRadius: [0, 40],
        border: [0, 6], barBorder: [0, 6], barInset: [0, 60], barHeight: [16, 80], panelGap: [0, 40], flush: "bool",
        offsetShadow: [0, 12], corners: { "*": [0, 80] }, cuts: { "*": [0, 80] },
        toggle: ["enum", "pill", "rect", "lean", "diamond"], workspaceMarker: ["enum", "pill", "rule", "block", "disc", "diamond", "frame", "glow", "tint"],
        cutCorners: ["enum", "all", "far", "br", "tl"], cutCornersFor: { "*": ["enum", "all", "far", "br", "tl"] },
        // ORV v10 (TH-D13): double rail along the outline, button edges, numerals, icon strips
        railOuter: [0, 6], railGap: [0, 20], railInner: [0, 6], buttonEdge: ["enum", "none", "ticks", "chamfer", "lean"],
        ticks: { "*": [0, 40] }, iconStrip: "bool", barButtonTrim: [0, 12], workspaceNumerals: ["enum", "digits", "roman"]
    },
    effects: {
        blur: "bool", blurRadius: [0, 64], shadow: "bool", shadowAlpha: [0, 1], glow: "bool", glowRadius: [0, 64],
        glowAlpha: [0, 1], gradientButtons: "bool", grain: "bool", greyscaleIcons: "bool", panelAlpha: [0, 1],
        shadowY: [0, 40], shadowBlur: [0, 64], shadowOn: ["enum", "all", "popups"], iconSaturation: [0, 1]
    },
    motion: {
        scale: [0.25, 3], easing: ["enum", "standard", "emphasized", "snappy", "soft", "steps"],
        workspace: ["enum", "step", "glow", "slide", "swing", "spin", "snap", "hop", "glide", "flicker", "light", "cut"],
        press: [0.5, 1], hover: [1, 1.3], durations: { "*": [0, 3000] }
    },
    surfaceOpen: {
        kind: ["enum", "slide", "slash", "blink", "glitch", "drift", "rise", "web", "curtain", "unroll", "fade", "settle", "swing"],
        popup: "list:ms", notification: "list:ms", dialog: "list:ms", launcher: "list:ms", bright: "bool"
    },
    popups: { style: "id", frame: ["enum", "panel", "system", "rails", "paper", "comic", "hud", "slash", "plain"], numeral: "bool", title: "text", icon: "bool" },
    dialogs: { style: "id", frame: ["enum", "panel", "system", "rails", "paper", "comic", "hud", "slash", "plain"], title: "text", scrim: [0, 1],
               // the dialogs' own words (Phase 5 stage 1b): polkitTitle, polkitOk, cancel; the request text itself stays verbatim
               words: { "*": "text" } },
    lockscreen: { style: "id", clock: ["enum", "big", "split", "stacked", "mono", "display"], clockAboveCard: "bool", card: "id", media: "id",
                  // Phase 5 stage 6 (lockLayer below): the lock / login screen's words ({name}, {time}), the clock colon's
                  // role, the clock's effect (a tinted copy behind it) and its weight
                  words: { "*": "text" }, colon: "role", clockFx: ["enum", "none", "split", "stroke", "glow", "soft"],
                  clockFxColor: "color", clockFxColor2: "color", clockWeight: [100, 900],
                  decor: ["enum", "none", "lily", "slash", "wall", "ring", "hud", "crystals", "webs"], decorColor: "role", cardShadow: "color" },
    decorations: { bar: "list:id", panel: "list:id", dot: "id", groupIcon: ["enum", "box", "plain"], corners: "id", lily: "bool", web: "bool", spider: "bool", crystals: "bool", rivets: "bool", texture: "id" },
    transition: {
        kind: ["enum", "crossfade", "system-window", "curtain", "slash", "dust", "spin", "glitch", "disc", "checkpoint", "web-line", "wipe"],
        ms: [0, 1500]
    },
    wallpapers: { default: "path", folder: "path", variants: { "*": "path" } },
    extras: { messages: { "*": "text" }, hpBar: "bool", checkpoints: "bool", variantPicker: "bool", scenario: "bool" }
}

// Blur: the empty theme. Every part is {}: "as today". The service reads a field
// with a fallback to today's value (Properties / Anim / Colors), so Blur needs no data.
var BLUR = { id: "blur", name: "Blur", parts: {} }
for (const p of PARTS) BLUR.parts[p] = {}

function isObj(v) { return v !== null && typeof v === "object" && !Array.isArray(v) }

function checkField(type, v) {
    if (type === "color") return typeof v === "string" && HEX.test(v)
    if (type === "bool") return typeof v === "boolean"
    if (type === "text") return typeof v === "string" && SAFE_TEXT.test(v)
    if (type === "path") return typeof v === "string" && SAFE_PATH.test(v) && !v.split("/").includes("..")
    if (type === "id") return typeof v === "string" && ID.test(v)
    if (type === "role") return ROLES.includes(v)
    if (type === "ms") return typeof v === "number" && isFinite(v) && v >= 0 && v <= 3000
    if (Array.isArray(type) && type[0] === "enum") return type.indexOf(v, 1) > 0
    if (Array.isArray(type)) return typeof v === "number" && isFinite(v) && v >= type[0] && v <= type[1]
    return false
}

// one field: returns the clean value or undefined (and records why)
function cleanField(type, v, where, warn) {
    if (typeof type === "string" && type.startsWith("list:")) {
        if (!Array.isArray(v) || v.length > 32) { warn.push(where + ": expected a list"); return undefined }
        const t = type.slice(5), out = v.filter(x => checkField(t, x))
        if (out.length !== v.length) warn.push(where + ": " + (v.length - out.length) + " bad entries dropped")
        return out
    }
    if (type === "colors") {
        if (!isObj(v)) { warn.push(where + ": expected role → colour"); return undefined }
        const out = {}
        for (const k of Object.keys(v)) {
            if (!ROLES.includes(k)) warn.push(where + "." + k + ": unknown colour role")
            else if (!checkField("color", v[k])) warn.push(where + "." + k + ": not a #rrggbb colour")
            else out[k] = v[k].toLowerCase()
        }
        return out
    }
    if (isObj(type)) {                                   // a map: { "*": type }
        if (!isObj(v)) { warn.push(where + ": expected an object"); return undefined }
        const out = {}
        for (const k of Object.keys(v)) {
            if (!ID.test(k) && !/^[a-z][A-Za-z0-9]{0,31}$/.test(k)) { warn.push(where + "." + k + ": bad key"); continue }
            const c = cleanField(type["*"], v[k], where + "." + k, warn)
            if (c !== undefined) out[k] = c
        }
        return out
    }
    if (checkField(type, v)) return v
    warn.push(where + ": bad value " + JSON.stringify(v).slice(0, 40))
    return undefined
}

function validate(json, id) {
    const warnings = []
    if (!isObj(json)) return { ok: false, theme: null, warnings: ["not a theme (expected an object)"] }
    const tid = id ?? json.id
    if (!ID.test(tid ?? "")) return { ok: false, theme: null, warnings: ["bad theme id " + JSON.stringify(tid)] }
    if (json.id !== undefined && id !== undefined && json.id !== id) warnings.push("id " + JSON.stringify(json.id) + " differs from its folder; the folder wins")
    const name = typeof json.name === "string" && SAFE_TEXT.test(json.name) && json.name.length > 0 ? json.name : tid
    const theme = { id: tid, name, description: typeof json.description === "string" && SAFE_TEXT.test(json.description) ? json.description : "", parts: {} }
    const parts = isObj(json.parts) ? json.parts : {}
    for (const p of Object.keys(parts)) if (!PARTS.includes(p)) warnings.push("unknown part " + p + " ignored")
    for (const p of PARTS) {
        const src = parts[p], out = {}
        if (src !== undefined && !isObj(src)) { warnings.push(p + ": expected an object, part ignored"); theme.parts[p] = {}; continue }
        for (const f of Object.keys(src ?? {})) {
            if (!(f in SCHEMA[p])) { warnings.push(p + "." + f + ": unknown field"); continue }
            const c = cleanField(SCHEMA[p][f], src[f], p + "." + f, warnings)
            if (c !== undefined) out[f] = c
        }
        theme.parts[p] = out
    }
    // a signature / tint role must exist in the palette
    const pal = theme.parts.palette
    for (const k of ["signature", "tint"]) if (pal[k]) pal[k] = pal[k].filter(r => pal.colors?.[r] !== undefined || r === "muted")
    return { ok: true, theme, warnings }
}

// shallow-per-field merge; nested maps (colors, durations, corners …) merge key by key
function merge(base, over) {
    const out = Object.assign({}, base)
    for (const k of Object.keys(over ?? {})) out[k] = isObj(over[k]) && isObj(base[k]) ? Object.assign({}, base[k], over[k]) : over[k]
    return out
}

// themes: { id → validated theme }; state: { active, mixOn, mix: { part → id }, off: [part …] or { part: true },
//          overrides: { part → { field → value } }, variant }
function resolve(themes, state) {
    const st = isObj(state) ? state : {}
    const get = id => (typeof id === "string" && themes && themes[id]) ? themes[id] : null
    const active = get(st.active) ?? BLUR
    const off = Array.isArray(st.off) ? st.off : Object.keys(isObj(st.off) ? st.off : {}).filter(k => st.off[k])
    const parts = {}, sources = {}
    for (const p of PARTS) {
        let v = {}, src = "blur"
        if (!off.includes(p)) {
            v = merge(v, active.parts[p]); src = active.id
            const m = st.mixOn ? get(st.mix?.[p]) : null
            if (m) { v = merge(v, m.parts[p]); src = m.id }
        }
        const o = isObj(st.overrides) && isObj(st.overrides[p]) ? cleanPart(p, st.overrides[p]) : {}
        v = merge(v, o)
        parts[p] = v; sources[p] = src
    }
    // a variant (Ninjago) recolours the palette: its colours sit on top, still under my override
    const pal = parts.palette
    // one variant per theme (`variants`: theme id → variant, the Theme page); the older single `variant` after it
    const per = isObj(st.variants) ? st.variants[active.id] : undefined
    const vname = typeof per === "string" && pal.variants?.[per] ? per
                : typeof st.variant === "string" && pal.variants?.[st.variant] ? st.variant : pal.defaultVariant
    if (vname && pal.variants?.[vname]) {
        const ov = isObj(st.overrides?.palette?.colors) ? st.overrides.palette.colors : {}
        pal.colors = Object.assign({}, pal.colors, pal.variants[vname], ov)
        pal.variant = vname
    }
    return { parts, sources, id: active.id }
}

function cleanPart(p, o) { const w = []; const out = {}; for (const f of Object.keys(o)) if (f in SCHEMA[p]) { const c = cleanField(SCHEMA[p][f], o[f], f, w); if (c !== undefined) out[f] = c } return out }

// ── colour ────────────────────────────────────────────────────────────────────
function rgb(h) { const n = parseInt(h.slice(1, 7), 16); return [(n >> 16) & 255, (n >> 8) & 255, n & 255] }
function hex(c) { return "#" + c.map(x => Math.max(0, Math.min(255, Math.round(x))).toString(16).padStart(2, "0")).join("") }
function lin(x) { x /= 255; return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4) }
function luminance(h) { const c = rgb(h); return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2]) }
function contrast(a, b) { const x = luminance(a), y = luminance(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
function toHsl(h) {
    const [r, g, b] = rgb(h).map(x => x / 255), mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2
    if (mx === mn) return [0, 0, l]
    const d = mx - mn, s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
    const hh = mx === r ? (g - b) / d + (g < b ? 6 : 0) : mx === g ? (b - r) / d + 2 : (r - g) / d + 4
    return [hh / 6, s, l]
}
function fromHsl(h, s, l) {
    if (s === 0) return hex([l * 255, l * 255, l * 255])
    const q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
    const f = t => { t = (t + 1) % 1; return t < 1 / 6 ? p + (q - p) * 6 * t : t < 1 / 2 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p }
    return hex([f(h + 1 / 3) * 255, f(h) * 255, f(h - 1 / 3) * 255])
}

// "Colours from wallpaper" on: the roles in `pal.tint` (default: background, surface, panel,
// card, raised, field, muted) take the wallpaper colour's hue and some of its saturation;
// lightness stays the theme's, so the look and the contrast stay. Signature roles never
// change. A tinted colour that leaves ink or muted text below 4.5 : 1 falls back to the fixed one.
// fixed: role → colour; wal: pywal colors.json ({ special, colors }); pal: the palette part
function mixPalette(fixed, wal, pal) {
    const p = isObj(pal) ? pal : {}, out = Object.assign({}, fixed), fallbacks = []
    const sig = new Set(p.signature ?? ["accent", "accent2", "accent3", "danger", "decoration"])
    const tint = (p.tint ?? ["background", "surface", "panel", "card", "raised", "field", "muted"]).filter(r => !sig.has(r) && fixed[r])
    const amount = typeof p.tintAmount === "number" ? p.tintAmount : 0.5
    const src = wal?.special?.background && HEX.test(wal.special.background) ? wal.special.background : null
    const acc = wal?.colors?.color4 && HEX.test(wal.colors.color4) ? wal.colors.color4 : src
    if (!src) return { colors: out, fallbacks: tint.slice() }
    for (const r of tint) {
        const base = toHsl(fixed[r].slice(0, 7)), w = toHsl(r === "muted" ? acc : src)
        const c = fromHsl(w[0], base[1] * (1 - amount) + w[1] * amount, base[2]) + fixed[r].slice(7)
        out[r] = c
    }
    // AA: body text (ink) and hints (muted) must stay readable on every tinted surface
    const ink = (out.ink ?? "#ffffff").slice(0, 7)
    for (const r of tint) {
        if (r === "muted") continue
        const bg = out[r].slice(0, 7)
        if (contrast(ink, bg) < 4.5 || (out.muted && contrast(out.muted.slice(0, 7), bg) < 4.5 && contrast(fixed.muted.slice(0, 7), fixed[r].slice(0, 7)) >= 4.5)) {
            out[r] = fixed[r]; fallbacks.push(r)
        }
    }
    if (out.muted && out.background && contrast(out.muted.slice(0, 7), out.background.slice(0, 7)) < 4.5 && out.muted !== fixed.muted) { out.muted = fixed.muted; fallbacks.push("muted") }
    return { colors: out, fallbacks }
}

// a pywal colors.json from a palette, so niri, kitty, cava, the wal templates and the
// greeter copy follow the theme. Colors.qml reads accent from color6, so it must be the
// accent. The result still goes through ThemeCheck.clean before `wal --theme`.
function walFile(c, wallpaper) {
    const g = k => (c[k] ?? "").slice(0, 7)
    const bg = HEX.test(g("background")) ? g("background") : "#000000"
    const ink = HEX.test(g("ink")) ? g("ink") : (luminance(bg) > 0.5 ? "#18171d" : "#ffffff")
    const pick = (k, d) => HEX.test(g(k)) ? g(k) : d
    const accent = pick("accent", ink)
    const row = [bg, pick("danger", "#f38ba8"), pick("success", "#a6e3a1"), pick("warning", "#f9e2af"),
                 pick("info", "#89b4fa"), pick("accent2", accent), accent, ink]
    const dim = pick("muted", fromHsl(toHsl(ink)[0], toHsl(ink)[1], luminance(bg) > 0.5 ? 0.55 : 0.45))
    const colors = {}
    row.forEach((v, i) => { colors["color" + i] = v })
    colors.color8 = dim
    for (let i = 1; i < 7; i++) colors["color" + (i + 8)] = row[i]
    colors.color15 = ink
    const out = { special: { background: bg, foreground: ink, cursor: ink }, colors }
    if (typeof wallpaper === "string" && /^\/[^'"`$\\\n\r\0]*$/.test(wallpaper)) out.wallpaper = wallpaper
    return out
}

// The shell's colour layer for a resolved palette (Colors.themeBase / themeRoles):
// base = the 16 colours (walFile), roles = the roles Colors takes from a theme, as Qt
// colours (#rrggbbaa → #aarrggbb). Blur / no palette → both empty (today's pywal).
// wal: the wallpaper's colors.json when the theme takes its colours from the wallpaper;
// wallpaper: its path, kept in the generated file (color-mode.sh --wal reads it there).
// (card, raised, field, muted, line: surfaces and text in Colors; the other palette roles,
// decorations and the hp bar, are read from Looks.parts.palette by the theme's own looks)
var LAYER_ROLES = ["ink", "accent", "onAccent", "danger", "warning", "success", "info", "card", "raised", "field", "muted", "line", "frame", "frameAlt", "gold", "decoration", "glow", "windowTop", "windowBottom", "status", "accent2", "paper", "paperLow", "paperInk", "button", "buttonHover", "buttonPressed", "onButton", "primary", "onPrimary", "trim", "shadow", "hpGood", "hpWarn", "hpLow", "hpFrame", "btnTop", "btnBottom", "btnTopHover", "btnBottomHover"]
function qtColor(h) { return typeof h === "string" && HEX.test(h) ? (h.length === 9 ? "#" + h.slice(7, 9) + h.slice(1, 7) : h) : undefined }
function colorLayer(parts, wal, wallpaper) {
    const pal = parts?.palette
    if (!pal || !isObj(pal.colors) || Object.keys(pal.colors).length === 0) return { base: {}, roles: {} }
    const colors = isObj(wal) ? mixPalette(pal.colors, wal, pal).colors : pal.colors
    const roles = {}
    for (const r of LAYER_ROLES) { const q = qtColor(colors[r]); if (q !== undefined) roles[r] = q }
    return { base: walFile(colors, wallpaper), roles: roles }
}
// the same 16 colours? (a colors.json text against a walFile result: was it ours?)
function sameColors(text, base) {
    let j
    try { j = JSON.parse(text) } catch (e) { return false }
    const n = x => String(x ?? "").toLowerCase().slice(0, 7)
    if (!isObj(j) || !isObj(base?.colors) || n(j.special?.background) !== n(base.special?.background)) return false
    for (let i = 0; i < 16; i++) if (n(j.colors?.["color" + i]) !== n(base.colors["color" + i])) return false
    return true
}

// ── the settings group `looks` ────────────────────────────────────────────────
// { active, variant, mixOn, mix: { part → id }, off: [part …], overrides: { part → { field → value } },
//   pywal (bool: colours from wallpaper for themes), pywalPer: { id → "follow" | "fixed" | "wal" },
//   transition (bool) }. Theme ids are checked against the themes that exist when used, not here
//   (a profile may name a theme this machine doesn't have: it falls back to Blur).
// checkState(v, err): err(path, message) for each problem (SettingsTransfer validator shape).
function checkState(v, err) {
    if (!isObj(v)) { err([], "must be an object"); return }
    const known = ["active", "variant", "variants", "mixOn", "mix", "off", "overrides", "pywal", "pywalPer", "transition"]
    for (const k of Object.keys(v)) {
        const x = v[k]
        if (!known.includes(k)) err([k], "unknown setting \"" + k + "\"")
        else if ((k === "active" || k === "variant") && !(typeof x === "string" && ID.test(x))) err([k], "must be a theme / variant id")
        else if (k === "variants") {
            if (!isObj(x)) err([k], "must be theme id → variant id")
            else for (const t of Object.keys(x)) if (!ID.test(t) || !(typeof x[t] === "string" && ID.test(x[t]))) err([k, t], "must be a variant id")
        }
        else if ((k === "mixOn" || k === "pywal" || k === "transition") && typeof x !== "boolean") err([k], "must be true or false")
        else if (k === "mix") {
            if (!isObj(x)) err([k], "must be part → theme id")
            else for (const p of Object.keys(x)) if (!PARTS.includes(p) || !ID.test(String(x[p]))) err([k, p], "unknown part or bad theme id")
        } else if (k === "off") {
            if (!Array.isArray(x) || x.some(p => !PARTS.includes(p))) err([k], "must be a list of part names")
        } else if (k === "overrides") {
            if (!isObj(x)) err([k], "must be part → fields")
            else for (const p of Object.keys(x)) {
                if (!PARTS.includes(p) || !isObj(x[p])) { err([k, p], "unknown part"); continue }
                for (const f of Object.keys(x[p])) {
                    const w = []
                    if (!(f in SCHEMA[p])) err([k, p, f], "unknown field")
                    else if (cleanField(SCHEMA[p][f], x[p][f], f, w) === undefined || w.length) err([k, p, f], w[0] ?? "bad value")
                }
            }
        } else if (k === "pywalPer") {
            if (!isObj(x)) err([k], "must be theme id → follow / fixed / wal")
            else for (const t of Object.keys(x)) if (!ID.test(t) || !["follow", "fixed", "wal"].includes(x[t])) err([k, t], "must be follow, fixed or wal")
        }
    }
}

// ── what the resolved parts change in the existing token layer ───────────────
// Properties keys a theme sets as its default (my own setting in settings.json still wins).
// Blur: {} → every key keeps today's default.
function propertyLayer(parts) {
    const s = parts?.shape ?? {}, t = parts?.typography ?? {}, m = parts?.motion ?? {}, out = {}
    const put = (k, v) => { if (v !== undefined) out[k] = v }
    put("radius", s.radius); put("barRadius", s.barRadius); put("panelRadius", s.panelRadius)
    // buttonradius is the "Bar stat modules" setting: a bar item, so the theme's bar-button radius
    put("popupRadius", s.popupRadius); put("buttonradius", s.barButtonRadius); put("barInset", s.barInset)
    put("panelBorderWidth", s.border)
    // the theme's panel colour: its background (wallpaper-mixed when pywal is on) at its own alpha
    if (typeof parts?.palette?.panelAlpha === "number") out.panelColor = { wal: "background", alpha: parts.palette.panelAlpha }
    if (s.join === "concave") put("flareRadius", s.joinRadius ?? s.panelRadius)
    else if (s.join !== undefined) out.flareRadius = 0                    // straight / cut / none: no concave corner
    put("fontFamily", t.family); put("pixelSize", t.pixelSize); put("fontBold", t.bold)
    put("bDuration", m.durations?.button); put("onPressedButtonScale", m.press); put("onEnteredButtonScale", m.hover)
    return out
}
// shape values without a setting of their own → Properties.themeShape (Tokens.radius / border)
function shapeLayer(parts) {
    const s = parts?.shape ?? {}, out = {}
    for (const k of ["cardRadius", "dialogRadius", "fieldRadius", "buttonRadius", "barButtonRadius", "barBorder"]) if (typeof s[k] === "number") out[k] = s[k]
    // inner cards cut like the panel (TH-D12): the size and the panel's corner set
    if (typeof s.cuts?.card === "number" && s.cuts.card > 0) { out.cardCut = s.cuts.card; out.cardCutCorners = s.cutCorners ?? "all" }
    // the button edge (ORV v10, ButtonEdge): its kind, cuts per button size, tick lengths
    // chamfer (Cyberpunk: cut top left + bottom right, a line) and lean (Bleach: a parallelogram) take the
    // theme's button colours (palette button / buttonHover / …); ticks is ORV v10's edge
    if (s.buttonEdge === "chamfer" || s.buttonEdge === "lean") {
        out.buttonEdge = s.buttonEdge
        out.buttonCuts = { button: s.cuts?.button ?? 6, small: s.cuts?.buttonSmall ?? s.cuts?.button ?? 6, tile: s.cuts?.tile ?? s.cuts?.button ?? 6, strip: s.cuts?.button ?? 6 }
        out.buttonLean = Math.min(8, s.lean ?? 6)
    }
    if (s.buttonEdge === "ticks") {
        out.buttonEdge = "ticks"
        out.buttonCuts = { button: s.cuts?.button ?? 6, small: s.cuts?.buttonSmall ?? s.cuts?.button ?? 6, tile: s.cuts?.tile ?? s.cuts?.button ?? 6, strip: s.cuts?.button ?? 6 }
        out.buttonTicks = { button: s.ticks?.button ?? 6, small: s.ticks?.small ?? 4, tile: s.ticks?.tile ?? 9, strip: s.ticks?.strip ?? 8 }
        out.iconStrip = s.iconStrip === true
    }
    // control frames (ThemeCut: field, tooltip, menu, toggle, notification) on the theme's corner set,
    // and the toggle shape (diamond / rect / lean), for every theme that sets them
    const k = {}
    for (const n of ["field", "tooltip", "menu", "toggle", "notification", "badge", "avatar"]) if (typeof s.cuts?.[n] === "number") k[n] = s.cuts[n]
    if (Object.keys(k).length) {
        out.cuts = k; out.cutCorners = s.cutCorners ?? "all"
        // a control whose cut sits on other corners than the theme's set (Bleach: the notification's top left)
        const f = {}
        for (const n in k) if (typeof s.cutCornersFor?.[n] === "string") f[n] = s.cutCornersFor[n]
        if (Object.keys(f).length) out.cutCornersFor = f
    }
    if (s.toggle) out.toggle = s.toggle
    return out
}
// typography values without a setting of their own → Properties.themeType (Tokens.font display*)
function typeLayer(parts) {
    const t = parts?.typography ?? {}, out = {}
    for (const k of ["display", "displayCase", "displayWeight", "displayItalic", "displayTracking", "labelTracking", "labelCase", "clockWeight"]) if (t[k] !== undefined) out[k] = t[k]
    return out
}
// the lock / login screen's look → Properties.themeLock (read by modules/lockscreen/parts, also in the greeter):
// words (known keys only), colon (the role's colour, Qt #aarrggbb), clockFx + its colours, clockWeight,
// decor (LockDecor's picture) + decorColor (its role's colour). {} with Blur.
var LOCK_WORDS = ["lockedSince", "anyKey", "anyKeyGreeter", "hello", "greet"]
function lockLayer(parts, roles) {
    const l = parts?.lockscreen ?? {}, out = {}
    if (isObj(l.words)) {
        const w = {}
        for (const k of LOCK_WORDS) if (typeof l.words[k] === "string" && l.words[k] !== "") w[k] = l.words[k]
        if (Object.keys(w).length) out.words = w
    }
    if (typeof l.colon === "string" && isObj(roles) && typeof roles[l.colon] === "string") out.colon = roles[l.colon]
    if (typeof l.clockFx === "string" && l.clockFx !== "none") {
        out.clockFx = l.clockFx
        const c1 = qtColor(l.clockFxColor), c2 = qtColor(l.clockFxColor2)
        if (c1 !== undefined) out.clockFxColor = c1
        if (c2 !== undefined) out.clockFxColor2 = c2
    }
    if (typeof l.clockWeight === "number") out.clockWeight = l.clockWeight
    const cs = qtColor(l.cardShadow)
    if (cs !== undefined) out.cardShadow = cs
    if (typeof l.decor === "string" && l.decor !== "none") {
        out.decor = l.decor
        if (typeof l.decorColor === "string" && isObj(roles) && typeof roles[l.decorColor] === "string") out.decorColor = roles[l.decorColor]
    }
    return out
}
// Anim: base durations a theme replaces (by Anim's token names) and its speed factor
function animLayer(parts) {
    const m = parts?.motion ?? {}, d = m.durations ?? {}, out = {}
    for (const k of ["instant", "fast", "normal", "medium", "slow", "slower", "theme", "panelIn", "panelOut", "workspace"]) if (typeof d[k] === "number") out[k] = d[k]
    return { durations: out, scale: typeof m.scale === "number" ? m.scale : 1 }
}
function blurTheme() { return BLUR }
