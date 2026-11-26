import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.services

// A theme's surface-open animation (theme engine, part `surfaceOpen`; THEMES.md,
// engine spec → Surface-open animation). Lay it exactly over the surface's visual
// item (`target`) and call play(true) on open, play(false) on close; `finished(opening)`
// fires when it is done. While it plays, the target is hidden and drawn here as a
// live snapshot with the effect; afterwards everything here is unloaded again
// (nothing left running or allocated while the surface is open).
//
// Kinds (Looks.parts.surfaceOpen.kind):
//   slide / unroll / drift / unset   not handled here: `custom` is false, the surface
//                                    keeps its own animation (today's)
//   settle   there at once at 96 %, settles to 100 %          (Tokyo Ghoul)
//   rise     rises 14 px and grows from 96 %, fading in        (Sword Art Online)
//   web      a line drops, the surface follows with one bounce  (Spider-Man)
//   blink    the frame blinks twice, the content is scanned in  (Omniscient Reader)
//   glitch   four hard frames: ghosts, a displaced slice, a tick (Cyberpunk)
//   slash    a cut along the diagonal, two halves snap together  (Bleach)
// Times: the part's [in, out] for `role` (popup / notification / dialog / launcher),
// × Anim.scale; Reduce motion → instant.
Item {
    id: root

    property Item target
    // the part of the target to animate (its own coordinates); empty = all of it
    property rect sourceRect: Qt.rect(0, 0, 0, 0)
    property string role: "popup"
    // ORV's bright frame: floating surfaces (dialogs); attached ones keep the quiet line
    property bool bright: role === "dialog" || role === "notification"
    signal finished(bool opening)

    readonly property var part: Looks.parts.surfaceOpen ?? {}
    readonly property string kind: part.kind ?? "slide"
    readonly property bool custom: ["settle", "rise", "web", "blink", "glitch", "slash"].includes(kind)
    readonly property var times: part[role] ?? part.popup ?? [200, 120]
    readonly property int inMs: Anim.ms(times[0] ?? 200)
    readonly property int outMs: Anim.ms(times[1] ?? 120)
    readonly property var colors: Looks.parts.palette?.colors ?? {}

    property bool playing: false
    property bool opening: true
    property real p: 0                 // 0 → 1 over the run

    function play(open) {
        anim.stop()
        opening = open
        const ms = open ? inMs : outMs
        if (!custom || ms <= 0 || !target) { playing = false; p = 1; finished(open); return }
        p = 0
        playing = true
        anim.duration = ms
        anim.start()
    }
    function stop() { anim.stop(); playing = false }

    // What is drawn right now, in this item's coordinates, for the surface's blur
    // region: the compositor's blur can't fade, scan or scale with the snapshot, so
    // while a kind plays the surface intersects its blur region with this (an empty
    // rect = no blur yet). Faded kinds count as drawn from half opacity on.
    readonly property rect cover: {
        const w = width, h = height, full = Qt.rect(0, 0, w, h), none = Qt.rect(0, 0, 0, 0)
        if (!playing) return full
        if (kind === "blink") {
            const reveal = opening ? outCubic(seg(0.3, 1)) : 1 - inCubic(seg(0, 0.6))
            return Qt.rect(0, 0, w, h * reveal)
        }
        if (kind === "settle" || kind === "rise") {
            const t = opening ? outCubic(p) : inCubic(p)
            const op = opening ? Math.min(1, p * (kind === "settle" ? 2.5 : 1.4)) : 1 - t
            if (op < 0.5) return none
            const s = opening ? 0.96 + 0.04 * t : 1 - 0.04 * t
            const ty = kind === "rise" && opening ? 14 * (1 - t) : 0
            return Qt.rect(w * (1 - s) / 2, ty, w * s, h * s)
        }
        if (kind === "web") {
            if (opening && p <= 0.34) return none
            const t = opening ? outCubic(seg(0.34, 1)) : inCubic(p)
            const y = opening ? (t < 0.8 ? -h * (1 - t / 0.8) + 8 * (t / 0.8) : 8 * (1 - (t - 0.8) / 0.2)) : -h * t
            const y0 = Math.max(0, y)
            return Qt.rect(0, y0, w, Math.max(0, Math.min(h, y + h) - y0))
        }
        if (kind === "slash") {
            const a = opening ? Math.min(1, seg(0.28, 0.28 + 0.25 * 0.72)) : 1 - inCubic(p)
            return a < 0.5 ? none : full
        }
        // glitch: drawn at once; its close is a plain fade
        return opening || p < 0.5 ? full : none
    }

    NumberAnimation {
        id: anim
        target: root; property: "p"; from: 0; to: 1; easing.type: Easing.Linear
        onFinished: { root.playing = false; root.finished(root.opening) }
    }

    // helpers: keyframe interpolation on p
    function seg(a, b) { return Math.max(0, Math.min(1, (p - a) / (b - a))) }
    function outCubic(t) { return 1 - Math.pow(1 - t, 3) }
    function inCubic(t) { return t * t * t }
    function snap(t) { return 1 - Math.pow(1 - t, 4) }        // cubic-bezier(.2,.8,.2,1) look-alike
    // glitch: the hard frame 0..3 (steps(4))
    readonly property int frame: Math.min(3, Math.floor(p * 4))

    // The snapshot lives as long as this item: destroying a ShaderEffectSource with
    // hideSource left its source hidden for good (the panel never came back). Its
    // source is only set while playing; with none it costs nothing.
    ShaderEffectSource {
        id: snap
        sourceItem: root.playing ? root.target : null
        sourceRect: root.sourceRect
        hideSource: root.playing
        live: root.playing
        visible: false
        width: root.width; height: root.height
    }

    Loader {
        anchors.fill: parent
        active: root.playing
        sourceComponent: Item {
            id: fx
            anchors.fill: parent
            readonly property real fw: width
            readonly property real fh: height


            // ── settle / rise / web: the snapshot moved, scaled, faded ──────
            Item {
                id: moved
                anchors.fill: parent
                visible: ["settle", "rise", "web"].includes(root.kind)
                readonly property real t: root.opening ? root.outCubic(root.kind === "web" ? root.seg(0.34, 1) : root.p) : root.inCubic(root.p)
                opacity: root.kind === "web" ? (root.opening ? (root.p > 0.34 ? 1 : 0) : 1 - t)
                       : root.opening ? Math.min(1, root.p * (root.kind === "settle" ? 2.5 : 1.4)) : 1 - t
                transform: [
                    Scale {
                        origin.x: fx.fw / 2; origin.y: 0
                        readonly property real s: root.kind === "web" ? 1 : root.opening ? 0.96 + 0.04 * moved.t : 1 - 0.04 * moved.t
                        xScale: s; yScale: s
                    },
                    Translate {
                        // web: pulled down along the line, 8 px past, back; rise: up from 14 px
                        y: root.kind === "rise" ? (root.opening ? 14 * (1 - moved.t) : 0)
                         : root.kind === "web" ? (root.opening ? (moved.t < 0.8 ? -fx.fh * (1 - moved.t / 0.8) + 8 * (moved.t / 0.8) : 8 * (1 - (moved.t - 0.8) / 0.2)) : -fx.fh * moved.t)
                         : 0
                    }
                ]
                ShaderEffect { anchors.fill: parent; property var source: snap }
            }
            // web: the line from the bar (first 35 %)
            Rectangle {
                visible: root.kind === "web" && root.opening
                x: fx.fw / 2 - 1; y: 0; width: 2
                height: fx.fh * root.seg(0, 0.35)
                color: "#ffffff"
                opacity: 1 - root.seg(0.35, 1)
            }

            // ── blink: frame blinks twice, then the content is scanned in ────
            Item {
                anchors.fill: parent
                visible: root.kind === "blink"
                // open: 0–30 % frame only, 30–100 % scan top-down; close: scan out bottom-up (0–60 %)
                readonly property real reveal: root.opening ? root.outCubic(root.seg(0.3, 1)) : 1 - root.inCubic(root.seg(0, 0.6))
                Item {
                    width: fx.fw; height: fx.fh * parent.reveal
                    clip: true
                    ShaderEffect { width: fx.fw; height: fx.fh; property var source: snap }
                }
                Rectangle {          // the scan line
                    visible: root.opening && root.p > 0.29 && root.p < 0.97
                    y: Math.max(0, fx.fh * parent.reveal - 2); width: fx.fw; height: 2
                    color: root.colors.frameAlt ?? "#cfeaff"
                }
                Rectangle {          // the frame
                    anchors.fill: parent
                    color: "transparent"
                    border.width: root.bright ? 2 : 1
                    border.color: root.bright ? (root.colors.frame ?? "#8fd0ff") : (root.colors.line ?? "#6b8fd0ff")
                    readonly property real p: root.p
                    opacity: root.opening
                        ? (p < 0.08 ? p / 0.08 : p < 0.14 ? 1 : p < 0.21 ? 0 : p < 0.75 ? 1 : 1 - (p - 0.75) / 0.25)
                        : (p < 0.6 ? 0 : p < 0.82 ? 1 : 0)
                }
            }

            // ── glitch: four hard frames ─────────────────────────────────────
            Item {
                anchors.fill: parent
                visible: root.kind === "glitch"
                readonly property real a: root.role === "notification" ? 4 : 8
                readonly property int f: root.frame
                opacity: root.opening ? 1 : 1 - root.p                  // close: a plain fade
                // the surface, nudged left / right on the first two frames
                ShaderEffect {
                    width: fx.fw; height: fx.fh
                    x: !root.opening ? 0 : parent.f === 0 ? -parent.a / 2 : parent.f === 1 ? parent.a / 2 : 0
                    property var source: snap
                }
                // one displaced slice (frames 0–2)
                Item {
                    visible: root.opening && parent.f < 3
                    readonly property var sl: parent.f === 0 ? [0.28, 0.34, 0] : parent.f === 1 ? [0.58, 0.70, 0.04] : [0.40, 0.46, -0.03]
                    x: fx.fw * sl[2]; y: fx.fh * sl[0]
                    width: fx.fw; height: fx.fh * (sl[1] - sl[0])
                    clip: true
                    ShaderEffect { y: -parent.y; width: fx.fw; height: fx.fh; property var source: snap }
                }
                // red and cyan ghosts (frames 0–2)
                Repeater {
                    model: [[root.colors.danger ?? "#ff3b6b", -1], [root.colors.info ?? "#00e5ff", 1]]
                    Rectangle {
                        required property var modelData
                        visible: root.opening && parent.f < 3
                        width: fx.fw; height: fx.fh
                        x: modelData[1] * (parent.f === 0 ? parent.a : parent.f === 1 ? -parent.a / 2 : parent.a / 3)
                        color: Colors.alpha(Qt.color(modelData[0]), 0.08)
                        border.width: 1.5; border.color: modelData[0]
                        opacity: parent.f === 0 ? 0.95 : parent.f === 1 ? 0.8 : 0.6
                    }
                }
                // the tick along the top edge (first frame)
                Rectangle {
                    visible: root.opening && parent.f === 0
                    width: fx.fw; height: 2
                    color: root.colors.accent ?? "#fcee0a"
                }
            }

            // ── slash: a cut, two halves snap together ───────────────────────
            Item {
                id: sl
                anchors.fill: parent
                visible: root.kind === "slash"
                // the cut runs from 60 % along the top to 40 % along the bottom (the kit's angle)
                readonly property real tx: fx.fw * 0.6
                readonly property real bx: fx.fw * 0.4
                readonly property real cut: 0.35
                // halves: open from 28 % on, 8 px apart along the cut → together; close: part 6 px, fade
                readonly property real t: root.opening ? root.snap(root.seg(cut * 0.8, 1)) : root.p
                readonly property real gapX: root.opening ? 8 * (1 - t) : 6 * t
                readonly property real alpha: root.opening ? Math.min(1, root.seg(cut * 0.8, cut * 0.8 + 0.25 * (1 - cut * 0.8)) ) : 1 - root.inCubic(t)
                Repeater {
                    model: [-1, 1]
                    Item {
                        required property int modelData
                        width: fx.fw; height: fx.fh
                        x: modelData * sl.gapX; y: modelData * sl.gapX / 4
                        opacity: sl.alpha
                        ShaderEffect {
                            id: half
                            anchors.fill: parent
                            property var source: snap
                            visible: false
                            layer.enabled: true
                        }
                        Item {
                            id: halfMask
                            anchors.fill: parent; visible: false; layer.enabled: true
                            Shape {
                                anchors.fill: parent
                                ShapePath {
                                    fillColor: "#ffffff"; strokeColor: "transparent"
                                    startX: modelData < 0 ? 0 : sl.tx; startY: 0
                                    PathLine { x: modelData < 0 ? sl.tx : fx.fw; y: 0 }
                                    PathLine { x: modelData < 0 ? sl.bx : fx.fw; y: fx.fh }
                                    PathLine { x: modelData < 0 ? 0 : sl.bx; y: fx.fh }
                                }
                            }
                        }
                        MultiEffect {
                            anchors.fill: parent
                            source: half
                            maskEnabled: true
                            maskSource: halfMask
                        }
                    }
                }
                // the cut: a thin white line with a glow, drawn along the diagonal (first 35 %)
                Rectangle {
                    visible: root.opening
                    readonly property real len: Math.hypot(sl.tx - sl.bx, fx.fh) + 16
                    x: sl.tx - 1; y: -8
                    width: 2; height: len * root.seg(0, sl.cut)
                    color: "#ffffff"
                    transformOrigin: Item.Top
                    rotation: Math.atan2(sl.tx - sl.bx, fx.fh) * 180 / Math.PI
                    opacity: root.p < 0.7 ? 1 : 1 - root.seg(0.7, 1)
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#ffffff"; shadowBlur: 0.6; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
                }
            }
        }
    }
}
