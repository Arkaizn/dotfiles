pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.services
import qs.services.lib

// The theme engine (THEMES.md, brain/projects/themes/PHASE2_PROGRESS.md). Not the
// pywal page: that is Theme.qml (its IPC target `theme` carries these functions too).
//
// Themes are folders in themes/ (themes/<id>/theme.json, themes/README.md), found at
// start and on rescan(). Each part (palette, shape, motion, …) resolves on its own:
// Blur ← the active theme ← a theme mixed in for that part ← my override
// (services/lib/ThemeEngine.js). The state lives in the settings group `looks`.
//
// The engine feeds the existing token layer instead of replacing it: it hands the
// resolved values to Properties.themeLayer (a theme's value is the default under my
// own setting) and Anim.themeDurations / themeScale. Those files don't import this
// one (they are copied into the greeter), so with Blur, or without this service,
// every value is exactly today's.
//
//   qs ipc call theme looksList            qs ipc call theme looksGet
//   qs ipc call theme looksSet <id>         qs ipc call theme looksRescan
Singleton {
    id: root

    readonly property string dir: Quickshell.shellDir + "/themes"
    // id → validated theme; Blur is always there, even without its folder
    property var themes: ({ blur: ThemeEngine.blurTheme() })
    property var warnings: ({})            // id → [text]: what validate() dropped
    property bool scanning: false
    // false until the first scan is in: before it, every theme resolves to Blur, so
    // nothing may act on "Blur" yet (syncWal would restore the wallpaper's colours
    // and re-apply the theme on every reload)
    property bool scanned: false

    // the user's choice (settings group "looks"), resolved against what exists
    readonly property var state: Settings.looks ?? {}
    readonly property var resolved: ThemeEngine.resolve(themes, state)
    readonly property string active: resolved.id
    readonly property var parts: resolved.parts
    readonly property var sources: resolved.sources
    readonly property var current: themes[active] ?? ThemeEngine.blurTheme()
    // [{ id, name, description }], Blur first
    readonly property var list: Object.keys(themes).sort((a, b) => a === "blur" ? -1 : b === "blur" ? 1 : themes[a].name.localeCompare(themes[b].name))
                                    .map(id => ({ id: id, name: themes[id].name, description: themes[id].description ?? "" }))

    // ── what the token layer gets ────────────────────────────────────────────
    readonly property var propertyLayer: ThemeEngine.propertyLayer(parts)
    readonly property var shapeLayer: ThemeEngine.shapeLayer(parts)
    readonly property var typeLayer: ThemeEngine.typeLayer(parts)
    // every layer pushes on its own change: a handler of another layer can run before this binding has
    // re-evaluated and push the old value (Gotchas: onXChanged sees a stale derived binding); without this
    // a switch kept the previous theme's display type (2026-11-21: SAO after Spider in italic caps)
    onTypeLayerChanged: push()
    onShapeLayerChanged: push()
    readonly property var animLayer: ThemeEngine.animLayer(parts)
    onPropertyLayerChanged: push()
    onAnimLayerChanged: push()
    // no blur behind panels (effects.blur false: Bleach, Spider): they must be nearly
    // opaque instead, at the theme's panelAlpha (the specs: 0.94)
    // app / tray icons in the theme's tone (IconFilter): 0 = grey (effects.greyscaleIcons), else
    // effects.iconSaturation; 1 = untouched (Blur, most themes: no layer at all)
    readonly property real iconSaturation: (parts.effects ?? {}).greyscaleIcons ? 0 : Math.max(0, Math.min(1, (parts.effects ?? {}).iconSaturation ?? 1))
    readonly property bool iconFilter: iconSaturation < 1
    readonly property real panelAlphaFloor: (parts.effects ?? {}).blur === false ? (parts.palette?.panelAlpha ?? 0.94) : 0
    onPanelAlphaFloorChanged: push()
    // ── colours (palette part) ───────────────────────────────────────────────
    // The shell gets the palette at once through Colors.themeBase / themeRoles (empty
    // with Blur). Other apps (niri, kitty, cava, the wal templates) get it through a
    // generated wal file, in the background, by the main shell only (syncWal below).
    // From wallpaper (looks.pywal / pywalPer, or the theme's pywalDefault): the palette
    // is tinted from the wallpaper's colours as they were before the theme took over.
    readonly property bool walMode: {
        const per = state.pywalPer?.[active]
        return per === "wal" || (per !== "fixed" && (state.pywal ?? parts.palette?.pywalDefault === true))
    }
    property string beforeText: ""        // the wallpaper's colors.json, kept for the return to Blur
    readonly property var _beforeJson: _json(beforeText)
    // "from wallpaper" with a theme's own picture up: tinted from that picture's pywal colours
    property string themeWallText: ""
    readonly property var _tintFrom: themeWallpaper !== "" ? _json(themeWallText) : _beforeJson
    readonly property var colorLayer: ThemeEngine.colorLayer(parts, walMode ? _tintFrom : null, _beforeJson?.wallpaper)
    onColorLayerChanged: { push(); walSync.restart() }
    function _json(t) { try { return JSON.parse(t) } catch (e) { return null } }
    // what the login screen gets (GreeterSync → meta.json "look", GreeterLib.cleanLook)
    readonly property var greeterLook: ({ properties: propertyLayer, durations: animLayer.durations, scale: animLayer.scale,
                                          roles: colorLayer.roles, floor: panelAlphaFloor, shape: shapeLayer, type: typeLayer, lock: lockLayer })
    // the lock / login screen's words, clock colon and clock effect (Properties.themeLock; {} with Blur)
    readonly property var lockLayer: ThemeEngine.lockLayer(parts, colorLayer.roles)
    onLockLayerChanged: push()

    function push() {
        if (JSON.stringify(Colors.themeBase) !== JSON.stringify(colorLayer.base) || JSON.stringify(Colors.themeRoles) !== JSON.stringify(colorLayer.roles)) {
            // under a transition the colours change at once (the stills cover them)
            Colors.instant = transitionRun !== null
            Colors.themeRoles = colorLayer.roles
            Colors.themeBase = colorLayer.base
            if (Colors.instant) Qt.callLater(() => { Colors.instant = false })
        }
        // assigned only on a real change: every assignment re-runs Properties.applySettings
        if (JSON.stringify(Properties.themeLayer) !== JSON.stringify(propertyLayer)) Properties.themeLayer = propertyLayer
        if (JSON.stringify(Anim.themeDurations) !== JSON.stringify(animLayer.durations)) Anim.themeDurations = animLayer.durations
        if (Anim.themeScale !== animLayer.scale) Anim.themeScale = animLayer.scale
        if (Properties.panelAlphaFloor !== panelAlphaFloor) Properties.panelAlphaFloor = panelAlphaFloor
        if (JSON.stringify(Properties.themeShape) !== JSON.stringify(shapeLayer)) Properties.themeShape = shapeLayer
        if (JSON.stringify(Properties.themeType) !== JSON.stringify(typeLayer)) Properties.themeType = typeLayer
        if (JSON.stringify(Properties.themeLock) !== JSON.stringify(lockLayer)) Properties.themeLock = lockLayer
    }

    // ── discovery ────────────────────────────────────────────────────────────
    function rescan() {
        if (scanning) return
        scanning = true
        Jobs.run(["find", "-L", dir, "-mindepth", "2", "-maxdepth", "2", "-name", "theme.json", "-type", "f"], (code, out) => {
            const found = { blur: ThemeEngine.blurTheme() }, warn = {}
            for (const path of out.split("\n").filter(l => l !== "").sort()) {
                const id = path.split("/").slice(-2)[0]
                let json = null
                try { json = JSON.parse(Files.read(path)) } catch (e) { warn[id] = ["not valid JSON: " + String(e).slice(0, 120)]; continue }
                const r = ThemeEngine.validate(json, id)
                if (!r.ok) { warn[id] = r.warnings; continue }
                found[id] = r.theme
                if (r.warnings.length > 0) warn[id] = r.warnings
            }
            for (const id of Object.keys(warn)) console.warn("theme " + id + ": " + warn[id].join("; "))
            themes = found
            warnings = warn
            scanning = false
            if (!scanned) { scanned = true; walSync.restart() }
        })
    }
    Component.onCompleted: { beforeText = Files.read(_before) ?? ""; themeWallText = Files.read(_themeWallColors) ?? ""; push(); rescan() }

    // ── other apps' colours: the generated wal file ──────────────────────────
    // Only the main shell runs wal (ThemeTransition sets mainShell; the files app
    // doesn't). Idempotent: a marker says what was applied, so a reload runs nothing.
    // Leaving Blur keeps the wallpaper's colors.json (looks-wal-before.json) and puts it
    // back on the return to Blur. A new wallpaper while a theme is active (wal -i rewrote
    // colors.json): that becomes the kept copy and the theme's file is applied again.
    // Tests point QS_WAL_CACHE_DIR / QS_COLORS_FILE / QS_LOOKS_STATE_DIR at scratch
    // folders (wal then skips niri's colours script).
    property bool mainShell: false
    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string stateDir: Quickshell.env("QS_LOOKS_STATE_DIR") || home + "/.local/state/quickshell"
    readonly property string walCache: Quickshell.env("QS_WAL_CACHE_DIR") || ""
    readonly property string colorsFile: Quickshell.env("QS_COLORS_FILE") || home + "/.cache/wal/colors.json"
    readonly property string _marker: stateDir + "/looks-wal.json"            // { key: "blur" | theme id, base }
    readonly property string _before: stateDir + "/looks-wal-before.json"
    readonly property string _themeFile: stateDir + "/looks-wal-theme.json"
    property bool _walBusy: false
    onMainShellChanged: if (mainShell) walSync.restart()
    FileView {
        path: root.colorsFile
        watchChanges: true
        printErrors: false
        onFileChanged: { reload(); walSync.restart() }
    }
    Timer { id: walSync; interval: 400; onTriggered: root.syncWal() }

    function syncWal(fast) {
        if (!mainShell || !scanned) return
        if (_walBusy) { walSync.restart(); return }
        _walBusy = true
        // whether my own wallpaper is up *before* this run (its colours may be kept only then)
        const wm0 = _json(Files.read(_wallMarker) ?? "") ?? {}
        const ownBefore = !wm0.key || wm0.key === "own"
        _syncWallpaper(() => { _walBusy = false; _syncColours(ownBefore) }, fast === true)
    }
    function _syncColours(ownBefore) {
        const themed = Object.keys(colorLayer.base).length > 0, key = active     // as of now: the steps below are async
        const marker = _json(Files.read(_marker) ?? "") ?? {}
        const cur = Files.read(colorsFile) ?? ""
        // then once more: a switch or a new colors.json while this ran is handled next
        const done = () => { _walBusy = false; walSync.restart() }
        if (!themed) {
            if (!marker.key || marker.key === "blur") return
            _walBusy = true
            const back = () => _write(_marker, JSON.stringify({ key: "blur" }), done)
            if (beforeText.trim() !== "") _runWal(_before, back)
            else back()
            return
        }
        // the wallpaper's colours to keep: colors.json now, unless it is this or the
        // previous theme's output; the theme's file carries that wallpaper's path
        const curJson = _json(cur) ?? {}
        // a foreign colors.json is my own wallpaper's only while my own wallpaper was up
        // (else it is wal run on the theme's picture: --login, the light / dark toggle)
        const keep = ownBefore !== false && cur.trim() !== "" && !ThemeEngine.sameColors(cur, colorLayer.base)
                     && !(marker.key && marker.key !== "blur" && ThemeEngine.sameColors(cur, marker.base))
        const wp = keep ? curJson.wallpaper : _beforeJson?.wallpaper
        const base = ThemeEngine.colorLayer(parts, walMode ? (keep ? curJson : _beforeJson) : null, wp).base
        if (ThemeEngine.sameColors(cur, base) && (base.wallpaper === undefined || curJson.wallpaper === base.wallpaper)) {
            if (marker.key !== key) { _walBusy = true; _write(_marker, JSON.stringify({ key: key, base: base }), done) }
            return
        }
        _walBusy = true
        const apply = () => _write(_themeFile, JSON.stringify(base), ok => {
            if (!ok) { done(); return }
            _runWal(_themeFile, () => _write(_marker, JSON.stringify({ key: key, base: base }), done))
        })
        if (keep) _write(_before, cur, ok => { if (ok) beforeText = cur; apply() })
        else apply()
    }

    // ── wallpaper (wallpapers part; THEME_WALLPAPERS.md) ─────────────────────
    // The shell's wallpaper is always one file (pywallpaper.png: awww, the lockscreen and
    // the login screen read it). A theme's own picture is copied there; my own is kept
    // first (looks-wallpaper-own) and comes back with Blur, a part that is off, or a
    // theme without one. A picture I pick while a theme is active is my own and stays
    // until the next switch. Same coordinator as the colours: the wallpaper step runs
    // first (syncWal), so the colours always see which wallpaper is up.
    readonly property string wallFile: Quickshell.env("QS_WALLPAPER_FILE") || home + "/.local/share/backgrounds/pywallpaper.png"
    readonly property string wallCmd: Quickshell.env("QS_WALLPAPER_CMD") || Quickshell.shellDir + "/scripts/set_wallpaper.sh"
    readonly property string _wallMarker: stateDir + "/looks-wallpaper.json"     // { key: "own" | <picture>, theme }
    readonly property string _ownWall: stateDir + "/looks-wallpaper-own"
    readonly property string _themeWallColors: stateDir + "/looks-wal-themewall.json"   // { picture, … pywal colours }
    property bool wallpaperPending: false       // a wallpaper is being put up (the transition waits for it)
    signal wallpaperApplied()
    // the picture the resolved theme wants; "" = my own
    readonly property string themeWallpaper: {
        const w = parts.wallpapers ?? {}, v = parts.palette?.variant
        const p = (v && w.variants?.[v]) || w.default || ""
        if (typeof p !== "string" || !/\.(jpe?g|png)$/i.test(p) || p.split("/").includes("..")) return ""
        return p.startsWith("~/") ? home + p.slice(1) : p.startsWith("/") ? p : dir + "/" + active + "/" + p
    }
    onThemeWallpaperChanged: walSync.restart()
    function ownWallpaperPicked() {
        if (!mainShell) return
        _write(_wallMarker, JSON.stringify({ key: "own", theme: active }), () => {})
    }
    // cb() when done; fast: no wipe (under the transition)
    function _syncWallpaper(cb0, fast) {
        // pending from the moment a change is decided (the transition checks it 32 ms after
        // applying; the copies below are async), cleared on every way out
        const cb = () => { wallpaperPending = false; cb0() }
        const m = _json(Files.read(_wallMarker) ?? "") ?? {}
        const mine = !m.key || m.key === "own", want = themeWallpaper
        // "picked while theme X was on" protects X's switch only while X stays active
        const pickedHere = m.key === "own" && m.theme === active
        const show = (extra) => {
            Jobs.start("looks-wallpaper", ["bash", wallCmd, "--no-wal"].concat(fast ? ["--fast"] : []), {
                store: false, timeout: 60000,
                onLine: t => { if (t.trim() === "shown") { wallpaperPending = false; wallpaperApplied() } },
                onExit: code => {
                    if (wallpaperPending) { wallpaperPending = false; wallpaperApplied() }
                    if (code !== 0) console.warn("theme wallpaper: set_wallpaper.sh failed (exit " + code + ")")
                    extra()
                }
            })
        }
        if (want === "") {
            if (mine) return m.theme ? _write(_wallMarker, JSON.stringify({ key: "own" }), cb) : cb()
            wallpaperPending = true
            // back to my own wallpaper
            if (Files.read(_ownWall + ".sum") === "") return _write(_wallMarker, JSON.stringify({ key: "own" }), cb)
            return Jobs.run(["cp", "--", _ownWall, wallFile], code => {
                if (code !== 0) { console.warn("theme wallpaper: couldn't restore my own wallpaper"); return cb() }
                show(() => _write(_wallMarker, JSON.stringify({ key: "own" }), cb))
            })
        }
        // "from wallpaper": the picture's own pywal colours (private cache; light themes: -l)
        const tint = next => {
            if (!walMode || want === "" || (_json(themeWallText)?.picture === want)) return next()
            const cache = stateDir + "/walgen"
            Jobs.run(["env", "PYWAL_CACHE_DIR=" + cache, "wal", "-i", want, "-n", "-q", "-s", "-t", "-e"].concat(parts.palette?.mode === "light" ? ["-l"] : []), code => {
                const j = code === 0 ? _json(Files.read(cache + "/colors.json") ?? "") : null
                if (j) { j.picture = want; const t = JSON.stringify(j); _write(_themeWallColors, t, () => { themeWallText = t; next() }) }
                else { console.warn("theme wallpaper: pywal failed on " + want); next() }
            })
        }
        if (m.key === want || pickedHere) return tint(cb)
        wallpaperPending = true
        const put = () => Jobs.run(["cp", "--", want, wallFile], code => {
            if (code !== 0) { console.warn("theme wallpaper: " + want + " is missing"); return cb() }
            show(() => _write(_wallMarker, JSON.stringify({ key: want }), () => tint(cb)))
        })
        // leaving my own wallpaper: keep it first (with a checksum, so a restore can be checked)
        if (mine) Jobs.run(["mkdir", "-p", "--", stateDir], () =>
            Jobs.run(["sh", "-c", 'umask 077; cp -- "$1" "$2.tmp" && mv -f -- "$2.tmp" "$2" && md5sum < "$2" > "$2.sum"', "sh", wallFile, _ownWall],
                     code => { if (code === 0) put(); else { console.warn("theme wallpaper: couldn't keep my own wallpaper, not switching it"); cb() } }))
        else put()
    }
    // a private file, written whole (temp + rename), never on argv
    function _write(path, text, cb) {
        Jobs.run(["mkdir", "-p", "--", stateDir], () =>
            Jobs.runInput(["sh", "-c", 'umask 077; cat > "$1.tmp" && mv -f -- "$1.tmp" "$1"', "sh", path], text, code => cb(code === 0)))
    }
    function _runWal(file, cb) {
        // tests (scratch cache): no terminals, ttys or reloads either, so nothing of the live session changes
        const argv = (walCache !== "" ? ["env", "PYWAL_CACHE_DIR=" + walCache] : []).concat(["wal", "--theme", file, "-n", "-q"])
                     .concat(walCache !== "" ? ["-s", "-t", "-e"] : [])
        Jobs.run(argv, code => {
            if (code !== 0) console.warn("theme colours: wal failed (exit " + code + ")")
            if (code === 0 && walCache === "") Jobs.run(["bash", home + "/.config/niri/niri-colors.sh"], () => cb())
            else cb()
        })
    }

    // ── changing it ──────────────────────────────────────────────────────────
    // With a transition (engine spec → Theme-switch transition): the overlay
    // (modules/themetransition, registered as transitionHost) puts a still of the
    // old look on every monitor, calls transitionApply() once all of them cover,
    // plays the new theme's kind and calls transitionDone(). Instant instead when
    // the switch is off (looks.transition), Reduce motion, the session is locked
    // (or the lock state is unknown), no overlay is loaded (the files app) or the
    // theme doesn't change. A second switch during a run ends it: the latest wins,
    // instantly.
    function setTheme(id) {
        if (!themes[id]) return false
        if (transitionRun) {
            const r = transitionRun
            _endTransition()
            if (!r.applied && !r.preview) _apply(r.id)
            _apply(id)
            return true
        }
        const run = id === active ? null : transitionFor(id)
        if (!run || !transitionHost.start(run)) { _apply(id); return true }
        transitionRun = run
        watchdog.interval = run.ms + 3000
        watchdog.restart()
        return true
    }
    function _apply(id) {
        if (id === "blur") Settings.reset("looks", "active")
        else Settings.set("looks", "active", id)
    }

    // ── the theme-switch transition ──────────────────────────────────────────
    property var transitionHost: null      // { kinds: [..], start(run) → bool, stop() }
    property var transitionRun: null       // { id, kind, ms, from, to, applied } while one plays
    readonly property bool transitionOn: state.transition !== false     // absent = on
    function locked() {
        const l = Panels._panels.lockscreen
        return !l || typeof l.locked !== "function" || l.locked() !== false
    }
    // the run for a switch to `id`, or null for an instant one. Kind and time come
    // from the target as it would resolve (mix / off / override count); an unknown
    // or missing kind (Blur) is Blur's crossfade. Times are the theme's own (they may
    // pass 600 ms: Re:Zero 900), × the animation speed, frozen here: the theme's
    // motion scale changes the moment it is applied.
    function transitionFor(id) {
        if (!transitionOn || !transitionHost || Properties.reduceMotion || locked()) return null
        const part = ThemeEngine.resolve(themes, Object.assign({}, state, { active: id })).parts.transition ?? {}
        const known = transitionHost.kinds.includes(part.kind)
        const ms = Math.round((known ? (part.ms ?? 600) : 600) * Math.max(0.25, Properties.animSpeed))
        if (ms <= 0) return null
        return { id: id, kind: known ? part.kind : "crossfade", ms: ms, from: current.name, to: themes[id].name, applied: false }
    }
    // the overlay covers every monitor: apply underneath
    // the Theme page: does a theme take its colours from the wallpaper (same rule as walMode)
    function walModeFor(id) {
        const per = (state.pywalPer ?? {})[id]
        return per === "wal" || (per !== "fixed" && (state.pywal ?? themes[id]?.parts?.palette?.pywalDefault === true))
    }
    // mix, parts switched off, overrides: anything on top of the theme
    readonly property bool hasCustom: state.mixOn === true || Object.keys(state.mix ?? {}).length > 0
                                      || (Array.isArray(state.off) ? state.off.length > 0 : Object.keys(state.off ?? {}).length > 0)
                                      || Object.keys(state.overrides ?? {}).length > 0
    function resetCustom() { for (const k of ["mixOn", "mix", "off", "overrides"]) Settings.reset("looks", k) }
    // the Theme page's Preview: the theme's switch animation plays, nothing changes underneath
    function previewTransition(id) {
        if (transitionRun || !themes[id] || !transitionHost || Properties.reduceMotion || locked()) return false
        const part = ThemeEngine.resolve(themes, Object.assign({}, state, { active: id })).parts.transition ?? {}
        const known = transitionHost.kinds.includes(part.kind)
        const ms = Math.round((known ? (part.ms ?? 600) : 600) * Math.max(0.25, Properties.animSpeed))
        const run = { id: id, kind: known ? part.kind : "crossfade", ms: ms, from: current.name, to: themes[id].name, applied: false, preview: true }
        if (ms <= 0 || !transitionHost.start(run)) return false
        transitionRun = run
        watchdog.interval = run.ms + 3000
        watchdog.restart()
        return true
    }
    // the theme's variant (Ninjago's ninja, ORV's character): one kept per theme
    function setVariant(themeId, variant) {
        const v = Object.assign({}, state.variants ?? {})
        v[themeId] = variant
        Settings.set("looks", "variants", v)
    }
    function variantOf(themeId) {
        const t = themes[themeId], pal = t?.parts?.palette ?? {}
        const v = (state.variants ?? {})[themeId]
        return typeof v === "string" && pal.variants?.[v] ? v : (themeId === active && typeof state.variant === "string" && pal.variants?.[state.variant] ? state.variant : pal.defaultVariant ?? "")
    }
    function transitionApply() {
        const r = transitionRun
        if (!r || r.applied) return
        r.applied = true
        if (r.preview) return
        _apply(r.id)
        // the wallpaper right away (no wipe): the transition waits for it before it reveals
        // (pending already now if it changes: the sync may still be busy with an earlier run)
        const wm = _json(Files.read(_wallMarker) ?? "") ?? {}
        if ((themeWallpaper || "own") !== (wm.key || "own") && !(wm.key === "own" && wm.theme === active)) wallpaperPending = true
        Qt.callLater(() => { walSync.stop(); syncWal(true) })
    }
    function transitionDone() {
        const r = transitionRun
        if (!r) return
        _endTransition()
        if (!r.applied && !r.preview) _apply(r.id)
    }
    function _endTransition() {
        watchdog.stop()
        transitionRun = null
        if (transitionHost) transitionHost.stop()
    }
    // the overlay never stays: whatever happened, it is gone after its time + 3 s
    Timer {
        id: watchdog
        repeat: false
        onTriggered: if (root.transitionRun) { console.warn("theme transition: watchdog ended a run (" + root.transitionRun.kind + ")"); root.transitionDone() }
    }
}
