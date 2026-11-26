import QtQuick
import qs.services

// decorations.texture = "stone" (Attack on Titan, aot/v2 bar + v3 "everything attached to the bar has the
// bar's stone"; kit: GRAIN, COURSES, MASONRY): the wall's surface over the host's own fill. Pitted grain and
// courses of 22 px blocks with staggered joints (dark line + a faint light one under it), clipped to the
// host's outline (`textureOutline`, an SVG path in the host's own coordinates). The fill colour stays the
// owner's panel background (TH-D14), so the stone gradient of the mockups is not drawn. Painted once per
// size (a Canvas, no animation); the bar also carries the regiment's cloth tag (accent / accent2: the
// variant's pair) just under its left third. Top bar and its panels only.
Item {
    id: root
    property var host
    property var value
    anchors.fill: parent

    readonly property bool isBar: host?.decoInput !== undefined
    readonly property bool on: (host?.edge ?? "top") === "top" && (host?.textureOutline ?? "") !== ""
    readonly property string outline: on ? host.textureOutline : ""

    Canvas {
        id: stone
        anchors.fill: parent
        visible: root.on
        renderStrategy: Canvas.Immediate
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections { target: root; function onOutlineChanged() { stone.requestPaint() } }
        onPaint: {
            const ctx = getContext("2d"), w = width, h = height
            ctx.reset()
            if (!root.on || w < 2 || h < 2) return
            ctx.save()
            ctx.path = root.outline
            ctx.clip()
            // grain: a fixed pseudo-random speckle (the same stone every time)
            let seed = 7
            const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647 }
            const n = Math.min(60000, Math.floor(w * h / 14))
            for (let i = 0; i < n; i++) {
                const v = rnd()
                ctx.fillStyle = v < 0.5 ? "rgba(0,0,0," + (0.10 + v * 0.16).toFixed(3) + ")" : "rgba(255,255,255," + ((v - 0.5) * 0.10).toFixed(3) + ")"
                ctx.fillRect(Math.floor(rnd() * w), Math.floor(rnd() * h), 1 + (v > 0.92 ? 1 : 0), 1)
            }
            // courses: a joint every 22 px down, every 190 px across, staggered by 95 per course
            for (let y = 0, row = 0; y < h; y += 22, row++) {
                if (y > 0) {
                    ctx.fillStyle = "rgba(0,0,0,0.5)"; ctx.fillRect(0, y - 1, w, 1)
                    ctx.fillStyle = "rgba(255,255,255,0.05)"; ctx.fillRect(0, y, w, 1)
                }
                for (let x = (row % 2) * 95; x < w; x += 190) {
                    ctx.fillStyle = "rgba(0,0,0,0.5)"; ctx.fillRect(x, y, 1, Math.min(22, h - y))
                    ctx.fillStyle = "rgba(255,255,255,0.05)"; ctx.fillRect(x + 1, y, 1, Math.min(22, h - y))
                }
            }
            ctx.restore()
        }
    }

    // the regiment's cloth tag, hanging under the bar (two colours, no emblem)
    Canvas {
        visible: root.on && root.isBar
        width: 22; height: 30
        x: root.width * 520 / 2540; y: root.height - 2
        readonly property color a: Colors.accent
        readonly property color b: Colors.role("accent2", Colors.ink)
        onAChanged: requestPaint()
        onBChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = a; ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(22, 0); ctx.lineTo(22, 22); ctx.lineTo(11, 30); ctx.lineTo(0, 22); ctx.closePath(); ctx.fill()
            ctx.fillStyle = b; ctx.beginPath(); ctx.moveTo(22, 0); ctx.lineTo(22, 22); ctx.lineTo(11, 30); ctx.lineTo(11, 11); ctx.closePath(); ctx.fill()
            ctx.strokeStyle = "rgba(0,0,0,0.45)"; ctx.lineWidth = 1
            ctx.beginPath(); ctx.moveTo(0.5, 0); ctx.lineTo(21.5, 0); ctx.lineTo(21.5, 22); ctx.lineTo(11, 29.5); ctx.lineTo(0.5, 22); ctx.closePath(); ctx.stroke()
        }
    }
}
