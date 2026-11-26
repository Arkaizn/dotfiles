import Quickshell
import QtQuick
import qs.services

// The theme-switch transition (theme engine, part `transition`; engine spec →
// Theme-switch transition; brain/projects/themes/PHASE2_PROGRESS.md S6). Registers
// itself with Looks as the transition host; without it (the files app) a switch is
// instant. Nothing exists while no switch runs: the windows come and go with a run.
//
// A run (Looks.setTheme → start): one `grim` job takes a still of every monitor
// (PPM, ~25 ms for 2560×1440) into a private folder under $XDG_RUNTIME_DIR, named
// per run → every monitor's overlay (TransitionScreen) loads its still → once all
// show (covering), a frame later the theme is applied underneath
// (Looks.transitionApply) → after that stall the run's kind (kinds/*.qml) plays the
// stills away over the new look: one `p` 0 → 1 over run.ms for every monitor →
// Looks.transitionDone() → stop(), which deletes the stills.
// No stills within 600 ms (grim failed or missing): instant switch, nothing shown.
// Looks' watchdog ends any run that hangs.
//
// Not Quickshell's ScreencopyView: inside the full shell, creating one crashed
// Quickshell 0.3.2 / Qt 6.12 in QWaylandSurface::surface_enter every 5–10 runs
// (Gotchas.md → ScreencopyView); grim runs in its own process.
Scope {
    id: root

    // kind id → file in kinds/
    readonly property var files: ({
        "crossfade": "Crossfade", "system-window": "SystemWindow", "curtain": "Curtain",
        "slash": "Slash", "dust": "Dust", "spin": "Spin", "glitch": "Glitch",
        "disc": "Disc", "checkpoint": "Checkpoint", "web-line": "WebLine"
    })
    property var run: null
    property real p: 0
    property bool covering: false
    property var ready: ({})                // screen name → true once its still shows
    property string stills: ""              // path prefix of this run's stills: <dir>/<token>-
    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || Quickshell.cachePath("run")) + "/quickshell-transition"
    readonly property var api: ({ kinds: Object.keys(files), start: r => root.start(r), stop: () => root.stop() })

    function start(r) {
        const names = Quickshell.screens.map(s => s.name)
        if (names.length === 0 || !files[r.kind] || !names.every(n => /^[A-Za-z0-9._-]{1,64}$/.test(n))) return false
        stop()
        ready = {}
        p = 0
        stills = ""
        r.token = String(Date.now())
        run = r
        captureTimeout.restart()
        // old stills (a run cut short before its job ended) go first; then one still per monitor
        Jobs.run(["sh", "-c", 'd=$1; t=$2; shift 2; mkdir -p -m 700 "$d" && find "$d" -maxdepth 1 -name "*.ppm" -delete || exit 1\n'
                 + 'rc=0; for o; do grim -o "$o" -t ppm "$d/$t-$o.ppm" || rc=1; done; exit $rc',
                  "sh", dir, r.token].concat(names), code => {
            if (!run || run.token !== r.token) { drop(r.token); return }     // superseded: its files go
            if (code === 0) stills = dir + "/" + r.token + "-"
            else Looks.transitionDone()
        })
        return true
    }
    function stop() {
        anim.stop(); captureTimeout.stop(); applyDelay.stop(); playDelay.stop()
        covering = false
        const t = run ? run.token : ""
        run = null
        stills = ""
        if (t) drop(t)
    }
    function drop(token) { Jobs.run(["find", dir, "-maxdepth", "1", "-name", token + "-*.ppm", "-delete"], () => {}) }
    function screenReady(name) {
        if (!run || covering) return
        const r = Object.assign({}, ready)
        r[name] = true
        ready = r
        if (!Quickshell.screens.every(s => ready[s.name])) return
        captureTimeout.stop()
        covering = true
        applyDelay.restart()
    }

    Timer { id: captureTimeout; interval: 600; onTriggered: Looks.transitionDone() }
    // the stills need a frame on screen before the theme changes beneath them
    Timer { id: applyDelay; interval: 50; onTriggered: { Looks.transitionApply(); playDelay.waited = 0; playDelay.restart() } }
    // applying re-evaluates much of the shell: start the clock after that stall
    // and while the theme's wallpaper is being put up (at most 1.2 s, then it goes on)
    Timer {
        id: playDelay; interval: 32
        property int waited: 0
        onTriggered: {
            if (!root.run) return
            if (Looks.wallpaperPending && waited < 1200) { waited += interval; restart(); return }
            anim.duration = root.run.ms; anim.start()
        }
    }
    NumberAnimation {
        id: anim
        target: root; property: "p"; from: 0; to: 1; easing.type: Easing.Linear
        onFinished: Looks.transitionDone()
    }

    LazyLoader {
        active: root.run !== null
        Variants {
            model: Quickshell.screens
            TransitionScreen { host: root }
        }
    }

    // the main shell's theme module: it also lets Looks run wal for other apps (S8a)
    Component.onCompleted: { Looks.transitionHost = api; Looks.mainShell = true }
    Component.onDestruction: if (Looks.transitionHost === api) Looks.transitionHost = null
}
