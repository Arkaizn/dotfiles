import QtQuick
import qs.services

// A theme's still picture behind the lock / login screen's clock (Properties.themeLock.decor, Phase 5
// stage 6; the kit's `lockDecor` in design/kit/themes-batch*.js). Kit sizes are for 2560 × 1440 and
// scale with the screen's height. Drawn once on a Canvas (repainted only when the size or the theme
// changes); nothing is created with Blur or a theme without one. Takes no input and no focus.
//   lily (Ghoul) · slash (Bleach) · wall (AoT) · ring (Ninjago) · hud (Cyberpunk) · crystals (Re:Zero) · webs (Spider)
Item {
    id: root

    readonly property var look: Properties.themeLock ?? {}
    readonly property string kind: look.decor ?? ""
    readonly property color tint: look.decorColor ?? "#ffffff"
    readonly property var kinds: ["lily", "slash", "wall", "ring", "hud", "crystals", "webs"]

    anchors.fill: parent
    enabled: false
    visible: kinds.includes(kind)

    Loader {
        anchors.fill: parent
        active: root.visible && root.width > 0 && root.height > 0
        sourceComponent: Canvas {
            id: c
            readonly property string kind: root.kind
            readonly property color tint: root.tint
            onKindChanged: requestPaint()
            onTintChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            function rgba(col, a) { return Qt.rgba(col.r, col.g, col.b, col.a * a) }
            property real ba: 1                  // the current box's opacity: alphas inside a drawing multiply it
            function alpha(a) { getContext("2d").globalAlpha = ba * a }

            // ── the kit's drawings, in their own 100-unit boxes ──
            function lily(g, col) {               // lily(size, 1, col): stem, stamens, six petals
                g.lineCap = "round"
                g.strokeStyle = "#3d5a3a"; g.lineWidth = 2
                g.beginPath(); g.moveTo(50, 46); g.lineTo(50, 98); g.stroke()
                for (let i = 0; i < 6; i++) {
                    const a = (-150 + i * 24 + (i > 2 ? 12 : 0)) * Math.PI / 180, len = 30 + (i % 2) * 4
                    const sx = 50 + Math.cos(a) * 44, sy = 40 + Math.sin(a) * 40 - 6
                    alpha(0.8); g.strokeStyle = col; g.lineWidth = 0.8
                    g.beginPath(); g.moveTo(50, 46); g.quadraticCurveTo(50 + Math.cos(a) * 30, 52 + Math.sin(a) * 8, sx, sy); g.stroke()
                    alpha(1); g.fillStyle = col
                    g.beginPath(); g.arc(sx, sy, 1.1, 0, Math.PI * 2); g.fill()
                }
                for (let i = 0; i < 6; i++) {
                    const a = (-150 + i * 24 + (i > 2 ? 12 : 0)) * Math.PI / 180, len = 30 + (i % 2) * 4
                    g.strokeStyle = col; g.lineWidth = 2.6
                    g.beginPath(); g.moveTo(50, 46)
                    g.quadraticCurveTo(50 + Math.cos(a) * len * 0.55, 46 + Math.sin(a) * len * 1.25 - 10, 50 + Math.cos(a) * len, 46 + Math.sin(a) * len)
                    g.stroke()
                }
            }
            function web(g, col) {                // web(size): 7 spokes, 5 rings of sagging arcs
                g.strokeStyle = col
                for (let i = 0; i <= 6; i++) {
                    const a = i / 6 * Math.PI / 2
                    g.lineWidth = 0.9; g.beginPath(); g.moveTo(0, 0); g.lineTo(Math.cos(a) * 100, Math.sin(a) * 100); g.stroke()
                }
                g.lineWidth = 0.8
                for (let r = 22; r <= 96; r += 18) for (let i = 0; i < 6; i++) {
                    const a1 = i / 6 * Math.PI / 2, a2 = (i + 1) / 6 * Math.PI / 2, am = (a1 + a2) / 2, q = r * 0.86
                    g.beginPath(); g.moveTo(Math.cos(a1) * r, Math.sin(a1) * r)
                    g.quadraticCurveTo(Math.cos(am) * q, Math.sin(am) * q, Math.cos(a2) * r, Math.sin(a2) * r); g.stroke()
                }
            }
            function spider(g) {                  // spider(s): thread, eight legs, body, head, eyes, smile, stripes (box 100 × 150)
                g.lineCap = "round"
                g.strokeStyle = "rgba(255,255,255,0.75)"; g.lineWidth = 1.4
                g.beginPath(); g.moveTo(50, 0); g.lineTo(50, 58); g.stroke()
                g.translate(0, 52)
                g.strokeStyle = "#14161d"; g.lineWidth = 3.4
                for (const side of [-1, 1]) for (let i = 0; i < 4; i++) {
                    const y = 44 + i * 7
                    g.beginPath(); g.moveTo(50 + side * 12, y)
                    g.quadraticCurveTo(50 + side * (24 + i * 2), y - 12 + i * 7, 50 + side * (34 - i), y + 8 + i * 8); g.stroke()
                }
                const ell = (x, y, rx, ry, fill, line) => {
                    g.save(); g.translate(x, y); g.scale(rx, ry); g.beginPath(); g.arc(0, 0, 1, 0, Math.PI * 2); g.restore()
                    if (fill) { g.fillStyle = fill; g.fill() }
                    if (line) { g.strokeStyle = line; g.lineWidth = 2; g.stroke() }
                }
                ell(50, 52, 19, 21, "#1c1f29", "#0b0c11")
                ell(50, 32, 14, 14, "#232733", "#0b0c11")
                ell(44, 31, 5, 6.5, "#ffffff"); ell(56, 31, 5, 6.5, "#ffffff")
                ell(45, 33, 2.2, 2.2, "#0b0c11"); ell(57, 33, 2.2, 2.2, "#0b0c11")
                g.strokeStyle = "#ffffff"; g.lineWidth = 1.4
                g.beginPath(); g.moveTo(45, 40); g.quadraticCurveTo(50, 44, 55, 40); g.stroke()
                g.strokeStyle = "#e23636"; g.lineWidth = 2.4
                g.beginPath(); g.moveTo(42, 56); g.lineTo(58, 56); g.moveTo(44, 64); g.lineTo(56, 64); g.stroke()
            }
            function crystal(g, col) {            // crystal(s, col): filled diamond, outline, facets
                const dia = () => { g.beginPath(); g.moveTo(50, 4); g.lineTo(72, 38); g.lineTo(50, 96); g.lineTo(28, 38); g.closePath() }
                alpha(0.28); g.fillStyle = col; dia(); g.fill()
                alpha(1); g.strokeStyle = col; g.lineWidth = 2.5; dia(); g.stroke()
                alpha(0.8); g.lineWidth = 1.6
                g.beginPath(); g.moveTo(28, 38); g.lineTo(72, 38); g.moveTo(50, 4); g.lineTo(50, 96)
                g.moveTo(28, 38); g.lineTo(50, 60); g.lineTo(72, 38); g.stroke()
                alpha(1)
            }
            // draw(fn) in a box of `size` px at (x, y) (kit px × u), opacity a
            function box(g, x, y, size, a, fn) {
                g.save(); ba = a; g.globalAlpha = a; g.translate(x, y); g.scale(size / 100, size / 100); fn(); g.restore(); ba = 1
            }

            onPaint: {
                const g = getContext("2d"), W = width, H = height, u = H / 1440
                g.reset()
                if (kind === "lily") {
                    box(g, W - (160 + 760) * u, H + 40 * u - 760 * u, 760 * u, 0.5, () => lily(g, tint))
                } else if (kind === "slash") {
                    // two 118° gradient lines (white at 61.8 %, the accent at 62.6 %), one thin cut across the screen
                    const a = 118 * Math.PI / 180, dx = Math.sin(a), dy = -Math.cos(a), L = Math.abs(W * dx) + Math.abs(H * dy)
                    const cut = (t, w, col) => {
                        const px = W / 2 + (t - 0.5) * L * dx, py = H / 2 + (t - 0.5) * L * dy
                        g.strokeStyle = col; g.lineWidth = Math.max(1, w * L)
                        g.beginPath(); g.moveTo(px - dy * L, py + dx * L); g.lineTo(px + dy * L, py - dx * L); g.stroke()
                    }
                    cut(0.619, 0.002, "rgba(255,255,255,0.9)")
                    cut(0.6266, 0.0012, rgba(tint, 0.9))
                } else if (kind === "wall") {
                    // the wall's top, 190 px: two courses of 380 px blocks, staggered; shadow above, a light top edge
                    const h = 190 * u, top = H - h, bw = 380 * u
                    g.globalAlpha = 0.94
                    const sh = g.createLinearGradient(0, top - 44 * u, 0, top)
                    sh.addColorStop(0, "rgba(0,0,0,0)"); sh.addColorStop(1, "rgba(0,0,0,0.45)")
                    g.fillStyle = sh; g.fillRect(0, top - 44 * u, W, 44 * u)
                    const st = g.createLinearGradient(0, top, 0, H)
                    st.addColorStop(0, "#46484c"); st.addColorStop(1, "#26272a")
                    g.fillStyle = st; g.fillRect(0, top, W, h)
                    // grain: a fixed pattern of pits (same every paint)
                    let s = 7
                    const rnd = () => { s = (s * 16807) % 2147483647; return s / 2147483647 }
                    for (let i = 0; i < W * h / 260; i++) {
                        g.fillStyle = rnd() < 0.5 ? "rgba(0,0,0,0.16)" : "rgba(255,255,255,0.06)"
                        g.fillRect(rnd() * W, top + rnd() * h, 1.2, 1.2)
                    }
                    const joint = (x, y, w, hh) => {
                        g.fillStyle = "rgba(0,0,0,0.5)"; g.fillRect(x, y, w, hh)
                        g.fillStyle = "rgba(255,255,255,0.05)"; g.fillRect(x + (w > hh ? 0 : w), y + (w > hh ? hh : 0), w > hh ? w : 1, w > hh ? 1 : hh)
                    }
                    joint(0, top + h / 2 - 1, W, 1)
                    for (let x = bw - 2; x < W; x += bw) joint(x, top, 1, h / 2)
                    for (let x = bw / 2 + bw - 2; x < W; x += bw) joint(x, top + h / 2, 1, h / 2)
                    g.fillStyle = "rgba(255,255,255,0.14)"; g.fillRect(0, top, W, 1)
                } else if (kind === "ring") {
                    // ring(860, trim, .16) in the middle: an open circle and a short second stroke
                    const S = 860 * u
                    box(g, W / 2 - S / 2, H / 2 - S / 2, S, 0.16, () => {
                        g.strokeStyle = tint; g.lineCap = "round"
                        g.lineWidth = 7; g.beginPath(); g.arc(50, 50, 42, -Math.PI / 2, Math.atan2(-29, -30) + Math.PI * 2, false); g.stroke()
                        alpha(0.7); g.lineWidth = 3
                        g.beginPath(); g.arc(50, 50, 42, Math.atan2(-34, -24), Math.atan2(-41.5, -6), false); g.stroke()
                    })
                } else if (kind === "hud") {
                    // scan lines (1 px every 4) and a thin frame 60 px in, top-left / bottom-right corners cut (40 px)
                    g.fillStyle = "rgba(0,0,0,0.22)"
                    for (let y = 0; y < H; y += 4 * u) g.fillRect(0, y, W, Math.max(1, u))
                    const m = 60 * u, ch = 40 * u, x0 = m + 0.5, y0 = m + 0.5, x1 = W - m - 0.5, y1 = H - m - 0.5
                    g.strokeStyle = rgba(tint, 0.35); g.lineWidth = 1
                    g.beginPath()
                    g.moveTo(x0 + ch, y0); g.lineTo(x1, y0); g.lineTo(x1, y1 - ch)
                    g.moveTo(x1 - ch, y1); g.lineTo(x0, y1); g.lineTo(x0, y0 + ch)
                    g.stroke()
                } else if (kind === "crystals") {
                    box(g, 180 * u, 200 * u, 120 * u, 0.25, () => crystal(g, "#cfe9ff"))
                    box(g, W - (240 + 200) * u, H - (260 + 200) * u, 200 * u, 0.2, () => crystal(g, "#d6ccff"))
                    box(g, W - (520 + 60) * u, 160 * u, 60 * u, 0.3, () => crystal(g, "#ffffff"))
                } else if (kind === "webs") {
                    const S = 520 * u
                    box(g, 0, 0, S, 0.55, () => web(g, "rgba(255,255,255,0.55)"))
                    g.save(); g.translate(W, 0); g.scale(-1, 1); box(g, 0, 0, S, 0.55, () => web(g, "rgba(255,255,255,0.55)")); g.restore()
                    // spider(90, -5): 90 × 135, turned 5° about the top of its thread
                    g.save(); g.translate(W - (420 + 45) * u, 0); g.rotate(-5 * Math.PI / 180); g.translate(-45 * u, 0)
                    g.scale(0.9 * u, 0.9 * u); spider(g); g.restore()
                }
            }
        }
    }
}
