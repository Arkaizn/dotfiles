.pragma library

// Pure helpers of the login screen (greeter/): sessions from
// /usr/share/wayland-sessions, users from /etc/passwd, what to launch.

// A .desktop file → { id, name, exec, desktopNames: [], tryExec } or null
// (hidden, no Exec, not an application).
function parseDesktop(id, text) {
    const o = {}
    let inEntry = false
    for (const raw of String(text ?? "").split("\n")) {
        const line = raw.trim()
        if (line.startsWith("[")) { inEntry = line === "[Desktop Entry]"; continue }
        if (!inEntry || line === "" || line.startsWith("#")) continue
        const eq = line.indexOf("=")
        if (eq < 1) continue
        const key = line.slice(0, eq).trim()
        if (!(key in o)) o[key] = line.slice(eq + 1).trim()     // first wins; Name[de] etc. are other keys
    }
    if (!o.Exec || (o.Type && o.Type !== "Application") || o.Hidden === "true" || o.NoDisplay === "true") return null
    return {
        id: id,
        name: o.Name || id,
        exec: o.Exec,
        desktopNames: (o.DesktopNames || "").split(/[;:]/).filter(s => s !== ""),
        tryExec: o.TryExec || ""
    }
}

// A session's logo (Nerd Font glyph) by what it is: niri, Hyprland, GNOME, KDE Plasma
// and a few more; anything else gets a monitor. (No niri logo in the font: columns.)
function sessionIcon(session) {
    const s = [session?.id, session?.name].concat(session?.desktopNames ?? []).join(" ").toLowerCase()
    const known = [["niri", "󰕬"], ["hypr", ""], ["gnome", ""], ["plasma", ""], ["kde", ""],
                   ["sway", ""], ["river", ""], ["xfce", ""], ["qtile", ""]]
    for (const [word, glyph] of known) if (s.includes(word)) return glyph
    return "󰍹"
}

// Exec line → argv (desktop-entry quoting; field codes like %U dropped)
function splitExec(exec) {
    const args = []
    let cur = "", quoted = false, has = false
    const s = String(exec ?? "")
    for (let i = 0; i < s.length; i++) {
        const c = s[i]
        if (quoted) {
            if (c === "\\" && i + 1 < s.length) { cur += s[++i]; continue }
            if (c === '"') { quoted = false; continue }
            cur += c
        } else if (c === '"') { quoted = true; has = true }
        else if (c === " " || c === "\t") { if (has || cur !== "") args.push(cur); cur = ""; has = false }
        else cur += c
    }
    if (has || cur !== "") args.push(cur)
    return args.filter(a => !/^%[a-zA-Z]$/.test(a)).map(a => a.replace(/%%/g, "%"))
}

// environment for greetd's start_session
function sessionEnv(session) {
    const names = session.desktopNames.length > 0 ? session.desktopNames : [session.name]
    return ["XDG_SESSION_TYPE=wayland",
            "XDG_CURRENT_DESKTOP=" + names.join(":"),
            "XDG_SESSION_DESKTOP=" + names[0].toLowerCase()]
}

// /etc/passwd → [{ name, uid, gecos }]: people (uid 1000–59999) with a login shell
function users(passwd) {
    const out = []
    for (const line of String(passwd ?? "").split("\n")) {
        const f = line.split(":")
        if (f.length < 7) continue
        const uid = Number(f[2])
        if (!(uid >= 1000 && uid < 60000)) continue
        if (/(nologin|false)$/.test(f[6]) || f[6] === "") continue
        out.push({ name: f[0], uid: uid, gecos: (f[4] || "").split(",")[0] })
    }
    return out
}

// A typed login name → the name to hand to PAM, or "" (nothing usable). Any account
// the system can log in works, also ones not in /etc/passwd (domain accounts:
// name@domain, DOMAIN\name), so only what no login name has is refused.
function cleanUser(text) {
    const s = String(text ?? "").trim()
    if (s === "" || s.length > 128 || s.startsWith("-") || /[\x00-\x1f\x7f:\/]/.test(s)) return ""
    return s
}

// the picker's users: those of /etc/passwd, then the remembered typed ones (uid -1)
function withOthers(list, names) {
    const out = list.slice()
    for (const n of names ?? []) {
        const name = cleanUser(n)
        if (name !== "" && !out.some(u => u.name === name)) out.push({ name: name, uid: -1, gecos: "" })
    }
    return out
}

// typed names to remember after `user` logged in: newest first, at most 5
function rememberOther(names, user) {
    const old = (names ?? []).map(cleanUser).filter(n => n !== "")
    if (!user || user.uid !== -1) return old.slice(0, 5)
    return [user.name].concat(old.filter(n => n !== user.name)).slice(0, 5)
}

// first of `wanted` that is in `list` (by key), else the first of the list
function pick(list, key, wanted) {
    for (const w of wanted) {
        if (!w) continue
        const hit = list.find(x => x[key] === w)
        if (hit) return hit
    }
    return list[0] ?? null
}

// /etc/greetd/config.toml → how you get logged in:
//   "greeter"         the login screen at boot and after logout (install.sh --switch greeter)
//   "autologin-boot"  autologin once per boot, the login screen after logout
//   "autologin"       greetd logs you in without the login screen (the setup before it)
//   "unknown"         unreadable / something else
function greetdMode(text) {
    const s = {}
    let cur = ""
    for (const raw of String(text ?? "").split("\n")) {
        const line = raw.replace(/#.*$/, "").trim()
        const sec = /^\[([a-z_]+)\]$/.exec(line)
        if (sec) { cur = sec[1]; s[cur] = s[cur] ?? {}; continue }
        const kv = /^([a-z_]+)\s*=\s*"(.*)"$/.exec(line)
        if (kv && cur) s[cur][kv[1]] = kv[2]
    }
    const def = s.default_session
    if (!def || !def.command) return "unknown"
    if (def.user !== "greeter") return "autologin"
    if (!def.command.includes("quickshell-greeter")) return "unknown"
    return s.initial_session && s.initial_session.command ? "autologin-boot" : "greeter"
}

// Lock the session at its start (QS_LOCK_AT_START)? Only when greetd logged
// you in without a password: always with "autologin", in the first session of
// a boot with "autologin-boot" (lastBoot = boot id the shell saw last). Fail
// closed: anything unknown locks.
function lockAtStart(mode, bootId, lastBoot) {
    if (mode === "greeter") return false
    if (mode === "autologin-boot") return !bootId || bootId !== lastBoot
    return true
}

// The shell's theme for the login screen (theme engine S8b): meta.json "look", written by
// GreeterSync from services/Looks.qml. Data from the user's side: only known keys, numbers
// in the engine's ranges, colours as plain hex, a font name from a narrow charset; anything
// else is dropped. Missing or junk = Blur (empty layers). Base colours come in colors.json.
var LOOK_NUMBERS = {
    radius: [0, 40], barRadius: [0, 60], panelRadius: [0, 80], popupRadius: [0, 60], buttonradius: [0, 40],
    barInset: [0, 60], panelBorderWidth: [0, 6], flareRadius: [0, 80], pixelSize: [8, 32], bDuration: [0, 2000],
    onPressedButtonScale: [0.5, 1.2], onEnteredButtonScale: [0.5, 1.5]
}
var LOOK_DURATIONS = ["instant", "fast", "normal", "medium", "slow", "slower", "theme", "panelIn", "panelOut"]
var LOOK_SHAPE = { cardRadius: [0, 40], dialogRadius: [0, 60], fieldRadius: [0, 40], buttonRadius: [0, 40], barButtonRadius: [0, 40], barBorder: [0, 6] }
var LOOK_ROLES = ["ink", "accent", "onAccent", "danger", "warning", "success", "info", "card", "raised", "field", "muted", "line", "frame", "frameAlt", "gold", "decoration", "glow", "button", "buttonHover", "buttonPressed", "onButton", "primary", "onPrimary", "btnTop", "btnBottom", "btnTopHover", "btnBottomHover"]
// shape keys for the shared theme parts (ButtonEdge, ThemeCut, the toggle) and the display type (Tokens.font.display*)
var LOOK_SHAPE_ENUM = { buttonEdge: ["ticks", "chamfer", "lean"], cutCorners: ["all", "far", "br", "tl"], toggle: ["pill", "rect", "lean", "diamond"] }
var LOOK_SHAPE_MAPS = { buttonCuts: ["button", "small", "tile", "strip"], buttonTicks: ["button", "small", "tile", "strip"], cuts: ["field", "tooltip", "menu", "toggle", "notification", "badge", "avatar"] }
// the lock part (ThemeEngine.lockLayer): words from a narrow set of keys, printable text without markup
// characters, ≤ 120 chars (shown as plain text anyway); colours as hex; the effect from a fixed list
var LOOK_LOCK_WORDS = ["lockedSince", "anyKey", "anyKeyGreeter", "hello", "greet"]
var LOOK_LOCK_FX = ["split", "stroke", "glow", "soft"]
var LOOK_LOCK_DECOR = ["lily", "slash", "wall", "ring", "hud", "crystals", "webs"]
function cleanLockLook(l) {
    const out = {}
    if (l === null || typeof l !== "object" || Array.isArray(l)) return out
    const hex = v => typeof v === "string" && /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(v)
    if (l.words !== null && typeof l.words === "object" && !Array.isArray(l.words)) {
        const w = {}
        for (const k of LOOK_LOCK_WORDS) {
            const v = l.words[k]
            if (typeof v === "string" && v.length <= 120 && /^[^\u0000-\u001f\u007f<>`$\\]+$/.test(v)) w[k] = v
        }
        if (Object.keys(w).length) out.words = w
    }
    if (hex(l.colon)) out.colon = l.colon
    if (LOOK_LOCK_FX.includes(l.clockFx)) {
        out.clockFx = l.clockFx
        if (hex(l.clockFxColor)) out.clockFxColor = l.clockFxColor
        if (hex(l.clockFxColor2)) out.clockFxColor2 = l.clockFxColor2
    }
    if (typeof l.clockWeight === "number" && isFinite(l.clockWeight) && l.clockWeight >= 100 && l.clockWeight <= 900) out.clockWeight = l.clockWeight
    if (hex(l.cardShadow)) out.cardShadow = l.cardShadow
    if (LOOK_LOCK_DECOR.includes(l.decor)) {
        out.decor = l.decor
        if (hex(l.decorColor)) out.decorColor = l.decorColor
    }
    return out
}
function cleanLook(look) {
    const out = { properties: {}, durations: {}, scale: 1, roles: {}, floor: 0, shape: {}, type: {}, lock: {} }
    const obj = v => v !== null && typeof v === "object" && !Array.isArray(v)
    const num = (v, r) => typeof v === "number" && isFinite(v) && v >= r[0] && v <= r[1]
    if (!obj(look)) return out
    const p = obj(look.properties) ? look.properties : {}
    for (const k of Object.keys(LOOK_NUMBERS)) if (num(p[k], LOOK_NUMBERS[k])) out.properties[k] = p[k]
    if (typeof p.fontBold === "boolean") out.properties.fontBold = p.fontBold
    if (typeof p.fontFamily === "string" && /^[A-Za-z0-9 ._-]{1,64}$/.test(p.fontFamily)) out.properties.fontFamily = p.fontFamily
    const d = obj(look.durations) ? look.durations : {}
    for (const k of LOOK_DURATIONS) if (num(d[k], [0, 5000])) out.durations[k] = d[k]
    if (num(look.scale, [0.25, 4])) out.scale = look.scale
    const r = obj(look.roles) ? look.roles : {}
    for (const k of LOOK_ROLES) if (typeof r[k] === "string" && /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(r[k])) out.roles[k] = r[k]
    if (num(look.floor, [0, 1])) out.floor = look.floor
    const sh = obj(look.shape) ? look.shape : {}
    for (const k of Object.keys(LOOK_SHAPE)) if (num(sh[k], LOOK_SHAPE[k])) out.shape[k] = sh[k]
    for (const k of Object.keys(LOOK_SHAPE_ENUM)) if (LOOK_SHAPE_ENUM[k].includes(sh[k])) out.shape[k] = sh[k]
    for (const k of Object.keys(LOOK_SHAPE_MAPS)) if (obj(sh[k])) {
        const m = {}
        for (const n of LOOK_SHAPE_MAPS[k]) if (num(sh[k][n], [0, 40])) m[n] = sh[k][n]
        out.shape[k] = m
    }
    if (num(sh.buttonLean, [0, 12])) out.shape.buttonLean = sh.buttonLean
    if (typeof sh.iconStrip === "boolean") out.shape.iconStrip = sh.iconStrip
    const t = obj(look.type) ? look.type : {}
    if (typeof t.display === "string" && /^[A-Za-z0-9 ._-]{1,64}$/.test(t.display)) out.type.display = t.display
    if (["none", "upper", "lower"].includes(t.displayCase)) out.type.displayCase = t.displayCase
    for (const [k, r] of [["displayWeight", [100, 900]], ["clockWeight", [100, 900]], ["displayTracking", [-0.2, 0.5]], ["labelTracking", [-0.2, 0.5]]])
        if (num(t[k], r)) out.type[k] = t[k]
    if (typeof t.displayItalic === "boolean") out.type.displayItalic = t.displayItalic
    out.lock = cleanLockLook(look.lock)
    return out
}

